locals {
  controllers = {
    alb    = "aws-load-balancer-controller"
    scaler = "cluster-autoscaler"
  }
}

resource "aws_iam_role" "pod" {
  for_each = toset(["alb", "scaler", "ebs", "document"])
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

resource "aws_eks_pod_identity_association" "document" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = local.name
  service_account = "document-service"
  role_arn        = aws_iam_role.pod["document"].arn
}

resource "aws_iam_role_policy" "document" {
  name = "contract-pdfs"
  role = aws_iam_role.pod["document"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject"]
      Resource = "${aws_s3_bucket.private["contracts"].arn}/*"
    }]
  })
}
