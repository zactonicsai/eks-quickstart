#!/usr/bin/env bash
# =============================================================================
# create-local-cluster.sh
#
# Builds the LOCAL Kubernetes cluster this project deploys to, so that
# "terraform apply" in ../terraform-local has something to talk to.
#
# Two providers:
#   kind            (default) - creates a real multi-node cluster with kind.
#                               1 control-plane + N workers, each worker
#                               labelled like an EKS managed node group.
#   docker-desktop            - does NOT create anything. Checks the cluster
#                               you enabled in Docker Desktop settings, labels
#                               its nodes, and writes the tfvars file.
#
# It also writes ../terraform-local/terraform.tfvars with the correct context
# name and node names, which is what prevents the classic
# "dial tcp 127.0.0.1:<port>: connect: connection refused" error.
#
# Usage:
#   ./create-local-cluster.sh                          # kind, 2 workers
#   ./create-local-cluster.sh --workers 3
#   ./create-local-cluster.sh --name mylab --k8s-version v1.33.1
#   ./create-local-cluster.sh --provider docker-desktop
#   ./create-local-cluster.sh --help
# =============================================================================
set -euo pipefail

# ---- defaults ---------------------------------------------------------------
PROVIDER="kind"
CLUSTER_NAME="desktop-lab"
WORKERS=2
K8S_VERSION=""                 # empty = whatever kind ships with
NODE_GROUP="local-node-group"
HOST_PORT=8080                 # localhost:8080 -> NodePort 30080 in the cluster
NODE_PORT=30080
WRITE_TFVARS=true

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TFVARS_FILE="${SCRIPT_DIR}/../terraform-local/terraform.tfvars"

# ---- pretty printing --------------------------------------------------------
c_ok()   { printf "\033[0;32m  ok  \033[0m %s\n" "$*"; }
c_step() { printf "\n\033[1;36m==>\033[0m \033[1m%s\033[0m\n" "$*"; }
c_warn() { printf "\033[0;33m warn \033[0m %s\n" "$*"; }
c_die()  { printf "\033[0;31m fail \033[0m %s\n" "$*" >&2; exit 1; }

usage() { sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

# ---- arguments --------------------------------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --provider)     PROVIDER="$2"; shift 2 ;;
    --name)         CLUSTER_NAME="$2"; shift 2 ;;
    --workers)      WORKERS="$2"; shift 2 ;;
    --k8s-version)  K8S_VERSION="$2"; shift 2 ;;
    --node-group)   NODE_GROUP="$2"; shift 2 ;;
    --host-port)    HOST_PORT="$2"; shift 2 ;;
    --no-tfvars)    WRITE_TFVARS=false; shift ;;
    -h|--help)      usage ;;
    *) c_die "unknown option: $1  (try --help)" ;;
  esac
done

# ---- 1. check the tools we need --------------------------------------------
c_step "Checking tools"

command -v docker  >/dev/null || c_die "docker not found. Install Docker Desktop first."
docker info >/dev/null 2>&1  || c_die "Docker is installed but not running. Start Docker Desktop and try again."
c_ok "docker is running"

command -v kubectl >/dev/null || c_die "kubectl not found. Install it: https://kubernetes.io/docs/tasks/tools/"
c_ok "kubectl $(kubectl version --client -o json 2>/dev/null | grep -o '"gitVersion":"[^"]*"' | head -1 | cut -d'"' -f4 || echo present)"

if [[ "$PROVIDER" == "kind" ]]; then
  if ! command -v kind >/dev/null; then
    c_die "kind not found. Install it with one of:
         brew install kind
         go install sigs.k8s.io/kind@latest
         choco install kind
       Or run this script with: --provider docker-desktop"
  fi
  c_ok "kind $(kind version | head -1)"
fi

# =============================================================================
# PROVIDER: docker-desktop  (verify only, create nothing)
# =============================================================================
if [[ "$PROVIDER" == "docker-desktop" ]]; then
  c_step "Using the Kubernetes built into Docker Desktop"

  CONTEXT="$(kubectl config get-contexts -o name | grep -E '^(docker-desktop|desktop|kind-desktop)$' | head -1 || true)"
  [[ -n "$CONTEXT" ]] || c_die "No Docker Desktop context found.
       Open Docker Desktop -> Settings -> Kubernetes -> Enable Kubernetes, wait
       for it to turn green, then run this script again.
       Contexts I can see: $(kubectl config get-contexts -o name | tr '\n' ' ')"

  kubectl --context "$CONTEXT" get nodes >/dev/null 2>&1 \
    || c_die "Found context '$CONTEXT' but the cluster is not answering.
       That is the 'connection refused' problem: Kubernetes is off, still
       starting, or was reset and moved to a new port.
       Fix: Docker Desktop -> Settings -> Kubernetes -> Enable / Reset, wait,
       then check with: kubectl --context $CONTEXT get nodes"
  c_ok "context '$CONTEXT' is reachable"
  KIND_MODE=false
  # kind-based Docker Desktop clusters have worker nodes; kubeadm ones do not
  kubectl --context "$CONTEXT" get nodes -o name | grep -q worker && KIND_MODE=true

# =============================================================================
# PROVIDER: kind  (create a real multi-node cluster)
# =============================================================================
else
  CONTEXT="kind-${CLUSTER_NAME}"

  if kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
    c_warn "cluster '$CLUSTER_NAME' already exists - reusing it"
    c_warn "delete it first with ./destroy-local-cluster.sh if you want a fresh one"
  else
    c_step "Writing kind config"

    NODE_IMAGE_LINE=""
    [[ -n "$K8S_VERSION" ]] && NODE_IMAGE_LINE="  image: kindest/node:${K8S_VERSION}"

    CONFIG_FILE="$(mktemp -t kind-config.XXXXXX.yaml)"
    {
      echo "kind: Cluster"
      echo "apiVersion: kind.x-k8s.io/v1alpha4"
      echo "name: ${CLUSTER_NAME}"
      echo "nodes:"
      echo "  # The control plane runs Kubernetes itself. Our app does NOT run here."
      echo "  - role: control-plane"
      [[ -n "$NODE_IMAGE_LINE" ]] && echo "$NODE_IMAGE_LINE"
      echo "    extraPortMappings:"
      echo "      # localhost:${HOST_PORT} -> NodePort ${NODE_PORT} inside the cluster."
      echo "      # NodePort is open on every node, so mapping one node is enough."
      echo "      - containerPort: ${NODE_PORT}"
      echo "        hostPort: ${HOST_PORT}"
      echo "        protocol: TCP"
      for i in $(seq 1 "$WORKERS"); do
        echo "  # Worker ${i}: a 'cook' in our node group. Pods land here."
        echo "  - role: worker"
        [[ -n "$NODE_IMAGE_LINE" ]] && echo "$NODE_IMAGE_LINE"
        echo "    labels:"
        echo "      # The SAME label EKS puts on managed node group nodes."
        echo "      eks.amazonaws.com/nodegroup: ${NODE_GROUP}"
      done
    } > "$CONFIG_FILE"

    cat "$CONFIG_FILE" | sed 's/^/      /'

    c_step "Creating cluster '${CLUSTER_NAME}' (1 control-plane + ${WORKERS} workers)"
    echo "      This pulls node images the first time and takes a minute or two."
    kind create cluster --config "$CONFIG_FILE" --wait 120s
    rm -f "$CONFIG_FILE"
  fi

  KIND_MODE=true
fi

# ---- 2. make sure the node group label is really there ----------------------
c_step "Labelling the node group: ${NODE_GROUP}"

# (plain read loops instead of mapfile, because macOS still ships bash 3.2)
ALL_NODES=()
while IFS= read -r n; do [[ -n "$n" ]] && ALL_NODES+=("$n"); done < <(
  kubectl --context "$CONTEXT" get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')

WORKER_NODES=()
while IFS= read -r n; do [[ -n "$n" ]] && WORKER_NODES+=("$n"); done < <(
  kubectl --context "$CONTEXT" get nodes -l '!node-role.kubernetes.io/control-plane' \
    -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')

# A single-node Docker Desktop cluster has no separate workers, so use the one node.
if [[ ${#WORKER_NODES[@]} -eq 0 ]]; then
  c_warn "no worker nodes found (single-node cluster) - using the control-plane node instead"
  TARGET_NODES=("${ALL_NODES[@]}")
else
  TARGET_NODES=("${WORKER_NODES[@]}")
fi

for n in "${TARGET_NODES[@]}"; do
  kubectl --context "$CONTEXT" label node "$n" "eks.amazonaws.com/nodegroup=${NODE_GROUP}" --overwrite >/dev/null
  c_ok "$n"
done

# ---- 3. write terraform.tfvars ---------------------------------------------
if [[ "$WRITE_TFVARS" == true ]]; then
  c_step "Writing $(cd "$(dirname "$TFVARS_FILE")" && pwd)/terraform.tfvars"

  NODE_LIST="$(printf '"%s", ' "${TARGET_NODES[@]}")"; NODE_LIST="[${NODE_LIST%, }]"
  SERVICE_TYPE="LoadBalancer"
  [[ "$PROVIDER" == "kind" ]] && SERVICE_TYPE="NodePort"   # plain kind has no LB

  cat > "$TFVARS_FILE" <<TFVARS
# Generated by scripts/create-local-cluster.sh on $(date)
# Safe to edit or delete.

kube_context      = "${CONTEXT}"
kind_mode         = ${KIND_MODE}
kind_cluster_name = "${CLUSTER_NAME}"
node_group_name   = "${NODE_GROUP}"

# Nodes are listed explicitly, so Terraform does not have to query the cluster
# while planning. That is what avoids the "connection refused" error at plan time.
node_names = ${NODE_LIST}

# Plain kind clusters do not hand out load balancers, so we expose the app on a
# NodePort that the cluster config maps to localhost:${HOST_PORT}.
service_type = "${SERVICE_TYPE}"
node_port    = ${NODE_PORT}
TFVARS
  c_ok "written"
fi

# ---- 4. done ----------------------------------------------------------------
c_step "Cluster is ready"
kubectl --context "$CONTEXT" get nodes -L eks.amazonaws.com/nodegroup

cat <<NEXT

Next steps:

  cd $(cd "$(dirname "$TFVARS_FILE")" && pwd)
  terraform init
  terraform apply

Then open:  http://localhost:${HOST_PORT}

Tear the cluster down again with:  ./scripts/destroy-local-cluster.sh --name ${CLUSTER_NAME}
NEXT
