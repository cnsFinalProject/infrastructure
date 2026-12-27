# 전자 차용증 서명·검증용 비대칭 RSA 2048 고객 관리형 키
resource "aws_kms_key" "document_signing" {
  description              = "BaroBorrow ${var.environment} document signing RSA 2048 key"
  key_usage                = "SIGN_VERIFY"
  customer_master_key_spec = "RSA_2048"
  deletion_window_in_days  = local.is_prod ? 30 : 7
}

resource "aws_kms_alias" "document_signing" {
  name          = "alias/${local.name}-document-signing"
  target_key_id = aws_kms_key.document_signing.key_id
}

output "document_signing_kms_key_arn" {
  value = aws_kms_key.document_signing.arn
}
