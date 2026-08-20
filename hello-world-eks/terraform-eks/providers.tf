provider "aws" {
  region = var.region
}

# "data" = read something that ALREADY EXISTS. We are not creating a cluster,
# we are just looking up the one you already have.
data "aws_eks_cluster" "this" {
  name = var.cluster_name
}

# The Kubernetes provider needs three things to talk to your cluster:
#   1. the API server address   2. the cluster's certificate   3. a login token
# The "exec" block asks the AWS CLI for a fresh token every run, which is the
# recommended way (tokens expire after ~15 minutes, so hardcoding one breaks).
provider "kubernetes" {
  host                   = data.aws_eks_cluster.this.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.region]
  }
}
