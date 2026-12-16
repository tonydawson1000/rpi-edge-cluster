# RPi Edge Cluster — Inventory, Design & Rebuild Plan

> Status: **DRAFT v0.4** (2026-12-13) · Owner: Tony · Lives in: [`rpi-edge-cluster`](https://github.com/tonydawson1000/rpi-edge-cluster) (public repo, root)
> Supersedes the old 4-node Pi Kubernetes cluster (powered off, flat `192.168.1.x` addressing — retired).
> **Work order:** [`CHECKLIST.md`](CHECKLIST.md), the tick-box master checklist (Steps 0–12).
> **Build progress:** [`evidence/README.md`](evidence/README.md), the dated build log with test logs and photos.
> **Network prerequisites:** see [`PREREQUISITES-network.md`](PREREQUISITES-network.md), the UDR / VLAN 90 review. Its P1 items must be done before any Pi is plugged in.

---

## 1. Hardware inventory (verified from photos)

| Node (new) | Old label | Board (silkscreen) | SoC / CPU | RAM | Ethernet | Wireless | Power | PoE header | SD card |
|---|---|---|---|---|---|---|---|---|---|
| `edge-cp1` | CP1 (pink "RPI4 4GB") | Raspberry Pi 4 Model B, © 2018, FCC ID 2ABCB-RPI4B | BCM2711, 4× Cortex-A72 @ 1.5 GHz (1.8 GHz on rev 1.4+ boards) | **4 GB LPDDR4 — per sticker, TO VERIFY** | True Gigabit | 802.11ac dual-band + BT 5.0 | USB-C, 5.1 V / 3 A | Yes | SanDisk Edge 32 GB microSDHC, UHS-I U1, A1, C10 |
| `edge-w1` | W1 (yellow) | Raspberry Pi 3 Model B+, © 2017 | BCM2837B0, 4× Cortex-A53 @ 1.4 GHz | 1 GB LPDDR2 (fixed for model) | Gigabit via USB 2.0 (LAN7515) — ~300 Mb/s real | 802.11ac dual-band + BT 4.2 (shielded can w/ logo) | micro-USB, 5.1 V / 2.5 A | Yes | Kingston Canvas Select Plus 32 GB, U1 V10 A1 |
| `edge-w2` | W2 (yellow) | Raspberry Pi 3 Model B V1.2, © 2015 | BCM2837, 4× Cortex-A53 @ 1.2 GHz | 1 GB LPDDR2 (fixed; chip on underside) | 10/100 (SMSC LAN9514) | 802.11n 2.4 GHz + BT 4.1 | micro-USB, 5.1 V / 2.5 A | **No** | Kingston Canvas Select Plus 32 GB, U1 V10 A1 |
| `edge-w3` | W3 (yellow) | Raspberry Pi 3 Model B V1.2, © 2015 | BCM2837, 4× Cortex-A53 @ 1.2 GHz | 1 GB LPDDR2 (fixed) | 10/100 (SMSC LAN9514) | 802.11n 2.4 GHz + BT 4.1 | micro-USB, 5.1 V / 2.5 A | **No** | Kingston Canvas Select Plus 32 GB, U1 V10 A1 |

All four are ARMv8 / **arm64-capable** — run 64-bit everywhere.

### 1.1 Corrections & discrepancies (text vs photos)

1. **W2 and W3 *do* have Wi-Fi + Bluetooth.** The Pi 3 Model B has a BCM43438 radio; it's unshielded and on the *underside*, with a tiny chip antenna on the top edge. What the 3B+ adds is the *shielded* dual-band module (the logo'd can you spotted — correct ID). Moot in practice: radios get **disabled on all nodes** (wired only).
2. **Pi 4 RAM is unconfirmed** — the sticker says 4 GB, the RAM package isn't legible in the photo. Confirm at first boot (§1.3).
3. **Pi 3 RAM isn't a question** — every Pi 3 B and B+ shipped with 1 GB. That's the binding constraint of this whole design.
4. **Pi 4 has no heatsink.** Decision (2026-12-13): build first, **monitor and fit one only if throttling shows up** (see §1.5). Mitigation: put CP1 on the **top layer** of the stack so it isn't cooking under the Pi 3s.
5. **Mixed stand-offs:** CP1/W1/W2 came with long brass stand-offs; W3 came with short screws/nuts → W3 was the top (or base) layer of the stack. Note for reassembly.
6. **Old IP labels** (`192.168.1.5–7`) are stale — peel them off and relabel with hostnames.

### 1.2 Board capability notes that affect design

| Capability | CP1 (Pi 4) | W1 (3B+) | W2/W3 (3B) |
|---|---|---|---|
| USB boot (SSD instead of SD) | Yes (EEPROM bootloader) | Yes, native | Possible after one-time OTP bit set |
| PoE HAT | Yes (PoE+ HAT) | Yes | No |
| Network throughput | ~940 Mb/s | ~300 Mb/s | ~95 Mb/s |
| Realistic free RAM for workloads after OS + k3s | ~2.5–3 GB | ~550–650 MB | ~550–650 MB |

### 1.3 Verification at first boot (capture into NetBox)

```bash
# Model + revision code (revision decodes RAM: Pi4 c031xx = 4GB, b031xx = 2GB, d031xx = 8GB)
cat /proc/device-tree/model; echo; grep -E 'Revision|Serial' /proc/cpuinfo
free -h
ip -br link show eth0                      # MAC for the UDR fixed-IP entry
vcgencmd get_throttled                     # 0x0 = no under-voltage/throttling ever
vcgencmd measure_temp
sudo rpi-eeprom-update                     # Pi 4 only — bootloader version
```

Expected revision codes: Pi 3B `a02082`/`a22082`/`a32082`, Pi 3B+ `a020d3`, Pi 4 4GB `c03111`/`c03112`/`c03114`/`c03115`.

### 1.4 Supporting kit (verified from photos)

| Item | Model | Key specs | Assessment |
|---|---|---|---|
| PSU | **Anker PowerPort 6** (model A2123) | 100–240 V in; **5 V ⎓ 12 A total (60 W), 2.4 A max per port**, 6× USB-A | ✅ OK for headless nodes. Worst-case draw ≈ Pi 4 ~1.5–2 A + Pi 3B+ ~1–1.4 A + 2× Pi 3B ~1 A + switch ~1 A ≈ 6–7 A, about half the budget. ⚠️ 2.4 A/port is below the Pi 4's official 3 A spec — fine with no USB peripherals attached, but **not** fine if you later add a USB SSD to CP1. Use the short, thick Anker cables; cable drop is the usual culprit. |
| Switch | **Edimax ES-5800G V3** (HW V1.1) | 8× 10/100/1000, **unmanaged**, no PoE, 802.3az EEE, jumbo frames, 5 V ⎓ 1 A | ✅ Fine as a dedicated "edge island" switch. No VLAN awareness → it becomes an extension of **one** UniFi access VLAN (§4). No PoE → PoE HATs are off the table; everything powers from the Anker. |

**Single point of failure (accepted):** one PSU powers all four Pis *and* the switch. If the Anker dies, the whole edge tier goes with it. Acceptable for a homelab; worth knowing when Tier 0 DNS lives here — the household resolver (Pi-hole) should keep a public upstream so it degrades gracefully rather than failing closed.

### 1.5 Health policy: power & thermal (monitor, then act)

The Pi tells on itself via `vcgencmd get_throttled`:

| Bit | Meaning | Action if seen |
|---|---|---|
| `0x1` / `0x10000` | Under-voltage now / since boot | Swap cable → swap port → dedicated 3 A PSU for CP1 |
| `0x2` / `0x20000` | ARM freq capped now / since boot | Check temp |
| `0x4` / `0x40000` | Throttled now / since boot | Investigate power and temp |
| `0x8` / `0x80000` | Soft temp limit (≈60 °C cap on Pi 3B+) / since boot | Heatsink candidate |

Pi 4 begins thermal throttling at **80 °C**; Pi 4 heatsink trigger = sustained > 75 °C under normal load, *or* any `0x40000` bit attributable to temperature. Implemented as: node_exporter textfile collector exporting `rpi_throttled_bits` and `rpi_soc_temp_celsius` (Ansible role `rpi_health`), alert rules `EdgeUnderVoltage` (any bit 0/16) and `EdgeHot` (> 75 °C for 10 m). Until Prometheus is up (Phase 8), a cron'd script logs both to journald every 5 min.

---

## 2. Role: the "always-on edge" — what it means

The main lab (Proxmox `pve4–6`, OKD `okd`/`ocp`, GitLab, Vault, Keycloak) is **heavy, power-hungry, and gets broken on purpose**. Some things must keep working when it's off or mid-rebuild:

- **Bootstrap dependencies.** OKD can't host the DNS/NTP it needs to install. The Proxmox cluster can't alert you that the Proxmox cluster is down.
- **Low power.** All four Pis together draw roughly 10–20 W — cheap to leave on 24/7, unlike the minis/servers.

So the Pis become a small, boring, always-on tier that sits *underneath* the lab:

```text
 ┌──────────────── Lab (can be off / broken) ────────────────┐
 │ Proxmox pve4-6 · OKD okd/ocp · GitLab · Vault · Keycloak   │
 └──────────────▲───────────────▲───────────────▲─────────────┘
                │ DNS / NTP     │ PXE (later)   │ probes/alerts
 ┌──────────────┴───────────────┴───────────────┴─────────────┐
 │  RPi Edge (always on, ~15 W)                                │
 │  Tier 0 (host-level, NOT in k8s): DNS for lab zone, NTP     │
 │  Tier 1 (k3s): uptime/blackbox probes, alerting            │
 │  Tier 2 (k3s): learning — ARM, edge GitOps, multi-cluster   │
 └──────────────────────────▲──────────────────────────────────┘
                            │
           UniFi UDR + switches (home network)
```

### Design principles

- **Don't put the foundations inside the building.** Tier 0 (DNS, NTP) runs as plain systemd services installed by Ansible on *two* nodes behind a keepalived VIP — it does not depend on k3s being healthy.
- **No dependency on the lab.** GitOps source for the edge is the public GitHub `rpi-edge-cluster` repo (not GitLab CE on Proxmox), pulled over anonymous HTTPS, and delivery is **pull-based Flux on k3s**, not ArgoCD on OKD pushing to it. If OKD is off, the edge still reconciles.
- **Cattle, not pets.** Definition of done: wipe any node and rebuild it from the repo in < 30 min with zero hand-edits.
- **Wired only.** Wi-Fi and Bluetooth disabled via `config.txt` overlays.

### 2.1 Node roles

| Node | Role | Tier 0 | k3s |
|---|---|---|---|
| `edge-cp1` (Pi 4) | k3s server (single CP, embedded SQLite/kine) + heavier Tier 1 pods | — | server |
| `edge-w1` (3B+) | DNS/NTP primary (keepalived MASTER) | ✔ | agent |
| `edge-w2` (3B) | DNS/NTP secondary (keepalived BACKUP) | ✔ | agent |
| `edge-w3` (3B) | general agent | — | agent |

Rationale: Tier 0 deliberately *not* on `edge-cp1` so a control-plane wobble or upgrade can't take DNS with it. DNS/NTP traffic is tiny — 10/100 on W2 is irrelevant.

### 2.2 What will NOT run here

OKD/OpenShift (needs ~16 GB/node), ArgoCD on the edge (~1 GB+), NetBox (Postgres+Redis — stays on Proxmox as planned), anything storage-heavy (SD cards). Single-CP k3s is not HA — accepted: Tier 0 is outside it.

---

## 3. OS decision

| Option | Verdict |
|---|---|
| **Raspberry Pi OS Lite 64-bit (Debian 13 "Trixie")** | ✅ **Chosen.** Best firmware/hardware support for *all four* boards incl. 2015 Pi 3B; ships cloud-init on Trixie releases, so first boot is declarative. Debian base matches your Debian LXCs/VMs. |
| Ubuntu Server LTS arm64 | Viable, cloud-init native, but heavier on 1 GB nodes and Pi 3 is a second-class target. |
| Talos Linux | Great fit for your style, **but** Talos lists 2 GB as the minimum for a control-plane node and 1 GB for a worker — the Pi 3s would sit exactly on the floor with no headroom. Revisit if the Pi 3s get replaced. |
| Flatcar / Fedora IoT | Pi support too patchy for these boards. |

Kubernetes distro: **k3s** (single binary, SQLite datastore, runs on 1 GB). Install flags: `--disable traefik` (use `haproxy-edge` pattern / ingress-nginx later if needed), `--write-kubeconfig-mode 0640`, kubelet `--system-reserved` set so the OS survives memory pressure.

SD-card longevity: journald volatile / log2ram, `noatime`, zram swap (no SD swap). **Recommended:** move `edge-cp1` to a small USB 3 SSD (the only node with real write load).

---

## 4. Network placement (UniFi)

- **VLAN: existing `RPiCluster`, VLAN 90, `10.25.90.0/24`**, zone `rpi_cluster_isolated`, defined in `home-iac-udr`. Wired only, no SSID mapped. Needs a lockdown overhaul first (see PREREQUISITES-network.md). Wherever this doc says `edge-infra`, read VLAN 90.
- **Uplink: upstairs UniFi switch port 7**, already on the RPi Cluster port profile.
- **Addressing (changed 2026-12-16):** **static IPs on the hosts** (cloud-init) **plus** a matching fixed-IP entry on the UDR, both generated from one addressing file in git: `edge-cp1` `.11`, workers `.21–.23`, DNS/NTP **VIP** `.53` (keepalived), k3s LoadBalancer pool `.240–.254`. Full plan with growth room: PREREQUISITES §6. Static on the host means Tier 0 DNS and k3s don't depend on the router's DHCP.
- **Physical topology:** Pis → **Edimax ES-5800G (unmanaged)** → *one* uplink cable → UniFi switch port. Because the Edimax can't tag, the UniFi port does the VLAN work:
  - Port profile: **Native VLAN = `edge-infra`**, **Tagged VLAN management = Block All** (stops any tagged frames leaking through the dumb switch).
  - Enable storm control / port isolation features on that UniFi port if available; nothing else gets plugged into the Edimax.
  - 4 Pi ports + 1 uplink used → 3 spare for future edge kit (Pi-hole stays on the UDR by design). Port map: §4.3.
  - Record the Edimax in NetBox as an unmanaged device with a cable to the UniFi port — it won't appear in UniFi's topology map, so NetBox is the only place it's documented.

### 4.1 Edimax behind one upstairs UniFi port — trade-offs

| ✅ Pros | ❌ Cons → mitigation |
|---|---|
| Costs nothing; uses one UniFi port instead of four | **No PoE** → irrelevant: Anker powers everything, W2/W3 can't do PoE anyway |
| Hard VLAN boundary: an access-only uplink means nothing behind the Edimax can reach another VLAN at layer 2 | **No per-Pi visibility** (UniFi sees 4 MACs on one port; no per-port stats, can't disable one Pi's port) → node_exporter + NetBox cabling fill the gap |
| Pi-to-Pi traffic stays on the Edimax at 1 Gb/s and never touches the UDR | **Pi-to-Pi traffic isn't firewalled by the UDR** (same VLAN, local L2) → host nftables on each node (Phase 5) |
| One cable = one kill switch for the whole edge tier | **Anyone plugging into a spare Edimax port lands in `edge-infra`** → MAC restriction on the UniFi port |
| Tidy physical grouping upstairs | **No spanning tree on the Edimax**: a cable looped between two of its ports causes a broadcast storm → loop protection + storm control on the UniFi port |
| | Single 1 Gb/s uplink shared by all four → fine: real traffic is DNS, NTP, images, metrics |

### 4.2 Lockdown checklist (UniFi uplink port + VLAN)

- [ ] Port profile: **Native VLAN `edge-infra`, Tagged VLAN management: Block All**
- [ ] **Port security / MAC restriction:** allow only the 4 Pi MACs (from Phase 1); add a MAC here and in NetBox before adding any new device
- [ ] **Loop protection + storm control** on (broadcast/multicast/unknown unicast)
- [ ] VLAN has **no Wi-Fi SSID** mapped (wired only)
- [ ] **DHCP Guard:** only the UDR is a trusted DHCP server on `edge-infra`
- [ ] Zone firewall: `edge-infra` denied by default to internal networks; allows per §4 Firewall intent
- [ ] Leave jumbo frames off (the uplink path is MTU 1500)
- [ ] Known quirk: if the Pi 3B+ link flaps, turn off Energy-Efficient Ethernet on it (`dtparam=eee=off` in `config.txt`)
- **Firewall intent (UDR zone rules):**
  - `edge-infra` → Internet: 80/443 (apt, images), 123 (upstream NTP), 53 to upstream resolvers.
  - Lab VLAN(s) → `edge-infra` VIP: 53/udp+tcp, 123/udp.
  - Admin/trusted VLAN + Teleport VPN clients → `edge-infra`: 22, 6443.
  - `edge-infra` → anything else internal: **deny** by default.
- **DNS integration:** existing Pi-hole stays the household resolver and **conditionally forwards** the lab zone to the edge VIP. Lab zone records live in git and are deployed by Ansible (delivers the "Pi-hole local records as code" goal).
- Note: `homelab.local` overlaps mDNS (`.local`). Moving the edge zone to something like `lab.<your-domain>` (internal-only, split-horizon) is a natural follow-on now you own the domain.

### 4.3 Edimax port map

Cabled 2026-12-15 (photos in the [build log](evidence/README.md)). Pis count down from port 8; the uplink sits at
the other end, next to the DC-in jack.

| Edimax port | Cable colour | Goes to |
|---|---|---|
| 8 | black | `edge-cp1` (Pi 4) |
| 7 | red | `edge-w1` (Pi 3B+) |
| 6 | blue | `edge-w2` (Pi 3B) |
| 5 | grey | `edge-w3` (Pi 3B) |
| 4, 3, 2 | — | spare, empty |
| 1 | — | **uplink** to upstairs UniFi switch port 7; left unplugged until Step 6 |

No "EDGE ONLY" label or port blockers on the spare ports: nothing reaches VLAN 90 through a spare port once the
upstairs port 7 MAC restriction is on (§4.2).

---

## 5. Everything-as-code layout

```text
rpi-edge-cluster/                  # repo root
├── README.md                  # this doc
├── CHECKLIST.md               # work order
├── evidence/                  # SD test logs, build photos (Step 1)
├── netbox/                    # NetBox-as-code (Ansible netbox.netbox)
│   ├── inventory.yml
│   └── netbox-rpi-edge.yml
├── cloud-init/                # per-node first-boot (rendered from template)
│   ├── user-data.tmpl
│   └── network-config
├── ansible/
│   ├── inventory/hosts.yml    # (later: generated from NetBox dynamic inventory)
│   ├── site.yml
│   └── roles/{base,hardening,chrony,dns,keepalived,k3s_server,k3s_agent,node_exporter}
└── gitops/                    # Flux: clusters/edge/{infra,apps}
```

Flow: **addressing file / NetBox (intent) → cloud-init static IP (first boot) + UniFi fixed-IP entries → Ansible (host config, Tier 0, k3s) → Flux (everything in-cluster)**. Secrets via SOPS + age in the repo (no dependency on lab Vault).

---

## 6. Plan of action & timeline

Assumes evenings (~2 h) — **≈ 14 sessions, 4–5 weeks at a relaxed pace** (incl. network prerequisites).

| # | Phase | Steps | Exit criteria | Est. |
|---|---|---|---|---|
| 0 | **Decide + network prerequisites** | Close remaining questions; scaffold the repo layout (§5); run PREREQUISITES-network.md steps N0–N2 (drift check, lock port 7, Gateway block, DNS scoping). No purchases | Prereq P1 findings closed | 3–4 |
| 1 | **Wipe, test & verify** | Run the SD runbook (§8) on all four cards — wipe and health-test in one pass; Pi 4: reset/update EEPROM bootloader via Imager "Misc utility → Bootloader"; boot each, run §1.3, record serial/MAC/revision | 4 cards pass `f3read` with 0 corrupted sectors; specs confirmed; MACs captured; `get_throttled = 0x0` on the Anker | 1 (+ card wipe running in background) |
| 2 | **NetBox** | Run `netbox-rpi-edge.yml` (device types, devices, interfaces, tags); add VLAN, prefix, reserved IPs, VIP | NetBox = intended state | 1 |
| 3 | **Network** | Create VLAN/network on UDR, fixed-IP entries matching the static IPs, switch port profiles, zone firewall rules, Pi-hole conditional forward placeholder | Node comes up on its static IP on the correct VLAN; rule tests pass | 1 |
| 4 | **Flash** | Render `user-data` per node (hostname, user, SSH key, no passwords); flash RPi OS Lite 64-bit with `rpi-imager` CLI (or `dd` + copy cloud-init files onto bootfs) | All 4 nodes SSH-reachable by key, by hostname | 1 |
| 5 | **Ansible baseline** | `base` + `hardening`: disable Wi-Fi/BT, unattended-upgrades, journald volatile, zram, sshd hardening, nftables host fw, node_exporter | `ansible-playbook site.yml` idempotent (2nd run = 0 changed) | 2 |
| 6 | **Tier 0** | chrony (W1/W2 serve NTP), authoritative DNS for lab zone (e.g. CoreDNS file plugin, zone from git), keepalived VIP; switch Pi-hole forward to VIP | Kill W1 → VIP fails over, lab still resolves | 1–2 |
| 7 | **k3s + Flux** | `k3s_server` on CP1, `k3s_agent` on W1–W3 (with system-reserved), kubeconfig added to your unified config as context `kedge`; bootstrap Flux from GitHub | `kubectl --context kedge get nodes` all Ready; Flux reconciling | 1–2 |
| 8 | **Tier 1 + DR proof** | Uptime Kuma or blackbox-exporter probing lab endpoints, alerting (e.g. ntfy); **chaos test:** wipe W3 SD, rebuild from repo, time it | Rebuild < 30 min, no hand edits | 1 |

Later (Tier 2 / backlog): Pi 4 → USB SSD boot; PXE/iPXE (or matchbox) on edge for bare-metal OKD installs on the HP minis; multi-arch image builds in Tekton targeting the edge; register `kedge` in Backstage as a "tier: edge" cluster.

---

## 7. Decisions & open questions

### Decided (2026-12-13)

- Power: **Anker PowerPort 6** for all four Pis + switch; monitored per §1.5.
- Switching: **Edimax ES-5800G V3** as dedicated edge switch, one uplink into a UniFi access port. No PoE.
- SD cards: **reuse all four** after wipe + full-surface test (§8). CP1 stays on SD for now; USB SSD is a later option (would need its own PSU — see §1.4).
- Pi 4 heatsink: **deferred**; fit if §1.5 alerts fire.
- Pi-hole: **separate fifth Pi, plugged directly into the UDR — stays there**, untouched by this project. It remains the household resolver and conditionally forwards the lab zone to the edge VIP. (Keeping it off the Edimax is a plus: household DNS doesn't share fate with the edge PSU/switch.)
- UPS: **none**. NUT dropped from Tier 1. Consequence: a power cut is a hard power-off for every Pi, the main SD-corruption risk. Mitigated by journald volatile + `noatime` (few writes in flight) and, ultimately, by §9: a corrupt card is a 30-minute rebuild.
- Rebuild model: **SD card + cloud-init + Ansible + Flux** (§9). Network boot (PXE) **rejected for the edge**, earmarked for the lab instead (§9.4).
- Git: **public** GitHub repo `rpi-edge-cluster`; secrets encrypted with SOPS + age, never plaintext; Flux pulls over anonymous HTTPS, no deploy key (§10).

- VLAN: **existing VLAN 90 `RPiCluster` (`10.25.90.0/24`)**, uplink on **upstairs switch port 7**; overhaul per PREREQUISITES-network.md.

### Decided (2026-12-15, CHECKLIST Step 3)

- Internal domain: **`lab.<your-domain>`**, with **`edge.lab.<your-domain>`** for the Pis; never `.local`. The real domain isn't written in plaintext here (public repo).
- "RPi-4": a spare Pi that powers a Pico for small projects; not connected; parked in the Backlog, never on VLAN 90.
- Downstairs port 1: **disabled** in Step 4 PR 1 (unused; the cluster stays upstairs). The PS5 is on downstairs port 7: Home today, Entertainment once DNS is fixed.
- IPv6: **off on every network**.
- Pi-hole Infra VLAN: **after the edge is live**.
- NetBox: assumed not built; inventory stays as YAML in git until it is.

**Still open:** which zone Teleport VPN clients land in (N-06c).

---

## 8. Runbook: SD card wipe + health test

### 8.1 Can the existing cards be reused?

Yes — with a test, not on faith.

- **They're the right class of card.** All four are **A1**-rated (application performance class: ≥1500 random-read / ≥500 random-write IOPS at 4 KB). For an OS disk, random IOPS matter far more than the headline MB/s, and A1 is the meaningful bar. U1/V10 sequential ratings are irrelevant here.
- **They're not endurance-rated**, and their age and write history are unknown. SD cards expose no SMART data, so there's no way to *read* their health — only to *test* it by writing and reading back every sector.
- **Wear is mitigated by design:** journald volatile, `noatime`, zram (no swap on SD), and a light k3s footprint. The real mitigation is the "cattle" principle: a dead card is a 30-minute rebuild from the repo, not a recovery.
- **Watch item:** CP1's card takes the most writes (k3s SQLite datastore). If any card goes first, it'll be that one; the spare-card strategy is "rebuild onto whichever card passes".

### 8.2 Threat model for the wipe (be honest about what it achieves)

What's on the cards: the old cluster's PKI (CA key, service-account signing key), join token, kubeconfigs, any secrets in the datastore, SSH host keys, possibly Wi-Fi PSKs and old user password hashes.

- **The cluster is dead, so those certs/tokens are worthless once the new cluster has a new CA.** Rotation, not erasure, is what actually neutralises them.
- **Re-check reused secrets:** if the old nodes had your *current* Wi-Fi PSK, a reused SSH key, or a password you still use elsewhere — those are live. Rotate them regardless of the wipe.
- **Overwriting flash is "very good", not "guaranteed".** Wear-levelling and over-provisioning mean a few retired blocks can survive a full overwrite; recovering them needs chip-off forensics. For a home lab handing cards back to yourself, a full-surface overwrite is proportionate. If a card ever *leaves the house*, physically destroy it instead.

The method below does wipe and health test **in one pass**: it fills the entire user-addressable area with pseudo-random data, then reads it all back and verifies. Overwrite + bad-sector + counterfeit-capacity check, one tool.

### 8.3 Procedure (macOS — your MacBook)

Prereqs: `brew install f3` · a USB SD reader · ~45–60 min per card (V10 = ≥10 MB/s write; 32 GB fill is the slow bit). Run cards sequentially; it's a fine background job.

The scripted version is `scripts/sd-wipe-verify.sh`. It refuses the system disk, anything that isn't SD/removable/external media, and anything over 64 GB, and asks you to type the disk ID back. It works with a MacBook's built-in SD slot, which macOS reports as "Internal" but "Secure Digital". The manual steps are:

```bash
# 1. Insert ONE card. Identify it — triple-check. The wrong disk here is unrecoverable.
diskutil list physical
#    Note the identifier, e.g. /dev/disk4 (31.9 GB). Never disk0 (the Mac's SSD).
#    Built-in SD slot = "(internal, physical)"; USB reader = "(external, physical)".

# 2. Repartition the whole card as one FAT32 volume (destroys old partitions incl. bootfs/rootfs)
diskutil eraseDisk FAT32 PIWIPE MBRFormat /dev/disk4

# 3. Fill every free byte with pseudo-random test data (the wipe)
f3write /Volumes/PIWIPE

# 4. Read it all back and verify (the health test)
f3read /Volumes/PIWIPE
#    PASS = "Data LOST: 0.00 Byte" and 0 corrupted/changed/overwritten sectors
#    and capacity ≈ 29.7 GiB usable (a 32 GB card).
#    FAIL = any corrupted sectors, or capacity far below the label (counterfeit) → bin it.

# 5. Eject; label the card with its node name and test date.
diskutil eject /dev/disk4
```

Then flash Raspberry Pi OS straight over it in Phase 4 — Imager rewrites the partition table, so no extra step.

### 8.4 Linux alternative (if you'd rather do it from a Proxmox node / Linux box)

```bash
lsblk -o NAME,SIZE,MODEL,TRAN                 # identify, e.g. /dev/sdX (TRAN=usb)
sudo blkdiscard /dev/sdX || true              # TRIM whole card if the reader supports it
sudo f3probe --destructive --time-ops /dev/sdX   # fast fake-capacity/defect probe
sudo badblocks -wsv -t random /dev/sdX        # single random-pattern pass: overwrite + verify
```

### 8.5 Record the result

Add to each NetBox device's comments: `SD: <model>, wiped+tested <date>, f3: PASS (0 bad sectors)`. A card that later fails gets its device record updated, not forgotten.

---

## 9. How the edge is built and rebuilt (for future Tony)

### 9.1 Three tools, three jobs

There is no single "config from GitHub" magic. Three tools each own one layer, and all three read from the same git repo:

| Layer | Tool | When it runs | Who starts it | What it does |
|---|---|---|---|---|
| **1. Identity** (first boot) | **cloud-init** | Once, on the very first boot of a freshly flashed card | The Pi itself, reading `user-data` / `network-config` / `meta-data` files from the card's boot partition | Sets the hostname, creates `tony` with your SSH public key, turns off password login, wired DHCP only. Just enough for the node to be reachable by SSH. |
| **2. Host config** | **Ansible** | Whenever you run it (from your Mac) | **Push** — you run `ansible-playbook`, it SSHes into the Pis | Everything about the OS: hardening, Wi-Fi/BT off, journald, zram, chrony, DNS + keepalived (Tier 0), host firewall, monitoring, installs k3s and joins nodes. Idempotent — run it 10 times, same result. |
| **3. Workloads** | **Flux** (inside k3s) | Continuously, every few minutes | **Pull** — a controller in the cluster polls GitHub | Everything *inside* Kubernetes (Tier 1/2 apps). Commit to `gitops/` → Flux applies it. Someone hand-edits the cluster → Flux puts it back. |

"Pull their config from GitHub" means **layer 3 only**: the cluster fetches its desired state itself. That's why the edge keeps working when your Mac, GitLab or OKD are off — it doesn't wait to be told. Layers 1–2 are push: they only change when you deliberately run them.

### 9.2 Rebuilding a node (the target workflow)

```text
 make card NODE=edge-w2      # render cloud-init for w2, flash RPi OS to SD, copy files onto bootfs   (~5 min)
 → insert card, power on      # cloud-init: hostname, user, key, reboot                                (~3 min)
 make node NODE=edge-w2       # ansible-playbook site.yml --limit edge-w2 → baseline, Tier 0, k3s join (~10–15 min)
 → Flux reschedules pods      # nothing to do                                                         (~2 min)
```

≈ 20–30 minutes, mostly waiting, **zero clicks in a UI and zero decisions**. All the decisions were made once, in git.

Rebuilding the **whole cluster** is the same thing four times, then install Flux and point it at the repo once (anonymous HTTPS, CHECKLIST Step 10).

**Hot spare (recommended):** keep one tested SD card pre-flashed with RPi OS and *no* cloud-init identity. When a card dies: copy that node's rendered cloud-init onto the spare → boot → `make node`. Cuts the rebuild to ~15 min.

### 9.3 Why not click-ops?

| | Click-ops (Imager GUI, SSH in, edit files) | Code (cloud-init + Ansible + Flux) |
|---|---|---|
| First build | Feels quicker | Slower — you write the code once |
| Second build | Repeat everything; forget a step | `make card && make node` |
| "What did I change on W2 in March?" | Nobody knows | `git log` |
| Drift | Inevitable; nodes become unique pets | Ansible re-run / Flux reconcile removes it |
| Documentation | Separate, goes stale | The code *is* the documentation |
| Disaster | Recovery, from memory | Rebuild, from the repo |

The break-even is roughly the second rebuild. With SD cards and no UPS, there *will* be a second rebuild.

### 9.4 What PXE / network boot is — and why it's not for the edge

**PXE (Preboot eXecution Environment)** means a machine boots *from the network* instead of a local disk. At power-on the firmware asks DHCP "where do I boot from?", downloads a bootloader + kernel over TFTP/HTTP from a boot server, then either:

- **installs an OS to local disk** (automated install — how bare-metal fleets and OKD agent-based installs work), or
- **runs diskless**, with its root filesystem on the network (NFS/iSCSI).

Raspberry Pis do their own Pi-specific flavour of this (not quite standard PXE): the Pi 4 via its EEPROM boot order, the Pi 3B+ natively, the Pi 3B after a one-time OTP bit is set. It needs a TFTP server plus a proxy-DHCP responder (dnsmasq) alongside the UDR's DHCP, plus an NFS root per node.

| Pros | Cons |
|---|---|
| No SD cards at all → no card wear or corruption | **The boot server must be up before the Pis can boot.** Put it on Proxmox and the "always-on edge" now depends on the lab — exactly the dependency this design exists to remove. Put it on a Pi and that Pi needs an SD card anyway. |
| Rebuild = reboot; one central image | Diskless k3s is painful: containerd's overlay snapshotter doesn't run on an NFS root, so you'd need iSCSI or a local disk anyway |
| Central image management | Network hiccup = every node's root filesystem disappears |
| | Pi 3B 10/100 links make NFS-root slow |
| | More moving parts (dnsmasq proxy-DHCP, TFTP, NFS exports, per-node dirs) than the problem deserves |

**Verdict:** for the edge, SD + cloud-init + Ansible is quicker and has fewer dependencies. **PXE flips direction instead:** once the edge is stable, *it* becomes the always-on boot server for the **lab** — netbooting/installing the HP mini PCs for bare-metal OKD (backlog item, Tier 2). The edge serves PXE; it doesn't consume it.

---

## 10. What lives in git — and what's sensitive

`rpi-edge-cluster` is a **public** repo: anything committed in plaintext is readable by anyone, forever (history included).

| Item | In git? | How |
|---|---|---|
| cloud-init templates, Ansible roles, Flux manifests, docs | ✅ Plain | The point of the repo |
| Hostnames, internal (RFC 1918) IPs, VLAN IDs, subnets | ✅ Plain | Low sensitivity. Reconnaissance value only to someone already inside your network. Accepted in this public repo |
| MAC addresses | ✅ Plain | Low sensitivity; needed for UDR fixed-IP entries and port MAC restriction |
| Device serial numbers, real domain name | ⚠️ Keep out of plaintext | No need for them in public; serials go in NetBox, the domain is `<your-domain>` in docs |
| Your SSH **public** key | ✅ Plain | Public by definition |
| Static **public** IP, Cloudflare zone details | 🔒 **Encrypted only** — SOPS + age | This is what points an attacker *at* you. Never plaintext in this repo (`.sops.yaml` encrypts `public_ip` and `cloudflare_*` keys) |
| k3s join token, keepalived auth, Flux/GitHub tokens, Cloudflare API token, any password | 🔒 **Encrypted only** — SOPS + age | Files are committed encrypted; the age private key lives on your Mac (and backed up in your password manager), **never** in git. Flux decrypts in-cluster with its own age key, provided once at bootstrap |
| SSH **private** keys, age private keys | ❌ Never | Stay on your Mac / password manager |
| Flux Git credentials | ❌ None exist | The repo is public, so Flux pulls over anonymous HTTPS: no deploy key, no token in the cluster |

**Guard rails:** pre-commit hooks run `gitleaks` (plaintext secrets) and refuse unencrypted files under `*/secrets/`; `.sops.yaml` rules encrypt those files with the age key; GitHub secret scanning with push protection is the server-side backstop. See [`CONTRIBUTING.md`](CONTRIBUTING.md).
