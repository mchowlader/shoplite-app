# ==============================================================================
# ShopLite: GitHub Actions OIDC Provider & Least-Privilege IAM Role (Q7.1a)
# Optional toggle (enable_github_oidc) so restricted sandboxes can leave false
# while Personal AWS / Production provisions keyless GitHub Actions OIDC.
# ==============================================================================

resource "aws_iam_openid_connect_provider" "github_actions" {
  count = var.enable_github_oidc && var.existing_github_oidc_provider_arn == "" ? 1 : 0

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1", "1c58a3a8518e8759bf075b76b750d4f2df264fcd"]

  tags = {
    Name = "shoplite-github-oidc-${var.environment}"
  }
}

locals {
  github_owner     = split("/", var.github_repository)[0]
  github_repo_name = split("/", var.github_repository)[1]

  github_oidc_provider_arn = var.enable_github_oidc ? (
    var.existing_github_oidc_provider_arn != ""
    ? var.existing_github_oidc_provider_arn
    : aws_iam_openid_connect_provider.github_actions[0].arn
  ) : ""
}

resource "aws_iam_role" "github_actions" {
  count = var.enable_github_oidc ? 1 : 0
  name  = "shoplite-github-actions-role-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = local.github_oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = [
              "repo:${local.github_owner}/${local.github_repo_name}:*",
              "repo:${local.github_owner}@*/${local.github_repo_name}@*:*"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Name = "shoplite-github-actions-role-${var.environment}"
  }
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  count = var.enable_github_oidc ? 1 : 0
  name  = "shoplite-github-actions-ecr-${var.environment}"
  role  = aws_iam_role.github_actions[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:CompleteLayerUpload",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart"
        ]
        Resource = module.ecr.repository_arns
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "github_actions_readonly_plan" {
  count      = var.enable_github_oidc ? 1 : 0
  role       = aws_iam_role.github_actions[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}
