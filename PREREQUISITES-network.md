# RPi Edge — Network Prerequisites (UDR / VLAN 90 review)

> Status: **DRAFT v0.1** (2026-12-13) · Reviewed: `tonydawson1000/home-iac-udr` @ `0e8c98f` (last commit 2026-04-23, "Added Postgres port (5432) and 8080 from 'internal' to 'homelab'")
> Scope: everything that must be true on the network **before** the Pis are plugged in (README Phase 3). Code review only: I can't see the live UDR, so every finding marked **[verify]** needs your eyeball in the portal.

---

## 1. What the code says VLAN 90 is today

| Aspect | In code (`home-iac-udr`) | Edge design needs |
|---|---|---|
| Network | `vlan_rpi_cluster` · VLAN **90** · `10.25.90.0/24` · purpose `corporate` | ✅ Keep VLAN 90 and the subnet (no renumbering) |
| DHCP | Enabled, pool `.100–.200`, DNS → Pi-hole (`var.pi_hole_dns_ip`) | ✅ Pool fine. Reservations and VIPs go outside the pool (§6) |
| Zone | Custom zone `rpi_cluster_isolated`, only VLAN 90 in it | ✅ Right shape |
| RPi → Internal | ALLOW tcp 80/443 and tcp/udp 53 → **entire Internal zone** | ⚠️ Too broad (N-03) |
| Internal (Home VLAN only) → RPi | ALLOW ICMP, tcp 80/443, tcp 22 | ⚠️ Missing 6443 and VPN clients (N-06) |
| HomeLab ↔ RPi | **Nothing** | ❌ Lab must reach edge DNS/NTP; edge must probe lab (N-06) |
| RPi → Gateway (UDR itself) | Nothing in code → zone default | ❌ Likely allow-all, incl. the UDR admin UI (N-02) |
| Port profile "VLAN - RPi Cluster" | `forward = "customize"`, native = VLAN 90, **no exclusions, no `tagged_vlan_mgmt`** | ❌ Likely trunks every VLAN tagged (N-01) |
| Switch ports on VLAN 90 | **Two:** downstairs port 1 "RPi Cluster" **and** upstairs port 7 "RaspberryPis (Cluster + RPi-4)" | ⚠️ Only upstairs port 7 is wanted (N-05) |

Upstairs port 7 is already on the RPi Cluster profile, so the Edimax uplinks to **upstairs switch port 7**. The VLAN exists; it needs locking down, not creating.

---

## 2. Findings

Severity: **P1** = fix before any Pi is plugged in · **P2** = fix during the build · **P3** = IaC hygiene (fix when convenient, before the next factory-reset rebuild).

### P1 — fix before the Pis go on the wire

**N-01 · The VLAN 90 port almost certainly trunks every VLAN [verify]**
`forward = "customize"` with no `excluded_network_ids` and no `tagged_vlan_mgmt` means the port carries VLAN 90 untagged *plus every other VLAN tagged*. Behind an unmanaged Edimax, anything that sends a tagged frame (a Pi with a VLAN sub-interface; one `ip link add` is enough) lands in Home, Work or HomeLab. That's VLAN hopping by configuration. **All seven port profiles share this pattern**, so the HomeLab ports (pve4–6) and Entertainment ports carry every VLAN too.
→ Fix: `forward = "native"` and/or `tagged_vlan_mgmt = "block_all"` on all access-port profiles; keep trunking only on switch-to-switch uplinks. For VLAN 90, add `port_security_enabled` + the 4 Pi MACs, and broadcast/multicast storm control.

**N-02 · The RPi zone can probably reach the UDR's own management [verify]**
In UniFi's zone-based firewall, a new custom zone defaults to *Block All* towards Internal/VPN/Hotspot/DMZ but *Allow All* to External **and Gateway**. "Gateway" is the UDR itself: web UI (443), SSH and its own DNS. Every Pi, or anything that compromises one, can attack the router's admin plane.
→ Fix: RPi → Gateway: allow UDP 67–68 (DHCP), ICMP; block everything else. Repeat for HomeLab, IoT, Guests, Entertainment.

**N-03 · RPi → Internal rules are zone-wide, not host-specific**
"Allow DNS → Internal" and "Allow HTTP/S → Internal" open port 53 and 80/443 to **every host** in Internal (Home and Work VLANs, Default/VLAN 1, possibly VPN clients), not just Pi-hole. The 80/443 rule has no stated purpose (Pi-hole's admin UI?).
→ Fix: DNS destination = Pi-hole IP only (address group). Drop RPi → Internal 80/443 unless a named need exists. Same pattern in `firewall_zone_policy_homelab.tf`.

**N-04 · Code says isolated VLANs use Pi-hole, but no rule lets them reach it [verify: drift or breakage]**
Guests, IoT and Entertainment hand out Pi-hole as DNS via DHCP, but their zones (`untrusted_internet`, `entertainment_isolated`) have **no** policy allowing 53 → Internal, where Pi-hole lives. One of three things is true:

1. DNS is broken for them and devices fall back to hard-coded resolvers (common for TVs/IoT), bypassing Pi-hole entirely;
2. someone (you, in March?) added the rule by hand in the portal → **drift**;
3. a firmware update changed zone defaults.

→ Fix: find out which (§3), then codify it: DNS → Pi-hole IP only. Optionally block outbound 53/853 to anything except Pi-hole to stop hard-coded-DNS bypass.

**N-05 · Two switch ports are live on VLAN 90**
Downstairs port 1 ("RPi Cluster") and upstairs port 7 ("Cluster + RPi-4"). The edge will only use upstairs port 7. An unused, enabled port on the cluster VLAN is an open door.
→ Fix: downstairs port 1 → a "Disabled" port profile (`forward = "disabled"`). Rename upstairs port 7 → "Port 7 - (RPi Edge — Edimax uplink)". **Q: what was "RPi-4" on port 7 — a sixth Pi?**
→ **2026-12-16:** UniFi Network 11 stores a `forward = "disabled"` profile as **allow all**, so that profile was deleted unused. Port 1 stays on the now locked-down RPi profile (VLAN 90 only, link down) until the 11.x way to disable a port is tested (CHECKLIST Step 4).

### P2 — needed by the edge design

#### N-06 · Missing policies for the "always-on edge" role

| # | Source → Destination | Port(s) | Why |
|---|---|---|---|
| a | HomeLab → RPi **(VIP only)** | 53 tcp/udp, 123 udp | Lab uses edge DNS + NTP |
| b | Home (admin) → RPi | 6443 tcp | `kubectl --context kedge` |
| c | VPN (Teleport) → RPi | 22, 6443 tcp | Remote admin; VPN zone membership not in code — [verify] |
| d | RPi → HomeLab | ICMP, 443, 8006, 6443 tcp | Tier 1 uptime/blackbox probes of the lab |
| e | RPi → External | 80/443 tcp, 123 udp | apt, container images, GitHub (Flux), upstream NTP. Default already allows; keep it explicit so the intent is in code |
| f | Internal → RPi | **remove** 80/443 until a service needs it | Least privilege; add per-service later |

**N-07 · Pi-hole lives on the "unused" Default VLAN, outside Terraform**
`network_vlan.tf` documents VLAN 1 (`10.25.1.0/24`) as "Default (Not Used)", yet Pi-hole on UDR port 1 is on it. The UDR `unifi_device` block (ports 1–5) is commented out, and the Default network isn't defined at all. The most critical DNS server in the house sits on the only unmanaged network, so every VLAN's DNS crosses into it.
→ Short term: codify the Default network (import it) and the UDR port overrides; fix the comment. Longer term (separate change, after the edge is live): a dedicated **Infra VLAN** (e.g. 5) for Pi-hole and other shared services, with its own zone.

**N-08 · Internal zone is flat (Home + Work + Default, possibly VPN) [verify]**
Built-in Internal → Internal is Allow All, so the **Work** VLAN (employer-managed laptops) can reach Home devices and Pi-hole's admin UI. Not an edge blocker, but it shapes where admin access *to* the edge comes from: rule N-06b should source **Home only**, never Work.
→ **Decided 2026-12-16:** a **Work Isolated** zone + dedicated Work SSID, internet only, blocked both ways from every other zone, public DNS (not Pi-hole). Scheduled as CHECKLIST Step 4b; see the *Work boundary rule* at the top of the checklist. The work laptop's wired port is upstairs port 3 (Work profile); the admin desk dock (upstairs port 2) is **not** Work: see N-21 in the checklist.

**N-09 · DNS naming and mDNS: decide before flashing**
Naming gets baked into hostnames, cloud-init (`fqdn:`), k3s TLS SANs and step-ca certificates, so it's expensive to change later.

- **`.local` is reserved for mDNS** (RFC 6762). `homelab.local` collides with Bonjour/Avahi; macOS (your MacBook) will try multicast first and resolution gets flaky. Raspberry Pi OS ships `avahi-daemon`, advertising `edge-w1.local` on the VLAN.
- No `domain_name` set on any UniFi network, so DHCP hands out no search domain.
- Pi-hole local records are hand-made (already a known to-do).

→ Decide (§5, Q1): recommend an internal-only subdomain of your real domain, e.g. **`lab.<your-domain>`**, with **`edge.lab.<your-domain>`** for the Pis. Never published in Cloudflare (internal split-horizon only); real public CA certs stay possible later via DNS-01 if you ever want them.
→ Set `domain_name` on VLAN 90 (and HomeLab). Disable avahi on edge nodes (Ansible). [verify] the UDR's **Multicast DNS** (mDNS reflector) setting doesn't include VLAN 90 (no reason for Bonjour to cross into the cluster VLAN).
→ Pi-hole: conditional forwarding for `edge.lab…` and `90.25.10.in-addr.arpa` → edge DNS VIP, once it exists.

**N-10 · IPv6 not addressed [verify]**
Every policy is `ip_version = "IPV4"`. If IPv6 is enabled on any VLAN (Zzoomm delivers native IPv6), isolation only holds for v4.
→ Confirm IPv6 is off on VLAN 90 (and the others), or mirror the policies for IPv6. Record the decision in code.

### P3 — IaC hygiene (the "rebuild from factory reset" promise)

| # | Finding | Fix |
|---|---|---|
| N-11 | Policies reference zones via `data "unifi_firewall_zone"` lookups by name, while the same config *creates* those zones as resources. On a fresh (factory-reset) apply the data sources read before the zones exist → the first apply fails or needs two runs. | Reference `unifi_firewall_zone.<name>.id` directly; keep data sources only for built-in zones (Internal). |
| N-12 | `insecure = true` (default): TLS verification to the UDR API is off, and the API key crosses that connection. | Issue the UDR a cert from step-ca (or pin its cert) and set `insecure = false`. |
| N-13 | State is local (`*.tfstate` ignored, good) but contains **every Wi-Fi passphrase in plaintext**. Where does it live and is it backed up? | Encrypted remote backend (e.g. S3 + KMS in your AWS account, or Terraform/OpenTofu state encryption), or at minimum an encrypted, backed-up location. |
| N-14 | `.terraform.lock*` is gitignored. | Commit `.terraform.lock.hcl`; it pins provider checksums (supply chain). |
| N-15 | Last apply ≈ 8 months ago; firmware + Network app updates since, plus possible portal edits. | Drift check (§3) before any change. |
| N-16 | VLAN IDs and names marked `sensitive = true`, so every plan shows `(sensitive value)` and diffs can't be reviewed, while the header comment documents the IDs anyway. | Un-mark IDs/names; keep passphrases, API key and MACs sensitive. |
| N-17 | README describes creating a Super Admin user, but the provider authenticates with an API key. | Document the API key's owner, scope and rotation; remove the stale user steps or mark them break-glass. |
| N-18 | Entertainment SSID: WPA3 + PMF disabled (presumably for TV/console compatibility). | Fine if intentional; add a comment saying so, so it doesn't look like an oversight. |

---

## 3. Drift check: code first, then eyeball

Do this **before** changing anything, so you know what's real.

### 3.1 Let Terraform tell you (5 minutes)

```bash
cd home-iac-udr
terraform init
terraform plan -refresh-only   # what changed in the UDR since the last apply (portal edits, firmware)
terraform plan                 # what Terraform would change to get back to code
```

Read the refresh-only output as "things someone did outside code". Anything there is either adopted into code or reverted, case by case; never blindly applied. Note: rules created by hand in the portal **won't** show up at all (Terraform only tracks what it created). That's what the eyeball is for.

### 3.2 Portal eyeball checklist (VLAN 90 focus)

| Where (UniFi Network app) | Check | Expected |
|---|---|---|
| Settings → Networks → *RPiCluster* | VLAN ID, subnet, DHCP range, DHCP DNS, domain name, IPv6, mDNS, IGMP snooping | 90 · 10.25.90.0/24 · .100–.200 · Pi-hole · (none yet) · **off** · **off** |
| Settings → Networks → *Default* | Subnet, what's on it | 10.25.1.0/24 · Pi-hole + device mgmt only |
| Settings → Security / Firewall → **Zone Matrix** | RPi row and column | Hand-made policies not in `firewall_zone_policy_rpi_cluster.tf` = **drift** |
| Zone Matrix: RPi → **Gateway** | Cell value | Today: probably "Allow All" (N-02) |
| Zone Matrix: Guests/IoT/Entertainment → Internal | Any DNS allow? | Answers N-04 |
| Zone Matrix: **VPN** zone | Which zone are Teleport clients in, and what can they reach? | Needed for N-06c |
| Port Manager → Upstairs switch → **Port 7** | Profile, Tagged VLAN Management, Port Security, Storm Control, STP/loop protection | Native 90 · *(today probably "Allow All")* · off · off |
| Port Manager → Downstairs switch → **Port 1** | Profile, is anything linked up? | Should become Disabled |
| Port Manager → UDR → Port 1 | Profile/network | Default (Pi-hole) |
| Settings → Networks → Global settings | Multicast DNS reflector: which VLANs | Not including 90 |
| Firewall Groups | Any groups not in `firewall_group_port_group.tf` | Drift |

Record anything unexpected as a row in this doc (§7) before fixing it. That record is the audit trail.

---

## 4. Proposed `home-iac-udr` changes (sketch)

> Attribute names for `unifi_port_profile` are from the `filipowm/unifi` docs. For zone-policy *address* targets (Pi-hole IP, VIP), confirm the exact attribute names against the provider docs for your pinned 1.0.0 before applying. Apply in small PRs, each with a `plan` reviewed first.

```hcl
# PR 1 — lock the edge port (N-01, N-05)
resource "unifi_port_profile" "port_profile_rpi_cluster_vlan" {
  name                  = "VLAN - RPi Edge (locked)"
  forward               = "native"
  native_networkconf_id = unifi_network.vlan_rpi_cluster.id
  tagged_vlan_mgmt      = "block_all"

  port_security_enabled     = true
  port_security_mac_address = var.rpi_edge_macs   # 4 Pi MACs, from Phase 1

  stormctrl_type          = "level"
  stormctrl_bcast_enabled = true
  stormctrl_bcast_level   = 5
  stormctrl_mcast_enabled = true
  stormctrl_mcast_level   = 5
}

resource "unifi_port_profile" "port_profile_disabled" {
  name    = "Disabled"
  forward = "disabled"
}
# downstairs_switch_poe → port 1 → port_profile_disabled
# upstairs_switch_poe   → port 7 → renamed "Port 7 - (RPi Edge — Edimax uplink)"
```

Then, as separate PRs:

- **PR 2 (N-01, all VLANs):** same `forward = "native"` / `tagged_vlan_mgmt = "block_all"` on the other access profiles.
- **PR 3 (N-02):** RPi → Gateway allow DHCP + ICMP, block the rest.
- **PR 4 (N-03, N-04):** Pi-hole address group; scope DNS rules to it; drop RPi → Internal 80/443.
- **PR 5 (N-06):** HomeLab → RPi VIP 53/123, Home → RPi 6443, VPN → RPi 22/6443, RPi → HomeLab probes.
- **PR 6 (N-09, N-10):** `domain_name` on VLAN 90; IPv6 decision.
- **PR 7 (N-11 – N-17):** hygiene.

---

## 5. Decisions needed from you

1. **Internal domain** (N-09): adopt `lab.<your-domain>` / `edge.lab.<your-domain>`, or another name? (Blocks cloud-init `fqdn`, which is currently `homelab.local` in the template.) **Decided:** `lab.<your-domain>` / `edge.lab.<your-domain>`.
2. **"RPi-4" on upstairs port 7**: what is it, and does it stay on VLAN 90? **Decided:** a spare Pi for a Pico; not connected; Backlog, not VLAN 90.
3. **Downstairs port 1**: OK to disable? **Decided:** yes (Step 4 PR 1); the cluster stays upstairs.
4. **Pi-hole → Infra VLAN**: now, or after the edge is live? (Recommend after; codify Default for now.) **Decided:** after.

---

## 6. VLAN 90 addressing plan (proposed)

**Decided 2026-12-16:** nodes get **static IPs** (set on the host by cloud-init) **and** a matching fixed-IP entry on the UDR. Blocks are sized so the last digit matches the node number, with room to grow.

| Range | Use | Today |
|---|---|---|
| `.1` | UDR gateway | ✓ |
| `.2–.9` | Network kit (e.g. a managed switch replacing the Edimax) | spare |
| `.10` | Reserved: **k3s API VIP** if the control plane ever goes HA (kube-vip) | spare |
| `.11–.19` | **Control plane**: `edge-cp1` = `.11` (cp2/cp3 → `.12`/`.13`) | `.11` |
| `.21–.29` | **Workers**: `edge-w1` = `.21`, `edge-w2` = `.22`, `edge-w3` = `.23` | `.21–.23` |
| `.30–.49` | Future node groups (storage, GPU/accelerator, etc.) | spare |
| `.50–.59` | **Service VIPs**: `.53` = edge DNS/NTP VIP (keepalived, W1/W2). Memorable on purpose | `.53` |
| `.60–.99` | Spare | spare |
| `.100–.200` | Dynamic DHCP pool (existing): anything unknown shows up here. Nothing static lives in it | ✓ |
| `.201–.239` | Spare | spare |
| `.240–.254` | k3s LoadBalancer pool (MetalLB/klipper; widened from `.240–.250`) | |

One addressing file in git is the source of intent. It feeds cloud-init (static IP on the host), `home-iac-udr` (UDR fixed-IP client entry, so the UDR names the node and never leases the IP), NetBox, and the DNS records (Pi-hole, then the edge zone).
**Host resolvers:** Pi-hole until Step 9; revisit once the edge VIP serves DNS (avoid a node depending on its own cluster to resolve).

---

## 7. Sequence & timeline (before README Phase 3)

| Step | Work | Est. |
|---|---|---|
| N0 | Drift check: §3.1 + §3.2 eyeball; record findings | 1 evening |
| N1 | Decisions §5; PR 1 (lock port 7, disable downstairs port 1) | 1 evening |
| N2 | PRs 3–4 (Gateway block, DNS scoping); verify Guests/IoT/TV DNS still works | 1 evening |
| N3 | PR 2 (tagged VLANs off on all access ports). **Touches every wired device, so do it at a quiet time with physical access**, port by port | 1 evening |
| N4 | PR 5–6 (edge policies, domain name, IPv6) and PR 7 hygiene | 1–2 evenings |

N0–N2 are **hard prerequisites** for plugging the Pis in; N3–N4 can overlap with README Phases 1–2 (card wiping, NetBox).

### Drift log

Step 2 checks were done through the UniFi Network API (read-only) on 2026-12-15, after the Network 11 state re-key
(CHECKLIST Step 2a). `terraform plan` reports no changes, so the rows below are what code and UDR *both* say, plus
what Terraform can't see.

| Date | Found | Action |
|---|---|---|
| 2026-12-15 | UniFi Network 11.1.61 re-keyed every object to UUIDs; state pointed at old IDs | **Fixed:** provider 1.1.0, 52 resources re-imported; `plan` clean (`home-iac-udr` `41c783c`) |
| 2026-12-15 | Config applied in July was never committed (Vault/Ollama groups and rules, port renames) | **Adopted:** committed as-is (`859dac6`); Ollama rules to review |
| 2026-12-15 | 3 orphan duplicate port profiles, one on Default with all VLANs tagged | **Reverted:** deleted by ID; 7 profiles remain |
| 2026-12-15 | Entertainment SSID moved onto the Default network (Internal zone), not in code | **Adopted as-is** with `prevent_destroy` + TODO (N-20); move back after N-04 is fixed |
| 2026-12-15 | Downstairs port 7 (game console) on Home, code said Entertainment | **Adopted:** Home for now; Entertainment after N-04 |
| 2026-12-15 | Provider doesn't detect switch port-override drift (upstairs ports 2/3/7 names differ) | **Known gap:** check ports in the portal after `devices.tf` changes; names left as they are |
| 2026-12-15 | **N-02 confirmed:** RPi → Gateway = Allow All (same for Untrusted Internet and Entertainment) | Fix in Step 4 PR 3 (RPi); others in Step 12 |
| 2026-12-15 | **N-04 confirmed:** Untrusted Internet and Entertainment → Internal = Block All, no DNS allow, yet DHCP hands them Pi-hole (on Default, in Internal) | DNS to Pi-hole is blocked for Guests, IoT and Entertainment: the likely root cause of the Sky DNS failure. Fix in Step 4 PR 4 |
| 2026-12-15 | **N-01 confirmed:** every port profile `forward = customize`, Tagged VLAN Management unset, no port security, no storm control | Step 4 PR 1 (port 7) and Step 12 PR 2 (the rest) |
| 2026-12-15 | **N-05:** downstairs port 1 and upstairs port 7 both on the RPi Cluster profile, both link-down, no clients on VLAN 90 | Disable downstairs port 1 in Step 4 PR 1; "RPi-4" isn't plugged in |
| 2026-12-15 | RPiCluster network: VLAN 90, `10.25.90.0/24`, DHCP `.100–.200`, DNS Pi-hole, IPv6 off, mDNS off, IGMP snooping off, no domain name | Matches §3.2; `domain_name` comes with PR 6a (N-09) |
| 2026-12-15 | **N-10:** IPv6 off on every network | No v6 policies needed while it stays off; record in code (PR 6a) |
| 2026-12-15 | mDNS reflector enabled for the Default network only | VLAN 90 already excluded; nothing to do |
| 2026-12-15 | Teleport VPN enabled; the VPN zone has no networks; RPi ↔ VPN = Block All | N-06c: confirm which zone Teleport clients land in, then add the rule |
| 2026-12-15 | Default network: UDR DNS (not Pi-hole), domain `localdomain`, mDNS on; not in Terraform | N-07, Step 12 |
| 2026-12-15 | Firewall groups: 10 in code, the same 10 on the UDR | No drift |
| 2026-12-16 | UniFi 11 stores a `forward = "disabled"` port profile as allow-all, and `customize` + `block_all` as `native` | `home-iac-udr` #3/#4: Disabled profile deleted; RPi profile written as `native`. N-05 follow-up open |
| 2026-12-16 | The UDR rejects "auto allow return traffic" on policies towards Gateway (400) | `home-iac-udr` #6: set `false` there; built-in Gateway → zone Allow All carries replies |
| 2026-12-17 | **N-04 confirmed by Pi-hole's own log:** 7 days with no queries from Guests, IoT or Entertainment; IoT devices used hard-coded resolvers | **Fixed:** `home-iac-udr` #9 (DNS → Pi-hole only); IoT starts in a no-block-lists Pi-hole group. First IoT queries seen within minutes |
| 2026-12-17 | N-03, N-06f, N-09, N-10, N-11 | **Fixed:** #8 (Pi DNS → Pi-hole only, 80/443 rules dropped), #10 (edge domain, IPv6 off in code), #11 (zone references); every re-plan clean |
