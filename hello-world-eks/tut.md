# Kubernetes, EKS, and Terraform: A Complete Beginner's Tutorial

**Learn how node groups, nodes, pods, and services really work — by building one on your laptop first, then understanding how the same ideas run on Amazon EKS.**

*Written August 2026. Versions and links checked against official docs as of that date.*

---

## Who this is for

You have never set up Kubernetes before, or you have poked at it and it felt like alphabet soup. You want to understand:

- What EKS actually is and what AWS does for you
- How Docker on your laptop can *pretend* to be EKS so you can practice for free
- Which tool creates which thing (this confuses almost everyone)
- How to add a new node group, a new pod, and a new service — for real

We will build one complete working example first, top to bottom. Then we will slow down and explain every piece. Then we will add two more realistic apps: **Grafana** (a dashboard tool) and **Keycloak** (a login server).

**You need:** a computer with 8 GB of RAM, and about two hours.

---

## Table of contents

1. [Foundations: the ideas behind everything](#part-1-foundations)
2. [The complete worked example (do this first)](#part-2-the-complete-worked-example)
3. [How EKS actually works](#part-3-how-eks-actually-works)
4. [How your laptop simulates EKS](#part-4-how-your-laptop-simulates-eks)
5. [The tool landscape: who creates what](#part-5-the-tool-landscape)
6. [Adding a new node group](#part-6-adding-a-new-node-group)
7. [Adding new pods: Grafana and Keycloak](#part-7-adding-new-pods)
8. [Services: how traffic gets in](#part-8-services)
9. [When things break: a debugging playbook](#part-9-debugging-playbook)
10. [Best practices, pros and cons](#part-10-best-practices)
11. [Official documentation links](#part-11-official-docs)
12. [Glossary](#glossary)

---

# Part 1: Foundations

Skip this if you already know what a container is. But if any word below is fuzzy, read it — everything later depends on these ideas.

## 1.1 The problem: "it works on my machine"

Imagine you write a small website. It works perfectly on your laptop. You send the code to a friend and it explodes. Why?

Because your laptop has things your friend's laptop does not: a specific version of Python, a certain font, a config file you forgot about, an environment variable you set six months ago.

For thirty years this was just how software worked. People wrote long setup documents and hoped.

## 1.2 The fix: containers

A **container** is your app plus *everything it needs to run*, sealed in a box.

Think of it like a school lunch. A messy lunch is "there's food in the kitchen somewhere, go find it." A packed lunch box is "here is the sandwich, the drink, the fruit, the napkin — all together, ready to go." You can hand that box to anyone, anywhere, and they get the exact same lunch.

A container holds:

- Your application code
- The language runtime (Python, Node.js, Java...)
- Libraries your code imports
- System files your code needs

It does **not** hold a whole operating system. That is the trick that makes containers small and fast. Containers borrow the Linux kernel from the machine they run on, the way apartments in a building share the foundation and plumbing but have their own walls and doors.

**Container vs. virtual machine:**

| | Virtual machine | Container |
|---|---|---|
| What it copies | An entire computer, including a full OS | Just your app and its libraries |
| Size | 5–40 GB | 20 MB – 1 GB |
| Start time | 30 seconds to minutes | Under a second |
| Isolation | Very strong (own kernel) | Strong but shared kernel |
| Good analogy | A separate house | An apartment in a building |

## 1.3 Images vs. containers

Two words that people mix up constantly:

- An **image** is the recipe. A frozen, read-only template. `nginx:1.27` is an image.
- A **container** is the running dish. You start a container *from* an image.

One image, many containers. Just like one cookie recipe makes many cookies.

Images live in a **registry** — a library of images. Public examples: Docker Hub, GitHub Container Registry, Quay. AWS's private one is **ECR** (Elastic Container Registry).

Images have **tags**, which are labels like `myapp:v3` or `myapp:local`. A tag is a nickname pointing at a specific build. This matters a lot later — a huge number of "why isn't my new code running" problems are just tag confusion.

## 1.4 Docker

**Docker** is the most popular tool for building and running containers. Three things you will do with it:

```bash
docker build -t myapp:local .    # turn a Dockerfile into an image
docker run myapp:local           # start a container from that image
docker images                    # list images on this machine
```

A **Dockerfile** is the written recipe:

```dockerfile
FROM node:22-alpine        # start from an existing image
WORKDIR /app               # work in this folder
COPY package*.json ./      # copy dependency list in
RUN npm ci --omit=dev      # install dependencies
COPY . .                   # copy the rest of the code
USER 1000:1000             # do NOT run as root (important — see below)
EXPOSE 8080                # document which port the app listens on
CMD ["node", "server.js"]  # what to run when the container starts
```

> **Note the `USER 1000:1000` line.** Writing `USER node` (a name) instead of a number causes a real, common Kubernetes failure. Kubernetes wants to check "is this user root?" *before* starting the container, and at that moment it only has the text `node` — it cannot look up what number that means. It gives up and refuses. Always use a number. We will see this exact error in [Part 9](#part-9-debugging-playbook).

## 1.5 One container is easy. A thousand is not.

Containers solve packaging. They do not solve any of this:

- I want 5 copies of my app running at all times. One crashes at 3 a.m. Who restarts it?
- I have 12 machines. Which one should this container run on?
- My app got popular. How do I go from 5 copies to 50, then back down?
- Copies come and go and get new IP addresses. How does anything find them?
- I want to release a new version without going offline.

You need a **conductor** — something that watches everything and keeps reality matching your wishes.

## 1.6 Kubernetes

**Kubernetes** (usually written **K8s** — "K", eight letters, "s") is that conductor. It is open-source software, originally from Google, now run by the Cloud Native Computing Foundation.

The single most important idea in Kubernetes:

> **You describe what you want. Kubernetes makes it true and keeps it true.**

This is called **declarative** management. You do not say "start a container." You say "there should always be three of these." Kubernetes checks constantly. If there are two, it starts one. If there are four, it stops one. If a machine dies, it rebuilds those copies elsewhere.

The loop is called **reconciliation**:

```
  ┌──────────────────────────────────────────────┐
  │                                              │
  │   Desired state          Actual state        │
  │   "3 web pods"    vs.    "2 web pods"        │
  │        │                      │              │
  │        └──────┬───────────────┘              │
  │               ▼                              │
  │        Difference found                      │
  │               │                              │
  │               ▼                              │
  │        Take action: start 1 pod              │
  │               │                              │
  └───────────────┘  ...and check again forever
```

This loop is why Kubernetes feels magical and also why it feels stubborn. If you manually delete a pod that a Deployment manages, Kubernetes puts it right back. It is not broken. It is doing its job.

## 1.7 The core objects

Here is the whole vocabulary. Read it once now; it will click properly in Part 2 when you build one.

### Cluster
The whole system: all the machines plus the brain that manages them. Think of it as the entire school.

### Node
One machine (physical or virtual) that runs your containers. Think of it as one classroom. A cluster has many nodes.

Every node runs:
- **kubelet** — the agent that talks to the brain and actually starts/stops containers
- **container runtime** — the thing that runs containers (usually `containerd`)
- **kube-proxy** — handles networking rules

### Control plane
The brain. Not where your apps run. It contains:
- **API server** — the front door; everything talks through it
- **etcd** — the database that stores the entire cluster state
- **scheduler** — decides which node each new pod goes on
- **controller manager** — runs the reconciliation loops

### Pod
**The smallest thing Kubernetes runs.** A pod is one or more containers that always live and die together, share a network address, and can share storage.

Usually a pod = one container. Sometimes there is a helper container alongside it (a "sidecar"), like a log shipper.

**Critical fact:** pods are disposable. They are cattle, not pets. They get killed and replaced constantly — during updates, when nodes are drained, when they crash. Their IP addresses change every time. Never write down a pod's IP.

### ReplicaSet
Keeps exactly N copies of a pod running. You almost never create one by hand.

### Deployment
What you actually use for normal apps. It manages ReplicaSets for you and gives you rolling updates: when you change the image, it starts new pods, waits until they are healthy, then removes old ones. No downtime.

```
Deployment  ──manages──▶  ReplicaSet  ──manages──▶  Pods
"I want 3 of v2"           "3 of v2"                 [pod] [pod] [pod]
```

### StatefulSet
Like a Deployment, but for apps that need stable identity and their own storage — databases, message queues. Pods get predictable names (`db-0`, `db-1`) and keep their disks across restarts.

### DaemonSet
Runs exactly one copy of a pod **on every node**. Used for log collectors, monitoring agents, and network plugins.

### Service
**A stable address for a group of pods.** This is the piece that makes pods usable.

Pods come and go with changing IPs. A Service is a permanent name and IP that automatically points at whichever pods are currently healthy. It also load-balances across them.

Think of it as the school's main phone number. Teachers change every year, classrooms get renumbered, but the main number always works and always reaches someone.

Services find their pods using **labels** — little key/value stickers. A Service says "send traffic to anything labeled `app: web`", and any pod wearing that sticker gets traffic.

```
        Service "web"  (10.96.4.7, never changes)
              │
              │  selector: app=web
              ▼
     ┌────────┼────────┐
     ▼        ▼        ▼
  [pod]    [pod]    [pod]      ← these get replaced all the time
 app=web  app=web  app=web        with brand new IPs, nobody cares
```

### Namespace
A folder for organizing objects. `dev`, `staging`, `monitoring`, `keycloak`. Names must be unique inside a namespace but can repeat across namespaces.

**Gotcha that bites everyone:** a pod can only see ConfigMaps and Secrets *in its own namespace*. There is no reaching across.

### ConfigMap and Secret
- **ConfigMap** — settings in plain text (a greeting message, a URL, a feature flag)
- **Secret** — settings that are sensitive (passwords, API keys)

Important honesty: a Kubernetes Secret is only base64-encoded by default, which is *encoding*, not *encryption*. Anyone who can read Secrets in your namespace can read the value. On EKS you should turn on envelope encryption with KMS, and for real secrets use External Secrets Operator pulling from AWS Secrets Manager.

### Labels, selectors, annotations
- **Label** — a sticker used for *selecting* things: `app=web`, `tier=frontend`
- **Selector** — a query over labels: "everything with `app=web`"
- **Annotation** — a sticker used for *information*, not selecting. Often used to pass instructions to other tools, like telling AWS what kind of load balancer to create.

Labels are the connective tissue of Kubernetes. Services find pods by label. Schedulers place pods by node label. Node groups are, as you will see, essentially just a label.

## 1.8 How a request flows, start to finish

Put it together. You type `kubectl apply -f deployment.yaml`:

```
 1. kubectl sends YAML to the API SERVER
 2. API server validates it, writes it to ETCD
 3. DEPLOYMENT CONTROLLER sees a new Deployment, creates a ReplicaSet
 4. REPLICASET CONTROLLER sees it needs 3 pods, creates 3 Pod objects
       (these pods have no node assigned yet — they are "Pending")
 5. SCHEDULER sees 3 unassigned pods. For each, it:
       - filters out nodes that do not fit
         (not enough CPU/memory, wrong labels, taint not tolerated)
       - scores the remaining nodes
       - picks the best, writes "you go on node-2" to etcd
 6. KUBELET on node-2 notices a pod was assigned to it
 7. Kubelet tells CONTAINERD: pull this image, start this container
 8. Kubelet reports back: container is running, probes are passing
 9. Pod is marked READY
10. ENDPOINTS CONTROLLER notices a ready pod matching a Service's
    selector, and adds its IP to the Service's endpoint list
11. KUBE-PROXY on every node updates routing rules
12. Traffic to the Service now reaches the new pod
```

Every arrow in that list is a place something can go wrong, and knowing the order tells you *where* to look. We use this in Part 9.

## 1.9 Infrastructure as Code and Terraform

One more foundation.

You could create all of this by clicking in the AWS console. People do. It is a bad idea for anything you care about, because:

- Nobody remembers what they clicked six months ago
- You cannot review a click in a pull request
- You cannot recreate the environment exactly
- Two people click slightly differently and environments drift apart

**Infrastructure as Code (IaC)** means writing your infrastructure in files, storing them in Git, and having a tool build it.

**Terraform** (by HashiCorp) is the most widely used IaC tool. **OpenTofu** is a fully open-source fork that works nearly identically — every example here works with either; just swap `terraform` for `tofu`.

Terraform's model:

1. You write `.tf` files describing what should exist
2. Terraform records what it built in a **state file**
3. `terraform plan` compares your files to the state and to reality, and shows the difference
4. `terraform apply` makes the changes

**The state file is the most important thing to understand about Terraform.** It is Terraform's memory. It maps "the thing I called `kubernetes_deployment_v1.app`" to "the actual object out there in the world." If state is lost or wrong, Terraform gets confused and may try to create duplicates or destroy things.

Terraform talks to different systems through **providers** — plugins. We use three:

| Provider | Talks to | Creates |
|---|---|---|
| `hashicorp/aws` | The AWS API | VPCs, EKS clusters, node groups, IAM roles |
| `hashicorp/kubernetes` | The Kubernetes API | Deployments, Services, ConfigMaps |
| `kreuzwerker/docker` | Your local Docker | Images, local containers |

> **A note on resource names in the Kubernetes provider.** This provider has two names for everything: an old one like `kubernetes_deployment` and a new one like `kubernetes_deployment_v1`. They do exactly the same thing. The old names are deprecated and produce warnings. **Always use the `_v1` names in new code.** Migrating old code is covered in [Part 9](#94-terraform-problems).

---
# Part 2: The complete worked example

**Goal:** a 3-node Kubernetes cluster on your laptop, with a "node group" just like EKS has, running a small web app that you can open in a browser — all built by Terraform.

Everything here is free and runs offline after setup. Do this whole part before reading further; the later parts will make far more sense once you have watched it work.

## 2.1 Install the tools

You need five things.

| Tool | What it does | Check it works |
|---|---|---|
| Docker | Builds and runs containers | `docker version` |
| kind | Makes a Kubernetes cluster out of Docker containers | `kind version` |
| kubectl | The command-line tool for talking to Kubernetes | `kubectl version --client` |
| Terraform (or OpenTofu) | Builds infrastructure from code | `terraform version` |
| Helm | Package manager for Kubernetes (used in Part 7) | `helm version` |

**macOS:**
```bash
brew install docker kind kubectl terraform helm
```

**Linux:**
```bash
# Docker
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER   # log out and back in after this

# kind
[ $(uname -m) = x86_64 ] && curl -Lo ./kind https://kind.sigs.k8s.io/dl/latest/kind-linux-amd64
chmod +x ./kind && sudo mv ./kind /usr/local/bin/kind

# kubectl
curl -LO "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl && sudo mv kubectl /usr/local/bin/

# Terraform and Helm: follow the official installers
# https://developer.hashicorp.com/terraform/install
# https://helm.sh/docs/intro/install/
```

**Windows:** use WSL2 with Ubuntu, then follow the Linux steps inside it. Docker Desktop with the WSL2 backend works well.

Verify everything:
```bash
docker version && kind version && kubectl version --client && terraform version && helm version
```

## 2.2 Why kind, and why three nodes

**kind** stands for "Kubernetes IN Docker." It runs each Kubernetes node as a Docker container. It is a real, certified Kubernetes cluster — the same code AWS runs — just with containers standing in for EC2 instances.

Alternatives and how they compare:

| Tool | Multi-node? | Speed | Best for |
|---|---|---|---|
| **kind** | **Yes** | Fast | Learning node groups, scheduling, CI |
| minikube | Yes (harder) | Medium | General learning, lots of addons |
| k3d / k3s | Yes | Very fast | Edge, low-resource machines |
| Docker Desktop's built-in K8s | **No — one node only** | Easy | Quick single-app testing |

We use kind specifically **because it can make multiple nodes.** Node groups are about *which node your pod lands on*, and you cannot learn that with only one node. Docker Desktop's built-in Kubernetes gives you a single node, so scheduling has no choices to make.

## 2.3 Create the cluster

Make a project folder:

```bash
mkdir -p ~/k8s-tutorial && cd ~/k8s-tutorial
```

Create `kind-cluster.yaml`:

```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: desktop-lab
nodes:
  # The control plane — the brain. On EKS, AWS runs this for you
  # and you never see it. Here you can see it as a container.
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      # Forwards laptop port 30080 to node port 30080 so a
      # browser can reach a NodePort Service.
      - containerPort: 30080
        hostPort: 30080
        protocol: TCP

  # Two workers — these are where your pods will actually run.
  # On EKS these would be EC2 instances in a managed node group.
  - role: worker
  - role: worker
```

Create it:

```bash
kind create cluster --config kind-cluster.yaml
```

This takes 1–2 minutes. Check it:

```bash
kubectl get nodes
```

Expected:

```
NAME                        STATUS   ROLES           AGE   VERSION
desktop-lab-control-plane   Ready    control-plane   90s   v1.34.0
desktop-lab-worker          Ready    <none>          75s   v1.34.0
desktop-lab-worker2         Ready    <none>          75s   v1.34.0
```

Three nodes. Prove they are really just Docker containers:

```bash
docker ps --format "table {{.Names}}\t{{.Image}}"
```

That is the whole trick. Each "machine" is a container.

## 2.4 Build the app

Create `app/server.js`:

```javascript
const http = require('http');
const os = require('os');

const PORT = process.env.PORT || 8080;
const GREETING = process.env.GREETING || 'Hello';

const server = http.createServer((req, res) => {
  if (req.url === '/healthz') {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    return res.end('ok');
  }

  res.writeHead(200, { 'Content-Type': 'text/html' });
  res.end(`
    <html><body style="font-family: system-ui; padding: 3rem; text-align:center">
      <h1>${GREETING}</h1>
      <p>Served by pod: <strong>${os.hostname()}</strong></p>
      <p>Running on node: <strong>${process.env.NODE_NAME || 'unknown'}</strong></p>
      <p>Node group: <strong>${process.env.NODE_GROUP || 'unknown'}</strong></p>
    </body></html>
  `);
});

server.listen(PORT, () => console.log(`listening on ${PORT}`));
```

Create `app/Dockerfile`:

```dockerfile
FROM node:22-alpine

WORKDIR /app
COPY server.js .

# Run as a NON-ROOT user, specified as a NUMBER.
# Using a name like "node" here breaks Kubernetes' runAsNonRoot check
# because kubelet cannot resolve a name to a UID before starting.
USER 1000:1000

EXPOSE 8080
CMD ["node", "server.js"]
```

Build it:

```bash
docker build -t hello-world-web:local ./app
```

Confirm the user is numeric — this saves you a debugging session later:

```bash
docker run --rm --entrypoint id hello-world-web:local
# want: uid=1000 gid=1000
```

## 2.5 Load the image into kind

**This step trips up almost everyone.**

kind nodes are Docker containers with their **own private image store**. An image sitting on your laptop's Docker is *not* visible inside them. You must copy it in:

```bash
kind load docker-image hello-world-web:local --name desktop-lab
```

Verify it landed:

```bash
docker exec desktop-lab-worker crictl images | grep hello-world-web
```

If you skip this, pods fail with `ErrImageNeverPull` or `ImagePullBackOff`. And **you must re-run it every time you rebuild the image.**

> On real EKS this step does not exist. There, nodes pull images from ECR over the network. `kind load` is the local stand-in for "push to a registry."

## 2.6 The shared module

Here is the key design idea of this whole tutorial: **write your app's Kubernetes objects once, in a module, and use the exact same module locally and on EKS.**

Create `modules/hello-app/variables.tf`:

```hcl
variable "name" {
  description = "Base name for all objects"
  type        = string
  default     = "hello-world-web"
}

variable "namespace" {
  description = "Namespace to deploy into"
  type        = string
  default     = "default"
}

variable "image" {
  description = "Container image including tag"
  type        = string
}

variable "image_pull_policy" {
  description = "IfNotPresent for local images, Always for registry images"
  type        = string
  default     = "IfNotPresent"
}

variable "replicas" {
  description = "How many copies of the pod"
  type        = number
  default     = 2
}

variable "greeting" {
  description = "Message the app displays"
  type        = string
  default     = "Hello from Kubernetes"
}

variable "node_group_name" {
  description = "Value of the eks.amazonaws.com/nodegroup label to schedule onto"
  type        = string
}

variable "service_type" {
  description = "ClusterIP, NodePort, or LoadBalancer"
  type        = string
  default     = "NodePort"
}

variable "node_port" {
  description = "Fixed NodePort (30000-32767). Ignored unless service_type is NodePort"
  type        = number
  default     = 30080
}

variable "enable_zone_spread" {
  description = "Spread pods across availability zones. True on EKS, false on a laptop"
  type        = bool
  default     = true
}
```

Create `modules/hello-app/main.tf`:

```hcl
resource "kubernetes_namespace_v1" "app" {
  count = var.namespace == "default" ? 0 : 1

  metadata {
    name = var.namespace
  }
}

resource "kubernetes_config_map_v1" "app" {
  metadata {
    name      = "${var.name}-config"
    namespace = var.namespace
    labels    = local.labels
  }

  data = {
    GREETING = var.greeting
  }

  depends_on = [kubernetes_namespace_v1.app]
}

locals {
  labels = {
    "app.kubernetes.io/name"       = var.name
    "app.kubernetes.io/managed-by" = "terraform"
  }
}

resource "kubernetes_deployment_v1" "app" {
  metadata {
    name      = var.name
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    replicas = var.replicas

    selector {
      match_labels = local.labels
    }

    template {
      metadata {
        labels = local.labels
      }

      spec {
        # ---- Node group targeting ----------------------------------
        # This ONE line is what "putting a pod in a node group" means.
        # It works identically on EKS and on our labelled kind nodes.
        node_selector = {
          "eks.amazonaws.com/nodegroup" = var.node_group_name
        }

        # ---- Spread pods across failure domains ---------------------
        dynamic "topology_spread_constraint" {
          for_each = var.enable_zone_spread ? [1] : []
          content {
            max_skew           = 1
            topology_key       = "topology.kubernetes.io/zone"
            when_unsatisfiable = "ScheduleAnyway"
            label_selector {
              match_labels = local.labels
            }
          }
        }

        # Always spread across nodes, even on a laptop.
        topology_spread_constraint {
          max_skew           = 1
          topology_key       = "kubernetes.io/hostname"
          when_unsatisfiable = "ScheduleAnyway"
          label_selector {
            match_labels = local.labels
          }
        }

        # ---- Pod-level security --------------------------------------
        security_context {
          run_as_non_root = true
          run_as_user     = 1000
          run_as_group    = 1000
          fs_group        = 1000
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name              = "web"
          image             = var.image
          image_pull_policy = var.image_pull_policy

          port {
            name           = "http"
            container_port = 8080
          }

          env {
            name = "GREETING"
            value_from {
              config_map_key_ref {
                name = kubernetes_config_map_v1.app.metadata[0].name
                key  = "GREETING"
              }
            }
          }

          # Tell the app which node and node group it landed on,
          # so the web page can show it. This is the "Downward API".
          env {
            name = "NODE_NAME"
            value_from {
              field_ref {
                field_path = "spec.nodeName"
              }
            }
          }

          env {
            name  = "NODE_GROUP"
            value = var.node_group_name
          }

          # ---- Resources: REQUIRED for good scheduling ---------------
          # requests = what the scheduler reserves for you
          # limits   = the hard ceiling
          resources {
            requests = {
              cpu    = "50m"
              memory = "64Mi"
            }
            limits = {
              cpu    = "200m"
              memory = "128Mi"
            }
          }

          # ---- Health checks -----------------------------------------
          # liveness:  "is it alive?"    fails -> restart the container
          # readiness: "can it serve?"   fails -> remove from Service
          liveness_probe {
            http_get {
              path = "/healthz"
              port = "http"
            }
            initial_delay_seconds = 5
            period_seconds        = 10
          }

          readiness_probe {
            http_get {
              path = "/healthz"
              port = "http"
            }
            initial_delay_seconds = 2
            period_seconds        = 5
          }

          # ---- Container-level security --------------------------------
          # NOTE: container-level settings OVERRIDE pod-level ones.
          # If you set run_as_non_root here you must set run_as_user here too.
          security_context {
            allow_privilege_escalation = false
            read_only_root_filesystem  = true
            run_as_non_root            = true
            run_as_user                = 1000
            capabilities {
              drop = ["ALL"]
            }
          }
        }
      }
    }
  }

  # Wait for pods to actually become Ready before declaring success.
  # Set to false while debugging so Terraform does not block for 10 minutes.
  wait_for_rollout = true
}

resource "kubernetes_service_v1" "app" {
  metadata {
    name      = var.name
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    # THIS is how the Service finds its pods: by label, not by name.
    selector = local.labels

    type = var.service_type

    port {
      name        = "http"
      port        = 80          # port the Service listens on
      target_port = "http"      # port on the pod (named, not numeric)
      node_port   = var.service_type == "NodePort" ? var.node_port : null
    }
  }
}
```

Create `modules/hello-app/outputs.tf`:

```hcl
output "service_name" {
  description = "Name of the Service"
  value       = kubernetes_service_v1.app.metadata[0].name
}

output "namespace" {
  description = "Namespace the app lives in"
  value       = var.namespace
}

output "cluster_ip" {
  description = "Internal cluster IP of the Service"
  value       = kubernetes_service_v1.app.spec[0].cluster_ip
}
```

## 2.7 The local root module

Now the part that is *only* for your laptop. Create `local/versions.tf`:

```hcl
terraform {
  required_version = ">= 1.9"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}

provider "kubernetes" {
  # kind writes this context into your kubeconfig
  config_path    = "~/.kube/config"
  config_context = "kind-desktop-lab"
}

provider "docker" {}
```

Create `local/variables.tf`:

```hcl
variable "cluster_name" {
  type    = string
  default = "desktop-lab"
}

variable "image_name" {
  type    = string
  default = "hello-world-web:local"
}

variable "node_group_name" {
  description = "The fake node group name we will label nodes with"
  type        = string
  default     = "general"
}

variable "node_names" {
  description = "Explicit node names to label. Empty means auto-discover."
  type        = list(string)
  default     = []
}

variable "replicas" {
  type    = number
  default = 2
}

variable "greeting" {
  type    = string
  default = "Hello from my laptop node group"
}

variable "service_type" {
  type    = string
  default = "NodePort"
}

variable "node_port" {
  type    = number
  default = 30080
}
```

Create `local/main.tf`:

```hcl
# ---------------------------------------------------------------------------
# 1. Build the image
# ---------------------------------------------------------------------------
resource "docker_image" "web" {
  name = var.image_name

  build {
    context = "${path.module}/../app"
  }

  # Rebuild when the source changes
  triggers = {
    dockerfile = filemd5("${path.module}/../app/Dockerfile")
    server     = filemd5("${path.module}/../app/server.js")
  }
}

# ---------------------------------------------------------------------------
# 2. Load the image into the kind nodes' private image stores
# ---------------------------------------------------------------------------
resource "terraform_data" "kind_load" {
  triggers_replace = [docker_image.web.image_id]

  provisioner "local-exec" {
    command = "kind load docker-image ${var.image_name} --name ${var.cluster_name}"
  }

  depends_on = [docker_image.web]
}

# ---------------------------------------------------------------------------
# 3. Make a "node group" on your laptop.
#
# EKS labels its nodes for you. kind does not, so we do it ourselves
# with the SAME label key. After this, the identical nodeSelector works
# in both places - that is the whole point of this exercise.
# ---------------------------------------------------------------------------
data "kubernetes_nodes" "all" {
  count = length(var.node_names) > 0 ? 0 : 1
}

locals {
  discovered_nodes = length(var.node_names) > 0 ? [] : data.kubernetes_nodes.all[0].nodes

  all_nodes = [for n in local.discovered_nodes : n.metadata[0].name]

  # Real worker nodes exist in kind, so prefer those.
  worker_nodes = [
    for n in local.discovered_nodes : n.metadata[0].name
    if lookup(n.metadata[0].labels, "node-role.kubernetes.io/control-plane", null) == null
  ]

  # Priority: names you typed in > workers found > the single node found.
  target_nodes = length(var.node_names) > 0 ? var.node_names : (
    length(local.worker_nodes) > 0 ? local.worker_nodes : local.all_nodes
  )
}

resource "kubernetes_labels" "node_group" {
  for_each = toset(local.target_nodes)

  api_version = "v1"
  kind        = "Node"
  force       = true

  metadata {
    name = each.value
  }

  labels = {
    "eks.amazonaws.com/nodegroup" = var.node_group_name
  }
}

# ---------------------------------------------------------------------------
# 4. Deploy the app using the SHARED module (the same one EKS would use)
# ---------------------------------------------------------------------------
module "hello_app" {
  source = "../modules/hello-app"

  image             = var.image_name
  image_pull_policy = "IfNotPresent" # never try to download from the internet
  replicas          = var.replicas
  greeting          = var.greeting

  node_group_name = var.node_group_name

  service_type       = var.service_type
  node_port          = var.node_port
  enable_zone_spread = false # laptops do not have availability zones

  depends_on = [
    kubernetes_labels.node_group,
    docker_image.web,
    terraform_data.kind_load,
  ]
}

output "url" {
  value = "http://localhost:${var.node_port}"
}
```

> **On `kubernetes_labels`:** this resource does not exist as `kubernetes_labels_v1`, so no deprecation warning here. `force = true` means "take ownership of this label even if something else set it."

## 2.8 Run it

```bash
cd local
terraform init
terraform plan
terraform apply
```

`plan` shows you what will happen before anything changes. Read it. Then `apply` and type `yes`.

Expected tail of the output:

```
Apply complete! Resources: 6 added, 0 changed, 0 destroyed.

Outputs:

url = "http://localhost:30080"
```

## 2.9 Look at what you built

```bash
kubectl get pods -o wide
```

```
NAME                               READY   STATUS    RESTARTS   AGE   NODE
hello-world-web-6d4f8b9c7d-4xk2p   1/1     Running   0          45s   desktop-lab-worker
hello-world-web-6d4f8b9c7d-9zm7q   1/1     Running   0          45s   desktop-lab-worker2
```

Two pods, one on each worker — the topology spread constraint at work.

See the node group label you created:

```bash
kubectl get nodes -L eks.amazonaws.com/nodegroup
```

```
NAME                        STATUS   ROLES           AGE   VERSION   NODEGROUP
desktop-lab-control-plane   Ready    control-plane   12m   v1.34.0
desktop-lab-worker          Ready    <none>          12m   v1.34.0   general
desktop-lab-worker2         Ready    <none>          12m   v1.34.0   general
```

The control plane has no node group. The workers do. **That is exactly what `kubectl get nodes` looks like on a real EKS cluster.**

See the Service and its endpoints:

```bash
kubectl get svc hello-world-web
kubectl get endpointslices -l kubernetes.io/service-name=hello-world-web
```

The endpoint list contains the current pod IPs. Delete a pod and watch the list change while the Service IP stays put:

```bash
kubectl delete pod -l app.kubernetes.io/name=hello-world-web
kubectl get pods -w    # Ctrl-C when done
```

New pods, new IPs, same Service. That is the whole point of a Service.

## 2.10 Open it

```bash
open http://localhost:30080     # macOS
xdg-open http://localhost:30080 # Linux
```

Refresh a few times. The pod name changes as the Service load-balances between your two pods.

## 2.11 Change something

Edit `local/variables.tf` and change the greeting default, then:

```bash
terraform apply
```

Terraform updates the ConfigMap and rolls the Deployment. Watch:

```bash
kubectl rollout status deployment/hello-world-web
```

Scale up:

```bash
terraform apply -var replicas=4
kubectl get pods -o wide
```

Four pods, spread across the two workers.

## 2.12 What you just proved

You built, from nothing:

- A multi-node Kubernetes cluster
- A container image, loaded onto the nodes
- A **node group** — which is nothing more than a label on some nodes
- A Deployment that targets that node group with a `nodeSelector`
- A Service giving it a stable address
- All of it in code, reproducible, in Git

And the module you wrote is **the same module you would use on EKS**. Only the root module — the wrapper — differs.

Do not tear down the cluster yet. Parts 6 and 7 build on it.

---
# Part 3: How EKS actually works

You now have a working mental model. Let's map it onto Amazon's managed service.

## 3.1 The one-sentence version

**EKS is Kubernetes where AWS runs the control plane for you, and you (mostly) run the worker nodes.**

That is genuinely it. EKS runs upstream, certified-conformant Kubernetes. Your YAML works the same. `kubectl` works the same. The difference is who is on the hook when etcd falls over at 2 a.m.

## 3.2 The split: control plane vs. data plane

```
╔═══════════════════════════════════════════════════════════════╗
║  AWS-MANAGED CONTROL PLANE  (AWS's account, you can't SSH in) ║
║                                                               ║
║   ┌─────────────┐  ┌──────┐  ┌───────────┐  ┌──────────────┐  ║
║   │ API server  │  │ etcd │  │ scheduler │  │ controllers  │  ║
║   └─────────────┘  └──────┘  └───────────┘  └──────────────┘  ║
║                                                               ║
║   Spread across 3 Availability Zones automatically.           ║
║   AWS patches it, scales it, backs up etcd, replaces          ║
║   failed instances. You get a 99.95% SLA.                     ║
║   Cost: $0.10/hour  (~$73/month) per cluster                  ║
╚═══════════════════════════════════════════════════════════════╝
                            ▲
                            │  nodes register and poll
                            │
╔═══════════════════════════════════════════════════════════════╗
║  YOUR DATA PLANE  (your AWS account, your VPC, your bill)     ║
║                                                               ║
║   ┌────────────────┐  ┌────────────────┐  ┌────────────────┐  ║
║   │  EC2 instance  │  │  EC2 instance  │  │  EC2 instance  │  ║
║   │  us-east-1a    │  │  us-east-1b    │  │  us-east-1c    │  ║
║   │  kubelet       │  │  kubelet       │  │  kubelet       │  ║
║   │  containerd    │  │  containerd    │  │  containerd    │  ║
║   │  [pod] [pod]   │  │  [pod] [pod]   │  │  [pod]         │  ║
║   └────────────────┘  └────────────────┘  └────────────────┘  ║
║                                                               ║
║   You choose instance types, sizes, counts, AMIs.             ║
║   You pay normal EC2 rates. This is most of your bill.        ║
╚═══════════════════════════════════════════════════════════════╝
```

**What AWS handles:** control plane availability and patching, etcd backups, the API endpoint, control-plane scaling, security patches to control-plane components.

**What you handle:** node capacity and cost, node OS patching (unless using Auto Mode), your workloads, networking design, IAM, secrets, upgrades of your cluster version.

## 3.3 The cost model

This is where beginners get surprised.

| Item | Cost |
|---|---|
| Control plane, supported K8s version | ~$0.10/hour (~$73/month) |
| Control plane, **extended support** version | ~$0.60/hour (~$438/month) |
| Worker nodes | Normal EC2 pricing |
| EKS Auto Mode | EC2 price + ~12% management fee |
| NAT Gateway | ~$32/month each, plus data charges |
| Load Balancer | ~$16–25/month each |
| EBS volumes | ~$0.08/GB/month |

Two traps:

1. **NAT Gateways.** A "highly available" three-AZ setup with one NAT per AZ is ~$100/month before any traffic. For dev, use a single NAT.
2. **Extended support.** EKS gives each Kubernetes version 14 months of standard support, then 12 months of extended support at 6× the control-plane price. Clusters left on an old version get charged automatically. Set a calendar reminder to upgrade.

## 3.4 Node groups: what they actually are

Here is the thing nobody says plainly:

> **In Kubernetes, a "node group" does not exist. It is an AWS concept that shows up inside Kubernetes as nothing but a label.**

Kubernetes knows about nodes. It does not know about groups of nodes. AWS creates a group of EC2 instances, and puts the label `eks.amazonaws.com/nodegroup=<name>` on each one. Your `nodeSelector` matches that label. Done.

That is exactly why the local exercise in Part 2 works. You wrote the same label by hand, and every scheduling behaviour became identical.

**An EKS Managed Node Group is really:**

```
  aws_eks_node_group  (the EKS-level object)
        │
        ├── creates an EC2 Launch Template
        │      (AMI, instance type, disk, user data, security groups)
        │
        ├── creates an EC2 Auto Scaling Group
        │      (min / desired / max instance counts)
        │
        ├── attaches an IAM role to the instances
        │      AmazonEKSWorkerNodePolicy
        │      AmazonEC2ContainerRegistryReadOnly (or PullOnly)
        │      AmazonEKS_CNI_Policy
        │
        └── on each instance, the bootstrap script:
               - joins the node to the cluster
               - applies labels including eks.amazonaws.com/nodegroup
               - applies any taints you configured
```

**Why have more than one node group?** Because different workloads need different machines:

| Node group | Instance type | Why |
|---|---|---|
| `general` | m7i.large | Normal stateless apps |
| `memory` | r7i.xlarge | Databases, caches, Keycloak |
| `gpu` | g5.xlarge | Machine learning |
| `spot` | mixed | Batch jobs that tolerate interruption |
| `arm` | m7g.large | Cheaper, if your images are multi-arch |

Node groups also give you a blast radius. Upgrading one node group at a time is safer than upgrading everything at once.

## 3.5 Taints and tolerations: the other half of scheduling

A `nodeSelector` says "I want to go *there*." It does **not** say "nobody else may go there."

To reserve nodes, you need a **taint** — a "keep out" sign on a node. Pods that lack a matching **toleration** will not be scheduled there.

```
nodeSelector  = the pod's preference   ("I want the GPU nodes")
taint         = the node's rejection   ("only GPU pods allowed")
toleration    = the pod's permission slip ("I'm allowed on GPU nodes")
```

You usually need all three. In Terraform, a tainted node group:

```hcl
eks_managed_node_groups = {
  gpu = {
    instance_types = ["g5.xlarge"]

    taints = {
      gpu = {
        key    = "workload"
        value  = "gpu"
        effect = "NO_SCHEDULE"
      }
    }

    labels = {
      workload = "gpu"
    }
  }
}
```

And the pod that is allowed there:

```hcl
node_selector = {
  "workload" = "gpu"
}

toleration {
  key      = "workload"
  operator = "Equal"
  value    = "gpu"
  effect   = "NoSchedule"
}
```

Taint effects:
- `NoSchedule` — do not place new pods here
- `PreferNoSchedule` — try not to, but allowed if necessary
- `NoExecute` — do not place new pods, and *evict* existing ones

## 3.6 Availability Zones

An **Availability Zone (AZ)** is a physically separate datacenter within an AWS region. `us-east-1` has six. Putting your nodes in multiple AZs means one datacenter burning down does not take you offline.

EKS spreads a managed node group across whichever subnets you give it. Nodes get the label `topology.kubernetes.io/zone=us-east-1a` automatically.

Your pods do **not** automatically spread across zones. You ask for that with a topology spread constraint — the block we wrote in Part 2 and disabled locally, because a laptop has one "zone."

**The gotcha:** EBS volumes are zone-locked. A pod using an EBS volume in `us-east-1a` can only be scheduled in `us-east-1a`. If that zone has no capacity, the pod stays Pending forever. This surprises people running databases.

## 3.7 Networking on EKS

EKS uses the **AWS VPC CNI** plugin by default. Its defining trait:

> **Every pod gets a real VPC IP address.**

Not a fake overlay address — an actual IP in your subnet, reachable from anything in the VPC. This is great for integrating with other AWS services and for security groups. It has one big consequence:

**You can run out of IPs.** Each instance type supports a limited number of network interfaces and IPs per interface. An `m5.large` supports 29 pods. A `/24` subnet holds ~250 addresses, which sounds like plenty until each node eats 30 of them.

Plan subnets generously — `/18` or larger for pod subnets is common. If you are tight on space, enable **prefix delegation**, which assigns /28 blocks to nodes and greatly raises pod density.

## 3.8 IAM and IRSA / Pod Identity

Your pods often need AWS permissions — read from S3, write to DynamoDB, pull a secret.

The bad way: put AWS access keys in a Secret. Do not do this.

The right way is one of:

**IRSA (IAM Roles for Service Accounts)** — the established approach. The cluster gets an OIDC identity provider. You annotate a Kubernetes ServiceAccount with an IAM role ARN. Pods using that ServiceAccount get temporary, automatically rotated credentials scoped to that role.

**EKS Pod Identity** — the newer, simpler approach. No OIDC provider to manage, no trust-policy editing, works across clusters more cleanly. Prefer this for new clusters.

Either way the principle is the same: **short-lived credentials, scoped per workload, no static keys.**

## 3.9 The three ways to get compute on EKS in 2026

This landscape changed significantly in the last two years.

### Option A: Managed Node Groups (the classic)

You define groups of EC2 instances. AWS manages their lifecycle, draining nodes gracefully on updates.

- ✅ Predictable, explicit, easy to reason about
- ✅ Full control over AMIs, instance types, user data
- ✅ Reserved Instances and Savings Plans apply cleanly
- ❌ You size them; over-provisioned nodes waste money
- ❌ Scaling needs Cluster Autoscaler, which is slower (3–4 min) and can only scale groups of one instance type

### Option B: Karpenter (the flexible one)

Karpenter is an open-source autoscaler from AWS, now a CNCF project. Instead of scaling predefined groups, **it looks at pending pods and provisions exactly the instance that fits them**, talking directly to the EC2 Fleet API.

- ✅ Much faster provisioning; skips Auto Scaling Groups entirely
- ✅ Picks the cheapest instance that fits, across many types
- ✅ Excellent Spot handling and bin-packing; consolidates underused nodes
- ❌ You install and operate the controller, NodePools, and EC2NodeClasses
- ❌ More moving parts to understand and upgrade

You configure it with `NodePool` and `EC2NodeClass` custom resources rather than node groups.

### Option C: EKS Auto Mode (the hands-off one)

Generally available since December 2024. AWS runs Karpenter *for you*, plus core add-ons, node patching, and node lifecycle.

- ✅ Almost no node operations; AWS rotates nodes (roughly every 21 days) and patches them
- ✅ Karpenter-quality provisioning with zero controller maintenance
- ✅ Great default for a small team or a greenfield project
- ❌ ~12% management fee on top of EC2 cost
- ❌ Bottlerocket only — **no custom AMIs**
- ❌ No SSH / direct host access, which some compliance regimes require
- ❌ Pricing changes for very large fleets; check with AWS past ~150 Auto Mode nodes

### Option D: Fargate (serverless pods)

No nodes at all. Each pod gets its own micro-VM.

- ✅ Zero node management, strong isolation
- ❌ No DaemonSets, no privileged pods, no GPUs
- ❌ Slower pod starts, more expensive at steady load
- ❌ Fargate Spot is **not** available for EKS (it is an ECS-only feature)

### Which should you pick?

| Situation | Recommendation |
|---|---|
| Learning Kubernetes | Managed node groups — you see every layer |
| Greenfield, small team, want speed | **EKS Auto Mode** |
| Cost-sensitive at scale, have platform engineers | Self-managed Karpenter |
| Need custom AMIs, SSH, or specialised kernels | Managed node groups (Auto Mode blocks these) |
| Strict per-pod isolation, spiky low volume | Fargate |

**This tutorial teaches managed node groups**, because understanding them teaches you what the other options are abstracting away. AWS's own guidance now leans toward Auto Mode for new clusters — but you will understand Auto Mode far better having done it the manual way once.

## 3.10 Kubernetes versions on EKS

As of August 2026, EKS offers up to Kubernetes **1.36**. Notable things to know:

- Standard support: **14 months** per minor version. Extended support: **12 more months** at 6× the price.
- From **1.33 onward, Amazon Linux 2 AMIs are gone.** New node groups default to AL2023. If you are still on AL2, migrating is required, not optional.
- **Ingress NGINX was retired by the upstream Kubernetes project in March 2026.** No more bug fixes or security patches. Existing installs keep working, but if you rely on it, plan a migration to the Gateway API or a third-party ingress controller. None are drop-in replacements.

Always check the official version table before choosing a version for a new cluster.

---

# Part 4: How your laptop simulates EKS

This is the "how does Docker simulate Terraform/EKS" question, answered precisely.

## 4.1 Nothing is being faked in the way you might think

Your kind cluster is not a simulator or an emulator. It is **real Kubernetes** — the same binaries, the same API, certified conformant. What is substituted is only the *substrate*: Docker containers stand in for EC2 instances.

So when people say "Docker simulates EKS," what they really mean is:

> Docker provides the machines. Kubernetes on top is genuine. AWS's *managed* parts — the control plane, the load balancer integration, IAM — are the parts that are missing or approximated.

## 4.2 The mapping, piece by piece

| Concept | On EKS | On your laptop | Faithful? |
|---|---|---|---|
| Control plane | AWS-managed, multi-AZ, invisible | A Docker container you can `docker exec` into | ✅ Same software |
| Worker node | EC2 instance | Docker container | ✅ Same kubelet |
| Node group | ASG + launch template + auto label | **A label you apply yourself** | ✅ Identical from K8s' view |
| Image registry | ECR, pulled over network | `kind load docker-image` | ⚠️ Different mechanism |
| Availability Zone | Real separate datacenters | Nothing — all one host | ❌ Cannot simulate |
| `LoadBalancer` Service | Provisions a real AWS NLB/ALB | Stays `<pending>` forever | ❌ Needs a substitute |
| Pod networking | VPC CNI, real VPC IPs | kindnet overlay | ⚠️ Behaves similarly, different internals |
| Persistent storage | EBS via CSI driver, zone-locked | hostPath / local-path | ⚠️ No zone constraints |
| IAM / IRSA | Real AWS identities | Nothing | ❌ Cannot simulate |
| Autoscaling | Karpenter or Cluster Autoscaler adds EC2 | Nothing adds nodes | ❌ Fixed node count |
| Node cost | Real dollars | Free | 🎉 |

## 4.3 What this means practically

**Things you can genuinely learn and test locally:**
- All Kubernetes objects and their YAML
- Node groups, nodeSelectors, taints, tolerations, affinity
- Scheduling behaviour and topology spread across nodes
- Rolling updates, probes, resource requests and limits
- Terraform module structure and the Kubernetes provider
- Helm charts and Kubernetes Operators
- Debugging skills — the same commands, the same failure modes

**Things you cannot learn locally and must test on real AWS:**
- Whether your IAM roles are correct
- Whether your load balancer annotations produce the ALB you expect
- VPC IP exhaustion, subnet sizing, security group rules
- Cross-zone behaviour and EBS zone-locking
- Autoscaling behaviour under real load
- Actual cost

## 4.4 Making the local environment closer to EKS

Three cheap upgrades:

**1. Fake availability zones.** Label your kind nodes with zone labels so topology spread constraints actually do something:

```bash
kubectl label node desktop-lab-worker  topology.kubernetes.io/zone=us-east-1a
kubectl label node desktop-lab-worker2 topology.kubernetes.io/zone=us-east-1b
```

Now you can set `enable_zone_spread = true` locally and watch it work.

**2. Get `LoadBalancer` Services working.** Install **Cloud Provider KIND**, which watches for `LoadBalancer` Services and assigns them a reachable local IP — filling in the role AWS's cloud controller plays:

```bash
# Run alongside your cluster (see the kind docs for current instructions)
# https://kind.sigs.k8s.io/docs/user/loadbalancer/
```

Alternatively use MetalLB. Either way, `type: LoadBalancer` stops hanging at `<pending>`.

**3. Add an Ingress controller.** The `ingress-ready=true` label in our kind config exists for exactly this. Install an ingress controller and you can test hostname-based routing locally.

## 4.5 The pattern that makes this worth it

Look again at what Part 2 built:

```
modules/
  hello-app/          ← ONE definition of the app. Shared.
      main.tf
      variables.tf
      outputs.tf

local/                ← laptop wrapper
  main.tf               kind + docker + hand-applied labels
                        enable_zone_spread = false

eks/                  ← AWS wrapper (Part 6)
  main.tf               VPC + EKS cluster + managed node groups
                        enable_zone_spread = true
```

The module never knows where it is running. It takes a `node_group_name` and uses it. The wrapper decides whether that node group came from AWS or from a `kubectl label` command.

This is the single most valuable habit in this tutorial: **push environment differences up into thin wrappers, and keep the shared definition environment-agnostic.**

---

# Part 5: The tool landscape

"Which tool creates node groups, nodes, and pods?" is the question that confuses beginners most, because *several tools can create the same thing*, and they overlap.

Here is the clean answer.

## 5.1 The layer diagram

```
╔═══════════════════════════════════════════════════════════════════════╗
║  LAYER 1: CLOUD INFRASTRUCTURE                                        ║
║  VPC, subnets, EKS cluster, node groups, IAM roles                    ║
║                                                                       ║
║  Tools: Terraform / OpenTofu  ·  eksctl  ·  CloudFormation  ·  CDK    ║
║         Pulumi  ·  AWS Console  ·  AWS CLI                            ║
╚═══════════════════════════════════════════════════════════════════════╝
                                  │
                                  │ produces a cluster with nodes
                                  ▼
╔═══════════════════════════════════════════════════════════════════════╗
║  LAYER 2: NODE AUTOSCALING (adds/removes individual nodes)            ║
║                                                                       ║
║  Tools: Cluster Autoscaler  ·  Karpenter  ·  EKS Auto Mode           ║
╚═══════════════════════════════════════════════════════════════════════╝
                                  │
                                  ▼
╔═══════════════════════════════════════════════════════════════════════╗
║  LAYER 3: KUBERNETES OBJECTS (pods, services, configmaps)            ║
║                                                                       ║
║  Tools: kubectl  ·  Helm  ·  Kustomize  ·  Terraform k8s provider    ║
║         Operators  ·  ArgoCD / Flux                                   ║
╚═══════════════════════════════════════════════════════════════════════╝
                                  │
                                  ▼
╔═══════════════════════════════════════════════════════════════════════╗
║  LAYER 4: KUBERNETES ITSELF creates the actual pods                   ║
║  Deployment → ReplicaSet → Pods, placed by the scheduler             ║
╚═══════════════════════════════════════════════════════════════════════╝
```

## 5.2 Who creates what — the definitive table

| Thing | Created by | Notes |
|---|---|---|
| **VPC / subnets** | Terraform, eksctl, CloudFormation | Layer 1 only |
| **EKS cluster** (control plane) | Terraform, eksctl, console, CLI | Layer 1 only |
| **Node group** | Terraform, eksctl, console, CLI | Layer 1 only. **Never kubectl.** |
| **An individual node** | The node group's ASG; or Karpenter; or Auto Mode | You rarely create one directly |
| **The node group *label*** | EKS bootstrap, automatically | You copy it manually only in local labs |
| **Namespace** | kubectl, Terraform, Helm | Layer 3 |
| **Deployment** | kubectl, Helm, Terraform, ArgoCD, Operator | Layer 3 |
| **Pod** | **Kubernetes itself**, from a Deployment | You almost never create a Pod directly |
| **Service** | kubectl, Helm, Terraform, Operator | Layer 3 |
| **Load balancer in AWS** | AWS Load Balancer Controller, triggered by a Service/Ingress | Layer 3 request → Layer 1 result |

**The two rules that clear up most confusion:**

1. **You cannot create a node group with `kubectl`.** A node group is an AWS object. Kubernetes has no idea it exists.
2. **You should not create pods directly.** You create a Deployment; Kubernetes creates the pods. A pod you create by hand has nothing watching it, so when it dies, it stays dead.

## 5.3 Layer 1 tools compared

### Terraform / OpenTofu
The general-purpose IaC tool. Manages AWS, Kubernetes, DNS, databases, and hundreds of other things in one workflow.

- ✅ One tool for your entire stack, not just Kubernetes
- ✅ Huge ecosystem; `terraform-aws-modules/eks` (v21.x as of 2026) is excellent and battle-tested
- ✅ `plan` shows you changes before they happen
- ✅ Explicit dependency graph
- ❌ State file must be stored and locked properly (S3 + DynamoDB, or Terraform Cloud)
- ❌ Verbose compared to eksctl for simple cluster creation
- ❌ Managing *Kubernetes objects* with Terraform is a debated practice (see 5.6)

**Use it when:** you manage more than just the cluster, or you already use Terraform.

### eksctl
AWS's purpose-built CLI for EKS. A cluster in one command.

```bash
eksctl create cluster --name demo --nodes 3 --node-type m7i.large
```

Or declaratively:

```yaml
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig
metadata:
  name: demo
  region: us-east-1
managedNodeGroups:
  - name: general
    instanceType: m7i.large
    desiredCapacity: 3
```

- ✅ Fastest path to a working cluster
- ✅ Sensible defaults; handles IRSA and add-ons well
- ✅ Excellent for learning and for throwaway clusters
- ❌ EKS-only; will not manage your database or DNS
- ❌ Less precise control than Terraform for complex setups
- ❌ Uses CloudFormation underneath, which can be awkward to debug

**Use it when:** you want a cluster fast, or you are learning.

### AWS Console
Clicking in the browser.

- ✅ Great for *looking* at things and understanding the model
- ✅ Fine for a one-off experiment
- ❌ Not reproducible, not reviewable, not versioned
- ❌ Creates drift that confuses your IaC tool later

**Use it when:** exploring or debugging. Never for anything permanent.

### CloudFormation / CDK / Pulumi
- **CloudFormation** — AWS-native, no state file to manage, AWS-only, verbose
- **CDK** — write CloudFormation in TypeScript/Python; nice if your team is developers
- **Pulumi** — like Terraform but in real programming languages

All valid. Terraform has the largest community and the most examples.

## 5.4 Layer 2: node autoscaling compared

| | Cluster Autoscaler | Karpenter | EKS Auto Mode |
|---|---|---|---|
| How it works | Scales existing ASGs | Provisions instances directly via EC2 Fleet | AWS-managed Karpenter |
| Speed | ~3–4 minutes | Much faster | Much faster |
| Instance flexibility | One type per node group | Any type that fits the pod | Any type that fits |
| Bin-packing | Basic | Excellent, with consolidation | Excellent |
| You operate | The controller | The controller, NodePools, EC2NodeClasses | Nothing |
| Cost | Free | Free | ~12% surcharge |
| Custom AMIs | Yes | Yes | **No** |
| Works on | Any cloud | AWS, Azure (GCP not yet) | AWS only |

**In 2026:** Karpenter is the default recommendation for EKS, and Auto Mode is Karpenter without the operational burden. Cluster Autoscaler remains the only production option on GKE.

## 5.5 Layer 3 tools compared

### kubectl
The direct way. Apply a YAML file, get an object.

```bash
kubectl apply -f deployment.yaml
```

- ✅ Universal, always available, essential to know
- ✅ Perfect for inspecting and debugging
- ❌ No templating; copy-paste across environments
- ❌ Nothing tracks what you applied

### Helm
The package manager. A **chart** is a templated bundle of Kubernetes YAML plus a `values.yaml` of settings.

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm install my-grafana grafana/grafana -n monitoring --create-namespace
```

- ✅ Enormous ecosystem — nearly every popular tool ships a chart
- ✅ One command installs 20 objects correctly wired together
- ✅ Versioned releases, easy rollback (`helm rollback`)
- ❌ Go templating inside YAML is genuinely unpleasant to debug
- ❌ Easy to install something you do not understand

**Use it for:** third-party software. Grafana, Prometheus, cert-manager, ingress controllers.

### Kustomize
Built into kubectl (`kubectl apply -k`). Instead of templating, you write plain YAML and layer **patches** on top for each environment.

- ✅ No templating language; it is just YAML
- ✅ Clean base/overlay pattern for dev/staging/prod
- ❌ Smaller ecosystem than Helm
- ❌ Awkward for very dynamic configuration

**Use it for:** your own applications across multiple environments.

### Terraform's Kubernetes provider
What we used in Part 2.

- ✅ Same tool and workflow as your infrastructure
- ✅ Real dependency graph across AWS and Kubernetes
- ✅ `plan` before apply
- ❌ Terraform is not built for Kubernetes' reconciliation model; drift handling is clumsy
- ❌ CRDs create ordering problems (the CRD must exist before Terraform can plan a resource using it)
- ❌ A slow rollout blocks your whole apply

### Operators
An **Operator** is a program running *inside* your cluster that manages a complex application, encoding the operational knowledge a human expert would have. You give it a Custom Resource; it does the rest.

```yaml
apiVersion: k8s.keycloak.org/v2alpha1
kind: Keycloak
metadata:
  name: my-keycloak
spec:
  instances: 2
```

That short file causes the Keycloak Operator to create a StatefulSet, Services, Secrets, and to handle upgrades and rolling restarts correctly.

- ✅ Handles genuinely hard operational tasks (database failover, backups, cluster rebalancing)
- ✅ Continuously reconciles — self-healing
- ❌ Another component to install and keep patched
- ❌ Debugging means reading the operator's logs, not just yours

**Use it for:** stateful, operationally complex software. Databases, Keycloak, Prometheus, Elasticsearch.

### GitOps: ArgoCD and Flux
A controller in the cluster watches a Git repository and continuously makes the cluster match it. Nobody runs `kubectl apply`; you merge a pull request.

- ✅ Git is the single source of truth; full audit trail
- ✅ Automatically corrects drift
- ✅ No CI system needs cluster credentials
- ❌ Another system to run
- ❌ Overkill for one small cluster

**Use it for:** teams, multiple clusters, production discipline.

## 5.6 The recommended combination

There is a genuine debate about whether Terraform should manage Kubernetes *objects* at all. Here is the split most experienced teams land on:

```
Terraform            →  AWS infrastructure
                        VPC, EKS cluster, node groups, IAM, RDS, S3
                        Also: cluster-critical add-ons that must exist
                        before anything else (CNI, CoreDNS, EBS CSI,
                        AWS Load Balancer Controller)

Helm                 →  Third-party applications
                        Grafana, Prometheus, cert-manager, operators

Kustomize or Helm    →  Your own applications
   via ArgoCD/Flux

Operators            →  Stateful, complex software
                        Keycloak, PostgreSQL, Prometheus
```

**Why not Terraform for everything?** Because Terraform and Kubernetes have different philosophies. Terraform takes a snapshot of desired state and applies deltas on command. Kubernetes reconciles continuously. When another controller legitimately modifies an object — an autoscaler changing replica counts, a webhook injecting a sidecar — Terraform sees "drift" and wants to undo it.

**Why use Terraform for Kubernetes objects anyway, as we did in Part 2?** Because for *learning*, seeing one dependency graph from VPC to pod is enormously clarifying. And for small setups it genuinely works fine. Just know the tradeoff before scaling it up.

---
# Part 6: Adding a new node group

The most common real task. We do it locally first, then on EKS.

## 6.1 The mental checklist

Adding a node group is always the same five questions:

1. **What machines?** Instance type, size, disk, AMI
2. **How many?** Minimum, desired, maximum
3. **What labels?** So pods can select it
4. **Any taints?** So *only* certain pods land there
5. **Which pods go there?** Update their `nodeSelector` (and `toleration` if tainted)

## 6.2 Locally: add a second node group

Right now both your kind workers are in the `general` group. Let's create a `memory` group for heavier apps.

Add a node to the cluster. kind cannot add nodes to a running cluster, so recreate it with three workers — update `kind-cluster.yaml`:

```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: desktop-lab
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      - containerPort: 30080
        hostPort: 30080
        protocol: TCP
      - containerPort: 30300
        hostPort: 30300
        protocol: TCP
      - containerPort: 30808
        hostPort: 30808
        protocol: TCP
  - role: worker
  - role: worker
  - role: worker      # <-- new, will become our "memory" group
```

```bash
kind delete cluster --name desktop-lab
kind create cluster --config kind-cluster.yaml
```

Now change the Terraform so different nodes get different group labels. Replace the labelling section of `local/main.tf`:

```hcl
variable "node_groups" {
  description = "Map of node group name -> list of node names"
  type        = map(list(string))
  default = {
    general = ["desktop-lab-worker", "desktop-lab-worker2"]
    memory  = ["desktop-lab-worker3"]
  }
}

locals {
  # Flatten {group => [nodes]} into {node => group}
  node_to_group = merge([
    for group, nodes in var.node_groups : {
      for node in nodes : node => group
    }
  ]...)
}

resource "kubernetes_labels" "node_group" {
  for_each = local.node_to_group

  api_version = "v1"
  kind        = "Node"
  force       = true

  metadata {
    name = each.key
  }

  labels = {
    "eks.amazonaws.com/nodegroup" = each.value
  }
}
```

> The `...` after the `merge([...])` list is Terraform's spread operator. It turns a list of maps into separate arguments for `merge`.

Apply and check:

```bash
terraform apply
kubectl get nodes -L eks.amazonaws.com/nodegroup
```

```
NAME                        STATUS   ROLES           NODEGROUP
desktop-lab-control-plane   Ready    control-plane
desktop-lab-worker          Ready    <none>          general
desktop-lab-worker2         Ready    <none>          general
desktop-lab-worker3         Ready    <none>          memory
```

Two node groups on a laptop. Now anything with `nodeSelector: eks.amazonaws.com/nodegroup=memory` lands on worker3 only.

Test it — deploy a second copy of the app into the memory group:

```hcl
module "hello_app_memory" {
  source = "../modules/hello-app"

  name            = "hello-world-memory"
  image           = var.image_name
  replicas        = 1
  greeting        = "I am on the memory node group"
  node_group_name = "memory"
  service_type    = "ClusterIP"

  enable_zone_spread = false

  depends_on = [kubernetes_labels.node_group, terraform_data.kind_load]
}
```

```bash
terraform apply
kubectl get pods -o wide
```

The new pod is on `desktop-lab-worker3`. Every other pod stays where it was.

## 6.3 Reserve the node group with a taint

Right now `memory` nodes accept any pod that asks. To make them *exclusive*:

```bash
kubectl taint node desktop-lab-worker3 workload=memory:NoSchedule
```

Now pods without a matching toleration cannot go there. Add tolerations to the module — in `variables.tf`:

```hcl
variable "tolerations" {
  description = "Taints this pod is allowed to tolerate"
  type = list(object({
    key      = string
    operator = optional(string, "Equal")
    value    = optional(string)
    effect   = string
  }))
  default = []
}
```

In `main.tf`, inside the pod `spec` block:

```hcl
dynamic "toleration" {
  for_each = var.tolerations
  content {
    key      = toleration.value.key
    operator = toleration.value.operator
    value    = toleration.value.value
    effect   = toleration.value.effect
  }
}
```

And pass it:

```hcl
module "hello_app_memory" {
  # ...
  node_group_name = "memory"

  tolerations = [{
    key    = "workload"
    value  = "memory"
    effect = "NoSchedule"
  }]
}
```

Confirm the reservation works: remove the toleration from the `general` app and try to force it onto the memory group. It will sit `Pending` with an event reading `node(s) had untolerated taint {workload: memory}`. That is the guard doing its job.

## 6.4 On EKS: the full cluster

Here is a complete, realistic EKS root module. This is the `eks/` sibling to your `local/` folder.

`eks/versions.tf`:

```hcl
terraform {
  required_version = ">= 1.9"

  required_providers {
    aws        = { source = "hashicorp/aws",        version = "~> 6.0" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 3.0" }
  }

  # Store state remotely. NEVER commit terraform.tfstate to Git.
  backend "s3" {
    bucket       = "my-terraform-state-bucket"
    key          = "eks/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true   # S3-native locking; DynamoDB no longer required
  }
}

provider "aws" {
  region = var.region
}

# Configure the Kubernetes provider using the cluster we are creating.
provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name]
  }
}
```

`eks/main.tf`:

```hcl
locals {
  name   = "tutorial-cluster"
  region = var.region

  tags = {
    Environment = "tutorial"
    ManagedBy   = "terraform"
  }
}

data "aws_availability_zones" "available" {
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "${local.name}-vpc"
  cidr = "10.0.0.0/16"

  azs = slice(data.aws_availability_zones.available.names, 0, 3)

  # Generous subnets. Remember: with the VPC CNI, every POD gets a
  # real VPC IP. A /24 runs out faster than you expect.
  private_subnets = ["10.0.0.0/19",   "10.0.32.0/19",  "10.0.64.0/19"]
  public_subnets  = ["10.0.96.0/24",  "10.0.97.0/24",  "10.0.98.0/24"]

  enable_nat_gateway = true
  single_nat_gateway = true   # ~$32/mo instead of ~$96. Dev only.
  enable_dns_hostnames = true

  # These tags let the AWS Load Balancer Controller discover subnets.
  public_subnet_tags  = { "kubernetes.io/role/elb"          = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }

  tags = local.tags
}

# ---------------------------------------------------------------------------
# Cluster + node groups
# ---------------------------------------------------------------------------
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = local.name
  kubernetes_version = "1.34"

  # Public endpoint is convenient for a tutorial.
  # In production: set this false and reach the API through a VPN,
  # a bastion, or restrict it with endpoint_public_access_cidrs.
  endpoint_public_access = true

  # Give the identity running Terraform admin rights on the cluster,
  # otherwise you will create a cluster you cannot talk to.
  enable_cluster_creator_admin_permissions = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Core add-ons managed by AWS
  addons = {
    coredns                = {}
    eks-pod-identity-agent = {}
    kube-proxy             = {}
    vpc-cni                = {}
    aws-ebs-csi-driver     = {}
  }

  # Defaults inherited by every node group below
  eks_managed_node_group_defaults = {
    ami_type       = "AL2023_x86_64_STANDARD"
    disk_size      = 50

    # Spread across all private subnets = across all three AZs
    subnet_ids = module.vpc.private_subnets
  }

  eks_managed_node_groups = {

    # ---- General purpose: normal stateless apps --------------------
    general = {
      instance_types = ["m7i.large"]

      min_size     = 2
      desired_size = 3
      max_size     = 6

      labels = {
        workload = "general"
      }
    }

    # ---- Memory optimised: Keycloak, caches, databases -------------
    memory = {
      instance_types = ["r7i.large"]

      min_size     = 1
      desired_size = 2
      max_size     = 4

      labels = {
        workload = "memory"
      }

      # Reserve these nodes. Only pods with a matching toleration
      # may be scheduled here.
      taints = {
        dedicated = {
          key    = "workload"
          value  = "memory"
          effect = "NO_SCHEDULE"
        }
      }
    }

    # ---- Spot: cheap, interruptible, for batch work ----------------
    spot = {
      # List several types so Spot can find capacity somewhere.
      instance_types = ["m7i.large", "m6i.large", "m5.large"]
      capacity_type  = "SPOT"

      min_size     = 0
      desired_size = 2
      max_size     = 10

      labels = {
        workload = "batch"
      }

      taints = {
        spot = {
          key    = "spot"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      }
    }
  }

  tags = local.tags
}

# ---------------------------------------------------------------------------
# The app - SAME module as local, different wrapper
# ---------------------------------------------------------------------------
module "hello_app" {
  source = "../modules/hello-app"

  # On EKS the image comes from a registry, so pull policy changes.
  image             = "${var.ecr_repository_url}:v1"
  image_pull_policy = "Always"

  replicas = 3
  greeting = "Hello from EKS"

  # Note: EKS names node groups "<name>-<random>", so read it from
  # the module output rather than hardcoding "general".
  node_group_name = module.eks.eks_managed_node_groups["general"].node_group_id

  service_type       = "LoadBalancer"
  enable_zone_spread = true    # real AZs exist here

  depends_on = [module.eks]
}
```

**The only differences from local:** image source, pull policy, service type, zone spread, and where the node group name comes from. The module itself is byte-for-byte identical.

### Adding another node group on EKS

Add a block. That is all:

```hcl
gpu = {
  instance_types = ["g5.xlarge"]
  ami_type       = "AL2023_x86_64_NVIDIA"

  min_size     = 0        # scale to zero when idle - GPUs are expensive
  desired_size = 0
  max_size     = 4

  labels = { workload = "gpu" }

  taints = {
    gpu = {
      key    = "nvidia.com/gpu"
      value  = "true"
      effect = "NO_SCHEDULE"
    }
  }
}
```

```bash
terraform plan   # read it carefully
terraform apply
```

Three to five minutes later, `kubectl get nodes -L eks.amazonaws.com/nodegroup` shows the new group.

### Warning: what forces node replacement

Changing these **replaces every node in the group**, rolling:

- `instance_types`
- `ami_type` or AMI version
- `disk_size`
- Anything in the launch template

Changing these does **not**:

- `min_size` / `desired_size` / `max_size`
- `labels` and `taints` (applied to new and existing nodes)

Managed node groups drain nodes gracefully, but **only if you have PodDisruptionBudgets**. Without them, all replicas of an app can be evicted at once. Always define a PDB for anything that matters:

```hcl
resource "kubernetes_pod_disruption_budget_v1" "app" {
  metadata {
    name      = "hello-world-web"
    namespace = "default"
  }
  spec {
    min_available = 1
    selector {
      match_labels = {
        "app.kubernetes.io/name" = "hello-world-web"
      }
    }
  }
}
```

---

# Part 7: Adding new pods

Three examples, each teaching a different installation method.

| App | Method | Teaches |
|---|---|---|
| Simple web (Part 2) | Terraform | Writing objects by hand |
| **Grafana** | **Helm** | Installing third-party software |
| **Keycloak** | **Operator** | Managing complex stateful apps |

## 7.1 Grafana via Helm

**Grafana** displays dashboards and graphs. It is a normal stateless-ish web app — a good first Helm install.

### The direct way

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

helm install grafana grafana/grafana \
  --namespace monitoring \
  --create-namespace \
  --set service.type=NodePort \
  --set service.nodePort=30300 \
  --set persistence.enabled=false
```

Get the generated admin password:

```bash
kubectl get secret -n monitoring grafana \
  -o jsonpath="{.data.admin-password}" | base64 --decode ; echo
```

Open `http://localhost:30300` and log in as `admin`.

### Inspect what Helm made

```bash
helm list -n monitoring
kubectl get all -n monitoring
```

One command produced a Deployment, a Service, a ConfigMap, a Secret, a ServiceAccount, and RBAC objects — all correctly wired. That is the value of Helm.

### The better way: a values file

Command-line `--set` flags do not belong in a repository. Create `grafana-values.yaml`:

```yaml
# Which node group to run on
nodeSelector:
  eks.amazonaws.com/nodegroup: general

replicas: 1

service:
  type: NodePort
  nodePort: 30300

persistence:
  enabled: false        # true + a storageClassName in production

# Always set these. Without requests, the scheduler is guessing.
resources:
  requests:
    cpu: 100m
    memory: 128Mi
  limits:
    cpu: 500m
    memory: 512Mi

securityContext:
  runAsNonRoot: true
  runAsUser: 472        # Grafana's UID - numeric, as always
  fsGroup: 472

# Set a real password from a pre-created Secret in production
adminUser: admin

# Pre-load a datasource so Grafana is useful immediately
datasources:
  datasources.yaml:
    apiVersion: 1
    datasources:
      - name: Prometheus
        type: prometheus
        url: http://prometheus-server.monitoring.svc.cluster.local
        access: proxy
        isDefault: true
```

```bash
helm upgrade --install grafana grafana/grafana \
  -n monitoring --create-namespace \
  -f grafana-values.yaml \
  --version 10.1.0
```

**Pin the chart version.** An unpinned `helm upgrade` six months from now installs something different than it does today.

### Helm through Terraform

If you want Helm releases in your Terraform graph:

```hcl
terraform {
  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
  }
}

provider "helm" {
  kubernetes = {
    config_path    = "~/.kube/config"
    config_context = "kind-desktop-lab"
  }
}

resource "helm_release" "grafana" {
  name       = "grafana"
  repository = "https://grafana.github.io/helm-charts"
  chart      = "grafana"
  version    = "10.1.0"

  namespace        = "monitoring"
  create_namespace = true

  values = [file("${path.module}/grafana-values.yaml")]
}
```

- ✅ One tool, one plan, one dependency graph
- ❌ `terraform plan` cannot show you what changes *inside* the chart
- ❌ Chart failures produce Helm errors wrapped in Terraform errors

### Production monitoring: use the bundle instead

For real monitoring, do not install Grafana alone. Install **kube-prometheus-stack**, which bundles Prometheus, Grafana, Alertmanager, node-exporter, kube-state-metrics, and the Prometheus Operator, with dashboards pre-wired:

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace
```

## 7.2 Keycloak via Operator

**Keycloak** handles logins, single sign-on, and user management. It is *stateful* — it needs a database, and upgrades require care. This is exactly the situation Operators exist for.

Keycloak 26.7 is current as of August 2026.

### Step 1: a database

Keycloak needs PostgreSQL. For a lab, a single instance is fine. **Do not do this in production** — use RDS, Aurora, or the CloudNativePG operator.

Save as `postgres.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: keycloak
---
apiVersion: v1
kind: Secret
metadata:
  name: keycloak-db-secret
  namespace: keycloak
type: Opaque
stringData:
  username: keycloak
  password: change-me-in-production
---
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: postgres
  namespace: keycloak
spec:
  serviceName: postgres
  replicas: 1
  selector:
    matchLabels:
      app: postgres
  template:
    metadata:
      labels:
        app: postgres
    spec:
      nodeSelector:
        eks.amazonaws.com/nodegroup: memory
      containers:
        - name: postgres
          image: postgres:17-alpine
          env:
            - name: POSTGRES_DB
              value: keycloak
            - name: POSTGRES_USER
              valueFrom:
                secretKeyRef: { name: keycloak-db-secret, key: username }
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef: { name: keycloak-db-secret, key: password }
            - name: PGDATA
              value: /var/lib/postgresql/data/pgdata
          ports:
            - containerPort: 5432
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
          resources:
            requests: { cpu: 100m, memory: 256Mi }
            limits:   { cpu: 500m, memory: 512Mi }
      volumes:
        - name: data
          emptyDir: {}       # LAB ONLY - data is lost on restart
---
apiVersion: v1
kind: Service
metadata:
  name: postgres
  namespace: keycloak
spec:
  selector:
    app: postgres
  ports:
    - port: 5432
```

If you tainted `worker3` in Part 6.3, add a toleration to the pod spec:

```yaml
      tolerations:
        - key: workload
          operator: Equal
          value: memory
          effect: NoSchedule
```

```bash
kubectl apply -f postgres.yaml
kubectl get pods -n keycloak -w
```

### Step 2: install the Keycloak Operator

Two CRDs, then the operator itself:

```bash
VERSION=26.7.2

kubectl apply -n keycloak -f \
  https://raw.githubusercontent.com/keycloak/keycloak-k8s-resources/$VERSION/kubernetes/keycloaks.k8s.keycloak.org-v1.yml

kubectl apply -n keycloak -f \
  https://raw.githubusercontent.com/keycloak/keycloak-k8s-resources/$VERSION/kubernetes/keycloakrealmimports.k8s.keycloak.org-v1.yml

kubectl apply -n keycloak -f \
  https://raw.githubusercontent.com/keycloak/keycloak-k8s-resources/$VERSION/kubernetes/kubernetes.yml
```

```bash
kubectl get pods -n keycloak
# keycloak-operator-... should reach Running
```

A **CRD (Custom Resource Definition)** teaches your cluster a new object type. After applying these, `kind: Keycloak` is as real to your cluster as `kind: Deployment`.

> There is also a cluster-wide install mode (`kubernetes/cluster-wide`) if you want one operator watching all namespaces. As of Keycloak 26.7 that mode is in preview.

### Step 3: a TLS certificate

Keycloak wants HTTPS. For a lab, self-signed:

```bash
openssl req -subj '/CN=keycloak.local/O=Tutorial/C=US' -newkey rsa:2048 -nodes \
  -keyout key.pem -x509 -days 365 -out certificate.pem

kubectl create secret tls keycloak-tls \
  --cert certificate.pem --key key.pem -n keycloak
```

In production use **cert-manager** with Let's Encrypt, or an ACM certificate on an ALB.

### Step 4: ask for a Keycloak

This is the payoff. Save as `keycloak.yaml`:

```yaml
apiVersion: k8s.keycloak.org/v2alpha1
kind: Keycloak
metadata:
  name: keycloak
  namespace: keycloak
spec:
  instances: 1

  db:
    vendor: postgres
    host: postgres
    database: keycloak
    usernameSecret:
      name: keycloak-db-secret
      key: username
    passwordSecret:
      name: keycloak-db-secret
      key: password

  http:
    tlsSecret: keycloak-tls

  hostname:
    hostname: https://keycloak.local

  # Which node group to run on
  scheduling:
    nodeSelector:
      eks.amazonaws.com/nodegroup: memory
    tolerations:
      - key: workload
        operator: Equal
        value: memory
        effect: NoSchedule

  resources:
    requests:
      cpu: "500m"
      memory: "1Gi"
    limits:
      cpu: "2"
      memory: "2Gi"
```

```bash
kubectl apply -f keycloak.yaml
kubectl get keycloak -n keycloak -w
```

Watch what the operator does on your behalf:

```bash
kubectl get statefulset,svc,secret -n keycloak
```

You wrote 30 lines. The operator created a StatefulSet with correct probes and JVM settings, a headless Service for clustering, a regular Service, and an admin Secret.

Get the admin password:

```bash
kubectl get secret keycloak-initial-admin -n keycloak \
  -o jsonpath='{.data.password}' | base64 --decode ; echo
```

Reach it:

```bash
kubectl port-forward -n keycloak svc/keycloak-service 8443:8443
# then open https://localhost:8443 (accept the self-signed warning)
```

### Step 5: scale it

```bash
kubectl patch keycloak keycloak -n keycloak --type merge -p '{"spec":{"instances":3}}'
```

The operator scales the StatefulSet and configures Infinispan clustering between the instances. Doing that correctly by hand is genuinely hard. **That is what an operator is for.**

### Why an Operator here but Helm for Grafana?

| | Grafana | Keycloak |
|---|---|---|
| State | Mostly stateless | Database-backed, clustered |
| Upgrades | Replace pods | Database schema migrations |
| Scaling | Add replicas | Requires cache clustering |
| Failure | Restart | Careful sequencing |
| Right tool | **Helm** | **Operator** |

Rule of thumb: **Helm for things that just need installing. Operators for things that need operating.**

---

# Part 8: Services

Making pods reachable is a separate concern from running them. Here are all the options.

## 8.1 ClusterIP (the default)

A stable internal IP. Reachable **only from inside the cluster**.

```hcl
spec {
  type     = "ClusterIP"
  selector = { "app.kubernetes.io/name" = "hello-world-web" }
  port {
    port        = 80
    target_port = "http"
  }
}
```

Other pods reach it by DNS:

```
http://hello-world-web.default.svc.cluster.local
      └─ service ─┘ └─ns─┘

# Same namespace? Just: http://hello-world-web
```

**Use for:** everything internal. Databases, backends, APIs consumed by other pods. This should be your default.

## 8.2 NodePort

Opens the same port on **every node**, in the range 30000–32767.

```hcl
type      = "NodePort"
node_port = 30080
```

- ✅ Works without a cloud provider — hence perfect for kind
- ✅ Simple
- ❌ Ugly high-numbered ports
- ❌ You must know a node's IP
- ❌ No TLS termination, no path routing

**Use for:** local development. Rarely production.

## 8.3 LoadBalancer

Asks the cloud provider for a real load balancer.

```hcl
type = "LoadBalancer"
```

On EKS with the AWS Load Balancer Controller installed, this creates a **Network Load Balancer**:

```hcl
metadata {
  annotations = {
    "service.beta.kubernetes.io/aws-load-balancer-type"            = "external"
    "service.beta.kubernetes.io/aws-load-balancer-nlb-target-type" = "ip"
    "service.beta.kubernetes.io/aws-load-balancer-scheme"          = "internet-facing"
  }
}
```

- ✅ Real, production-grade entry point
- ❌ **One load balancer per Service** — 20 services means 20 load balancers and a painful bill
- ❌ Layer 4 only; no hostname or path routing

On kind this stays `<pending>` forever unless you install Cloud Provider KIND or MetalLB (see 4.4).

## 8.4 Ingress

The solution to "one load balancer per service." **One** load balancer, routing by hostname and path to many services.

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: apps
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/group.name: shared   # share ONE ALB
spec:
  ingressClassName: alb
  rules:
    - host: app.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: hello-world-web
                port: { number: 80 }
    - host: grafana.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: grafana
                port: { number: 80 }
```

The `group.name` annotation is the money-saver: multiple Ingress resources share a single ALB.

An Ingress does nothing on its own — it needs an **ingress controller** watching for it. On EKS, that is the AWS Load Balancer Controller.

> **Important 2026 update:** the upstream Kubernetes project **retired Ingress NGINX in March 2026**. No further releases, bug fixes, or security patches. Existing deployments keep running, but staying on it leaves you exposed. If you use it, plan a migration — to the Gateway API or a maintained third-party controller. Nothing is a straight drop-in replacement, so budget engineering time.

## 8.5 Gateway API

The intended successor to Ingress. Ingress crammed everything into annotations, which became vendor-specific chaos. Gateway API replaces it with proper typed resources and a clean split of responsibilities:

- **GatewayClass** — the infrastructure type (platform team)
- **Gateway** — an actual listener (platform team)
- **HTTPRoute** — routing rules (application team)

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: hello-route
spec:
  parentRefs:
    - name: my-gateway
  hostnames:
    - "app.example.com"
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /
      backendRefs:
        - name: hello-world-web
          port: 80
```

- ✅ Portable across implementations, no annotation soup
- ✅ Native traffic splitting, header matching, cross-namespace routing
- ✅ Clean RBAC boundary between platform and app teams
- ❌ Smaller ecosystem than Ingress today
- ❌ More concepts to learn

**Given the Ingress NGINX retirement, Gateway API is the direction to move for new work.**

## 8.6 Choosing

| Need | Use |
|---|---|
| Pod-to-pod inside the cluster | ClusterIP |
| Quick local browser access | NodePort |
| One TCP/UDP service exposed externally | LoadBalancer |
| Many HTTP services behind one entry point | Ingress or Gateway API |
| New project, modern setup | **Gateway API** |

## 8.7 Headless Services

One special case worth knowing. Set `clusterIP: None` and you get **no** load balancing — DNS returns the individual pod IPs instead.

```hcl
spec {
  cluster_ip = "None"
  selector   = { app = "postgres" }
}
```

Used by StatefulSets so each pod is individually addressable: `postgres-0.postgres.keycloak.svc.cluster.local`. Databases and clustered software need this.

---
# Part 9: Debugging playbook

Everything in this section is a real failure you will hit. Learn the *method*, not just the fixes.

## 9.1 The method

Remember the request flow from 1.8. When something is broken, find the step it stopped at.

```
Pod exists?            → kubectl get pods
Scheduled to a node?   → STATUS Pending means NO
Image pulled?          → ImagePullBackOff / ErrImageNeverPull means NO
Container configured?  → CreateContainerConfigError means NO
Container started?     → CrashLoopBackOff means it started and died
Container ready?       → 0/1 Running means probes are failing
Reachable?             → check Service endpoints
```

Four commands answer almost everything:

```bash
kubectl get pods -o wide                        # where are things, what state
kubectl describe pod <name>                     # WHY - read the Events at the bottom
kubectl logs <name>                             # what the app itself said
kubectl get events --sort-by=.lastTimestamp     # cluster-wide recent history
```

`kubectl describe` is the one people underuse. **The Events section at the bottom is usually the literal answer.**

Add these for tougher cases:

```bash
kubectl logs <pod> --previous          # logs from the crashed container
kubectl logs <pod> -c <container>      # a specific container in the pod
kubectl get pod <pod> -o yaml          # the full resolved spec
kubectl exec -it <pod> -- sh           # shell inside a running container
kubectl debug <pod> -it --image=busybox --target=<container>   # for distroless images
```

## 9.2 Pod problems by status

### `Pending`

The scheduler could not place it. Run `kubectl describe pod` and read the event.

| Event says | Meaning | Fix |
|---|---|---|
| `didn't match Pod's node affinity/selector` | No node has the label | Check `kubectl get nodes --show-labels`; label mismatch or typo |
| `had untolerated taint {...}` | Node is reserved | Add the matching toleration |
| `Insufficient cpu` / `Insufficient memory` | No room | Lower requests, or add nodes |
| `had volume node affinity conflict` | EBS volume is in another AZ | Pod must go to the volume's zone |
| `pod has unbound immediate PersistentVolumeClaims` | No storage available | Check StorageClass and CSI driver |

The label-mismatch one is worth a closer look, because it is the classic node-group error:

```bash
kubectl get nodes -L eks.amazonaws.com/nodegroup
kubectl get deploy <name> -o jsonpath='{.spec.template.spec.nodeSelector}'
```

Compare the two strings character by character. On EKS, the real node group name is `<name>-<random-suffix>`, **not** the name you wrote in Terraform — which is why the EKS example in 6.4 reads it from `module.eks.eks_managed_node_groups["general"].node_group_id` instead of hardcoding it.

### `ImagePullBackOff` / `ErrImagePull`

Kubernetes cannot fetch the image.

- Typo in the image name or tag
- Private registry with no `imagePullSecrets`
- On EKS: the node's IAM role lacks ECR read permission
- The tag genuinely does not exist

```bash
kubectl describe pod <name> | grep -A5 Events
```

### `ErrImageNeverPull`

Different, and specific to `imagePullPolicy: IfNotPresent` or `Never`: the image is **not on the node** and Kubernetes has been told not to download it.

On kind, this means you forgot `kind load docker-image`, or you rebuilt and did not re-load. Check the node's actual image store:

```bash
docker exec desktop-lab-worker crictl images | grep hello-world-web
```

**Remember: rebuild → re-load. Every time.**

### `CreateContainerConfigError`

The image is there, but something the pod spec references does not exist. Almost always a ConfigMap or Secret.

```bash
kubectl describe pod <name> | tail -25
```

You will see something like `configmap "x-config" not found` or `couldn't find key GREETING in ConfigMap`.

Three causes:
1. It genuinely does not exist → `kubectl get configmap,secret -n <namespace>`
2. It exists in a **different namespace** → references are namespace-local, no cross-namespace lookup
3. It exists but the **key** is wrong → `kubectl get configmap <name> -o yaml`

### The `runAsNonRoot` error

A specific, very common `CreateContainerConfigError`:

```
Error: container has runAsNonRoot and image has non-numeric user (node),
cannot verify user is non-root
```

**What is happening:** your pod spec sets `runAsNonRoot: true`. Your Dockerfile ends with `USER node` — a *name*. Kubelet must verify the user is not root **before** starting the container, and at that point it only has the string `node`. It cannot resolve a name to a UID without running the image. It cannot prove the user is non-root, so it refuses.

The user really *is* non-root. This is a verification failure, not an actual violation.

**Two fixes, do both:**

In the Dockerfile — numeric, so the image is portable:
```dockerfile
USER 1000:1000
```

In the pod spec — explicit, so you do not depend on the image default:
```hcl
security_context {
  run_as_non_root = true
  run_as_user     = 1000
  run_as_group    = 1000
}
```

Confirm the UID first:
```bash
docker run --rm --entrypoint id <your-image>
```

**Watch which `security_context` you edit.** There are two: pod-level (`spec.template.spec.security_context`) and container-level (`spec.template.spec.container.security_context`). **Container-level overrides pod-level.** If `run_as_non_root` is set on the container, `run_as_user` must be set there too — otherwise the container-level block wins and you get the identical error again.

### `CrashLoopBackOff`

The container starts, then exits, repeatedly. Kubernetes backs off — 10s, 20s, 40s, up to 5 minutes.

```bash
kubectl logs <pod> --previous
```

Common causes: missing required env var, cannot reach a database, wrong command, port already in use, out of memory (`OOMKilled` — check `kubectl describe`), or a liveness probe killing a healthy but slow-starting app.

If it is slow startup, use a **startup probe** rather than loosening the liveness probe:

```hcl
startup_probe {
  http_get { path = "/healthz", port = "http" }
  failure_threshold = 30
  period_seconds    = 10     # allows up to 5 minutes to start
}
```

### `Running` but `0/1 READY`

The container is alive but its **readiness probe** is failing, so the Service will not send it traffic.

```bash
kubectl describe pod <name> | grep -A10 "Readiness"
kubectl logs <pod>
```

Usually: wrong port, wrong path, `initialDelaySeconds` too short, or the app binds `127.0.0.1` instead of `0.0.0.0` (a container listening only on localhost is unreachable from outside the pod).

## 9.3 Service problems

**Symptom: Service exists but nothing responds.**

Check whether it has any endpoints:

```bash
kubectl get endpointslices -l kubernetes.io/service-name=<service-name>
```

**No endpoints** means the Service is not matching any ready pods. Two causes:

1. **Selector mismatch.** Compare them:
```bash
kubectl get svc <name> -o jsonpath='{.spec.selector}'
kubectl get pods --show-labels
```
The Service's selector must be a subset of the pod's labels. This breaks constantly when someone edits labels in one place and not the other.

2. **No pods are Ready.** A failing readiness probe removes pods from the Service. Fix the pod first.

**Symptom: `LoadBalancer` stuck at `<pending>`.**

- On kind: expected. Install Cloud Provider KIND or MetalLB, or use NodePort.
- On EKS: the AWS Load Balancer Controller is missing, or its IAM permissions are wrong, or your subnets lack the `kubernetes.io/role/elb` tags.

```bash
kubectl logs -n kube-system deploy/aws-load-balancer-controller
```

**Test connectivity from inside the cluster:**

```bash
kubectl run tmp --rm -it --image=nicolaka/netshoot -- bash
# then:
curl http://hello-world-web.default.svc.cluster.local
nslookup hello-world-web.default.svc.cluster.local
```

## 9.4 Terraform problems

### Deprecated resource warnings

```
Warning: Deprecated Resource
  Deprecated; use kubernetes_service_v1.
```

The Kubernetes provider has renamed every resource with a `_v1` suffix. Old names still work but will be removed.

**Fix, step by step:**

1. Rename the resource type in your `.tf` files:
```hcl
resource "kubernetes_service_v1" "app" {   # was kubernetes_service
```

2. Update **every reference**, including outputs — a stale reference produces a second, confusing warning:
```hcl
value = kubernetes_service_v1.app.metadata[0].name
```
Find them all:
```bash
grep -rn 'kubernetes_service\.\|kubernetes_deployment\.\|kubernetes_config_map\.' .
```

3. **Migrate the state.** This is the part that bites. Renaming a resource type changes its state address, so a plain `plan` shows destroy-and-recreate.

**`moved` blocks do not work here.** Terraform rejects moves across different resource types with a "Resource type mismatch" error. Use `state mv`:

```bash
terraform state mv \
  'module.hello_app.kubernetes_service.app' \
  'module.hello_app.kubernetes_service_v1.app'
```

Repeat per resource. Then `terraform plan` should be clean — the schemas are identical, so nothing should actually change. **If the plan shows changes, stop and investigate before applying.**

To defer the work, pin the provider (`version = "~> 2.38"`). That is postponement, not a fix.

### `Waiting for rollout to finish: N replicas wanted; 0 replicas Ready`

Terraform created the Deployment, waited, and gave up. **Terraform cannot tell you why — ask Kubernetes.** Go to 9.2 and diagnose the pods.

While debugging, stop Terraform from blocking for ten minutes:

```hcl
resource "kubernetes_deployment_v1" "app" {
  wait_for_rollout = false
}
```

Apply, inspect at your own pace, turn it back on when healthy. The failed Deployment is left tainted, so the next apply replaces it — that is expected.

### Provider cannot reach the cluster during destroy

A classic. You destroy the EKS cluster and the Kubernetes provider's credentials — which came from the cluster — vanish mid-run:

```
Error: Get "http://localhost/api/v1/namespaces/x": dial tcp 127.0.0.1:80: connection refused
```

`localhost` is the giveaway: the provider got no configuration at all and fell back to a default.

**Prevention:** keep cluster infrastructure and Kubernetes objects in **separate Terraform states**. Build the cluster in one, applications in another. This single decision avoids a whole family of chicken-and-egg problems.

### CRD ordering

Terraform cannot plan a resource whose CRD does not exist yet. If you install an operator and its custom resources in one apply, the first run fails.

**Fix:** two applies, or better, separate states — operators in one, custom resources in another.

## 9.5 Node problems

```bash
kubectl get nodes
kubectl describe node <name>
kubectl top nodes            # needs metrics-server
```

| Node condition | Meaning |
|---|---|
| `NotReady` | Kubelet is not reporting. Check the node, network, or kubelet logs |
| `MemoryPressure` | Low memory; pods may be evicted |
| `DiskPressure` | Low disk; often images filling the disk |
| `PIDPressure` | Too many processes |

On EKS, a node stuck `NotReady` is usually IAM, the CNI failing to assign IPs, or a security group blocking node↔control-plane traffic.

Check what a node is actually committed to:

```bash
kubectl describe node <name> | grep -A6 "Allocated resources"
```

This shows *requests*, not usage — which is what the scheduler cares about. A node can look busy to the scheduler while sitting idle, if requests are set too high.

---

# Part 10: Best practices

## 10.1 Always set resource requests and limits

Without `requests`, the scheduler is guessing. It will overpack nodes and everything will fight.

```hcl
resources {
  requests = { cpu = "100m", memory = "128Mi" }   # reserved for you
  limits   = { cpu = "500m", memory = "512Mi" }   # hard ceiling
}
```

- **CPU**: `1000m` = 1 core. Exceeding the CPU limit **throttles** the container.
- **Memory**: exceeding the memory limit **kills** the container (OOMKilled). There is no throttling for memory.

A widely used guideline: set memory `requests == limits` for predictability, and be generous with CPU limits (or omit them) since throttling hurts latency more than it helps.

Get real numbers before guessing:
```bash
kubectl top pods
```

## 10.2 Always define health probes

| Probe | Question | On failure |
|---|---|---|
| `startupProbe` | Has it finished starting? | Keeps other probes quiet until done |
| `livenessProbe` | Is it alive? | **Restart the container** |
| `readinessProbe` | Can it serve traffic? | **Remove from Service** (no restart) |

The most common mistake: pointing a liveness probe at an endpoint that checks the database. Then a brief database blip restarts every pod, making everything worse. **Liveness should test the process. Readiness should test dependencies.**

## 10.3 Security

- **Never run as root.** `runAsNonRoot: true` plus a **numeric** `runAsUser`.
- `readOnlyRootFilesystem: true`, with `emptyDir` volumes for anything that needs writing.
- `allowPrivilegeEscalation: false`, `capabilities: drop: [ALL]`.
- `seccompProfile: RuntimeDefault`.
- Enable **Pod Security Admission** on namespaces:
```bash
kubectl label namespace prod pod-security.kubernetes.io/enforce=restricted
```
- **Never bake secrets into images or commit them to Git.**
- On EKS, use **Pod Identity** (or IRSA) for AWS access — never static keys in Secrets.
- Kubernetes Secrets are base64, not encrypted. Turn on **KMS envelope encryption** on EKS, and use **External Secrets Operator** with AWS Secrets Manager for anything real.
- Scan images (Trivy, Grype) and pin base images by digest.
- Use **NetworkPolicies** to restrict pod-to-pod traffic — by default, everything can reach everything.

## 10.4 Reliability

- **Minimum 2 replicas** for anything that matters.
- **PodDisruptionBudgets** — without them, node draining can take out every replica at once.
- **Topology spread constraints** across zones and nodes.
- **Set `terminationGracePeriodSeconds`** and handle SIGTERM in your app so in-flight requests finish.
- **Pin image tags.** Never `:latest` — you cannot tell what is running or roll back reliably. Digests are better still.

## 10.5 Terraform

- **Remote state**, always. S3 with `use_lockfile = true` (S3-native locking; the separate DynamoDB table is no longer required).
- **Never commit `terraform.tfstate`** — it contains secrets in plaintext.
- **Pin provider and module versions.** `~> 21.0`, not unbounded.
- **Separate states**: network / cluster / platform add-ons / applications. Small blast radius, faster plans, no destroy-time credential problems.
- **Always read the plan.** Especially before an apply that says "destroy."
- Use `terraform fmt` and `terraform validate` in CI. Add `tflint` and `checkov` or `tfsec`.

## 10.6 Cost

- **Right-size from real data.** `kubectl top` first, guess second.
- **Use Spot** for anything interruptible. 60–90% cheaper.
- **Scale to zero** for expensive idle node groups (GPUs). `min_size = 0`.
- **Single NAT Gateway in dev.** Three-AZ NAT is ~$100/month before traffic.
- **Share ALBs** with the Ingress `group.name` annotation instead of one LB per service.
- **Stay on a supported Kubernetes version.** Extended support costs 6× the control-plane rate and applies automatically.
- **Delete lab clusters.** `terraform destroy` when you are done.

## 10.7 Operations

- **Upgrade regularly.** Control plane first, then node groups, then add-ons. One minor version at a time; you cannot skip.
- **Watch the deprecation guide** before every upgrade — removed APIs break applies.
- **Test upgrades in a non-production cluster** first.
- **Monitor from day one.** kube-prometheus-stack takes ten minutes to install.
- **Label everything consistently** — use the `app.kubernetes.io/*` standard labels.

## 10.8 Pros and cons summary

### Terraform vs eksctl for cluster creation

| | Terraform | eksctl |
|---|---|---|
| Learning curve | Steeper | Gentle |
| Manages non-EKS resources | ✅ Everything | ❌ EKS only |
| Preview changes | ✅ `plan` | ⚠️ Limited |
| State management | ⚠️ You handle it | ✅ None (CloudFormation) |
| Best for | Production, mixed infra | Learning, quick clusters |

### Managed node groups vs Karpenter vs Auto Mode

| | Node groups | Karpenter | Auto Mode |
|---|---|---|---|
| Setup effort | Low | Medium | Very low |
| Ongoing effort | Medium | Medium-high | Very low |
| Cost efficiency | Fair | Best | Good (−12%) |
| Scaling speed | 3–4 min | Fast | Fast |
| Custom AMIs | ✅ | ✅ | ❌ |
| SSH access | ✅ | ✅ | ❌ |
| Best for | Learning, strict control | Cost-optimised scale | Small teams, greenfield |

### Helm vs Kustomize vs Terraform for apps

| | Helm | Kustomize | Terraform |
|---|---|---|---|
| Ecosystem | Huge | Small | N/A |
| Templating | Go templates | Patches | HCL |
| Rollback | ✅ `helm rollback` | ❌ Manual | ⚠️ Re-apply |
| Multi-env | values files | overlays | workspaces / tfvars |
| Best for | Third-party software | Your own apps | Infrastructure |

---

# Part 11: Official docs

Bookmark these. Blog posts go stale; these do not.

## Kubernetes
- **Concepts** — https://kubernetes.io/docs/concepts/
- **Tutorials** — https://kubernetes.io/docs/tutorials/
- **kubectl cheat sheet** — https://kubernetes.io/docs/reference/kubectl/quick-reference/
- **Deprecated API migration guide** — https://kubernetes.io/docs/reference/using-api/deprecation-guide/ (read before every upgrade)
- **Assigning pods to nodes** — https://kubernetes.io/docs/concepts/scheduling-eviction/assign-pod-node/
- **Taints and tolerations** — https://kubernetes.io/docs/concepts/scheduling-eviction/taint-and-toleration/
- **Services** — https://kubernetes.io/docs/concepts/services-networking/service/
- **Gateway API** — https://gateway-api.sigs.k8s.io/

## Amazon EKS
- **User guide** — https://docs.aws.amazon.com/eks/latest/userguide/what-is-eks.html
- **Best practices guides** — https://docs.aws.amazon.com/eks/latest/best-practices/introduction.html (excellent; read the security and reliability sections)
- **Managed node groups** — https://docs.aws.amazon.com/eks/latest/userguide/managed-node-groups.html
- **EKS Auto Mode** — https://docs.aws.amazon.com/eks/latest/best-practices/automode.html
- **Kubernetes versions & support calendar** — https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html
- **Pod Identity** — https://docs.aws.amazon.com/eks/latest/userguide/pod-identity.html
- **EKS Workshop** (hands-on labs) — https://www.eksworkshop.com/

## Terraform
- **Install** — https://developer.hashicorp.com/terraform/install
- **Language docs** — https://developer.hashicorp.com/terraform/language
- **AWS provider** — https://registry.terraform.io/providers/hashicorp/aws/latest/docs
- **Kubernetes provider** — https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs
- **Kubernetes provider v3 upgrade guide** — https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/guides/v3-upgrade-guide
- **EKS module** — https://registry.terraform.io/modules/terraform-aws-modules/eks/aws/latest
- **VPC module** — https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/latest
- **OpenTofu** — https://opentofu.org/docs/

## Tools
- **kind** — https://kind.sigs.k8s.io/
- **kind load balancers** — https://kind.sigs.k8s.io/docs/user/loadbalancer/
- **Helm** — https://helm.sh/docs/
- **Karpenter** — https://karpenter.sh/
- **eksctl** — https://eksctl.io/
- **AWS Load Balancer Controller** — https://kubernetes-sigs.github.io/aws-load-balancer-controller/

## The example apps
- **Grafana Helm chart** — https://grafana.com/docs/grafana/latest/setup-grafana/installation/helm/
- **kube-prometheus-stack** — https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack
- **Keycloak Operator** — https://www.keycloak.org/operator/installation
- **Keycloak on Kubernetes** — https://www.keycloak.org/guides#operator

---

# Glossary

**Add-on** — Cluster software AWS can install and update for you (VPC CNI, CoreDNS, EBS CSI driver).

**AMI** — Amazon Machine Image. The disk image an EC2 instance boots from. For EKS nodes, use AL2023 or Bottlerocket; AL2 is gone from Kubernetes 1.33 onward.

**Annotation** — Metadata attached to an object for *information*, not selection. Frequently used to pass instructions to controllers.

**API server** — The control plane's front door. Everything goes through it.

**ASG (Auto Scaling Group)** — The AWS mechanism that keeps N EC2 instances running. What a managed node group is built on.

**Availability Zone (AZ)** — A physically separate datacenter within an AWS region.

**Container** — An app plus its dependencies, isolated and portable.

**Control plane** — The brain: API server, etcd, scheduler, controllers. AWS manages it on EKS.

**CRD (Custom Resource Definition)** — Teaches your cluster a new object type. How operators extend Kubernetes.

**DaemonSet** — Runs one pod on every node.

**Deployment** — Manages a replicated, stateless app with rolling updates.

**ECR** — AWS's private container image registry.

**EKS** — Amazon Elastic Kubernetes Service. Managed Kubernetes control plane on AWS.

**etcd** — The database storing all cluster state.

**Endpoint / EndpointSlice** — The list of pod IPs currently backing a Service.

**Gateway API** — The modern successor to Ingress. Typed resources instead of annotations.

**Helm** — Kubernetes package manager. Installs templated bundles called charts.

**Image** — The read-only template a container is created from.

**Ingress** — HTTP routing into the cluster. **Ingress NGINX was retired upstream in March 2026.**

**IRSA** — IAM Roles for Service Accounts. Gives pods scoped AWS credentials via OIDC. **Pod Identity** is the newer, simpler alternative.

**kind** — Kubernetes IN Docker. Runs cluster nodes as Docker containers.

**kubelet** — The agent on each node that starts and stops containers.

**Karpenter** — Fast, flexible node autoscaler that provisions instances directly rather than scaling groups.

**Label** — A key/value tag used for selection. The connective tissue of Kubernetes.

**Namespace** — A folder for organizing objects. ConfigMap and Secret references cannot cross namespaces.

**Node** — One machine running your containers.

**Node group** — An AWS concept: a managed set of EC2 instances. Appears inside Kubernetes only as the label `eks.amazonaws.com/nodegroup`.

**nodeSelector** — A pod's requirement that it run on nodes with specific labels.

**Operator** — Software running in your cluster that manages a complex application through custom resources.

**Pod** — The smallest unit Kubernetes runs. One or more containers that live and die together.

**PodDisruptionBudget (PDB)** — A rule limiting how many pods can be voluntarily disrupted at once. Essential for safe node draining.

**Probe** — A health check. Startup, liveness, and readiness.

**Provider** — A Terraform plugin for talking to a specific system.

**ReplicaSet** — Keeps N copies of a pod running. Managed by a Deployment.

**Scheduler** — Decides which node each new pod goes on.

**Secret** — Sensitive configuration. **Base64-encoded, not encrypted, by default.**

**Service** — A stable network address for a changing set of pods.

**State file** — Terraform's memory, mapping config to real-world objects. Store it remotely, never in Git.

**StatefulSet** — Like a Deployment, but with stable pod identity and storage. For databases.

**Taint** — A "keep out" marker on a node. Pods need a matching toleration to be scheduled there.

**Toleration** — A pod's permission slip to be scheduled on a tainted node.

**Topology spread constraint** — A rule spreading pods evenly across nodes or zones.

**VPC CNI** — The AWS networking plugin that gives every pod a real VPC IP address.

---

# Where to go next

You have built a cluster, a node group, a Deployment, a Service, and installed software three different ways. Reasonable next steps, roughly in order:

1. **Do the [EKS Workshop](https://www.eksworkshop.com/)** — hands-on labs on a real cluster
2. **Install kube-prometheus-stack** and actually look at your cluster's metrics
3. **Set up Ingress or Gateway API** so you stop using NodePort
4. **Add persistent storage** — a PersistentVolumeClaim backed by EBS
5. **Try Karpenter** — replace a node group with a NodePool and watch the difference
6. **Set up GitOps** with ArgoCD
7. **Study for the CKA** if you want a structured path with a credential at the end

## Clean up

```bash
# Local
kind delete cluster --name desktop-lab

# EKS - do this, or the bill continues
cd eks && terraform destroy
```

Verify in the AWS console afterwards that load balancers, EBS volumes, and NAT gateways are actually gone. Objects created by controllers inside the cluster (like ALBs from Ingress resources) are **not** in Terraform state and can survive a `destroy`. Delete Kubernetes Services and Ingresses *before* destroying the cluster.

---

*Written August 2026. Kubernetes and EKS move quickly — check the official documentation linked in Part 11 for anything version-specific.*