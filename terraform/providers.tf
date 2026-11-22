
terraform {
  required_version = ">= 1.11.0"

  backend "s3" {
    bucket       = "eks-gitops-tfstate-625867802088"
    key          = "new-eks-platform/dev/terraform.tfstate"
    region       = "eu-north-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = local.region
}
