# cloud-init

Per-node first-boot identity (README §9.1): hostname and FQDN, the admin user with the homelab SSH key (no
password at all), SSH on, password login off, and the node's **static IP** from `../addressing.yml`
(wired only, IPv4 only, DNS = Pi-hole until Step 9).

- `user-data.j2`, `network-config.j2`, `meta-data.j2`: templates
- `render.yml`: renders them per node into `build/cloud-init/<node>/` (git-ignored: it holds the real domain,
  read from `secrets/site.yaml`)

```bash
make cloud-init               # all four nodes
make cloud-init NODE=edge-w2  # one node
```

Then flash Raspberry Pi OS Lite 64-bit (Trixie, image from 2025-11-24 or later: earlier ones have no cloud-init)
with **no** Imager customisation, and copy the three files onto the card's boot partition, replacing Imager's.
`meta-data` gets a new `instance-id` on every render, so a re-rendered card always re-runs cloud-init.
