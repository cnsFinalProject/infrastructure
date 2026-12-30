resource "aws_ecr_repository" "service" {
  for_each = toset([
    "gateway-service", "user-service", "contract-service", "document-service",
    "trade-service", "notification-service", "admin-service", "ai-service",
    "bank-service", "open-banking-service"
  ])
  name                 = "${local.name}/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
}

output "ecr_repositories" {
  value = { for key, repo in aws_ecr_repository.service : key => repo.repository_url }
}

resource "aws_s3_bucket" "private" {
  for_each = toset(["contracts", "signatures", "admin"])
  bucket   = "${local.name}-${var.account_id}-${each.key}"
}

resource "aws_s3_bucket_public_access_block" "private" {
  for_each                = aws_s3_bucket.private
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# 차용증(contracts)·관리자 웹(admin)만 버전 관리를 켜고, 삭제 대상인 서명 그림(signatures)은 버전 잔존을 막기 위해 제외한다
resource "aws_s3_bucket_versioning" "private" {
  for_each = { for key, bucket in aws_s3_bucket.private : key => bucket if key != "signatures" }
  bucket   = each.value.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_cors_configuration" "contracts" {
  count  = length(var.contracts_cors_allowed_origins) > 0 ? 1 : 0
  bucket = aws_s3_bucket.private["contracts"].id

  cors_rule {
    allowed_methods = ["GET", "HEAD"]
    allowed_origins = sort(tolist(var.contracts_cors_allowed_origins))
    allowed_headers = ["*"]
    expose_headers  = ["ETag", "Content-Disposition", "Content-Length", "Content-Type"]
    max_age_seconds = 3600
  }
}

resource "aws_cloudfront_origin_access_control" "admin" {
  name                              = "${local.name}-admin"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

resource "aws_cloudfront_distribution" "admin" {
  enabled             = true
  default_root_object = "index.html"
  origin {
    domain_name              = aws_s3_bucket.private["admin"].bucket_regional_domain_name
    origin_id                = "admin"
    origin_access_control_id = aws_cloudfront_origin_access_control.admin.id
  }
  default_cache_behavior {
    target_origin_id       = "admin"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = data.aws_cloudfront_cache_policy.optimized.id
    compress               = true
  }
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }
  viewer_certificate {
    cloudfront_default_certificate = true
  }
  # React Router SPA 하위 경로 새로고침 시 S3 OAC 403/404를 index.html(200)로 폴백한다
  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }
  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }
}

resource "aws_s3_bucket_policy" "admin" {
  bucket = aws_s3_bucket.private["admin"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.private["admin"].arn}/*"
      Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.admin.arn } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.private]
}

output "admin_domain" {
  value = aws_cloudfront_distribution.admin.domain_name
}

output "admin_cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.admin.id
}

output "buckets" {
  value = { for key, bucket in aws_s3_bucket.private : key => bucket.id }
}
