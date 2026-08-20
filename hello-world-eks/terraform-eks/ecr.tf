# ECR = Elastic Container Registry = AWS's private storage locker for images.
# EKS nodes cannot pull an image that only exists on your laptop, so the image
# has to be pushed somewhere the cluster can reach. ECR is the default choice.

resource "aws_ecr_repository" "app" {
  count = var.create_ecr_repository ? 1 : 0

  name                 = var.app_name
  image_tag_mutability = "IMMUTABLE" # best practice: a tag can never be re-pointed
  force_delete         = true        # convenience for a demo; remove for production

  image_scanning_configuration {
    scan_on_push = true # free vulnerability scan of every image
  }
}

# Keep only the last 10 images so the repo does not grow forever.
resource "aws_ecr_lifecycle_policy" "app" {
  count      = var.create_ecr_repository ? 1 : 0
  repository = aws_ecr_repository.app[0].name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 10 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 10 }
      action       = { type = "expire" }
    }]
  })
}

locals {
  # If you passed an image URI, use it. Otherwise build it from the ECR repo.
  image_uri = var.image != "" ? var.image : "${aws_ecr_repository.app[0].repository_url}:${var.image_tag}"
}
