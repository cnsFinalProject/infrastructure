variable "gateway" {
  description = "Gateway Service와 서울 리전의 인증서가 준비되면 입력"
  type = object({
    host            = string
    certificate_arn = string
    service_port    = number
    health_path     = string
  })
  default = null
  validation {
    condition = var.gateway == null ? true : (
      can(regex("^[a-z0-9-]+([.][a-z0-9-]+)+$", var.gateway.host)) &&
      can(regex("^arn:aws:acm:ap-northeast-2:${var.account_id}:certificate/[0-9a-f-]{36}$", var.gateway.certificate_arn)) &&
      var.gateway.service_port >= 1 && var.gateway.service_port <= 65535 &&
      floor(var.gateway.service_port) == var.gateway.service_port &&
      startswith(var.gateway.health_path, "/")
    )
    error_message = "Gateway 호스트와 포트, 상태 경로, 대상 계정의 서울 ACM 인증서 ARN을 확인하세요."
  }
}

resource "aws_wafv2_web_acl" "gateway" {
  count = var.gateway == null ? 0 : 1
  name  = "${local.name}-gateway"
  scope = "REGIONAL"
  default_action {
    allow {}
  }
  rule {
    name     = "common"
    priority = 1
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-common"
      sampled_requests_enabled   = false
    }
  }
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name}-gateway"
    sampled_requests_enabled   = false
  }
}
