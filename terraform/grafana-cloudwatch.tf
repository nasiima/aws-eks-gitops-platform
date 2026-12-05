# Read-only CloudWatch permissions for Grafana
resource "aws_iam_policy" "grafana_cloudwatch" {
  name = "GrafanaCloudWatchReadOnlyPolicy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:ListMetrics",
          "cloudwatch:GetMetricData",
          "cloudwatch:GetMetricStatistics"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestedRegion" = "eu-north-1"
          }
        }
      }
    ]
  })
}

# IAM role for Grafana
resource "aws_iam_role" "grafana_cloudwatch" {
  name = "grafana-cloudwatch-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "pods.eks.amazonaws.com"
        }
        Action = [
          "sts:AssumeRole",
          "sts:TagSession"
        ]
      }
    ]
  })

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "grafana_cloudwatch" {
  role       = aws_iam_role.grafana_cloudwatch.name
  policy_arn = aws_iam_policy.grafana_cloudwatch.arn
}

# Associate IAM role with Grafana's ServiceAccount
resource "aws_eks_pod_identity_association" "grafana_cloudwatch" {
  cluster_name    = module.eks.cluster_name
  namespace       = "monitoring"
  service_account = "monitoring-grafana"
  role_arn        = aws_iam_role.grafana_cloudwatch.arn

  depends_on = [
    aws_iam_role_policy_attachment.grafana_cloudwatch
  ]
}
