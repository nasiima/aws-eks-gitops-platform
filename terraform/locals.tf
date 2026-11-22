
locals {
  region       = "eu-north-1"
  cluster_name = "aws-eks-gitops-platform"

  tags = {
    Project     = "aws-eks-gitops-platform"
    Environment = "dev"
    ManagedBy   = "Terraform"
  }
}
