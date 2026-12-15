# RPi Edge + Home Network Refactor: Master Checklist

> Started 2026-12-14 · Tick in GitHub (edit → `[x]`) or locally. Each step's **Gate** must be true before starting the next.
> Details live in [`README.md`](README.md) (Pi build) and [`PREREQUISITES-network.md`](PREREQUISITES-network.md) (UDR/VLAN 90 findings `N-xx`).
> 🔌 = needs a Pi powered on · 🌐 = changes the live network (do at a quiet time, with physical access) · ⏳ = long-running, leave it going

**Golden rule:** no Pi is powered on *and* plugged into the network until **Step 4's gate** is green.

---

## Step 0 — Prep & decisions (today, ~30 min)

- [x] **Salvage check:** anything on the old cards worth keeping (manifests, scripts, notes)? Default assumption: **no**, the old cluster is fully disposable. If unsure, image one card first: `sudo dd if=/dev/rdiskN of=~/old-cp1.img bs=4m`
- [x] Rotate anything the old cluster knew that's still live: current Wi-Fi passphrase(s) on those nodes, any SSH key or password reused elsewhere (README §8.2)
- [x] Install tooling on the Mac: `brew install f3` (wipe and test). Later steps also need `terraform`, `ansible`, `sops`, `age`, `flux`, `gitleaks`; install as you reach them
- [x] Get the plan docs into `rpi-edge-cluster` (initial PR), so this checklist lives in git
- [x] Confirm card-reader route: built-in SD slot + microSD adapter, or USB reader (the script handles both). **Used: built-in SD slot** (all four logs)
- [x] Label four card sleeves or adapters `cp1` · `w1` · `w2` · `w3`. Cards stay paired with their original Pi

**Gate:** tooling installed, salvage decided.

---

## Step 1 — Wipe & health-test SD cards + physical rebuild (today, ⏳ ~1 h per card)

### 1a. SD wipe + test (no Pi, no network needed)

**Tool:** [`f3`](https://github.com/AltraMayor/f3) (Fight Flash Fraud), installed with `brew install f3`. `f3write` fills every free byte of the card with pseudo-random data (the wipe); `f3read` reads it all back and verifies (the health and counterfeit test). Wrapped by `scripts/sd-wipe-verify.sh`, which refuses the system disk, non-removable media and anything over 64 GB, and asks you to type the disk ID back.

Per card, one at a time:

```bash
diskutil list physical                   # find it — e.g. disk4, 31.9 GB. TRIPLE-CHECK. Run from any directory.
#   The MacBook's built-in SD slot shows as "(internal, physical)", a USB reader as "(external, physical)".
#   disk0 is the Mac's own SSD: never that.
./scripts/sd-wipe-verify.sh --check disk4 edge-cp1   # every guardrail, changes nothing
./scripts/sd-wipe-verify.sh disk4 edge-cp1           # the real run (from the repo root, so the log lands in evidence/)
```

- [x] `cp1` — SanDisk Edge 32 GB · result: **PASS** · [log saved](evidence/sd-edge-cp1-20261214-113058.log)
- [x] `w1` — Kingston Canvas Select Plus 32 GB · **PASS** · [log](evidence/sd-edge-w1-20261214-132623.log)
- [x] `w2` — Kingston Canvas Select Plus 32 GB · **PASS** · [log](evidence/sd-edge-w2-20261214-145617.log)
- [x] `w3` — Kingston Canvas Select Plus 32 GB · **PASS** · [log](evidence/sd-edge-w3-20261214-155615.log)
- [x] Commit the four `sd-*.log` files under `evidence/` (audit trail; no secrets in them)
- [x] Any FAIL → that card is binned (physically destroyed) and replaced. Note it in README §7. **n/a: all four PASS, no failures**

PASS = `Data LOST: 0.00 Byte`, ~29.7 GiB usable. Leave the cards **blank**; nothing is flashed until Step 6.

### 1b. Physical reassembly (unpowered)

- [x] Peel off the old IP stickers; relabel each Pi with its new hostname: `edge-cp1` (Pi 4), `edge-w1` (3B+), `edge-w2`, `edge-w3` (3B). Old stickers destroyed; labels use the short form `CP1` · `W1` · `W2` · `W3` (hostnames stay `edge-*`)
- [x] Stack order: **`edge-cp1` (Pi 4) on top** (no heatsink, needs the airflow); W3's short screws go on the top or base layer, as before. Top to bottom: cp1, w1, w2, w3; the short screws are the stack's feet
- [x] Before tightening the stack, confirm you can still reach **each SD slot** (you'll be swapping cards during rebuilds)
- [x] Edimax ES-5800G: Pis on ports 8–5, **port 1 = uplink** (leave unplugged). Port map in [README §4.3](README.md#43-edimax-port-map): `edge-cp1` black → 8, `edge-w1` red → 7, `edge-w2` blue → 6, `edge-w3` grey → 5. No switch label or port blockers (dropped: the MAC restriction on upstairs port 7 is the real control)
- [x] Power: Anker PowerPort 6 → 4 Pis + Edimax (USB→barrel cable). Use the short, thick Anker cables. **Leave the Anker unplugged at the wall**. USB-C → `edge-cp1`, micro-USB → W1–W3; confirmed unplugged
- [x] Photograph the finished build; add it to the [build log](evidence/README.md) (see its photo rules)

**Gate:** 4 tested cards, cluster physically assembled, nothing powered.

---

## Step 2 — Network drift check (1 evening, read-only)

- [ ] `home-iac-udr`: commit `.terraform.lock.hcl` (N-14), remove its ignore line
- [ ] Un-mark non-secret variables (VLAN IDs and names) as `sensitive` so plans are readable (N-16)
- [ ] `terraform init && terraform plan -refresh-only` → record every difference in the drift log (PREREQUISITES §7)
- [ ] `terraform plan` → record what code would change
- [ ] Portal eyeball, PREREQUISITES §3.2 table, row by row; especially:
  - [ ] RPiCluster network: VLAN 90, `10.25.90.0/24`, DHCP `.100–.200`, DNS = Pi-hole, IPv6 state, mDNS state
  - [ ] Zone Matrix: RPi → **Gateway** cell (N-02), hand-made policies (drift), VPN zone membership
  - [ ] Guests / IoT / Entertainment → Internal: is there a DNS allow? (N-04: answers "drift or broken")
  - [ ] Upstairs switch **port 7**: profile, Tagged VLAN Management, port security, storm control
  - [ ] Downstairs switch **port 1**: anything linked?
  - [ ] Global Multicast DNS (mDNS reflector): which VLANs
- [ ] Where does the Terraform state file live, and is it backed up? (N-13)

**Gate:** drift log filled in; every drift item marked *adopt into code* or *revert*.

---

## Step 3 — Decisions (alongside Step 2)

- [ ] **Internal domain** (N-09): `lab.<your-domain>` with `edge.lab.<your-domain>` for the Pis, or other? Never `.local`
- [ ] What is **"RPi-4"** on upstairs port 7? Stays on VLAN 90 or moves?
- [ ] OK to **disable downstairs port 1** (N-05)?
- [ ] **IPv6** on VLAN 90 (N-10): off (recommended) or mirrored v6 policies?
- [ ] Pi-hole → dedicated **Infra VLAN**: confirm "after the edge is live"
- [ ] Is **NetBox** built yet? If not: NetBox records stay as YAML in git (Step 5) and the playbook runs when NetBox exists; it doesn't block the build

**Gate:** all six answered and noted in README §7.

---

## Step 4 — Network P1 fixes for VLAN 90 (🌐 1–2 evenings) — *must be done before power-on*

Small PRs to `home-iac-udr`, each `plan` → review → `apply` → verify.

- [ ] **PR 1 (N-01, N-05):** upstairs port 7 profile → `forward = "native"`, `tagged_vlan_mgmt = "block_all"`, storm control on; renamed "RPi Edge — Edimax uplink". Port security **not yet** (MACs unknown until Step 6). Downstairs port 1 → `Disabled` profile
  - [ ] Verify in portal: port 7 shows native 90, tagged = Block All
- [ ] **PR 3 (N-02):** RPi zone → Gateway: allow DHCP (UDP 67–68) and ICMP, block everything else
- [ ] **PR 4 (N-03, N-04):** Pi-hole address group; RPi → Internal DNS scoped to **Pi-hole IP only**; drop RPi → Internal 80/443; drop Internal → RPi 80/443 (N-06f)
  - [ ] Codify whatever Step 2 found for Guests / IoT / Entertainment DNS
  - [ ] Verify: a phone on Guests, a TV/Sky on Entertainment and a smart plug on IoT still resolve names
- [ ] **PR 6a (N-09):** `domain_name` on VLAN 90 = the Step 3 domain; mDNS reflector excludes VLAN 90; IPv6 per Step 3
- [ ] **N-11:** policies reference `unifi_firewall_zone.<x>.id`, not data lookups (so a factory-reset apply works first time)
- [ ] Commit the drift-log outcomes

**Gate:** `terraform plan` clean (no diff); port 7 locked to VLAN 90 untagged only; RPi → Gateway blocked except DHCP/ICMP. ✅ **Pis may now be powered on.**

---

## Step 5 — Addressing & inventory as code (1 evening)

- [ ] Fill `netbox/netbox-rpi-edge.yml` → set `site`; serials/MACs come in Step 6
- [ ] Record the VLAN 90 plan (PREREQUISITES §6): reservations `.11–.14`, DNS/NTP VIP `.53`, LB pool `.240–.250`
- [ ] Run the NetBox playbook (if NetBox exists); otherwise commit the YAML and move on
- [ ] Generate an `age` key for SOPS; back up the private key in your password manager; add `.sops.yaml` (age **public** key as recipient) to `rpi-edge-cluster` (the `gitleaks` and SOPS pre-commit hooks are already in place)

**Gate:** intended state for VLAN 90 exists in git.

---

## Step 6 — Flash & first boot (🔌 1 evening)

- [ ] Render cloud-init per node: `HOSTNAME=edge-cp1 DOMAIN=<Step 3> SSH_PUBKEY=…` → `user-data` (README §9.2)
- [ ] Pi 4 only: update the EEPROM bootloader first (Imager → Misc utility → Bootloader) using `cp1`'s card, then re-flash that card
- [ ] Flash Raspberry Pi OS **Lite 64-bit** (Trixie) to each card; copy `user-data`, `network-config`, `meta-data` onto bootfs
- [ ] Plug Edimax **port 1** → upstairs switch **port 7**. Insert cards. Plug the Anker into the wall
- [ ] Each node appears in the UniFi client list on VLAN 90 from the `.100–.200` pool; SSH by key works; password login refused
- [ ] Run README §1.3 on each node and record: model, **revision code (confirms Pi 4 RAM)**, serial, **MAC**, `get_throttled`, temperature
  - [ ] `edge-cp1` · rev ____ · RAM ____ · MAC ____ · throttled ____
  - [ ] `edge-w1` · rev ____ · MAC ____ · throttled ____
  - [ ] `edge-w2` · rev ____ · MAC ____ · throttled ____
  - [ ] `edge-w3` · rev ____ · MAC ____ · throttled ____
- [ ] Any `get_throttled` ≠ `0x0` → swap cable or port first (README §1.5)

**Gate:** 4 nodes reachable by SSH key; MACs and serials captured.

---

## Step 7 — Lock it to the known MACs (🌐 30 min)

- [ ] `home-iac-udr`: DHCP reservations `.11–.14` (`unifi_user` fixed IPs) for the 4 MACs
- [ ] Port 7 profile: `port_security_enabled = true` + the 4 MACs
- [ ] NetBox: serials, MACs, IPs, cables → status `active`
- [ ] Reboot all 4 → each takes its reserved IP. Test: a laptop plugged into a spare Edimax port gets **no** connectivity

**Gate:** only the 4 Pis can use port 7; addresses are fixed; NetBox matches reality.

---

## Step 8 — Host baseline with Ansible (🔌 2 evenings)

- [ ] Inventory from NetBox (or a static `hosts.yml` for now)
- [ ] `base` + `hardening`: Wi-Fi/BT off, unattended-upgrades, journald volatile, `noatime`, zram, sshd hardening, nftables host firewall, **avahi disabled**
- [ ] `rpi_health`: temperature + throttle logging every 5 min (journald now, Prometheus later). This is the **Pi 4 heatsink tripwire**
- [ ] `node_exporter`
- [ ] Second run reports 0 changed (idempotent)

**Gate:** all nodes converge; health logging visible in `journalctl`.

---

## Step 9 — Tier 0: DNS + NTP on the edge (1–2 evenings)

- [ ] chrony on W1/W2 serving NTP; authoritative DNS for the edge zone (zone file from git); keepalived VIP `.53`
- [ ] **PR 5 (N-06):** HomeLab → VIP 53/123; Home → RPi 6443; VPN → RPi 22/6443 (confirm VPN zone first); RPi → HomeLab ICMP/443/8006/6443; RPi → External 80/443/123 explicit
- [ ] Pi-hole: conditional forwarding for the edge zone + `90.25.10.in-addr.arpa` → VIP
- [ ] Failover test: power off W1 → names still resolve via W2

**Gate:** lab and home can resolve edge names through Pi-hole; VIP fails over.

---

## Step 10 — k3s + Flux (1–2 evenings)

- [ ] `k3s_server` on cp1 (`--disable traefik`, system-reserved), `k3s_agent` on W1–W3
- [ ] Kubeconfig merged as context `kedge`; `kubectl --context kedge get nodes` → 4 Ready
- [ ] Flux over **anonymous HTTPS** (public repo: no deploy key, no token): `flux install`, then a `GitRepository` → `https://github.com/tonydawson1000/rpi-edge-cluster` (branch `main`, no `secretRef`) and a `Kustomization` → `./gitops/clusters/edge` with SOPS decryption; age private key given to Flux as the `sops-age` Secret
- [ ] Commit a test change → Flux applies it; hand-edit the cluster → Flux reverts it

**Gate:** cluster healthy; Git is the only way changes get in.

---

## Step 11 — Tier 1 + prove the rebuild (1 evening)

- [ ] Uptime Kuma or blackbox exporter probing lab endpoints; alerts (e.g. ntfy) to your phone
- [ ] Alert rules: `EdgeUnderVoltage`, `EdgeHot` (> 75 °C for 10 m) → heatsink decision
- [ ] **Chaos test:** wipe `w3`'s card (Step 1 script) → rebuild from repo → time it. Target **< 30 min, zero hand edits**
- [ ] Prepare the **hot-spare** card (README §9.2)
- [ ] README → v1.0; NetBox status reviewed

**Gate:** 🎉 edge is live and provably rebuildable.

---

## Step 12 — Network follow-ups (non-blocking, schedule after Step 11)

- [ ] 🌐 **PR 2 (N-01, everywhere):** `tagged_vlan_mgmt = "block_all"` on every other access-port profile (HomeLab pve4–6, Entertainment, Home, IoT), port by port at a quiet time
- [ ] **N-07:** import the Default network + UDR port overrides into Terraform; fix the "Not Used" comment
- [ ] **N-08:** Work VLAN into its own zone (Internet + DNS only)
- [ ] **N-12:** step-ca cert on the UDR → `insecure = false`
- [ ] **N-13:** encrypted remote Terraform state
- [ ] **N-17 / N-18:** README auth notes; comment the Entertainment WPA2/PMF choice
- [ ] Pi-hole: hygiene overhaul + local records as code; then move to an **Infra VLAN**
- [ ] VPN (Teleport) access review: which zones and ports clients can reach
- [ ] HomeLab zone: mirror the N-03 scoping (DNS → Pi-hole IP only)

## Backlog (only when needed)

- [ ] Pi 4 heatsink (if `EdgeHot` fires) · USB SSD for cp1 (needs its own 3 A PSU) · edge as PXE server for bare-metal OKD on the HP minis · register `kedge` in Backstage
