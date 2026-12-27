mock_provider "aws" {
  mock_data "aws_eks_cluster" {
    defaults = {
      version               = "1.37"
      endpoint              = "https://mock.example.org"
      certificate_authority = [{ data = "bW9jaw==" }]
      vpc_config            = [{ vpc_id = "vpc-00000000000000000" }]
    }
  }
}
mock_provider "helm" {}
mock_provider "random" {}

variables {
  account_id = "000000000000"
}

run "internal_only" {
  command = plan
  assert {
    condition     = length(aws_wafv2_web_acl.gateway) == 0 && helm_release.platform.namespace == "baroborrow-dev"
    error_message = "Gateway 입력 전에는 내부 구성만 설치해야 합니다."
  }
}

run "gateway_with_waf" {
  command = plan
  variables {
    gateway = {
      host            = "api.example.org"
      certificate_arn = "arn:aws:acm:ap-northeast-2:000000000000:certificate/00000000-0000-0000-0000-000000000000"
      service_port    = 8080
      health_path     = "/actuator/health"
    }
  }
  assert {
    condition     = length(aws_wafv2_web_acl.gateway) == 1
    error_message = "외부 Gateway에는 WAF가 필요합니다."
  }
}
