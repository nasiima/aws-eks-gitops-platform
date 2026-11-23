
resource "aws_iam_openid_connect_provider" "github_actions" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "github_actions_role" {
  name = "github-actions-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github_actions.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "repo:nasiima@100859916/aws-eks-gitops-platform@1467811278:ref:refs/heads/main"
          }
        }
      }
    ]
  })

  tags = local.tags
}


resource "aws_iam_role_policy" "s3_backend" {
  name = "terraform-s3-backend"
  role = aws_iam_role.github_actions_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = "arn:aws:s3:::eks-gitops-tfstate-625867802088"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::eks-gitops-tfstate-625867802088/new-eks-platform/dev/terraform.tfstate",
          "arn:aws:s3:::eks-gitops-tfstate-625867802088/new-eks-platform/dev/terraform.tfstate.tflock"
        ]
      }
    ]
  })
}


resource "aws_iam_role_policy_attachment" "terraform_readonly" {
  role       = aws_iam_role.github_actions_role.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}


# GitHub Actions role for infrastructure deployment
resource "aws_iam_role" "github_deploy_role" {
  name = "github-actions-deploy-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github_actions.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "repo:nasiima@100859916/aws-eks-gitops-platform@1467811278:environment:dev"
          }
        }
      }
    ]
  })

  tags = local.tags
}

# Grant access to Terraform remote state
resource "aws_iam_role_policy" "deploy_s3_backend" {
  name   = "terraform-deploy-s3-backend"
  role   = aws_iam_role.github_deploy_role.id
  policy = aws_iam_role_policy.s3_backend.policy
}

# Allow AWS resource inspection
resource "aws_iam_role_policy_attachment" "deploy_readonly" {
  role       = aws_iam_role.github_deploy_role.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}


# Allow GitHub Actions to manage AWS infrastructure
resource "aws_iam_role_policy_attachment" "deploy_poweruser" {
  role       = aws_iam_role.github_deploy_role.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}


# Allow GitHub Actions to manage IAM resources required by EKS
resource "aws_iam_role_policy" "deploy_eks_iam" {
  name = "eks-deployment-iam-permissions"
  role = aws_iam_role.github_deploy_role.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid    = "ManageEKSClusterAndNodeRoles"
        Effect = "Allow"

        Action = [
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:GetRole",
          "iam:UpdateAssumeRolePolicy",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:ListRolePolicies",
          "iam:ListAttachedRolePolicies",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy"
        ]

        Resource = [
          "arn:aws:iam::625867802088:role/aws-eks-gitops-platform-eks-cluster-*",
          "arn:aws:iam::625867802088:role/default-eks-node-group-*"
        ]
      },
      {
        Sid    = "PassEKSRoles"
        Effect = "Allow"

        Action = ["iam:PassRole"]

        Resource = [
          "arn:aws:iam::625867802088:role/aws-eks-gitops-platform-eks-cluster-*",
          "arn:aws:iam::625867802088:role/default-eks-node-group-*"
        ]

        Condition = {
          StringEquals = {
            "iam:PassedToService" = [
              "eks.amazonaws.com"
            ]
          }
        }
      },
      {
        Sid    = "ManageEKSEncryptionPolicy"
        Effect = "Allow"

        Action = [
          "iam:CreatePolicy",
          "iam:DeletePolicy",
          "iam:GetPolicy",
          "iam:GetPolicyVersion",
          "iam:ListPolicyVersions",
          "iam:TagPolicy",
          "iam:UntagPolicy"
        ]

        Resource = [
          "arn:aws:iam::625867802088:policy/aws-eks-gitops-platform-eks-cluster-ClusterEncryption*"
        ]
      },
      {
        Sid    = "ManageEKSOIDCProvider"
        Effect = "Allow"

        Action = [
          "iam:CreateOpenIDConnectProvider",
          "iam:DeleteOpenIDConnectProvider",
          "iam:GetOpenIDConnectProvider",
          "iam:TagOpenIDConnectProvider",
          "iam:UntagOpenIDConnectProvider"
        ]

        Resource = [
          "arn:aws:iam::625867802088:oidc-provider/oidc.eks.eu-north-1.amazonaws.com/id/*"
        ]
      }
    ]
  })
}
