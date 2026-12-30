# KRaft 데이터 볼륨이 사용하는 ID를 재배포 때도 유지한다.
resource "random_id" "kafka" {
  byte_length = 16
}

resource "helm_release" "platform" {
  name             = "baroborrow-platform"
  namespace        = local.name
  create_namespace = true
  chart            = "${path.module}/chart"
  atomic           = true
  timeout          = 900
  values = [yamlencode({
    clusterId    = random_id.kafka.b64_url
    kafkaZone    = var.environment == "prod" ? "${local.region}b" : "${local.region}a"
    kafkaStorage = var.environment == "prod" ? "30Gi" : "20Gi"
    gateway = var.gateway == null ? null : merge(var.gateway, {
      waf_arn = aws_wafv2_web_acl.gateway[0].arn
    })
    argocd_ingress = (var.gateway == null || var.argocd_ingress == null) ? null : merge(var.argocd_ingress, {
      waf_arn = aws_wafv2_web_acl.gateway[0].arn
    })
    grafana_ingress = (var.gateway == null || var.grafana_ingress == null) ? null : merge(var.grafana_ingress, {
      waf_arn = aws_wafv2_web_acl.gateway[0].arn
    })
    chartRevision = sha256(join("", [
      for filename in sort(tolist(fileset("${path.module}/chart", "**"))) :
      filesha256("${path.module}/chart/${filename}")
    ]))
  })]
  depends_on = [helm_release.alb]
}

output "kafka_bootstrap" {
  value = "kafka.${helm_release.platform.namespace}.svc.cluster.local:9092"
}
