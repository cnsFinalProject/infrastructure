mock_provider "aws" {
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::000000000000:role/mock"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:ap-northeast-2:000000000000:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_s3_bucket" {
    defaults = {
      arn = "arn:aws:s3:::baroborrow-dev-000000000000-contracts"
    }
  }
}

variables {
  account_id        = "000000000000"
  valkey_auth_token = "MockForPlanningOnly0000000000000000"
}

run "dev_layout" {
  command = plan

  variables {
    environment                    = "dev"
    enable_mock_finance            = true
    contracts_cors_allowed_origins = ["http://localhost:8081"]
  }

  assert {
    condition = length(aws_s3_bucket_cors_configuration.contracts) == 1 && anytrue([
      for rule in aws_s3_bucket_cors_configuration.contracts[0].cors_rule :
      contains(rule.allowed_methods, "GET") && contains(rule.allowed_origins, "http://localhost:8081")
    ])
    error_message = "개발 환경에서 Expo 웹 로컬 출처의 차용증 PDF GET 요청을 허용해야 합니다."
  }

  assert {
    condition = (
      length(aws_subnet.public) == 2 && length(aws_subnet.app) == 2 &&
      alltrue([for net in aws_subnet.public : net.tags["kubernetes.io/role/elb"] == "1"]) &&
      length(aws_nat_gateway.this) == 0 &&
      length(aws_instance.nat) == 1 &&
      length(aws_iam_instance_profile.nat) == 1 &&
      aws_instance.nat[0].iam_instance_profile == aws_iam_instance_profile.nat[0].name &&
      aws_instance.nat[0].instance_type == "t3.small" &&
      aws_instance.nat[0].source_dest_check == false &&
      aws_instance.nat[0].tags["Name"] == "baroborrow-dev-nat-instance" &&
      aws_eip.nat.domain == "vpc" &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].min_size]) == 2 &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].desired_size]) == 2 &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].max_size]) == 6 &&
      alltrue([for group in aws_eks_node_group.workers : group.instance_types[0] == "t3.medium"])
    )
    error_message = "Dev v2 환경의 2-AZ, NAT Instance(t3.small), t3.medium 기본 2대(최소 2~최대 6대 Auto Scale) 워커 구성을 확인하세요."
  }

  assert {
    condition = (
      !aws_eks_cluster.this.vpc_config[0].endpoint_public_access &&
      aws_db_instance.this["business"].instance_class == "db.t4g.small" &&
      !aws_db_instance.this["business"].multi_az &&
      aws_db_instance.this["ai"].engine == "postgres" &&
      aws_db_instance.this["ai"].engine_version == "17" &&
      aws_db_instance.this["ai"].instance_class == "db.t4g.small" &&
      aws_db_instance.this["ai"].db_name == "ai_db" &&
      aws_db_instance.this["ai"].port == 5432 &&
      aws_elasticache_replication_group.valkey.engine == "valkey" &&
      aws_elasticache_replication_group.valkey.engine_version == "8.1" &&
      aws_elasticache_replication_group.valkey.node_type == "cache.t4g.micro" &&
      aws_elasticache_replication_group.valkey.num_cache_clusters == 1 &&
      !aws_elasticache_replication_group.valkey.multi_az_enabled &&
      aws_elasticache_replication_group.valkey.transit_encryption_enabled &&
      aws_elasticache_replication_group.valkey.at_rest_encryption_enabled
    )
    error_message = "Dev v2 환경의 Single-AZ db.t4g.small MariaDB/PostgreSQL 및 Valkey 8.1(cache.t4g.micro 1노드) 구성을 확인하세요."
  }

  assert {
    condition = (
      length(aws_secretsmanager_secret.app) == 8 &&
      aws_kms_key.document_signing.customer_master_key_spec == "RSA_2048" &&
      length(aws_instance.mock_finance) == 2 &&
      length(aws_iam_instance_profile.mock_finance) == 1 &&
      alltrue([for inst in aws_instance.mock_finance : inst.iam_instance_profile == aws_iam_instance_profile.mock_finance[0].name]) &&
      toset([for rule in aws_security_group.mock_finance["openbanking"].ingress : rule.from_port]) == toset([8080]) &&
      toset([for rule in aws_security_group.mock_finance["bank"].ingress : rule.from_port]) == toset([8091, 8092]) &&
      alltrue([for rule in aws_security_group.mock_finance["bank"].ingress : rule.protocol == "tcp" && rule.from_port == rule.to_port]) &&
      alltrue([for inst in aws_instance.mock_finance : inst.instance_type == "t3.medium"]) &&
      length(aws_vpc_peering_connection.main_to_mock) == 2 &&
      length(aws_vpc_peering_connection.openbanking_to_bank) == 1 &&
      !contains(keys(aws_ecr_repository.service), "common") &&
      length(aws_iam_openid_connect_provider.github) == 1 &&
      length(aws_iam_role.gh_ecr_push) == 10 &&
      aws_iam_role.gh_ecr_push["user-service"].name == "baroborrow-dev-gh-ecr-user-service" &&
      aws_iam_role.gh_admin_web.name == "baroborrow-dev-gh-admin-web" &&
      length(aws_iam_role.gh_mock_ssm) == 2 &&
      aws_iam_role.gh_mock_ssm["openbanking"].name == "baroborrow-dev-gh-mock-openbanking-ssm" &&
      aws_iam_role.gh_mock_ssm["bank"].name == "baroborrow-dev-gh-mock-bank-ssm" &&
      aws_iam_role.pod["eso"].name == "baroborrow-dev-eso" &&
      aws_eks_pod_identity_association.eso.namespace == "external-secrets" &&
      aws_eks_pod_identity_association.eso.service_account == "external-secrets" &&
      contains(keys(aws_s3_bucket.private), "signatures") &&
      !contains(keys(aws_s3_bucket_versioning.private), "signatures")
    )
    error_message = "Dev v2 환경의 앱 시크릿 8개, KMS RSA 2048 키, 외부 모의 금융 EC2 2대(t3.medium), Peering 및 GitHub OIDC 서비스별 배포 Role을 확인하세요."
  }
}

run "prod_layout" {
  command = plan

  variables {
    environment                 = "prod"
    enable_mock_finance         = false
    create_github_oidc_provider = false
  }

  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 0
    error_message = "같은 계정에 이미 OIDC 공급자가 있을 때 create_github_oidc_provider = false면 공급자를 중복 생성하지 않아야 합니다."
  }

  assert {
    condition     = length(aws_s3_bucket_cors_configuration.contracts) == 0
    error_message = "운영 환경에서 허용 출처를 지정하지 않으면 차용증 버킷에 CORS 구성을 생성하지 않아야 합니다."
  }

  assert {
    condition = (
      length(aws_subnet.public) == 3 && length(aws_subnet.app) == 3 &&
      alltrue([for net in aws_subnet.public : net.tags["kubernetes.io/role/elb"] == "1"]) &&
      length(aws_instance.nat) == 0 &&
      length(aws_iam_instance_profile.nat) == 0 &&
      length(aws_nat_gateway.this) == 1 &&
      aws_nat_gateway.this[0].tags["Name"] == "baroborrow-prod-nat-gw" &&
      aws_eip.nat.domain == "vpc" &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].min_size]) == 3 &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].max_size]) == 5 &&
      alltrue([for group in aws_eks_node_group.workers : group.instance_types[0] == "t3.medium"])
    )
    error_message = "Prod 환경의 3-AZ, 관리형 NAT Gateway, t3.medium 3~5대 워커 구성을 확인하세요."
  }

  assert {
    condition = (
      aws_db_instance.this["business"].instance_class == "db.t4g.medium" &&
      aws_db_instance.this["business"].multi_az &&
      aws_db_instance.this["business"].deletion_protection &&
      aws_db_instance.this["ai"].instance_class == "db.t4g.medium" &&
      aws_elasticache_replication_group.valkey.engine == "valkey" &&
      aws_elasticache_replication_group.valkey.engine_version == "8.1" &&
      aws_elasticache_replication_group.valkey.node_type == "cache.t4g.small" &&
      aws_elasticache_replication_group.valkey.num_cache_clusters == 2 &&
      aws_elasticache_replication_group.valkey.multi_az_enabled &&
      aws_elasticache_replication_group.valkey.automatic_failover_enabled &&
      length(aws_secretsmanager_secret.app) == 8 &&
      length(aws_instance.mock_finance) == 0 &&
      length(aws_iam_instance_profile.mock_finance) == 0 &&
      length(aws_iam_role.gh_mock_ssm) == 0
    )
    error_message = "Prod 환경의 Multi-AZ MariaDB(db.t4g.medium), AI db.t4g.medium, Valkey 8.1(cache.t4g.small 2노드 Multi-AZ) 및 보안 구성을 확인하세요."
  }
}

run "document_iam_policy" {
  command = apply

  plan_options {
    target = [aws_iam_role_policy.document]
  }

  override_resource {
    target = aws_s3_bucket.private["signatures"]
    values = {
      arn = "arn:aws:s3:::baroborrow-dev-000000000000-signatures"
    }
  }

  variables {
    environment                    = "dev"
    enable_mock_finance            = false
    contracts_cors_allowed_origins = ["http://localhost:8081", "https://app.example.com", "https://[::1]:8081"]
  }

  assert {
    condition = (
      anytrue([
        for statement in jsondecode(aws_iam_role_policy.document.policy).Statement :
        statement.Effect == "Allow" && statement.Resource == "${aws_s3_bucket.private["contracts"].arn}/*" &&
        contains(statement.Action, "s3:GetObjectVersion")
      ]) &&
      alltrue([
        for statement in jsondecode(aws_iam_role_policy.document.policy).Statement :
        statement.Resource != "${aws_s3_bucket.private["contracts"].arn}/*" ||
        (!contains(statement.Action, "s3:DeleteObject") && !contains(statement.Action, "s3:DeleteObjectVersion"))
      ])
    )
    error_message = "문서 서비스에 차용증 PDF의 특정 버전을 조회할 권한이 필요하며, 차용증 버킷 삭제 권한은 어떤 정책문에서도 허용하면 안 됩니다."
  }

  assert {
    condition = anytrue([
      for statement in jsondecode(aws_iam_role_policy.document.policy).Statement :
      statement.Effect == "Allow" && statement.Resource == "${aws_s3_bucket.private["signatures"].arn}/*" &&
      toset(statement.Action) == toset(["s3:GetObject", "s3:PutObject", "s3:DeleteObject"])
    ])
    error_message = "문서 서비스에 서명 그림 버킷 읽기·쓰기·삭제 권한이 필요합니다."
  }
}

run "github_oidc_trust_policy" {
  command = apply

  plan_options {
    target = [aws_iam_role.gh_ecr_push, aws_iam_role.gh_mock_ssm]
  }

  variables {
    environment         = "dev"
    enable_mock_finance = true
  }

  assert {
    condition = (
      jsondecode(aws_iam_role.gh_ecr_push["bank-service"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:job_workflow_ref"] == "cnsFinalProject/infrastructure/.github/workflows/reusable-service-cd.yml@refs/heads/develop" &&
      jsondecode(aws_iam_role.gh_mock_ssm["bank"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:job_workflow_ref"] == "cnsFinalProject/infrastructure/.github/workflows/reusable-mock-ssm-cd.yml@refs/heads/develop"
    )
    error_message = "ECR Role과 모의 금융 SSM Role은 job_workflow_ref 조건으로 서로 다른 재사용 워크플로우에 격리되어야 합니다."
  }
}

run "eso_iam_policy" {
  command = apply

  plan_options {
    target = [aws_iam_role_policy.eso_secrets]
  }

  variables {
    environment         = "dev"
    enable_mock_finance = false
  }

  assert {
    condition = alltrue([
      for statement in jsondecode(aws_iam_role_policy.eso_secrets.policy).Statement :
      statement.Effect == "Allow" &&
      toset(statement.Action) == toset(["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]) &&
      length(statement.Resource) == 8 &&
      alltrue([for arn in statement.Resource : arn != "*"])
    ])
    error_message = "ESO 정책은 앱 시크릿 8개 ARN에 대한 읽기 전용 권한만 허용해야 합니다."
  }
}

run "reject_invalid_cors_origin" {
  command = plan

  variables {
    environment                    = "dev"
    contracts_cors_allowed_origins = ["https://app.example.com?download"]
  }

  expect_failures = [var.contracts_cors_allowed_origins]
}
