terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.30"
    }
  }

  # BEST PRACTICE for real teams: keep state in S3 so everyone shares it.
  # Uncomment and fill in, then run: terraform init -migrate-state
  #
  # backend "s3" {
  #   bucket       = "my-terraform-state-bucket"
  #   key          = "hello-world-eks/terraform.tfstate"
  #   region       = "us-east-1"
  #   encrypt      = true
  #   use_lockfile = true   # native S3 locking (no DynamoDB table needed)
  # }
}
