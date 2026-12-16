# Container registry for the app. Tags are immutable: a git SHA or semver tag
# always points to the same image, and "latest" is never used.

resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}-campus-app"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true # allows terraform destroy for the teardown proof

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Drop untagged images after 1 day"
        selection    = { tagStatus = "untagged", countType = "sinceImagePushed", countUnit = "days", countNumber = 1 }
        action       = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep the 30 most recent tagged images (stay inside the free 500 MB)"
        selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 30 }
        action       = { type = "expire" }
      },
    ]
  })
}
