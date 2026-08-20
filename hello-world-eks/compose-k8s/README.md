# Compose -> Kubernetes with Compose Bridge

Docker Desktop can no longer "deploy a Compose stack to Kubernetes" directly -
that old feature was removed. The supported way now is **Compose Bridge**, which
translates `docker-compose.yml` into real Kubernetes manifests plus a Kustomize
overlay aimed at Docker Desktop's cluster.

```bash
# from the project root
docker compose bridge convert -f docker-compose.yml -o compose-k8s/out

# look at what it made (Namespace, Deployment, Service, ConfigMaps, kustomization)
ls -R compose-k8s/out

# deploy it
kubectl apply -k compose-k8s/out
```

To pin those pods to the local node group, add this to the generated
`kustomization.yaml`:

```yaml
patches:
  - path: ../nodegroup-patch.yaml
    target:
      kind: Deployment
      name: web
```

Then re-apply. Check where the pods landed:

```bash
kubectl get pods -o wide
```

Alternative tool: `kompose convert -f docker-compose.yml -o out/`. Kompose is
older, vendor-neutral, and does not know about Docker Desktop; Compose Bridge is
Docker's own and produces a tidier Kustomize layout. Either way, treat the output
as a **starting point** - neither adds probes, resource limits, or nodeSelectors
for you. That is exactly why the Terraform module in this project writes those by
hand.
