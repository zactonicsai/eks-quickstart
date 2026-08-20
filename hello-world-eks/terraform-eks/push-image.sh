#!/usr/bin/env bash
# Build the image on your laptop and push it to ECR so EKS can pull it.
# Usage: ./push-image.sh <aws-region> <ecr-repo-url> <tag>
# Example: ./push-image.sh us-east-1 1234.dkr.ecr.us-east-1.amazonaws.com/hello-world-web v1
set -euo pipefail

REGION="${1:?region required}"
REPO_URL="${2:?ecr repo url required}"
TAG="${3:-v1}"
REGISTRY="${REPO_URL%%/*}"
APP_DIR="$(cd "$(dirname "$0")/../app" && pwd)"

echo "==> Logging in to ECR"
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

echo "==> Building for linux/amd64 (important on Apple Silicon Macs!)"
docker build --platform linux/amd64 -t "$REPO_URL:$TAG" "$APP_DIR"

echo "==> Pushing"
docker push "$REPO_URL:$TAG"
echo "==> Done: $REPO_URL:$TAG"
