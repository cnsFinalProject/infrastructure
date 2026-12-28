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
  type        = string
  default     = "dev"
  description = "배포 환경 (dev 또는 prod)"
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "dev 또는 prod를 지정하세요."
  }
}

variable "contracts_cors_allowed_origins" {
  description = "차용증 PDF를 직접 다운로드할 수 있는 웹 출처 목록"
  type        = set(string)
  default     = []

  validation {
    condition = alltrue([
      for origin in var.contracts_cors_allowed_origins :
      can(regex("^https?://(\\[[0-9A-Fa-f:]+\\]|([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\\.)*[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(:[0-9]{1,5})?$", origin)) &&
      (
        !can(regex(":[0-9]{1,5}$", origin))
        ? true
        : try(tonumber(regex("[0-9]{1,5}$", origin)) >= 1 && tonumber(regex("[0-9]{1,5}$", origin)) <= 65535, false)
      )
    ])
    error_message = "웹 출처에는 HTTP 또는 HTTPS 스킴, 유효한 호스트와 선택적 포트(1~65535)만 입력하세요. 사용자 정보, 경로, 쿼리, 프래그먼트, 와일드카드와 공백은 허용하지 않습니다."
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
  type        = string
  default     = null
  description = "메인 VPC /16 CIDR (미지정 시 dev=10.40.0.0/16, prod=10.50.0.0/16)"
  validation {
    condition     = var.vpc_cidr == null ? true : (can(cidrnetmask(var.vpc_cidr)) && endswith(var.vpc_cidr, "/16"))
    error_message = "다른 VPC와 겹치지 않는 /16 대역을 지정하세요."
  }
}

variable "worker_instance_type" {
  type        = string
  default     = null
  description = "EKS 워커 EC2 인스턴스 타입 (미지정 시 dev/prod 공통 t3.medium)"
}

variable "worker_desired_per_az" {
  type        = number
  default     = null
  description = "AZ당 EKS 워커 희망 노드 수 (미지정 시 dev=1[총 2대], prod=1[총 3대])"
}

variable "worker_max_per_az" {
  type        = number
  default     = null
  description = "AZ당 EKS 워커 최대 노드 수 (미지정 시 dev=3[총 6대], prod=2[총 5대])"
}

variable "use_nat_instance" {
  type        = bool
  default     = null
  description = "Outbound NAT에 NAT Instance 사용 여부 (미지정 시 dev=true[NAT Instance], prod=false[관리형 NAT Gateway])"
}

variable "nat_instance_type" {
  type        = string
  default     = "t3.small"
  description = "Dev NAT Instance EC2 인스턴스 타입 (기본값 t3.small)"
}

variable "enable_mock_finance" {
  type        = bool
  default     = false
  description = "외부 모의 금융 독립 VPC 2개(오픈뱅킹·모의 은행 EC2) 및 VPC Peering 생성 여부"
}

variable "mock_finance_instance_type" {
  type        = string
  default     = null
  description = "외부 모의 금융 EC2 인스턴스 타입 (미지정 시 dev=t3.medium, prod=t3.small)"
}

variable "mock_openbanking_cidr" {
  type        = string
  default     = null
  description = "오픈뱅킹 독립 VPC /16 CIDR (미지정 시 dev=10.41.0.0/16, prod=10.51.0.0/16)"
}

variable "mock_bank_cidr" {
  type        = string
  default     = null
  description = "모의 은행 독립 VPC /16 CIDR (미지정 시 dev=10.42.0.0/16, prod=10.52.0.0/16)"
}

locals {
  region  = "ap-northeast-2"
  is_prod = var.environment == "prod"
  name    = "baroborrow-${var.environment}"

  # Dev는 2-AZ(a, c), Prod는 3-AZ(a, b, c). c=2 인덱스를 유지해 서브넷 CIDR 교체를 방지한다.
  zones = local.is_prod ? { a = 0, b = 1, c = 2 } : { a = 0, c = 2 }

  vpc_cidr              = coalesce(var.vpc_cidr, local.is_prod ? "10.50.0.0/16" : "10.40.0.0/16")
  mock_openbanking_cidr = coalesce(var.mock_openbanking_cidr, local.is_prod ? "10.51.0.0/16" : "10.41.0.0/16")
  mock_bank_cidr        = coalesce(var.mock_bank_cidr, local.is_prod ? "10.52.0.0/16" : "10.42.0.0/16")

  use_nat_instance = var.use_nat_instance != null ? var.use_nat_instance : !local.is_prod

  worker_instance_type    = coalesce(var.worker_instance_type, "t3.medium")
  worker_root_volume_size = local.is_prod ? 40 : 20
  worker_desired_per_az   = coalesce(var.worker_desired_per_az, 1)
  worker_max_per_az       = coalesce(var.worker_max_per_az, local.is_prod ? 2 : 3)

  mock_finance_instance_type = coalesce(var.mock_finance_instance_type, local.is_prod ? "t3.small" : "t3.medium")

  business_db_instance_class = local.is_prod ? "db.t4g.medium" : "db.t4g.small"
  business_db_multi_az       = local.is_prod
  ai_db_instance_class       = local.is_prod ? "db.t4g.medium" : "db.t4g.small"

  valkey_node_type          = local.is_prod ? "cache.t4g.small" : "cache.t4g.micro"
  valkey_num_cache_clusters = local.is_prod ? 2 : 1
}

provider "aws" {
  region              = local.region
  allowed_account_ids = [var.account_id]
  default_tags {
    tags = {
      Project     = "baroborrow"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
