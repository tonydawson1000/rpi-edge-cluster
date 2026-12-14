# gitops

Flux manifests for the edge cluster: `clusters/edge/infra` and `clusters/edge/apps`.

Flux pulls this public repository over anonymous HTTPS (no deploy key, no token). Encrypted Kubernetes secrets go
under `gitops/secrets/` (SOPS + age, see `CONTRIBUTING.md`). Wired up at CHECKLIST Step 10.
