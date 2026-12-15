resource "helm_release" "alb" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.7.1"
  atomic     = true
  values = [yamlencode({
    clusterName                 = local.name
    region                      = local.region
    vpcId                       = data.aws_eks_cluster.this.vpc_config[0].vpc_id
    serviceAccount              = { create = true, name = "aws-load-balancer-controller" }
    enableServiceMutatorWebhook = false
    enableWaf                   = false
    enableWafv2                 = true
  })]
}

resource "helm_release" "autoscaler" {
  name       = "cluster-autoscaler"
  namespace  = "kube-system"
  repository = "https://kubernetes.github.io/autoscaler"
  chart      = "cluster-autoscaler"
  version    = "9.61.0"
  atomic     = true
  values = [yamlencode({
    cloudProvider = "aws"
    awsRegion     = local.region
    autoDiscovery = { clusterName = local.name }
    rbac          = { serviceAccount = { create = true, name = "cluster-autoscaler" } }
    extraArgs     = { "balance-similar-node-groups" = "true" }
  })]
  lifecycle {
    precondition {
      condition     = data.aws_eks_cluster.this.version == "1.37"
      error_message = "EKS와 Cluster Autoscaler의 마이너 버전을 맞추세요."
    }
  }
}
