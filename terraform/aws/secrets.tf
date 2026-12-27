locals {
  # RDS 마스터 시크릿 2개(manage_master_user_password) 외 앱 서비스별 시크릿 8개 = 총 10개
  app_secret_names = toset([
    "common",
    "user",
    "contract",
    "document",
    "trade",
    "notification",
    "admin",
    "ai",
  ])
}

# 평문 비밀값은 Terraform State에 저장하지 않고 시크릿 컨테이너만 생성한다.
# 실제 값은 AWS 콘솔/CLI 또는 보안 배포 파이프라인에서 별도 주입한다.
resource "aws_secretsmanager_secret" "app" {
  for_each                = local.app_secret_names
  name                    = "baroborrow/${var.environment}/${each.key}"
  description             = "BaroBorrow ${var.environment} ${each.key} service secret"
  recovery_window_in_days = local.is_prod ? 30 : 7
}

output "app_secret_arns" {
  value = { for k, s in aws_secretsmanager_secret.app : k => s.arn }
}
