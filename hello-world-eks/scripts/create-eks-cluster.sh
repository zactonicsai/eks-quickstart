#!/usr/bin/env bash
# =============================================================================
# create-eks-cluster.sh
#
# OPTIONAL. The rest of this project assumes you ALREADY have an EKS cluster.
# This script is here for the case where you do not, and want a small one to
# practise on. It uses eksctl, which is the quickest supported path.
#
#   >>> THIS COSTS REAL MONEY <<<
#   EKS control plane ~$0.10/hour, plus the EC2 nodes, plus any load balancer.
#   A two-node t3.small cluster runs roughly $0.15-0.20/hour. Delete it when
#   you are done:  ./create-eks-cluster.sh --delete
#
# Usage:
#   ./create-eks-cluster.sh --dry-run                     # just print the config
#   ./create-eks-cluster.sh
#   ./create-eks-cluster.sh --name lab --region us-west-2 --nodes 3
#   ./create-eks-cluster.sh --subnets subnet-aaa,subnet-bbb   # reuse an existing VPC
#   ./create-eks-cluster.sh --delete
# =============================================================================
set -euo pipefail

CLUSTER_NAME="hello-eks-lab"
REGION="us-east-1"
NODE_GROUP="local-node-group"     # same name the local cluster uses, on purpose
NODES=2
INSTANCE_TYPE="t3.small"
K8S_VERSION="1.33"
SUBNETS=""                        # comma separated: reuse an existing VPC
DRY_RUN=false
DELETE=false

c_step() { printf "\n\033[1;36m==>\033[0m \033[1m%s\033[0m\n" "$*"; }
c_die()  { printf "\033[0;31m fail \033[0m %s\n" "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name) CLUSTER_NAME="$2"; shift 2 ;;
    --region) REGION="$2"; shift 2 ;;
    --node-group) NODE_GROUP="$2"; shift 2 ;;
    --nodes) NODES="$2"; shift 2 ;;
    --instance-type) INSTANCE_TYPE="$2"; shift 2 ;;
    --k8s-version) K8S_VERSION="$2"; shift 2 ;;
    --subnets) SUBNETS="$2"; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    --delete) DELETE=true; shift ;;
    -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) c_die "unknown option: $1" ;;
  esac
done

command -v aws    >/dev/null || c_die "AWS CLI not found: https://docs.aws.amazon.com/cli/"
command -v eksctl >/dev/null || c_die "eksctl not found: brew install eksctl (or see eksctl.io)"
aws sts get-caller-identity >/dev/null 2>&1 || c_die "Not logged in to AWS. Run: aws configure"

if [[ "$DELETE" == true ]]; then
  c_step "Deleting cluster '$CLUSTER_NAME' in $REGION"
  echo "    This also deletes its node group. Load balancers created by Kubernetes"
  echo "    services are NOT always removed - run 'terraform destroy' first."
  read -r -p "Type the cluster name to confirm: " reply
  [[ "$reply" == "$CLUSTER_NAME" ]] || { echo "Cancelled."; exit 0; }
  eksctl delete cluster --name "$CLUSTER_NAME" --region "$REGION" --wait
  exit 0
fi

# ---- build the eksctl config ------------------------------------------------
CONFIG_FILE="$(mktemp -t eksctl-config.XXXXXX.yaml)"
{
  echo "apiVersion: eksctl.io/v1alpha5"
  echo "kind: ClusterConfig"
  echo ""
  echo "metadata:"
  echo "  name: ${CLUSTER_NAME}"
  echo "  region: ${REGION}"
  echo "  version: \"${K8S_VERSION}\""
  echo ""
  if [[ -n "$SUBNETS" ]]; then
    echo "# Reusing subnets you already have instead of building a new VPC."
    echo "vpc:"
    echo "  subnets:"
    echo "    public:"
    i=0
    IFS=',' read -ra SUBNET_ARR <<< "$SUBNETS"
    for s in "${SUBNET_ARR[@]}"; do
      i=$((i+1))
      echo "      subnet-${i}: { id: ${s} }"
    done
    echo ""
  fi
  echo "managedNodeGroups:"
  echo "  # A managed node group: AWS creates the EC2 instances, joins them to the"
  echo "  # cluster, and labels each one eks.amazonaws.com/nodegroup=${NODE_GROUP}."
  echo "  - name: ${NODE_GROUP}"
  echo "    instanceType: ${INSTANCE_TYPE}"
  echo "    desiredCapacity: ${NODES}"
  echo "    minSize: 1"
  echo "    maxSize: $((NODES + 2))"
  echo "    volumeSize: 20"
  echo "    amiFamily: AmazonLinux2023"
  echo "    privateNetworking: false"
  echo "    iam:"
  echo "      withAddonPolicies:"
  echo "        # Lets the nodes pull images from ECR."
  echo "        imageBuilder: true"
  echo ""
  echo "# OIDC lets pods assume IAM roles later (IRSA). Cheap to enable now,"
  echo "# annoying to add afterwards."
  echo "iam:"
  echo "  withOIDC: true"
  echo ""
  echo "addons:"
  echo "  - name: vpc-cni"
  echo "  - name: coredns"
  echo "  - name: kube-proxy"
} > "$CONFIG_FILE"

c_step "eksctl config"
sed 's/^/    /' "$CONFIG_FILE"

if [[ "$DRY_RUN" == true ]]; then
  echo ""
  echo "Dry run - nothing was created. Config left at: $CONFIG_FILE"
  exit 0
fi

cat <<WARN

  ------------------------------------------------------------------
   This creates real AWS resources and starts billing immediately.
   Rough cost: EKS control plane ~\$0.10/hr + ${NODES} x ${INSTANCE_TYPE}.
   Creation takes 15-20 minutes.
   Delete later with: $0 --delete --name ${CLUSTER_NAME} --region ${REGION}
  ------------------------------------------------------------------

WARN
read -r -p "Type 'create' to continue: " reply
[[ "$reply" == "create" ]] || { echo "Cancelled."; rm -f "$CONFIG_FILE"; exit 0; }

c_step "Creating the cluster (15-20 minutes - go get a drink)"
eksctl create cluster -f "$CONFIG_FILE"
rm -f "$CONFIG_FILE"

c_step "Checking access"
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER_NAME"
kubectl get nodes -L eks.amazonaws.com/nodegroup

SUBNET_IDS=$(aws eks describe-cluster --name "$CLUSTER_NAME" --region "$REGION" \
  --query 'cluster.resourcesVpcConfig.subnetIds' --output text | tr '\t' '\n' | sed 's/^/    "/;s/$/",/')

cat <<NEXT

Cluster is up. Put these in terraform-eks/terraform.tfvars:

  region          = "${REGION}"
  cluster_name    = "${CLUSTER_NAME}"
  node_group_name = "${NODE_GROUP}"
  subnet_ids = [
${SUBNET_IDS}
  ]

Then:
  cd terraform-eks
  terraform init
  terraform apply -target=aws_ecr_repository.app
  ./push-image.sh ${REGION} \$(terraform output -raw ecr_repository_url) v1
  terraform apply

REMEMBER: terraform destroy, then $0 --delete
NEXT
