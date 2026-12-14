# ansible

Host configuration, Tier 0 (DNS, NTP) and k3s.

- `inventory/hosts.yml`: static for now, later generated from NetBox
- `site.yml`: the one playbook
- `roles/`: `base`, `hardening`, `chrony`, `dns`, `keepalived`, `k3s_server`, `k3s_agent`, `node_exporter`

Used from CHECKLIST Step 8. Encrypted variables go under `ansible/secrets/` (SOPS, see `CONTRIBUTING.md`).
