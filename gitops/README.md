# gitops

Flux manifests for the edge cluster. Flux pulls this public repository over anonymous HTTPS (no deploy key,
no token) and applies `clusters/edge` every 10 minutes. Change the cluster by committing here; anything
changed by hand is put back.

```text
clusters/edge/
├── kustomization.yaml      # what Flux applies: flux-system, infra, apps, ../../secrets
├── flux-system/            # Flux itself (v2.10.2): install.yaml unchanged + sync config
├── infra/                  # cluster services (Tier 1): monitoring namespace, uptime-kuma
└── apps/                   # workloads (Tier 2)
secrets/                    # SOPS-encrypted Secrets (canary first)
```

Flux runs 4 controllers (source, kustomize, helm, notification), all on edge-cp1. The image automation
controllers and source-watcher are patched out in `flux-system/kustomization.yaml`.

## Secrets

Files under `gitops/secrets/` are encrypted to two age keys (`.sops.yaml`): yours, so you can edit them, and
a cluster-only key, so Flux can decrypt them. The cluster key's private half lives only in the cluster
(the `flux-system/sops-age` Secret) and in Bitwarden. Add a Secret: write it under `gitops/secrets/`,
`sops -e -i` it, add it to `gitops/secrets/kustomization.yaml`.

## Bootstrap (once per cluster build)

```bash
# 1. The cluster key, from Bitwarden into the file, then into the cluster (never into git)
oc --context kedge create namespace flux-system
oc --context kedge -n flux-system create secret generic sops-age \
  --from-file=age.agekey=$HOME/.config/sops/age/kedge-cluster.agekey

# 2. Flux itself (the second run catches resources whose CRDs weren't ready yet)
oc --context kedge apply --server-side -k gitops/clusters/edge/flux-system
oc --context kedge apply --server-side -k gitops/clusters/edge/flux-system

# 3. From here Flux manages itself and everything else from main
oc --context kedge -n flux-system get gitrepositories,kustomizations
oc --context kedge -n flux-system get secret sops-canary    # proves decryption works
```

Upgrade Flux: replace `flux-system/gotk-components.yaml` with the new release's `install.yaml` (check it
against `flux_<version>_checksums.txt`) and update the sha256 in `flux-system/kustomization.yaml`.

## Uptime Kuma (Tier 1)

`infra/uptime-kuma`: one pod on edge-cp1, SQLite on a 2Gi local-path volume, image pinned by tag + digest.
Its monitors and the ntfy notification are set in its UI and kept in its database, not in git.

```bash
oc --context kedge -n monitoring port-forward svc/uptime-kuma 3001:3001   # then http://localhost:3001
```

First run: choose **SQLite**, create the admin user (save it in Bitwarden), then Settings → Notifications →
ntfy (server `https://ntfy.sh`, your random topic), and Settings → Monitor History → keep 7 days.

Phone (ntfy app): subscribe to the topic on `ntfy.sh`, then in the topic's **Subscription settings** turn on
**Instant delivery**. Without it, Android (Samsung) held the alerts until the app was opened. Also set the app
to battery **Unrestricted** and add it to **Never auto sleeping apps**. Test with a throwaway Ping monitor on an
unused IP (Down), then point it at a live node (Up), with the phone locked.

The topic name is a secret (anyone who knows it can read and send): never in git or logs. Uptime Kuma's
**Test** message puts the topic name in its title, so don't share that message.
