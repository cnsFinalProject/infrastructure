mock_provider "aws" {}

variables {
  account_id        = "000000000000"
  valkey_auth_token = "MockForPlanningOnly0000000000000000"
}

run "seoul_layout" {
  command = plan

  assert {
    condition = (
      length(aws_subnet.public) == 3 && length(aws_subnet.app) == 3 &&
      alltrue([for net in aws_subnet.public : net.tags["kubernetes.io/role/elb"] == "1"]) &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].min_size]) == 3 &&
      sum([for group in aws_eks_node_group.workers : group.scaling_config[0].max_size]) == 5
    )
    error_message = "ALB 서브넷과 3~5개 워커 배치를 확인하세요."
  }

  assert {
    condition = (
      !aws_eks_cluster.this.vpc_config[0].endpoint_public_access &&
      aws_db_instance.this["business"].multi_az &&
      aws_elasticache_replication_group.valkey.automatic_failover_enabled &&
      !contains(keys(aws_ecr_repository.service), "common")
    )
    error_message = "EKS 기본 접근 범위, 데이터 이중화 또는 배포 대상이 달라졌습니다."
  }
}
