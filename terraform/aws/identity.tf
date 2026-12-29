locals {
  controllers = {
    alb    = "aws-load-balancer-controller"
    scaler = "cluster-autoscaler"
  }

  # 각 서비스 Pod가 접근할 수 있는 Secrets Manager 키 목록 (RDS 마스터 시크릿 제외, 최소 권한 격리)
  app_services = {
    gateway      = ["common"]
    user         = ["common", "user"]
    contract     = ["common", "contract"]
    document     = ["common", "document"]
    trade        = ["common", "trade"]
    notification = ["common", "notification"]
    admin        = ["common", "admin"]
    ai           = ["common", "ai"]
  }
}

resource "aws_iam_role" "pod" {
  for_each = setunion(toset(["alb", "scaler", "ebs", "eso"]), toset(keys(local.app_services)))
  name     = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = { "aws:SourceAccount" = var.account_id }
        ArnEquals    = { "aws:SourceArn" = aws_eks_cluster.this.arn }
      }
    }]
  })
}

resource "aws_eks_pod_identity_association" "controllers" {
  for_each        = local.controllers
  cluster_name    = aws_eks_cluster.this.name
  namespace       = "kube-system"
  service_account = each.value
  role_arn        = aws_iam_role.pod[each.key].arn
}

resource "aws_iam_role_policy_attachment" "ebs" {
  role       = aws_iam_role.pod["ebs"].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

# https://github.com/kubernetes-sigs/aws-load-balancer-controller/blob/v3.7.1/docs/install/iam_policy.json
resource "aws_iam_role_policy" "alb" {
  name   = "load-balancer-controller"
  role   = aws_iam_role.pod["alb"].id
  policy = file("${path.module}/lbc-iam-policy.json")
}

resource "aws_iam_role_policy" "scaler" {
  name = "cluster-autoscaler"
  role = aws_iam_role.pod["scaler"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "autoscaling:DescribeAutoScalingGroups", "autoscaling:DescribeAutoScalingInstances",
          "autoscaling:DescribeLaunchConfigurations", "autoscaling:DescribeScalingActivities",
          "autoscaling:DescribeTags", "ec2:DescribeImages", "ec2:DescribeInstanceTypes",
          "ec2:DescribeLaunchTemplateVersions", "ec2:GetInstanceTypesFromInstanceRequirements",
          "eks:DescribeNodegroup"
        ]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["autoscaling:SetDesiredCapacity", "autoscaling:TerminateInstanceInAutoScalingGroup"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/k8s.io/cluster-autoscaler/${local.name}" = "owned"
            "aws:ResourceTag/k8s.io/cluster-autoscaler/enabled"       = "true"
          }
        }
      }
    ]
  })
}

# 서비스별 Pod Identity 연결 및 Secrets Manager 최소 권한 부여
resource "aws_eks_pod_identity_association" "app" {
  for_each        = local.app_services
  cluster_name    = aws_eks_cluster.this.name
  namespace       = local.name
  service_account = "${each.key}-service"
  role_arn        = aws_iam_role.pod[each.key].arn
}

resource "aws_iam_role_policy" "app_secrets" {
  for_each = local.app_services
  name     = "secrets-read"
  role     = aws_iam_role.pod[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource = [for secret_key in each.value : aws_secretsmanager_secret.app[secret_key].arn]
    }]
  })
}

# External Secrets Operator: 앱 시크릿 8개만 읽기 전용 동기화 (RDS 마스터 시크릿 제외)
resource "aws_eks_pod_identity_association" "eso" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = aws_iam_role.pod["eso"].arn
}

resource "aws_iam_role_policy" "eso_secrets" {
  name = "external-secrets-read"
  role = aws_iam_role.pod["eso"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource = [for secret in aws_secretsmanager_secret.app : secret.arn]
    }]
  })
}

# document-service 전용: 계약 PDF(삭제 불가)·서명 그림(삭제 가능) S3 버킷 접근 + KMS RSA 2048 서명·검증 권한
resource "aws_iam_role_policy" "document" {
  name = "contract-pdfs-and-kms-sign"
  role = aws_iam_role.pod["document"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
        Resource = "${aws_s3_bucket.private["contracts"].arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.private["signatures"].arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Sign", "kms:Verify", "kms:GetPublicKey"]
        Resource = aws_kms_key.document_signing.arn
      }
    ]
  })
}
