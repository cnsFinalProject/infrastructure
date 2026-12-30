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

variable "argocd_ingress" {
  description = "ArgoCD UI를 기존 Gateway ALB(IngressGroup)에 HTTPS로 공유 공개할 때 입력 (선택)"
  type = object({
    host            = string
    certificate_arn = string
  })
  default = null
  validation {
    condition = var.argocd_ingress == null ? true : (
      can(regex("^[a-z0-9-]+([.][a-z0-9-]+)+$", var.argocd_ingress.host)) &&
      can(regex("^arn:aws:acm:ap-northeast-2:${var.account_id}:certificate/[0-9a-f-]{36}$", var.argocd_ingress.certificate_arn))
    )
    error_message = "ArgoCD 호스트와 대상 계정의 서울 ACM 인증서 ARN을 확인하세요."
  }
  validation {
    condition = var.argocd_ingress == null ? true : (
      var.gateway == null ? false : var.argocd_ingress.host != var.gateway.host
    )
    error_message = "argocd_ingress는 gateway가 설정된 상태에서만 사용할 수 있으며 gateway와 다른 호스트를 지정해야 합니다."
  }
}

variable "grafana_ingress" {
  description = "Grafana UI를 기존 Gateway ALB(IngressGroup)에 HTTPS로 공유 공개할 때 입력 (선택)"
  type = object({
    host            = string
    certificate_arn = string
  })
  default = null
  validation {
    condition = var.grafana_ingress == null ? true : (
      can(regex("^[a-z0-9-]+([.][a-z0-9-]+)+$", var.grafana_ingress.host)) &&
      can(regex("^arn:aws:acm:ap-northeast-2:${var.account_id}:certificate/[0-9a-f-]{36}$", var.grafana_ingress.certificate_arn))
    )
    error_message = "Grafana 호스트와 대상 계정의 서울 ACM 인증서 ARN을 확인하세요."
  }
  validation {
    condition = var.grafana_ingress == null ? true : (
      var.gateway == null ? false : (
        var.grafana_ingress.host != var.gateway.host &&
        (var.argocd_ingress == null ? true : var.grafana_ingress.host != var.argocd_ingress.host)
      )
    )
    error_message = "grafana_ingress는 gateway가 설정된 상태에서만 사용할 수 있으며 gateway·argocd_ingress와 다른 호스트를 지정해야 합니다."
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
  # 대규모 봇·DDoS 트래픽을 ALB 앞단에서 1차 차단한다 (IP당 5분 2,000회 초과 시 403 차단, 이슈 #60)
  rule {
    name     = "rate-limit"
    priority = 0
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 2000
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-rate-limit"
      sampled_requests_enabled   = false
    }
  }
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name}-gateway"
    sampled_requests_enabled   = false
  }
}
