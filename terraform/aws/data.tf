locals {
  databases = {
    business = {
      engine         = "mariadb"
      version        = "11.4"
      port           = 3306
      instance_class = local.business_db_instance_class
      multi_az       = local.business_db_multi_az
      db_name        = null
    }
    ai = {
      engine         = "postgres"
      version        = "17"
      port           = 5432
      instance_class = local.ai_db_instance_class
      multi_az       = false
      db_name        = "ai_db"
    }
  }
}

# t3.medium 워커는 ENI Trunking(Security Groups for Pods)을 미지원하므로 EKS 클러스터 SG로 통합하고,
# AI DB 접근 권한은 Secrets Manager(baroborrow/{env}/ai) Pod Identity 격리와 Kubernetes NetworkPolicy로 분리한다.
resource "aws_security_group" "data" {
  for_each = merge({ for key, db in local.databases : key => db.port }, { valkey = 6379 })
  name     = "${local.name}-${each.key}"
  vpc_id   = aws_vpc.this.id
  ingress {
    protocol        = "tcp"
    from_port       = each.value
    to_port         = each.value
    security_groups = [aws_eks_cluster.this.vpc_config[0].cluster_security_group_id]
  }
}

resource "aws_db_subnet_group" "this" {
  name       = local.name
  subnet_ids = [for subnet in aws_subnet.data : subnet.id]
}

resource "aws_db_instance" "this" {
  for_each                    = local.databases
  identifier                  = "${local.name}-${each.key}"
  engine                      = each.value.engine
  engine_version              = each.value.version
  db_name                     = each.value.db_name
  port                        = each.value.port
  instance_class              = each.value.instance_class
  allocated_storage           = 30
  max_allocated_storage       = 100
  storage_type                = "gp3"
  storage_encrypted           = true
  username                    = "baroadmin"
  manage_master_user_password = true
  multi_az                    = each.value.multi_az
  db_subnet_group_name        = aws_db_subnet_group.this.name
  vpc_security_group_ids      = [aws_security_group.data[each.key].id]
  publicly_accessible         = false
  backup_retention_period     = 7
  deletion_protection         = local.is_prod
  skip_final_snapshot         = !local.is_prod
  final_snapshot_identifier   = local.is_prod ? "${local.name}-${each.key}-final" : null
}

variable "valkey_auth_token" {
  type        = string
  sensitive   = true
  description = "Secrets Manager 또는 CI에서 TF_VAR_valkey_auth_token으로 주입하는 임의의 영숫자 토큰"
  validation {
    condition     = can(regex("^[A-Za-z0-9]{32,128}$", var.valkey_auth_token))
    error_message = "32~128자리 영숫자 토큰을 사용하세요."
  }
}

resource "aws_elasticache_subnet_group" "valkey" {
  name       = "${local.name}-valkey"
  subnet_ids = [for subnet in aws_subnet.data : subnet.id]
}

resource "aws_elasticache_replication_group" "valkey" {
  replication_group_id       = "${local.name}-valkey"
  description                = "BaroBorrow Valkey 8.1 (${var.environment})"
  engine                     = "valkey"
  engine_version             = "8.1"
  node_type                  = local.valkey_node_type
  num_cache_clusters         = local.valkey_num_cache_clusters
  parameter_group_name       = "default.valkey8"
  port                       = 6379
  subnet_group_name          = aws_elasticache_subnet_group.valkey.name
  security_group_ids         = [aws_security_group.data["valkey"].id]
  automatic_failover_enabled = local.is_prod
  multi_az_enabled           = local.is_prod
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  auth_token                 = var.valkey_auth_token
  auth_token_update_strategy = "SET"
  snapshot_retention_limit   = local.is_prod ? 3 : 1
  snapshot_window            = "18:00-19:00"
}

output "databases" {
  value = { for key, db in aws_db_instance.this : key => {
    endpoint          = db.endpoint
    master_secret_arn = db.master_user_secret[0].secret_arn
  } }
}

output "valkey_primary" {
  value = aws_elasticache_replication_group.valkey.primary_endpoint_address
}
