# Hello World on Kubernetes — Docker Desktop first, then Amazon EKS

**The goal:** run the exact same pod, in the exact same "node group", in two
places — the Kubernetes built into Docker Desktop on your laptop, and your
existing Amazon EKS cluster — using one shared Terraform module and a plain
`node:22-alpine` image.

Everything is explained in plain language. Do the parts in order.

---

## 1. The big picture

Imagine one recipe, cooked in two kitchens: your kitchen at home, and a
professional kitchen you rent. Same recipe, same steps, different building.

| Real word | What it really is | Kitchen analogy |
|---|---|---|
| **Dockerfile** | steps to build your app's box | the **recipe card** |
| **Image** | the frozen box with Linux + Node + your app | the **frozen meal** |
| **Container** | an image that is running | the **meal on a plate** |
| **Docker Compose** | run containers on your laptop, no Kubernetes | a **lunch order form** |
| **Kubernetes (K8s)** | keeps containers running across many machines | the **head chef** who never sleeps |
| **Pod** | smallest thing K8s runs (1+ containers) | one **plate** |
| **Node** | one machine in the cluster | one **cook** |
| **Node group** | a named set of identical nodes | a **team of cooks** |
| **nodeSelector** | "only run me on nodes with this label" | "**Team B only**" written on the ticket |
| **Deployment** | "always keep N pods alive" | the **rule**: 2 plates ready at all times |
| **Service (LoadBalancer)** | one stable address in front of the pods | the **front counter** |
| **Terraform** | makes real infrastructure match your files | the **blueprint** the builder follows |
| **EKS** | Kubernetes operated for you by AWS | the **rented pro kitchen** |
| **ECR** | AWS's private image storage | the **freezer at the rented kitchen** |

### The trick that makes local and cloud identical

EKS automatically puts this label on every node in a managed node group:

```
eks.amazonaws.com/nodegroup = <your node group name>
```

Docker Desktop does not. **So Terraform adds that same label to your local
nodes.** After that, one line of configuration works in both worlds:

```hcl
node_selector = { "eks.amazonaws.com/nodegroup" = var.node_group_name }
```

Local it means `local-node-group`. On EKS it means your real node group. Same
code, no `if cloud then ... else ...` anywhere.

```
   app/  ->  IMAGE  ->  Docker Desktop Kubernetes  -> pod on "local-node-group"
                 |
                 +-->  ECR  ->  Amazon EKS         -> pod on your real node group
```

---

## 2. What you need

| Tool | Why | Check |
|---|---|---|
| Docker Desktop **with Kubernetes enabled** | your local cluster | `kubectl get nodes` |
| Terraform ≥ 1.5 | builds everything from code | `terraform -version` |
| kubectl | talks to Kubernetes by hand | `kubectl version --client` |
| AWS CLI v2 *(Part 4 only)* | AWS login + EKS tokens | `aws --version` |
| kind CLI *(only if you pick kind mode)* | loads images into multi-node clusters | `kind version` |

### Turning on Kubernetes in Docker Desktop

**Settings → Kubernetes → Enable Kubernetes.** Since Docker Desktop 4.38 you
choose a **provisioner**, and this choice matters a lot for this tutorial:

| Mode | What you get | Pros | Cons |
|---|---|---|---|
| **kubeadm** (classic) | **one** node called `docker-desktop` | simplest; locally built images just work | one node, so a "node group" is a pretend group of one |
| **kind** (newer) | a **real multi-node** cluster: `desktop-control-plane`, `desktop-worker`, `desktop-worker2`… | a genuine node group you can schedule across; closest to EKS | needs a Docker login + containerd image store; images must be loaded into the cluster; uses more RAM |

<cite index="27-1">Multi-node clusters are resource-hungry — give Docker Desktop at least 8 CPUs and 16 GB of RAM in Settings → Resources, or nodes may fail to start.</cite>

Recommended: start with **kubeadm** mode to learn the flow, then switch to
**kind** mode to see pods actually spread across several worker nodes.

Check which one you got and note your context name:

```bash
kubectl config get-contexts        # kubeadm -> "docker-desktop", kind -> usually "desktop"
kubectl get nodes
```

---

## 3. Project map

```
hello-world-eks/
├── app/                        the website
│   ├── server.js               ~30 lines of Node.js, plus a /healthz page
│   ├── package.json            no dependencies at all
│   ├── Dockerfile              node:22-alpine, non-root user
│   └── .dockerignore
├── scripts/                    cluster setup, run this FIRST
│   ├── create-local-cluster.sh   builds the local cluster + writes terraform.tfvars
│   ├── destroy-local-cluster.sh  deletes it again
│   └── create-eks-cluster.sh     OPTIONAL: makes an EKS cluster if you have none
├── docker-compose.yml          Part 1: plain Docker, no Kubernetes
├── modules/hello-app/          THE SHARED PIECE: Namespace + Deployment + Service
│   ├── variables.tf  main.tf  outputs.tf
├── terraform-local/            Part 2: Docker Desktop Kubernetes
│   ├── versions.tf  providers.tf  variables.tf
│   ├── image.tf                builds the image, loads it into kind if needed
│   ├── main.tf                 labels local nodes as a node group, calls the module
│   └── outputs.tf
├── compose-k8s/                Part 3: turn the Compose file into K8s manifests
│   ├── README.md  nodegroup-patch.yaml
└── terraform-eks/              Part 4: your existing EKS cluster
    ├── versions.tf  providers.tf  variables.tf  ecr.tf
    ├── app.tf                  calls the SAME module with AWS settings
    ├── outputs.tf  push-image.sh  terraform.tfvars.example
```

---

# PART 0 — Build the cluster with one script

`terraform apply` needs a cluster that already exists and answers the phone. This
script builds one and writes the matching `terraform.tfvars`, so Terraform is
pointed at the right place from the start.

```bash
cd hello-world-eks/scripts
./create-local-cluster.sh                 # kind: 1 control-plane + 2 workers
```

What it does, in order:

1. checks that Docker is **running**, and that `kubectl` and `kind` exist
2. writes a kind config: one control-plane, N workers, each worker carrying the
   label `eks.amazonaws.com/nodegroup=local-node-group`
3. creates the cluster and waits for the nodes to be Ready
4. labels the nodes (again, so it also works on a cluster it did not create)
5. writes `terraform-local/terraform.tfvars` with the context name, the node
   names, and the right service type

Useful flags:

```bash
./create-local-cluster.sh --workers 3            # bigger node group
./create-local-cluster.sh --name mylab           # different cluster name
./create-local-cluster.sh --k8s-version v1.33.1  # pin the Kubernetes version
./create-local-cluster.sh --provider docker-desktop   # do not create anything;
                                                      # just check + label the
                                                      # cluster Docker Desktop runs
./create-local-cluster.sh --help
```

Check the result:

```bash
kubectl get nodes -L eks.amazonaws.com/nodegroup

# NAME                        STATUS   ROLES           NODEGROUP
# desktop-lab-control-plane   Ready    control-plane
# desktop-lab-worker          Ready    <none>          local-node-group
# desktop-lab-worker2         Ready    <none>          local-node-group
```

Delete it when you are done:

```bash
./destroy-local-cluster.sh --name desktop-lab
```

### kind vs Docker Desktop's own Kubernetes

| | `--provider kind` (default) | `--provider docker-desktop` |
|---|---|---|
| Who makes the cluster | this script | you, in Docker Desktop settings |
| Nodes | real workers, as many as you ask for | 1 (kubeadm mode) or several (kind mode) |
| `type: LoadBalancer` | stays `<pending>` unless you install cloud-provider-kind, so the script uses a **NodePort** mapped to `localhost:8080` | works, published on localhost |
| Repeatable / scriptable | yes, fully | no, it is a GUI toggle |
| Cost in RAM | you choose the worker count | fixed by Docker Desktop |

Either is fine. kind is the better teacher because you get real, separate worker
nodes to schedule across.

### If you do not have an EKS cluster either

`scripts/create-eks-cluster.sh` builds a small one with eksctl. **It costs real
money** (control plane ~$0.10/hour plus nodes), so it asks you to type `create`
before doing anything, and it prints the exact `terraform.tfvars` values when it
finishes.

```bash
./create-eks-cluster.sh --dry-run    # print the eksctl config, create nothing
./create-eks-cluster.sh
./create-eks-cluster.sh --delete
```

It names the node group `local-node-group` on purpose, so the same
`node_group_name` value works locally and in AWS.

---

# PART 1 — Sanity check with plain Docker Compose (2 minutes)

Before Kubernetes, prove the app itself works.

```bash
cd hello-world-eks
docker compose up --build
```

Open **http://localhost:8080**. You should see "Hello World from Docker Compose"
and a random hostname — that is the container ID.

```bash
docker compose ps      # STATUS becomes "healthy" after ~15s
docker compose down    # stop and delete
```

Notes on the file: modern Compose needs **no** `version:` line (obsolete), and
the command is `docker compose` with a space, not the old `docker-compose`.
`"8080:3000"` means *your laptop's 8080 → the container's 3000*.

Compose is still the fastest way to iterate on code. It just is not Kubernetes —
no pods, no nodes, no scheduler. That is what Part 2 adds.

---

# PART 2 — Docker Desktop Kubernetes with Terraform (the main event)

One `terraform apply` will: build the image → label your local nodes as a node
group → create a Namespace, Deployment and Service → wait for the pods to be
healthy.

### Step 1 — Point Terraform at the right cluster

If you ran `scripts/create-local-cluster.sh`, this is already done — it wrote
`terraform-local/terraform.tfvars` for you. Skip to Step 2.

Doing it by hand instead:

```bash
cd terraform-local
kubectl config get-contexts        # which cluster?
kubectl get nodes                  # must work BEFORE terraform plan
```

Then create `terraform.tfvars`:

```hcl
kube_context = "desktop"   # whatever context actually works above
kind_mode    = true        # true for any kind-based cluster
node_names   = ["desktop-worker", "desktop-worker2"]   # from kubectl get nodes
service_type = "NodePort"  # plain kind; use "LoadBalancer" on Docker Desktop's own
```

### Step 2 — Apply

```bash
terraform init
terraform plan     # dry run: shows what it would do, changes nothing
terraform apply    # type: yes
```

### Step 3 — Look at what you built

```bash
# The node group! Every worker now wears the EKS-style label.
kubectl get nodes -L eks.amazonaws.com/nodegroup

# NAME                     STATUS   ROLES           NODEGROUP
# desktop-control-plane    Ready    control-plane
# desktop-worker           Ready    <none>          local-node-group
# desktop-worker2          Ready    <none>          local-node-group

# Your pods, and which node each one landed on
kubectl -n hello-world get pods -o wide
```

### Step 4 — Visit the site

Docker Desktop turns a `LoadBalancer` service into something on localhost:

```bash
kubectl -n hello-world get svc hello-world-web
```

Open **http://localhost** (or the EXTERNAL-IP shown). If it is stubborn, the
always-works method is:

```bash
kubectl -n hello-world port-forward svc/hello-world-web 8080:80
# open http://localhost:8080
```

Refresh a few times — the hostname changes between your two pods. That is load
balancing, on your laptop.

### Step 5 — Play with it (this is where it clicks)

```bash
# scale up
terraform apply -var replicas=4
kubectl -n hello-world get pods -o wide     # watch them spread across workers

# delete a pod and watch Kubernetes replace it in seconds
kubectl -n hello-world delete pod -l app=hello-world-web --wait=false
kubectl -n hello-world get pods -w

# prove the nodeSelector is real: give the label a name no node has
terraform apply -var node_group_name=does-not-exist
kubectl -n hello-world get pods                 # Pending
kubectl -n hello-world describe pod <name>      # "0/3 nodes are available: node(s) didn't match node selector"
terraform apply                                  # back to normal
```

### Step 6 — Clean up

```bash
terraform destroy
```

### How the local code works

**`image.tf` — build, and (kind only) load**

```hcl
resource "docker_image" "web" {        # = docker build ./app
  build { context = "../app" }
}

resource "terraform_data" "kind_load" { # = kind load docker-image ...
  count = var.kind_mode ? 1 : 0
  provisioner "local-exec" { command = "kind load docker-image ..." }
}
```

Why the second one: in **kubeadm** mode the cluster shares Docker's image store,
so a freshly built image is instantly usable. In **kind** mode every node is its
own container with its own image store, so the image must be copied in or pods
fail with `ImagePullBackOff`. `terraform_data` is the modern replacement for the
old `null_resource`.

**`main.tf` — inventing a node group**

```hcl
data "kubernetes_nodes_v1" "all" {}       # read the nodes that exist

locals {
  worker_nodes = [...nodes without the control-plane label...]
  target_nodes = length(local.worker_nodes) > 0 ? local.worker_nodes : local.all_nodes
}

resource "kubernetes_labels_v1" "node_group" {
  for_each = toset(local.target_nodes)
  kind     = "Node"
  labels   = { "eks.amazonaws.com/nodegroup" = var.node_group_name }
}
```

In kind mode that labels the workers. In kubeadm mode there is only one node and
it is also the control plane, so the code falls back to labelling that one. Then
the module's `nodeSelector` matches — no special cases needed.

**`data` vs `resource`:** `data` *reads* something that already exists;
`resource` says *"I want this to exist"* and Terraform creates, fixes or deletes
it to match.

---

# PART 3 — Take the Compose file to Kubernetes (Compose Bridge)

Docker Desktop's old "deploy a Compose stack to Kubernetes" feature is gone. The
current supported path is <cite index="14-1">Compose Bridge, which converts a Compose file into Kubernetes manifests plus a Kustomize overlay designed for Docker Desktop with Kubernetes enabled</cite>.

```bash
cd hello-world-eks
docker compose bridge convert -f docker-compose.yml -o compose-k8s/out
ls -R compose-k8s/out          # Namespace, Deployment, Service, ConfigMap, kustomization.yaml
kubectl apply -k compose-k8s/out
```

To pin those pods to the node group, add to the generated `kustomization.yaml`:

```yaml
patches:
  - path: ../nodegroup-patch.yaml
    target:
      kind: Deployment
      name: web
```

(`compose-k8s/nodegroup-patch.yaml` is included and also adds probes and resource
limits.) Then `kubectl apply -k compose-k8s/out` again.

| Path | Pros | Cons |
|---|---|---|
| **Compose Bridge** | official Docker tool, tidy Kustomize output, customizable Go templates | output is a starting point: no probes, limits or nodeSelectors |
| **Kompose** (`kompose convert`) | vendor-neutral, works anywhere, been around for years | same gaps, and it knows nothing about Docker Desktop |
| **Write manifests / Terraform yourself** *(this project)* | full control: probes, limits, security context, node groups | more to learn up front |

**Best practice:** use converters to *learn* or to migrate once, then keep the
real manifests (or Terraform) in Git. Generated files are a draft, not a
deployment strategy.

---

# PART 4 — Deploy to your EXISTING EKS cluster

Nothing here creates a cluster, VPC, subnets or IAM roles. It looks up what you
already have and adds the app on top — using the **same module** as Part 2.

### Step 1 — Confirm access and collect three facts

```bash
aws eks update-kubeconfig --region us-east-1 --name my-existing-eks-cluster
kubectl get nodes                                  # if this works, you are mapped in

# 1. node group name (this is the label your pods will match)
kubectl get nodes -L eks.amazonaws.com/nodegroup

# 2. subnets
aws eks describe-cluster --name my-existing-eks-cluster \
  --query 'cluster.resourcesVpcConfig.subnetIds' --output table

# 3. is the AWS Load Balancer Controller installed?
kubectl get deployment -n kube-system aws-load-balancer-controller
```

Found the controller → `use_lb_controller = true`. "NotFound" → leave it `false`.

### Step 2 — Fill in your values

```bash
cd terraform-eks
cp terraform.tfvars.example terraform.tfvars   # then edit it
```

### Step 3 — Create the image storage (ECR) first

```bash
terraform init
terraform apply -target=aws_ecr_repository.app
terraform output ecr_repository_url
```

`-target` is normally discouraged, but here it solves an honest chicken-and-egg
problem: the repo must exist before you can push, and the image must exist before
pods can start.

### Step 4 — Build and push

```bash
./push-image.sh us-east-1 123456789012.dkr.ecr.us-east-1.amazonaws.com/hello-world-web v1
```

**Apple Silicon Macs, the #1 gotcha:** your Mac builds ARM images and most EKS
nodes are Intel/AMD. The script passes `--platform linux/amd64`. Without it, pods
crash with `exec format error`.

### Step 5 — Deploy and check

```bash
terraform apply
terraform output website_url
kubectl -n hello-world get pods -o wide
```

The first request can take 2–4 minutes while AWS load balancer DNS spreads.

### Step 6 — Clean up (load balancers bill by the hour)

```bash
terraform destroy
```

---

## 4. What actually changes between laptop and EKS

| Thing | Docker Desktop | Amazon EKS |
|---|---|---|
| Deployment + Service definition | `modules/hello-app` | **the same** `modules/hello-app` |
| Node group label | Terraform adds it with `kubernetes_labels` | AWS adds it automatically |
| Where the image lives | your local image store (or loaded into kind) | ECR |
| `image_pull_policy` | `IfNotPresent` (never leaves the laptop) | `IfNotPresent` (pulled once from ECR) |
| How you log in | kubeconfig context | `aws eks get-token` via an `exec` block |
| LoadBalancer | localhost, free, instant | a real AWS NLB, ~$16–20/month, 2–4 min |
| Zone spreading | off (a laptop has no AZs) | on |
| Cost | $0 | control plane + nodes + load balancer |

That first row is the payoff: **the app definition is byte-for-byte identical.**

---

## 5. The module explained, piece by piece

**Node group targeting** — three ways to do it:

| Method | What it does | Pros | Cons |
|---|---|---|---|
| `nodeSelector` *(used here)* | hard match on a label | dead simple | all-or-nothing, no fallback |
| `nodeAffinity` | required **or** preferred rules | flexible ("prefer B, else anywhere") | verbose |
| taints + tolerations | the node repels everything that does not tolerate it | truly reserves nodes | you must change the node group too |

**Probes** — `liveness` fails → the container is **restarted** (it is frozen).
`readiness` fails → traffic is **stopped**, no restart (it is busy or starting).
Skipping them is the classic beginner mistake: users hit pods that are not ready.

**Requests and limits** — `cpu = "50m"` is 50 milli-CPU = 5% of one core.
Requests are reserved for you (the scheduler needs them to place pods sensibly);
limits are the ceiling. Over the memory limit = the pod is killed (`OOMKilled`).

**Security context** — non-root, read-only root filesystem, all Linux
capabilities dropped. Cheap to add on day one, painful to retrofit later.

**Service annotations** on EKS:

| Option | Needs | Pros | Cons |
|---|---|---|---|
| in-tree NLB (`use_lb_controller = false`) | nothing | works on any cluster today | deprecated, targets nodes not pods |
| AWS LB Controller + NLB (`= true`) | controller + IAM role | modern, traffic goes straight to pods | one-time setup |
| ALB Ingress | controller | one ALB shared by many apps, TLS, WAF | more concepts |

If the load balancer never gets an address, 90% of the time the subnets lack
tags: public need `kubernetes.io/role/elb = 1`, private need
`kubernetes.io/role/internal-elb = 1`.

---

## 6. Best practices checklist

**Images**
- Pin the base tag (`node:22-alpine`); never build on `latest`.
- Deploy versioned tags (`v1`, or the git commit SHA), never `:latest` in K8s —
  with `latest` you cannot tell what is running or roll back.
- ECR: `IMMUTABLE` tags, `scan_on_push`, a lifecycle rule to expire old images.
- Non-root user, dropped capabilities, `.dockerignore` so secrets never get baked in.

**Terraform**
- `plan` before every `apply`, and actually read it.
- Never commit `terraform.tfvars` or `*.tfstate` (state can hold secrets).
- Share state in S3 with locking — the commented backend in `versions.tf` uses
  `use_lockfile = true`, the native S3 lock, so no DynamoDB table is needed.
- Put shared shapes in a **module** (like `modules/hello-app`) and pass different
  variables per environment. Copy-paste between folders is how drift starts.
- Use `-var-file=prod.tfvars` for environments, not edited-in-place defaults.

**Kubernetes**
- Always: requests, limits, liveness, readiness.
- 2+ replicas, spread across AZs, plus a `PodDisruptionBudget` in production.
- One namespace per app or team.
- Secrets from AWS Secrets Manager / SSM via External Secrets or the Secrets
  Store CSI driver — not environment variables in Git.

**Local development**
- Compose for fast code loops, Kubernetes locally before you touch the cloud.
- Test node affinity and rolling updates on kind mode — a single-node cluster
  will happily hide bugs that only appear when pods land on different machines.

---

## 7. Troubleshooting

| Symptom | Meaning | Fix |
|---|---|---|
| `ImagePullBackOff` locally | kind node does not have your image | set `kind_mode = true`, or run `kind load docker-image hello-world-web:local --name desktop` |
| `ImagePullBackOff` on EKS | node cannot reach the image | check the URI; node role needs `AmazonEC2ContainerRegistryReadOnly` |
| `exec format error` | ARM image on Intel nodes | rebuild with `--platform linux/amd64` |
| Pod `Pending`, "didn't match node selector" | no node wears the label | `kubectl get nodes -L eks.amazonaws.com/nodegroup` |
| Pod `Pending`, "Insufficient cpu" | node is full | fewer replicas, smaller requests, or more nodes |
| Terraform: `context "docker-desktop" does not exist` | wrong context name | `kubectl config get-contexts`, set `kube_context` |
| `dial tcp 127.0.0.1:<port>: connect: connection refused` | nothing is listening at the API address in your kubeconfig | easiest fix: run `scripts/create-local-cluster.sh`, which builds a cluster and writes matching tfvars. Otherwise see the walkthrough below |
| `Warning: Deprecated Resource ... use kubernetes_namespace_v1` | old un-suffixed resource names | already fixed here — the code uses `kubernetes_namespace_v1`, `kubernetes_deployment_v1`, `kubernetes_service_v1`, `kubernetes_labels_v1`, `kubernetes_nodes_v1` |
| `CrashLoopBackOff` | app keeps dying | `kubectl logs <pod> --previous` |
| EXTERNAL-IP stuck `<pending>` on EKS | AWS is not building the LB | subnet tags, subnet IDs, or missing LB controller |
| `Unauthorized` from the EKS API | your IAM identity is not mapped in | add an EKS access entry (or edit `aws-auth`) |
| Port 8080 already allocated | something else uses it | change the host port |

### "connection refused" on 127.0.0.1 — what it means and how to fix it

Your kubeconfig says the cluster's API server is at something like
`https://127.0.0.1:60234`. "Connection refused" means **nothing is listening on
that port right now**. The cluster is off, or it restarted and moved.

Work through these in order:

```bash
# 1. Is it Terraform, or is everything broken? If this also fails, it is not
#    Terraform's fault - fix the cluster first.
kubectl get nodes

# 2. Which context and which address is Terraform being pointed at?
kubectl config get-contexts
kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}{"\n"}'

# 3. Is anything actually running?
docker ps --filter name=desktop        # kind mode: desktop-control-plane, desktop-worker...
```

The usual causes:

| Cause | Sign | Fix |
|---|---|---|
| Kubernetes is switched off or still starting | Docker Desktop's Kubernetes tab is not green | Settings → Kubernetes → Enable, wait for "running" |
| The cluster was reset or Docker Desktop restarted | port in the kubeconfig no longer matches `docker ps` | re-enable Kubernetes, or `kubectl config use-context <name>` to refresh, then re-run |
| Terraform is aimed at a different context than kubectl | the two commands in step 2 disagree with `kube_context` | set `kube_context` in `terraform.tfvars` to the context that works |
| Multiple contexts, stale entry left behind | an old `kind-*` or `docker-desktop` entry lingers | `kubectl config delete-context <old>` |

**Why it fails during `plan` and not `apply`:** `data "kubernetes_nodes_v1"`
*reads* the cluster, and data sources are read while planning. So a dead cluster
breaks the plan before Terraform creates anything.

If you would rather not have that read at all, skip discovery and name the nodes
yourself in `terraform.tfvars`:

```hcl
node_names = ["desktop-worker", "desktop-worker2"]   # from: kubectl get nodes
```

With that set, the data source is not created (`count = 0`) and Terraform only
talks to the cluster during `apply`.

Commands that answer almost everything:

```bash
kubectl -n hello-world describe pod <name>          # the Events list at the bottom is gold
kubectl -n hello-world logs -l app=hello-world-web -f
kubectl -n hello-world get events --sort-by=.lastTimestamp
kubectl get nodes -o wide -L eks.amazonaws.com/nodegroup
```

---

## 8. Where to go next

1. Switch Docker Desktop to kind mode and watch pods spread over real workers.
2. Add a `HorizontalPodAutoscaler` so replicas follow CPU load.
3. Replace the Service with an ALB Ingress and add HTTPS with ACM.
4. Push images from GitHub Actions using OIDC — no AWS keys stored anywhere.
5. Package the module as a Helm chart, or deploy it with Argo CD (GitOps).

---

## 9. Cheat sheet

```bash
# Part 0 - make a cluster
./scripts/create-local-cluster.sh --workers 2
kubectl get nodes -L eks.amazonaws.com/nodegroup
./scripts/destroy-local-cluster.sh --name desktop-lab

# Part 1 - plain Docker
docker compose up --build && open http://localhost:8080
docker compose down

# Part 2 - Docker Desktop Kubernetes
cd terraform-local && terraform init && terraform apply
kubectl get nodes -L eks.amazonaws.com/nodegroup
kubectl -n hello-world get pods -o wide
terraform apply -var replicas=4
terraform destroy

# Part 3 - Compose -> Kubernetes
docker compose bridge convert -f docker-compose.yml -o compose-k8s/out
kubectl apply -k compose-k8s/out

# Part 4 - EKS
aws eks update-kubeconfig --region <region> --name <cluster>
cd terraform-eks && terraform init
terraform apply -target=aws_ecr_repository.app
./push-image.sh <region> <ecr-url> v1
terraform apply && terraform output website_url
terraform destroy          # IMPORTANT: deletes the load balancer
```
