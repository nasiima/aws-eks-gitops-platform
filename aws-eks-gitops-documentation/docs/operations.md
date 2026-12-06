# Operations and Rebuild Runbook

This runbook captures the workflow used to build and operate the EKS portfolio project. It distinguishes what is **managed by Terraform/Git** from what was **manually installed with Helm or the console**. Execute commands from the repository root unless otherwise specified.

## Preconditions

- AWS CLI authenticated in account hosting the EKS cluster; GitHub CLI, Git, Terraform, Helm, Docker and `kubectl` installed.
- AWS region: `eu-north-1`; cluster: `aws-eks-gitops-platform-eks`.
- GitHub Actions OIDC deploy role and required inline permissions available.
- GitHub `dev` environment variables configured (particularly `ADMIN_CIDR`, if used by your workflow).
- Terraform S3 remote backend exists and is accessible before infrastructure deployment.
- Domain/Route 53 hosted zone and ACM validation remain available if reusing the hostname.

**Safety:** Never commit credentials or hardcode a wide-open Kubernetes API CIDR. Don't run a local `terraform apply` if it uses a different AWS identity from the GitHub Actions role: the build previously encountered differences in EKS access-entry planning between identities.

## 1. Validate AWS identity and cluster

```bash
aws login
aws sts get-caller-identity
aws eks describe-cluster --name aws-eks-gitops-platform-eks \
  --region eu-north-1 --query 'cluster.status' --output text
aws eks update-kubeconfig --name aws-eks-gitops-platform-eks --region eu-north-1
kubectl get nodes
```

If `aws login` has expired, authenticate again. If `kubectl` times out but AWS CLI authentication works, compare the live EKS public endpoint allowlist to your **current** public IP:

```bash
curl -4 https://checkip.amazonaws.com
aws eks describe-cluster --name aws-eks-gitops-platform-eks \
  --region eu-north-1 \
  --query 'cluster.resourcesVpcConfig.publicAccessCidrs' --output json
```

An approved administrator may update EKS public-access CIDRs; also update the corresponding GitHub `dev` environment `ADMIN_CIDR` to prevent Terraform reverting the setting. Use the narrowest possible admin CIDR. Never apply this workaround blindly to a different account/cluster.

## 2. Provision infrastructure using GitHub Actions

The repository contains `.github/workflows/deploy-infra.yml`, with Terraform checks, TFLint, Checkov, a plan and guarded apply. Trigger the workflow from GitHub Actions after reviewing its inputs and environment.

Expect a clean new build to include `create` actions. After an existing deployment, expected plans should not include unintended updates or deletions. The deployment safety allowlist blocks unapproved actions; **do not disable it just to make a red job green**.

Before `apply`, inspect any proposed updates to EKS addons, public API CIDRs, cluster versions, IAM OIDC thumbprints or other existing resources. During the build, a stale `ADMIN_CIDR` caused a proposed cluster update, and resolving the configuration mismatch restored a clean plan.

**Role bootstrap warning:** Some GitHub Actions role permissions were added manually with IAM inline policies:
- `AWSLoadBalancerControllerTerraformPermissions`
- `ExternalDNSTerraformPermissions`
- `GrafanaCloudWatchTerraformPermissions`

Their presence can be checked with:

```bash
aws iam list-role-policies --role-name github-actions-deploy-role \
  --query 'PolicyNames' --output json
```

Recreating `github-actions-deploy-role` may delete these inline policies. Restore/bootstrap them before running Terraform if absent. Do not grant broad IAM wildcard administrative privileges as a shortcut.

## 3. Verify cluster resources

```bash
kubectl get nodes -o wide
kubectl get pods -A
kubectl get ingress -A
kubectl get svc -A
```

Verify EKS addons from AWS:

```bash
aws eks list-addons --cluster-name aws-eks-gitops-platform-eks \
  --region eu-north-1
```

## 4. Reinstall Helm components after a full rebuild

**Important:** The Terraform pipeline does **not** automatically reinstall these Helm releases, based on the implementation captured here. EKS recreation removes in-cluster controllers, Argo CD and monitoring. Reinstall when the new cluster and Pod Identity associations are ready.

Add chart repositories:

```bash
helm repo add eks https://aws.github.io/eks-charts
helm repo add external-dns https://kubernetes-sigs.github.io/external-dns/
helm repo add argo https://argoproj.github.io/argo-helm
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
```

Install the ALB controller using its saved Helm values:

```bash
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --version 3.7.0 -n kube-system \
  -f helm-values/aws-load-balancer-controller.yaml --wait
```

Install ExternalDNS:

```bash
helm upgrade --install external-dns external-dns/external-dns \
  --version 1.24.0 -n kube-system \
  -f helm-values/external-dns.yaml --wait
```

Install Argo CD (the observed release used chart `argo/argo-cd` `10.20.4`):

```bash
helm upgrade --install argocd argo/argo-cd \
  --version 10.20.4 -n argocd --create-namespace --wait --timeout 10m
kubectl apply -f argocd/application.yaml
kubectl get applications -n argocd
```

Argo CD must be able to reach the GitHub repository. At build time the repository was initially private, causing `authentication required: Repository not found`; it was subsequently made public and the Application reached `Synced` / `Healthy`. For a private repository, use appropriately scoped Git credentials via Argo CD instead of making a sensitive repository public.

Install the monitoring stack:

```bash
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --version 94.5.0 -n monitoring --create-namespace \
  -f helm-values/monitoring.yaml --wait --timeout 10m
kubectl get pods -n monitoring
```

**Grafana:**

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
```

In a separate terminal (do not post this password publicly):

```bash
kubectl get secret monitoring-grafana -n monitoring \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

Browse `http://localhost:3000`. The CloudWatch data source should be provisioned by Helm values, using default AWS SDK authentication and EKS Pod Identity.

## 5. Application deployment and GitOps verification

The container image is built/pushed to Amazon ECR by `.github/workflows/build-and-push.yml`. Ensure `k8s/deployment.yaml` points to an image tag that **exists** in ECR before pushing it to Git. In the build observed, tag `db37349` worked; an earlier manifest used a nonexistent `v1` tag and Pods could not pull the image.

```bash
kubectl get deployment eks-gitops-app
kubectl get pods -l app=eks-gitops-app
kubectl get deployment eks-gitops-app \
  -o jsonpath='{.spec.template.spec.containers[*].image}{"\n"}'
kubectl get applications -n argocd
```

Expected Argo CD Application: `eks-gitops-app` showing `Synced` and `Healthy`. GitOps auto-sync, prune and self-heal are configured; retain caution around `prune: true` when altering manifests.

## 6. Route 53, ACM and ingress checks

```bash
kubectl get ingress eks-gitops-ingress -n default
aws acm list-certificates --region eu-north-1
aws route53 list-resource-record-sets \
  --hosted-zone-id Z07775131SJRJEF8EVJCV \
  --query "ResourceRecordSets[?contains(Name, 'app.nasiimacloud.uk')]" \
  --output json
curl -i https://app.nasiimacloud.uk/health
curl -I http://app.nasiimacloud.uk/health
```

Expected HTTPS health check is a successful application response (when the application and ALB targets are healthy), and HTTP should redirect to HTTPS. DNS target/ALB names may change after a rebuild. Verify target health and ExternalDNS ownership if DNS is not updating.

## 7. Monitoring validation

- Grafana dashboard **Kubernetes / Compute Resources / Cluster**: CPU and memory usage by namespace.
- **Kubernetes / Compute Resources / Node (Pods)**: per-node Pod CPU and memory.
- Custom **AWS EKS - ALB Traffic**: RequestCount, ALB HTTP 5XX and TargetResponseTime.
- CloudWatch namespace `AWS/ApplicationELB`; region `eu-north-1`.

The custom dashboard is exported to `monitoring/dashboards/alb-traffic.json` in **Grafana `dashboard.grafana.app/v2` resource format**. The file is a source-controlled backup, **not a deployed Helm dashboard provisioner**. Import/convert it after a rebuild, or configure supported provisioning in the future. An empty ALB 5XX panel often means no datapoints were published for the selected time range.

## 8. Cost control and cleanup

Before leaving the environment running, check AWS Billing/Cost Explorer and configure a budget alert. EKS, EC2 managed nodes, NAT Gateway and ALB may incur recurring charges; Route 53 hosted zones and domain registration can incur charges independently.

The repository contains a **separate destruction workflow** (`.github/workflows/destroy-infra.yaml`). Review its exact deletion plan and GitHub confirmation input before running it. Preserve or intentionally remove domain registration, Route 53 hosted zone and ACM resources separately as appropriate; the registered domain may not be part of the same Terraform state.

To avoid surprises, do **not** run ad hoc `terraform destroy` from a local session with different IAM credentials or backend settings. After teardown, verify which AWS resources and Helm/Kubernetes resources remain and check accrued costs.

## 9. Known failure modes seen during implementation

| Symptom | Cause encountered | Recommended diagnostic |
|---|---|---|
| `kubectl` fails with expired session | AWS CLI login expired | `aws login`, then `aws sts get-caller-identity` |
| Kubernetes API timeout | Current public IP not in EKS API allowlist | Check `curl -4 https://checkip.amazonaws.com` and EKS `publicAccessCidrs`; reconcile GitHub variable |
| Terraform plan contains 6 updates | Addon versions/OIDC re-evaluation and stale admin CIDR | Inspect all changed addresses; repair config mismatch; do not bypass safety guard |
| Terraform `iam:CreateRole`/`iam:CreatePolicy` denied | Deploy role lacks scoped IAM creation permission | Restore relevant inline bootstrap policy |
| Argo CD `Repository not found` | Repo private without Argo CD credentials | Configure repo auth or make suitable repo accessible |
| ECR image `ErrImagePull` | Referenced image tag absent from registry | Compare Kubernetes manifest tag with ECR tags |
| CloudWatch query says `No data` | Missing recent request/error datapoints or query dimension mismatch | Inspect region, metric, LoadBalancer dimension, time range; verify in CloudWatch |
| Grafana panel says `No visualization configured` | Panel visualization type not selected | Choose `Time series` and save |

## 10. Limitations of current rebuild automation

It is not accurate to say the whole EKS platform can be recreated from *only one workflow* yet. Terraform infrastructure is codified, but manual/Helm steps, bootstrap IAM inline policies, Grafana dashboard import and image-tag promotion still need full automation. Capturing these gaps explicitly is a strength in technical interviews: you can explain both the working system and concrete improvements.
