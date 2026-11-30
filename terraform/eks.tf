
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.29.0"

  name               = "${local.cluster_name}-eks"
  kubernetes_version = "1.35"

  endpoint_public_access       = true
  endpoint_private_access      = true
  endpoint_public_access_cidrs = [var.admin_cidr]

  enable_cluster_creator_admin_permissions = true

  addons = {
    "vpc-cni" = {
      before_compute = true
    }

    "kube-proxy" = {}

    "coredns"                = {}
    "eks-pod-identity-agent" = {}
  }
  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  eks_managed_node_groups = {
    default = {
      instance_types = ["t3.large"]

      min_size     = 1
      max_size     = 2
      desired_size = 2

      use_latest_ami_release_version = false

      iam_role_additional_policies = {
        SSM = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
      }
    }
  }

  tags = local.tags
}

variable "admin_cidr" {
  type = string
}
