# Object storage: database backups (expire after the variant's 14 days) and
# app attachments. Private, encrypted, TLS-only.

locals {
  buckets = {
    backups = "${var.prefix}-db-backups"
    files   = "${var.prefix}-app-files"
  }
}

resource "aws_s3_bucket" "backups" {
  bucket        = local.buckets.backups
  force_destroy = true # teardown proof; backups are disposable in this project
  tags          = { Name = local.buckets.backups, Purpose = "mysql-backups" }
}

resource "aws_s3_bucket" "files" {
  bucket        = local.buckets.files
  force_destroy = true
  tags          = { Name = local.buckets.files, Purpose = "app-attachments" }
}

locals {
  bucket_ids = {
    backups = aws_s3_bucket.backups.id
    files   = aws_s3_bucket.files.id
  }
  bucket_arns = {
    backups = aws_s3_bucket.backups.arn
    files   = aws_s3_bucket.files.arn
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = local.bucket_ids
  bucket                  = each.value
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  for_each = local.bucket_ids
  bucket   = each.value
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

#trivy:ignore:AVD-AWS-0132 SSE-S3 (AES256) instead of a customer-managed KMS key: no extra cost (see docs/security-gates.md)
resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = local.bucket_ids
  bucket   = each.value
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = local.bucket_ids
  bucket   = each.value
  versioning_configuration {
    status = "Enabled"
  }
}

data "aws_iam_policy_document" "tls_only" {
  for_each = local.bucket_arns
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [each.value, "${each.value}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "tls_only" {
  for_each = local.bucket_ids
  bucket   = each.value
  policy   = data.aws_iam_policy_document.tls_only[each.key].json

  depends_on = [aws_s3_bucket_public_access_block.this]
}

# Variant backup_retention_days = 14: backups older than that are deleted.
resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = aws_s3_bucket.backups.id

  rule {
    id     = "expire-backups-after-${var.backup_retention_days}-days"
    status = "Enabled"
    filter {}

    expiration {
      days = var.backup_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = aws_s3_bucket.files.id

  rule {
    id     = "cleanup"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 7
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}
