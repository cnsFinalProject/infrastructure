terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}

variable "account_id" {
  type        = string
  description = "배포할 AWS 계정 번호"
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "AWS 계정 번호 12자리를 입력하세요."
  }
}

variable "environment" {
  type    = string
  default = "dev"
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "dev 또는 prod를 지정하세요."
  }
}

variable "operator_cidrs" {
  description = "EKS API 접근을 허용할 운영자 공인 IPv4 CIDR 목록. 빈 목록은 VPC 내부 전용"
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for cidr in var.operator_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) >= 24, false)])
    error_message = "운영자 IPv4 대역을 /24 이상으로 제한하세요."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && endswith(var.vpc_cidr, "/16")
    error_message = "다른 VPC와 겹치지 않는 /16 대역을 지정하세요."
  }
}

locals {
  region = "ap-northeast-2"
  name   = "barobaro-${var.environment}"
  zones  = { a = 0, b = 1, c = 2 }
}

provider "aws" {
  region              = local.region
  allowed_account_ids = [var.account_id]
  default_tags {
    tags = {
      Project     = "barobaro"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
