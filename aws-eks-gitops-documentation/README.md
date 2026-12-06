# AWS EKS GitOps Platform

**A production-inspired DevOps portfolio project built on AWS, Kubernetes, Terraform, GitHub Actions, Argo CD, Prometheus and Grafana.**

This project deploys a containerised Flask status application to Amazon Elastic Kubernetes Service (EKS). Terraform provisions the AWS infrastructure; GitHub Actions validates infrastructure and builds the container image; Argo CD reconciles Kubernetes application manifests from Git; AWS Load Balancer Controller exposes the application through an HTTPS Application Load Balancer (ALB); ExternalDNS integrates Ingress with Amazon Route 53; and Prometheus, Grafana and Amazon CloudWatch provide visibility into the cluster and incoming traffic.

> **Status:** Core infrastructure, application delivery, DNS/TLS, GitOps and monitoring were implemented and observed working in December 2026. This repository is a learning/portfolio platform, **not** a fully hardened production deployment. See [Known limitations](#known-limitations-and-next-improvements).

## Architecture at a glance

```mermaid
flowchart LR
    Visitor([User / browser]) --> DNS[Route 53\napp.nasiimacloud.uk]
    DNS --> ALB[Public Application Load Balancer\nHTTP 80 → HTTPS 443\nACM certificate]
    ALB --> App[Flask app Service\nEKS Pods × 2]

    Dev[Developer] --> GH[GitHub repository]
    GH --> GA[GitHub Actions\nTerraform checks + plan/apply\nDocker build + Trivy + ECR]
    GA --> AWS[AWS infrastructure\nTerraform]
    GA --> ECR[Amazon ECR]
    ECR --> App
    GH --> Argo[Argo CD\nAuto-sync + self-heal]
    Argo --> App

    Ingress[Kubernetes Ingress] --> Controller[AWS Load Balancer Controller]
    Controller --> ALB
    Ingress --> ExtDNS[ExternalDNS]
    ExtDNS --> DNS

    App --> Prom[Prometheus\nPod / node metrics]
    Prom --> Graf[Grafana]
    ALB --> CW[CloudWatch\nALB metrics]
    CW --> Graf
```

This overview is intentionally simplified. The [detailed architecture](docs/architecture.md) shows VPC boundaries, public/private subnets, identity, security groups and deployment flows.

## Technologies

| Layer | Technology | Purpose |
|---|---|---|
| Infrastructure as Code | Terraform | VPC, EKS, IAM, addons and controller-related AWS resources |
| Cloud platform | AWS (`eu-north-1`) | Hosted platform and managed services |
| Networking | VPC, subnets, NAT Gateway, Internet Gateway, security groups | Public entry and private compute |
| Orchestration | Amazon EKS, Kubernetes | Run and manage containers |
| Container build and registry | Docker, Amazon ECR | Package and store the Flask application |
| Continuous integration / delivery | GitHub Actions | Validate Terraform, scan code/images, push images, run infrastructure deployment |
| GitOps | Argo CD | Reconcile Kubernetes manifests from the repository |
| Public routing | AWS Load Balancer Controller, ALB | Route HTTPS traffic to Kubernetes services |
| DNS and TLS | Route 53, ExternalDNS, AWS Certificate Manager | Domain resolution and TLS certificate |
| Metrics | Prometheus, Node Exporter, kube-state-metrics | Kubernetes and node observability |
| Visualisation | Grafana, CloudWatch data source | Cluster health and ALB traffic dashboards |

## Implemented architecture

- **Region:** `eu-north-1` (Stockholm).
- **EKS cluster:** `aws-eks-gitops-platform-eks`, Kubernetes 1.35 at the time of implementation.
- **VPC:** `10.0.0.0/16`, spanning three Availability Zones.
- **Subnets:** three public `/24` subnets for public-facing infrastructure and three private `/24` subnets for worker nodes. Public subnet CIDRs: `10.0.4.0/24`, `10.0.5.0/24`, `10.0.6.0/24`. Private subnet CIDRs: `10.0.1.0/24`, `10.0.2.0/24`, `10.0.3.0/24`.
- **Outbound networking:** one NAT Gateway for the private subnets. This is cost-conscious but not fully zone-redundant.
- **Compute:** managed node group using `t3.large`, desired 2 nodes, min 1, max 2. Nodes run in private subnets.
- **Cluster access:** Kubernetes API public endpoint CIDR-restricted to a configured admin address, with private endpoint access enabled. The allowed IP can change between sessions.
- **EKS addons:** VPC CNI, CoreDNS, kube-proxy and EKS Pod Identity Agent.
- **Application:** Flask container on port `8080`, two replicas, `/health` and `/ready` probes, `ClusterIP` Service exposing port `80` to the container.
- **Public host:** `https://app.nasiimacloud.uk` with an ACM-issued certificate and an internet-facing ALB.

Resource names and versions reflect the implementation discussed in December 2026 and should be checked against live AWS/Kubernetes state when rebuilding.

## Repository layout

```text
aws-eks-gitops/
├── .github/workflows/
│   ├── deploy-infra.yml             # Terraform checks, plan, guarded apply
│   ├── destroy-infra.yaml           # Infrastructure teardown workflow
│   └── build-and-push.yml           # Docker image CI, scanning and ECR push
├── app/                             # Flask application and Docker build context
├── terraform/                       # VPC, EKS, IAM, ECR/related resources
│   ├── eks.tf
│   ├── load-balancer-controller.tf
│   ├── external-dns.tf
│   └── grafana-cloudwatch.tf
├── k8s/
│   ├── deployment.yaml
│   ├── service.yaml
│   └── ingress.yaml
├── argocd/
│   └── application.yaml
├── helm-values/
│   ├── aws-load-balancer-controller.yaml
│   ├── external-dns.yaml
│   └── monitoring.yaml
├── monitoring/dashboards/
│   └── alb-traffic.json             # Saved Grafana dashboard export / backup
└── docs/
    ├── architecture.md
    └── operations.md
```

The files under `docs/` are supplied with this documentation package; copy them into your repository. Exact other files may differ depending on later commits.

## Request and deployment flows

**User request:** Browser → Route 53 DNS → internet-facing ALB (TLS via ACM) → target group of Kubernetes Pod IPs → Flask application (`/` and `/health`). The AWS Load Balancer Controller reconciles the Kubernetes Ingress into an ALB and listeners; ExternalDNS can publish DNS from Ingress configuration using Route 53 and TXT ownership records.

**Infrastructure delivery:** Changes to Terraform → GitHub Actions validation (Terraform, TFLint, Checkov) → Terraform plan → a `jq` allowlist checks permitted planned actions → Terraform apply with an AWS OIDC-assumed deployment role and remote state stored in S3. This guard intentionally blocks unexpected updates, replacements or deletes on the normal deploy path. A separate teardown workflow is used for deliberate destruction.

**Application delivery:** Application change → GitHub Actions builds and scans Docker image with Trivy → image pushed to ECR with a commit-derived tag → `k8s/deployment.yaml` references the chosen image tag → Argo CD reads the repository's `k8s/` path and synchronises it to the `default` namespace. **Automatic image-tag updates were not independently verified**; updating the manifest tag remains a distinct step unless image automation is added.

**Monitoring:** Prometheus scrapes cluster/node/workload metrics; Grafana's built-in Kubernetes dashboards show CPU, memory and workload information. Grafana's CloudWatch source uses EKS Pod Identity to read ALB `RequestCount`, `HTTPCode_ELB_5XX_Count` and `TargetResponseTime` metrics.

## CI/CD and GitOps

### Infrastructure workflow

1. GitHub Actions authenticates to AWS using OIDC rather than long-lived AWS access keys.
2. Terraform runs its validation, security checks and a plan against its S3 remote backend.
3. The `Verify planned changes` step allows a limited set of intended creations and otherwise fails the deployment.
4. Approved Terraform changes create or update infrastructure through the CI role.
5. The deployment role has additional narrowly scoped IAM permissions for the ALB Controller, ExternalDNS and Grafana CloudWatch role/policy resources.

The safety allowlist is deliberately restrictive. Review its permitted actions whenever introducing new Terraform resources. **Retain create permissions for infrastructure that must be recreated after a full destroy**, but do not broadly allow unexpected modifications and deletions.

### Argo CD GitOps

The `argocd/application.yaml` Application uses:

- Git repository: `https://github.com/nasiima/aws-eks-gitops-platform.git`
- Branch: `main`
- Source path: `k8s`
- Destination namespace: `default`
- Automated sync: `prune: true`, `selfHeal: true`

The Application was observed as **`Synced` and `Healthy`**, and the deployment was observed with two replicas. A dedicated Git-push reconciliation/self-heal demonstration was not recorded; those features were configured rather than independently stress-tested.

> `prune: true` means Git deletions can remove managed Kubernetes resources. Review changes before pushing and before destroying/recreating infrastructure.

## Security approach

- **Private worker subnets:** EKS workers are not placed directly in the public subnets.
- **Inbound routing:** ALB handles public HTTPS. Kubernetes Service is `ClusterIP`; Grafana is also `ClusterIP` and accessed locally with port forwarding, not a public ALB.
- **TLS:** ACM certificate attached to ALB's HTTPS listener; HTTP is redirected to HTTPS.
- **IAM:** Pod Identity provides temporary AWS credentials to the AWS Load Balancer Controller, ExternalDNS and Grafana, with roles and policies scoped for their tasks.
- **Deployment credentials:** GitHub Actions assumes a deployment role through OIDC. IAM changes are scoped and reviewed.
- **Kubernetes access:** EKS API public CIDR allowlist restricts administrative access. Reconcile the GitHub `ADMIN_CIDR` configuration with your current IP before deployment.
- **Network security groups:** EKS and ALB security groups enforce network boundaries. Their exact IDs/rules are generated by Terraform/AWS and should be inspected using `terraform state` and AWS EC2/ELB describe commands rather than copied as fixed IDs into this document.
- **Observability:** Prometheus/Grafana use internal services; CloudWatch metrics use temporary Pod Identity credentials.

Avoid committing credentials, Grafana administrator passwords or session tokens. Dashboard JSON should be reviewed for embedded private URLs or datasource-specific metadata before public distribution.

## Monitoring implementation

The pinned monitoring stack was installed using Helm chart `prometheus-community/kube-prometheus-stack` **94.5.0**, in namespace `monitoring`:

- Prometheus, Prometheus Operator, Grafana
- Node Exporter on both worker nodes
- kube-state-metrics
- Grafana's prebuilt Kubernetes dashboard collection
- An additional CloudWatch datasource configured in `helm-values/monitoring.yaml`

Monitoring was observed collecting real data from `argocd`, `default`, `kube-system` and `monitoring` namespaces. CPU, memory, workload and per-node Pod metrics were visible.

Custom Grafana dashboard: **AWS EKS - ALB Traffic** with panels for:

1. **ALB Request Count** (`AWS/ApplicationELB` / `RequestCount` / `Sum`)
2. **ALB HTTP 5XX Errors** (`HTTPCode_ELB_5XX_Count` / `Sum` — ALB-generated errors)
3. **ALB Target Response Time** (`TargetResponseTime` / `Average`)

A lack of `5XX` datapoints should be described as *no datapoints in the selected period*, not proof that the service never produced errors. For backend-generated 5XX responses, add the separate `HTTPCode_Target_5XX_Count` metric.

## Rebuild and operations

For a step-by-step checklist of prerequisites, deploy/rebuild, GitOps, monitoring, validation and cleanup, see [Operations and rebuild runbook](docs/operations.md).

Important rebuild caveats:

- Terraform-backed resources recreate through the infrastructure workflow, **but Helm-installed controllers, Argo CD and monitoring require their Helm releases reinstalled or an automated bootstrap added**.
- The `monitoring/dashboards/alb-traffic.json` file is a saved **Grafana v2 resource-format export**, not yet automatically provisioned by Helm. A rebuild requires manual import or conversion and provisioning.
- Grafana's CloudWatch IAM role is created with Terraform; some *permissions on the GitHub Actions deployment role* were added manually as inline IAM policies. If you recreate that deployment role, restore/bootstrap those policies first.
- DNS ownership should be checked after rebuilding; the ALB hostname and target groups change. Preserve the domain and hosted zone unless you intentionally want to retire them.
- Prometheus was configured for approximately two days' retention with ephemeral storage; metric history is not guaranteed to survive Pod recreation.

## Validation evidence

The following were observed during the project build:

- Two EKS managed worker nodes in `Ready` state.
- Flask deployment running with **two replicas** and ECR image tag `db37349`.
- Public ALB `/health` responded successfully during HTTP testing; HTTPS/ACM and DNS were subsequently configured.
- ExternalDNS controller Running and Route 53 test DNS/TXT records were created during validation; test records were cleaned up.
- Argo CD controller Pods Running; Application showed **`Synced` / `Healthy`**.
- Monitoring Helm release `deployed`; all six monitoring Pods ready with no restarts at verification.
- Grafana Kubernetes cluster and node dashboards displayed real CPU/memory metrics.
- Grafana CloudWatch source produced a RequestCount time series and TargetResponseTime observations for the ALB.

These are historical observations, not guarantees of current live state.

## Known limitations and next improvements

1. **Rebuild automation:** Terraform rebuilds AWS infrastructure, but Helm releases and Argo CD Application installation are not yet fully wired into the teardown/redeploy pipeline.
2. **Dashboard persistence:** Export is backed up in Git, but automatic Grafana dashboard provisioning has not been set up. The v2 export may need format conversion.
3. **Monitoring durability:** Prometheus metric storage and some Grafana state are ephemeral without a configured persistent volume.
4. **Image promotion:** Docker images are pushed to ECR, but the Kubernetes image tag must be advanced in Git or automated with an image updater. Verify the complete change→build→GitOps deployment sequence before claiming hands-free image promotion.
5. **Security and resiliency:** One NAT Gateway is economical but is a single-AZ dependency; worker node count is small; resource requests and limits, security-group rules, role scope and data-retention settings should be revisited for production.
6. **Cost management:** EKS control plane, worker instances, NAT Gateway and ALB can incur charges while running. Set a billing budget and destroy unused infrastructure through the intended, reviewed teardown workflow.
7. **Architecture variance:** The original project guide references **NGINX Ingress + cert-manager**, but this implementation intentionally uses **AWS Load Balancer Controller + ACM**. Functionally, both provide ingress and HTTPS; the diagram documents what was actually deployed.

## Further documentation

- [Architecture diagram and design rationale](docs/architecture.md)
- [Deployment, validation and teardown runbook](docs/operations.md)

---

**Portfolio takeaway:** This project demonstrates AWS Infrastructure as Code, private Kubernetes compute, OIDC-based CI/CD, container security scanning, GitOps reconciliation, automated ingress/DNS, HTTPS/TLS and cross-platform monitoring using Prometheus, Grafana and CloudWatch.
