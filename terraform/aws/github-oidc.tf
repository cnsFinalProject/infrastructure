variable "create_github_oidc_provider" {
  type        = bool
  default     = true
  description = "AWS 계정에 GitHub Actions OIDC 공급자를 새로 생성할지 여부 (같은 계정에서 이미 생성된 경우 false)"
}

locals {
  # GitHub 저장소별 use_immutable_subject=true 설정에 맞춰 조직@ID/저장소@ID 형식을 사용한다.
  github_org_sub  = "cnsFinalProject@356099848"
  github_branch   = local.is_prod ? "main" : "develop"
  github_oidc_arn = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : "arn:aws:iam::${var.account_id}:oidc-provider/token.actions.githubusercontent.com"

  github_repo_ids = {
    "gateway-service"      = "1488141314"
    "user-service"         = "1488142116"
    "contract-service"     = "1488142187"
    "document-service"     = "1488139183"
    "trade-service"        = "1488142234"
    "notification-service" = "1488142288"
    "admin-service"        = "1488142343"
    "ai-service"           = "1488142415"
    "bank-service"         = "1488142532"
    "open-banking-service" = "1488142477"
    "FrontEnd-Admin"       = "1489431313"
  }

  # 모의 금융 EC2 키 -> GitHub 저장소명 1:1 매핑 (서로의 EC2에 SSM 명령 실행 차단)
  mock_finance_repos = {
    openbanking = "open-banking-service"
    bank        = "bank-service"
  }
}

# 1. GitHub Actions OIDC 공급자 (장기 Access Key 대신 임시 자격 증명 발급)
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# 2-1. 서비스별 Docker 이미지 ECR 푸시 전용 Role (저장소 <-> ECR 리포지토리 1:1 격리)
resource "aws_iam_role" "gh_ecr_push" {
  for_each = aws_ecr_repository.service
  name     = "${local.name}-gh-ecr-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud"              = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub"              = "repo:${local.github_org_sub}/${each.key}@${local.github_repo_ids[each.key]}:ref:refs/heads/${local.github_branch}"
          "token.actions.githubusercontent.com:job_workflow_ref" = "cnsFinalProject/infrastructure/.github/workflows/reusable-service-cd.yml@refs/heads/${local.github_branch}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "gh_ecr_push" {
  for_each = aws_ecr_repository.service
  name     = "ecr-push"
  role     = aws_iam_role.gh_ecr_push[each.key].id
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
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart"
        ]
        Resource = each.value.arn
      }
    ]
  })
}

# 2-2. 관리자 웹(FrontEnd-Admin) S3 동기화 + CloudFront 캐시 무효화 전용 Role
resource "aws_iam_role" "gh_admin_web" {
  name = "${local.name}-gh-admin-web"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud"              = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub"              = "repo:${local.github_org_sub}/FrontEnd-Admin@${local.github_repo_ids["FrontEnd-Admin"]}:ref:refs/heads/${local.github_branch}"
          "token.actions.githubusercontent.com:job_workflow_ref" = "cnsFinalProject/infrastructure/.github/workflows/reusable-admin-web-cd.yml@refs/heads/${local.github_branch}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "gh_admin_web" {
  name = "admin-s3-and-cloudfront"
  role = aws_iam_role.gh_admin_web.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.private["admin"].arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.private["admin"].arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["cloudfront:CreateInvalidation"]
        Resource = aws_cloudfront_distribution.admin.arn
      }
    ]
  })
}

# 2-3. 모의 금융(open-banking · bank) EC2 SSM 원격 갱신 전용 Role (저장소별 EC2 1:1 격리)
resource "aws_iam_role" "gh_mock_ssm" {
  for_each = var.enable_mock_finance ? local.mock_finance_repos : {}
  name     = "${local.name}-gh-mock-${each.key}-ssm"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud"              = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub"              = "repo:${local.github_org_sub}/${each.value}@${local.github_repo_ids[each.value]}:ref:refs/heads/${local.github_branch}"
          "token.actions.githubusercontent.com:job_workflow_ref" = "cnsFinalProject/infrastructure/.github/workflows/reusable-mock-ssm-cd.yml@refs/heads/${local.github_branch}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "gh_mock_ssm" {
  for_each = var.enable_mock_finance ? local.mock_finance_repos : {}
  name     = "mock-finance-ssm"
  role     = aws_iam_role.gh_mock_ssm[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["ssm:SendCommand"]
        Resource = [
          "arn:aws:ssm:${local.region}::document/AWS-RunShellScript",
          aws_instance.mock_finance[each.key].arn
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:GetCommandInvocation"]
        Resource = "*"
      }
    ]
  })
}

output "github_deploy_roles" {
  value = {
    ecr_push  = { for k, role in aws_iam_role.gh_ecr_push : k => role.arn }
    admin_web = aws_iam_role.gh_admin_web.arn
    mock_ssm  = { for k, role in aws_iam_role.gh_mock_ssm : k => role.arn }
  }
}
