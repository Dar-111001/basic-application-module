# Static frontend: a private S3 bucket that only CloudFront can read (Origin
# Access Control), and a CloudFront distribution that also sends
# var.api_path_patterns to the load balancer. One domain, so no CORS.
#
# CloudFront's always-free monthly allowance (1 TB out, 10 million requests)
# covers almost any student project, and HTTPS on *.cloudfront.net is free.

locals {
  frontend_origin_id = "s3"
  api_origin_id      = "alb"

  # CloudFront adds this header to every request it sends to the load
  # balancer. The ALB answers 403 to anything without it, so nobody can skip
  # CloudFront and hit the ALB directly.
  origin_verify_header = "X-Origin-Verify"
}

resource "random_password" "origin_verify" {
  count = local.create_frontend ? 1 : 0

  length  = 32
  special = false
}

module "frontend_bucket" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "~> 5.18"

  create_bucket = local.create_frontend

  bucket_prefix = "${var.name}-frontend-"
  force_destroy = var.frontend_bucket_force_destroy

  # Private: blocked from the public, readable only by this distribution
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256"
      }
    }
  }

  attach_policy = true
  policy        = local.create_frontend ? data.aws_iam_policy_document.frontend_bucket[0].json : null

  tags = local.tags
}

data "aws_iam_policy_document" "frontend_bucket" {
  count = local.create_frontend ? 1 : 0

  statement {
    sid       = "AllowCloudFrontRead"
    actions   = ["s3:GetObject"]
    resources = ["${module.frontend_bucket.s3_bucket_arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [module.cdn.cloudfront_distribution_arn]
    }
  }
}

module "cdn" {
  source  = "terraform-aws-modules/cloudfront/aws"
  version = "~> 6.8"

  create = local.create_frontend

  comment             = "${var.name} frontend"
  enabled             = true
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  price_class         = var.frontend_price_class
  default_root_object = "index.html"
  aliases             = var.frontend_aliases
  wait_for_deployment = false

  origin_access_control = {
    s3 = {
      name             = "${var.name}-frontend"
      description      = "${var.name} frontend bucket"
      origin_type      = "s3"
      signing_behavior = "always"
      signing_protocol = "sigv4"
    }
  }

  origin = {
    (local.frontend_origin_id) = {
      domain_name               = module.frontend_bucket.s3_bucket_bucket_regional_domain_name
      origin_access_control_key = "s3"
    }

    (local.api_origin_id) = {
      domain_name = var.alb_domain_name != "" ? var.alb_domain_name : module.alb.dns_name
      custom_origin_config = {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = var.alb_domain_name != "" ? "https-only" : "http-only"
        origin_ssl_protocols   = ["TLSv1.2"]
        # A paused database takes about 15-30 seconds to answer the first query
        origin_read_timeout = 60
      }
      custom_header = {
        (local.origin_verify_header) = try(random_password.origin_verify[0].result, "")
      }
    }
  }

  cloudfront_functions = var.frontend_spa_routing ? {
    spa = {
      name    = "${var.name}-spa-routing"
      comment = "Serve index.html for client-side routes"
      publish = true
      code    = <<-JS
        function handler(event) {
          var request = event.request;
          var lastSegment = request.uri.split('/').pop();
          if (lastSegment.indexOf('.') === -1) {
            request.uri = '/index.html';
          }
          return request;
        }
      JS
    }
  } : null

  default_cache_behavior = {
    target_origin_id       = local.frontend_origin_id
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_name      = "Managed-CachingOptimized"

    function_association = var.frontend_spa_routing ? {
      viewer-request = {
        event_type   = "viewer-request"
        function_key = "spa"
      }
    } : null
  }

  # Every API path goes to the load balancer, uncached, with all headers,
  # cookies and query strings (except Host, so the ALB sees its own name)
  ordered_cache_behavior = [
    for pattern in var.api_path_patterns : {
      path_pattern               = pattern
      target_origin_id           = local.api_origin_id
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_name          = "Managed-CachingDisabled"
      origin_request_policy_name = "Managed-AllViewerExceptHostHeader"
    }
  ]

  viewer_certificate = var.frontend_certificate_arn != "" ? {
    acm_certificate_arn      = var.frontend_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
    } : {
    cloudfront_default_certificate = true
    minimum_protocol_version       = "TLSv1"
  }

  tags = local.tags
}
