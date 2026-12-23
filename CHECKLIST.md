# RPi Edge + Home Network Refactor: Master Checklist

> Started 2026-12-14 · Tick in GitHub (edit → `[x]`) or locally. Each step's **Gate** must be true before starting the next.
> Details live in [`README.md`](README.md) (Pi build) and [`PREREQUISITES-network.md`](PREREQUISITES-network.md) (UDR/VLAN 90 findings `N-xx`).
> 🔌 = needs a Pi powered on · 🌐 = changes the live network (do at a quiet time, with physical access) · ⏳ = long-running, leave it going

**Golden rule:** no Pi is powered on *and* plugged into the network until **Step 4's gate** is green.

> ⛔ **Work boundary rule (decided 2026-12-16):** the employer-managed work laptop lives on the **Work Isolated** network/Wi-Fi only (Step 4b).
> No traffic in either direction between it and Home, the homelab, the edge, Pi-hole or the UDR UI: **not even for testing**. It gets internet only.
> Never: a temporary allow rule; moving the laptop onto Home/Wi-Fi "just for a minute"; RDP/SSH/kubectl/Terraform/Ansible from it into the homelab, or into it from home;
> homelab credentials, SSH keys, kubeconfigs or the age key on it; work credentials or repos on homelab machines. Prove isolation with a **personal** device, not the work laptop.
> If a step seems to need crossing the line, stop: it's a design problem, not an exception.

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

> **Order from here (2026-12-15):** 2b repo guardrails → finish the open Step 2 portal checks → Step 3 decisions → Step 4 PRs → power on the Pis.
> The portal checks are read-only but **must** be done before Step 4: they decide what the VLAN 90 PRs change.
> 2b goes first because Step 4 is the first change made by PR, and those PRs should run through the hooks.

- [x] `home-iac-udr`: commit `.terraform.lock.hcl` (N-14), remove its ignore line (`41c783c`)
- [ ] Un-mark non-secret variables (VLAN IDs and names) as `sensitive` so plans are readable (N-16)
- [x] `terraform plan` → drift found and reconciled in 2a; `plan` is now clean
- [x] Record the 2a findings in the drift log (PREREQUISITES §7): Network 11 UUID re-key, Entertainment SSID on Default, orphan port profiles, port 7 on Home, provider blind to port drift
- [x] Portal eyeball, PREREQUISITES §3.2 table, row by row (done by API 2026-12-15; results in the drift log); especially:
  - [x] RPiCluster network: VLAN 90, `10.25.90.0/24`, DHCP `.100–.200`, DNS = Pi-hole, IPv6 state, mDNS state *(matches; IPv6 off, mDNS off, no domain name yet)*
  - [x] Zone Matrix: RPi → **Gateway** cell (N-02), hand-made policies (drift), VPN zone membership *(Gateway = Allow All; no hand-made policies; Teleport zone still to confirm, N-06c)*
  - [x] Guests / IoT / Entertainment → Internal: is there a DNS allow? (N-04: answers "drift or broken") *(No: Block All. DNS to Pi-hole is blocked for all three: broken, not drift. Likely root cause of the Sky DNS problem)*
  - [x] Upstairs switch **port 7**: profile, Tagged VLAN Management, port security, storm control *(all VLANs tagged, no port security, no storm control: N-01 live; link down)*
  - [x] Downstairs switch **port 1**: anything linked? *(RPi Cluster profile, link down, nothing connected: N-05 live)*
  - [x] Global Multicast DNS (mDNS reflector): which VLANs *(Default only)*
- [x] Where does the Terraform state file live, and is it backed up? (N-13) Local on the Mac, backed up 2026-12-15; remote options reviewed later (Step 12)

### 2a. Reconcile after the UniFi Network 11 ID migration (one-off, direct to `main`)

Network 11.1.61 re-keyed every UDR object to UUIDs, so the old state pointed at IDs that no longer exist (22 "not found" errors).

- [x] UDR backup downloaded; copies of `terraform.tfstate` + `.backup` kept (2026-12-15)
- [x] Commit the applied-but-uncommitted July snapshot (port renames, Vault/Ollama port groups and rules, Entertainment SSID)
- [x] Delete the 3 orphan duplicate port profiles (Work, RPi Cluster, Guests-on-Default), by exact ID
- [x] Provider `filipowm/unifi` 1.0.0 → 1.1.0 (imports Network 11 UUIDs)
- [x] Re-key state: 52 `import` blocks, plan = 52 import / 0 add / 0 destroy, apply, then `plan` = no changes (done 2026-12-15: commits `859dac6` + `41c783c`)
- [x] Entertainment SSID codified exactly as live (on Default, WPA2, `prevent_destroy`), TODO to move it back to Entertainment
- [x] Downstairs port 7 (game console) stays on **Home** for now; move to Entertainment once Entertainment DNS works
- [ ] Known gap: the provider does not detect switch `port_override` drift, so check port names and profiles by API or by eye

### 2b. `home-iac-udr` repo guardrails (before any Step 4 PR)

Private repo on GitHub Free: **branch protection and rulesets are unavailable** (API returns 403, "Upgrade to GitHub Pro").
Mirror the `idp-rosa` setup as far as the free tier allows; enforcement is mostly client-side.

- [x] `.pre-commit-config.yaml` (`home-iac-udr` PR #1): pre-commit-hooks (incl. `detect-private-key`, `no-commit-to-branch main`), terraform fmt/validate/tflint/trivy, gitleaks, conventional-pre-commit (scopes for this repo)
- [x] Signed commits: already on locally (SSH signing); GitHub can show *Verified* but cannot **require** it
- [x] `cliff.toml` + `CHANGELOG.md` + `CONTRIBUTING.md`, `.gitattributes`, `.github/CODEOWNERS`, PR template (PR #2)
- [x] GitHub Actions PR checks (PR title, changelog, `terraform fmt`/`validate`, PR #2): run on the free minutes, **informational only** (cannot be made required)
- [x] Repo settings (free): squash merge only, delete branch on merge, Dependabot alerts (2026-12-15) + version updates for `terraform` and Actions (PR #2)
- [x] Not available free on private repos (accepted): rulesets/branch protection, required signatures/checks, secret scanning + push protection, CodeQL
- [x] Decided 2026-12-15: stay on **GitHub Free** (client-side discipline). Making it public is ruled out: it is a map of the home network
- [ ] `CLAUDE.md` linking this repo and `rpi-edge-cluster`; include the **Work boundary rule** (top of this checklist) so every session flags a crossing

### 2c. Pi-hole safety net (⏱ ~45 min; before Step 4 PR 4, which touches DNS)

Pi-hole is the household resolver and is entirely hand-made today: web UI only, **no backup**. Checked 2026-12-16 (unauthenticated API probe): it runs **Pi-hole v6** (config in `/etc/pihole/pihole.toml`, REST API at `/api`); the exact version needs a login. Goal: **everything as code**. This step only makes it safe and reachable by automation; nothing about how it behaves changes.

- [x] **SSH key login** (done 2026-12-16): a dedicated homelab key on the admin Mac (`~/.ssh/id_ed25519_homelab`, passphrase in the keychain) and a `Host pihole` entry (`HostName 10.25.1.2` so SSH works even when DNS doesn't, `User`, `IdentityFile`, `IdentitiesOnly yes`)
  - [x] Accounts checked: `root` locked, no default `pi` account, one admin user; admin password changed
  - [x] `authorized_keys` cleaned: old keys from another machine removed (Work boundary rule); only the homelab key remains
  - [x] **Turn off password SSH** (done 2026-12-17, after Backup 2): drop-in `/etc/ssh/sshd_config.d/10-key-only.conf` (`PasswordAuthentication no`, `KbdInteractiveAuthentication no`, plus `ChallengeResponseAuthentication no` for older OpenSSH, `PermitRootLogin no`); `sudo sshd -t`; `sudo systemctl reload ssh`; `sudo sshd -T` shows all three as `no`. Keep the first session open. **Test with connection sharing off**, or the test reuses the open session and passes falsely: `ssh -o ControlMaster=no -o ControlPath=none pihole 'echo KEY OK'` works, and `ssh -o ControlMaster=no -o ControlPath=none -o PubkeyAuthentication=no pihole` is refused. Fallback if locked out: keyboard + HDMI on the Pi
  - Never from the work laptop (Work boundary rule)
- [x] **Short-term home for backups (2026-12-16; checked 2026-12-17: not in a synced folder):** one private folder on the Mac (FileVault on) holding the UDR backups, old Terraform state and Pi-hole exports. **Make sure it isn't under `~/Desktop` or `~/Documents`** (iCloud "Desktop & Documents" sync is set up on this Mac) or any other synced folder. Only one copy for now (no Time Machine), so it's a stop-gap until N-24
- [x] **Backup 1: Teleporter** (settings, lists, local DNS, clients/groups) *(UI export done 2026-12-16)*:
  - UI: *Settings → Teleporter → Export* → downloads a `.zip`
  - or SSH: `cd /tmp && pihole-FTL --teleporter` writes the `.zip` in the current directory; copy it off with `scp`
  - Restore: *Settings → Teleporter → Import*, or `pihole-FTL --teleporter <file>.zip`
  - **Treat it as a secret:** it contains `pihole.toml` with the admin password hash. Keep it in the password manager or private, encrypted storage; **never** in this public repo
- [x] **Backup 1b: Unbound config** *(done 2026-12-16)*. Pi-hole forwards to a local **Unbound** recursive resolver, and Teleporter does **not** include its config: `ssh pihole 'sudo tar czf - /etc/unbound' > ~/Backups/pihole/unbound-$(date +%Y%m%d).tgz`
- [x] **Backup 2: whole SD card image** *(done 2026-12-17)* (the real safety net: OS, Pi-hole, Unbound, everything). Built-in macOS tools only (`diskutil`, `dd`, `hdiutil`); needs an SD card reader and free disk space bigger than the card. ⚠️ Household DNS is down while the Pi is off (about 20–40 min), so pick a quiet time
  1. Mac keeps working: `networksetup -setdnsservers "<service>" 1.1.1.1 9.9.9.9` (`networksetup -listallnetworkservices` lists the names)
  2. `ssh pihole 'sudo poweroff'`; wait until the green activity LED stops (the red power LED stays on); unplug the power; remove the card
  3. Card into the Mac. If macOS says the disk isn't readable, click **Ignore** (never *Initialize*)
  4. `diskutil list physical` → the disk the size of the card with a FAT `boot` and a Linux partition. The MacBook's **built-in SD slot shows as *internal*** (not external): confirm with `diskutil info /dev/diskN` → "Built In SDXC Reader", "Removable". `disk0` is the Mac's own drive: never that. **Check `N` twice**
  5. `diskutil unmountDisk /dev/diskN` → `sudo dd if=/dev/rdiskN of=<backup folder>/pihole-$(date +%Y%m%d).img bs=4m status=progress` (`Ctrl+T` shows progress if `status=` isn't supported)
  6. Sanity check: the `.img` is the card's size; `hdiutil attach -readonly -nomount <file>.img` lists the two partitions; `hdiutil detach /dev/diskM`
  7. `diskutil eject /dev/diskN` → card back in the Pi → power on → wait about 5 min (FTL reloads its query history first, and the web UI may not answer until it's done; the Pi has no clock battery, so the time jumps when it syncs and the logs look out of order)
  8. Test: `dig @10.25.1.2 bbc.co.uk +short` returns an address; `ssh pihole 'pihole status'` shows FTL listening and blocking enabled; the web dashboard loads; a phone browses normally
  9. Revert the Mac: `networksetup -setdnsservers "<service>" Empty`
  10. Then (DNS is back): `gzip <file>.img`; store privately (N-24)
- [ ] Find a **spare SD card** at least as big as the Pi-hole's card, to restore the image onto
- [x] Exact version (2026-12-16): Pi-hole core v6.6, web v6.6.1, FTL v6.9, **all latest**. Services: Pi-hole FTL + Unbound only. RAM 1 GB (≈660 MB available), disk 25% used. The OS install is several years old and hand-built → rebuild as code (N-25)
- [x] Updates *(done 2026-12-17: `full-upgrade` applied, no reboot needed)*: `pihole -up` isn't needed today (already latest). OS: `sudo apt update && sudo apt full-upgrade` **after** the SD image; reboot if `/var/run/reboot-required` exists. Run by hand for now; becomes an Ansible play below
- [x] **App password for automation** *(done 2026-12-17: in the Mac's login Keychain as `pihole-app-password` (this Mac only; copy it into Bitwarden below); API login tested)*: *Settings → Web interface / API → App password*. Use it for Ansible/API calls instead of the admin password; store it in the password manager (and SOPS-encrypted once that exists). Rotate it if it leaks
- [x] **Password manager: Bitwarden** (chosen 2026-12-17, free plan, EU region; the Passwords app only takes website logins). Needed before Step 5 (the `age` private key) and N-24 *(set up 2026-12-19)*:
  - [x] Account with a long master passphrase you can remember (Bitwarden's passphrase generator; KDF Argon2id, the default), plus **two-step login** with an authenticator app on the phone (not SMS, not Bitwarden's own). **Recovery code** written on paper and kept at home, not on the Mac
  - [x] Install the Mac app, the browser extension and the phone app (biometric unlock; vault timeout → Lock). The browser's and the phone's own password managers are off, so nothing else saves the master password
  - [x] Move in (a `Home Infra` folder): the Pi-hole admin password, the Pi-hole app password, the UDR admin login and API key, plus a copy of `home-iac-udr`'s git-ignored `terraform.tfvars` (its only other copy is on the Mac). Later: the `age` private keys (Step 5, N-24) as Secure notes
  - [x] Personal and home only: nothing from the work laptop or work accounts goes in (Work boundary rule)
  - [x] First **encrypted export** (`.json`, password protected) stored privately off the vault; repeat after big changes
- [ ] **Rename `home-iac-udr` → `home-iac`** (near future, once `pihole/` exists):
  - [ ] Optionally move the UDR Terraform into `udr/` first (local state moves with it: `terraform init` in the new folder, then `plan` must show no changes)
  - [ ] Rename on GitHub (old URLs redirect, but don't rely on that), then `git remote set-url origin git@github.com:<owner>/home-iac.git` and rename the local folder
  - [ ] Update the references: this repo's docs, `CLAUDE.md`, the PR template and CONTRIBUTING, Dependabot `directory` paths, CI working directories, and the pre-commit commit scopes (add `pihole`)

**Gate:** two backups exist off the Pi (Teleporter + SD image); SSH by key works and password SSH is off; version recorded. ✅ Met 2026-12-17

#### Later: Pi-hole as code (Step 7b for the edge names, Step 12 for the rest)

Ansible over SSH + the v6 API, from the private repo: `pihole.toml` settings (upstreams, conditional forwarding, `dns.hosts`, `dns.cnameRecords`), adlists, groups and clients, the update play (`pihole -up` + OS), and a **scheduled Teleporter export** copied off the Pi. After that, no more changes in the web UI: the UI is for looking, not changing.

**Gate:** drift log filled in; every drift item marked *adopt into code* or *revert*.

---

## Step 3 — Decisions (alongside Step 2)

- [x] **Internal domain** (N-09): `lab.<your-domain>`, with `edge.lab.<your-domain>` for the Pis. Never `.local`. The real domain stays out of plaintext in this public repo (render it from a SOPS-encrypted value)
- [x] What is **"RPi-4"** on upstairs port 7? A spare Pi that powers the Pico (advent calendar, mini projects); not connected now. Ignored for now, see Backlog
- [x] OK to **disable downstairs port 1** (N-05)? **Yes:** it was only there in case the cluster lived downstairs (no plans to). The PS5 is on downstairs **port 7** (Home today, Entertainment once DNS is fixed)
- [x] **IPv6** on VLAN 90 (N-10): **off everywhere** (it is today); revisit only if something needs it
- [x] Pi-hole → dedicated **Infra VLAN**: **after the edge is live** (Step 12)
- [x] Is **NetBox** built yet? Assume **not** (it may exist as a VM on Proxmox: check later). NetBox records stay as YAML in git (Step 5); the playbook runs when NetBox exists; it doesn't block the build

**Gate:** all six answered and noted in README §7. ✅ 2026-12-15

---

## Step 4 — Network P1 fixes for VLAN 90 (🌐 1–2 evenings) — *must be done before power-on*

Small PRs to `home-iac-udr`, each `plan` → review → `apply` → verify.

- [x] **PR 1 (N-01, N-05):** upstairs port 7 profile → `forward = "native"`, `tagged_vlan_mgmt = "block_all"`, storm control on. Port security **not yet** (MACs unknown until Step 6). *(Applied 2026-12-16, `home-iac-udr` #3 + #4; re-plan clean)*
  - [x] Verify (API): port 7 profile is native VLAN 90, tagged = Block All, storm control 1000 pps broadcast/multicast
  - [ ] ~~Downstairs port 1 → `Disabled` profile~~ **Didn't work:** UniFi Network 11 stored a `forward = "disabled"` profile as **allow all** (every VLAN, Default native). No port used it; deleted in #4. Port 1 stays on the locked-down RPi profile (VLAN 90 only, link down) for now
  - [ ] **N-05 follow-up:** find how 11.x disables a port (likely a setting on the port itself, not a profile); test on downstairs port 1, check via the API that it carries nothing, then codify. Also check the provider can express it
  - [ ] Rename upstairs port 7 → "RPi Edge — Edimax uplink" in the portal (optional; the provider doesn't push port names)
- [x] **PR 3 (N-02):** RPi zone → Gateway: allow DHCP (UDP 67) and ICMP, block everything else (logged). *(Applied 2026-12-16, `home-iac-udr` #5 + #6; re-plan clean; API order: DHCP, ICMP, Block All, then the built-in Allow All)*
  - Lesson: the UDR rejects "auto allow return traffic" on policies towards Gateway (400); keep it `false` there
- [x] **PR 4 (N-03, N-04):** Pi-hole address group; RPi → Internal DNS scoped to **Pi-hole IP only**; drop RPi → Internal 80/443; drop Internal → RPi 80/443 (N-06f) *(Applied 2026-12-17, `home-iac-udr` #8; re-plan clean)*
  - [ ] **Now unblocked by PR 4b:** move downstairs port 7 (the game console, Home today) to the Entertainment profile, and the Entertainment SSID back onto the Entertainment VLAN (N-20). Pick a time nobody is gaming or streaming: each device drops off and has to get a new address
  - [x] **PR 4b:** Guests, IoT and Entertainment → Pi-hole DNS (TCP/UDP 53, Pi-hole only) *(Applied 2026-12-17, `home-iac-udr` #9; re-plan clean)*. Before it, Pi-hole's 7-day log had **no** queries from these networks: IoT devices were falling back to hard-coded resolvers. In Pi-hole, the IoT subnet sits in a **no-block-lists group** until N-22 adds lists in stages; Guests and Entertainment get normal blocking
  - [ ] Verify: a phone on Guests, a TV/Sky on Entertainment and a smart plug on IoT still resolve names
- [x] **PR 6a (N-09):** `domain_name` on VLAN 90 = the Step 3 domain; mDNS reflector excludes VLAN 90; IPv6 per Step 3 *(Applied 2026-12-17, `home-iac-udr` #10: the domain comes from a git-ignored variable that rejects `.local`; mDNS off on VLAN 90 and IPv6 off on all 7 networks now written in code; re-plan clean)*
- [x] **N-11:** policies reference `unifi_firewall_zone.<x>.id`, not data lookups (so a factory-reset apply works first time) *(2026-12-17, `home-iac-udr` #11; plan: no changes. Only the built-in Internal and Gateway zones are still looked up)*
- [x] Commit the drift-log outcomes *(2026-12-17, PREREQUISITES §3 drift log)*

**Gate:** `terraform plan` clean (no diff); port 7 locked to VLAN 90 untagged only; RPi → Gateway blocked except DHCP/ICMP. ✅ **Pis may now be powered on.** **Met 2026-12-17** (re-plan clean after #11; port 7 and RPi → Gateway verified via the API)

### 4b. Work Isolated network + Wi-Fi (N-08) — 🌐 1 evening, **not** an edge gate; any evening after PR 1

**Priority (decided 2026-12-18): build it over Christmas 2026.** From **January 2027** the work laptop only ever joins the Work network (Wi-Fi or its wired port), never Home.

The Work VLAN (15) already exists, but it sits in the **Internal** zone (Internal → Internal is Allow All), hands out **Pi-hole** for DNS and has **no SSID**; its wired port profile is on no port.
Target: the work laptop reaches the internet and nothing else, and nothing at home reaches it. See the **Work boundary rule** at the top.

- [x] Where is the work laptop today (which SSID / VLAN)? Check the UDR client list (read-only) before changing anything *(2026-12-18: on the **Home** Wi-Fi: the crossing this step removes)*
- [x] **PR W1 — zone:** new custom zone **Work Isolated** holding only the Work VLAN; remove Work from Internal and from every existing policy's `network_ids` *(Applied 2026-12-18, `home-iac-udr` #13: 17 policies; the Work network left Internal; re-plan clean)*
  - [x] Work → External (internet): **Allow**
  - [x] Work → Gateway: **Block**, except DHCP (UDP 67–68); this also blocks the UDR admin UI and SSH from Work
  - [x] Work → Internal, HomeLab, RPi edge, Untrusted, Entertainment, VPN: **Block All**
  - [x] Every other zone (Internal, HomeLab, RPi edge, Untrusted, Entertainment, VPN) → Work: **Block All** (no RDP, SSH, SMB, ping into the laptop). Set each one **explicitly** in Terraform; don't rely on the controller's defaults
  - [x] Intra-zone Work → Work: Block All (another Work device can't reach the laptop at L3; Wi-Fi client isolation covers L2)
- [x] **PR W2 — network:** Work VLAN DHCP DNS → **public resolvers**, not Pi-hole (Pi-hole is on the home side; the laptop's own VPN/DNS takes over when connected); mDNS reflector **excludes** Work; IPv6 stays off; no Pi-hole/local `domain_name` *(Applied 2026-12-18, #14: **Quad9**; review in the new year if anything breaks)*
- [x] **PR W3 — Wi-Fi:** a dedicated **Work SSID** (name and passphrase in the private repo's tfvars only) on the Work VLAN: WPA3 (or WPA2/WPA3 transition if the laptop needs it), PMF required, **client device isolation on** *(Applied 2026-12-18, #16: WPA3 only, PMF required, client isolation. Needed **Wireless Meshing off** first (#15): with meshing on, the UDR allows only 4 Wi-Fi networks per band, and all 4 were in use)*
- [x] **Wired (decided 2026-12-16):** upstairs port 3 "(Work Laptop)" is the work laptop's wired port → Work port profile with `tagged_vlan_mgmt = "block_all"` + storm control (N-01 pattern). It's on the **Home** profile today, so **don't plug the work laptop into it until this is applied** *(Applied 2026-12-18, `home-iac-udr` #17: profile locked down by Terraform; port 3 set once in the portal (the provider doesn't see port changes; IGMP snooping prompt: Keep Current); re-plan clean)*
  - [ ] Signal check 2026-12-18: the upstairs office is weak on Wi-Fi (about −87 to −92 dBm for every device), so the wired port is the dependable option for the work laptop
  - [ ] Upstairs port 2 (the office dock) is **not** work: it's the home admin desk. Leave it on Home until N-21 decides; it must never carry the Work VLAN
- [ ] VPN (Teleport) clients: confirm they can't reach Work (ties into the Step 12 Teleport review)
- [ ] **Remove work-laptop trust from the home side** (any evening; no network change):
  - [ ] Sweep every homelab host (Proxmox nodes, mini PCs, the flight tracker Pi, anything else with SSH) for work-laptop keys in `authorized_keys`; remove them and install the homelab key instead. Pi-hole done 2026-12-16
  - [ ] Review the keys on the **personal GitHub account**: remove any work-laptop key (auth or signing) and any device key that's no longer needed; if a device needs one repo, give it a deploy key instead
  - [ ] On the work laptop itself: remove any homelab private keys and `~/.ssh/config` entries pointing at home addresses
- [ ] **Work laptop tidy-up** (after the move, January 2027): remove personal and homelab files, personal OneDrive/cloud accounts and anything else personal from it. **Done from the work side** (the work laptop and its own work tooling), not from this repo or the home Claude setup: separation runs both ways
- [x] 🌐 Move the laptop to the Work SSID; forget the Home SSID on it *(2026-12-18: on Work, browsing and work VPN OK; no Pi-hole queries since)*
- [x] **Verify with a personal phone/laptop on the Work SSID** (then forget the network on it): *(2026-12-18, personal phone, then forgotten)*
  - [x] Internet works; DNS resolves via the public resolvers
  - [ ] Can't reach: Pi-hole, the UDR UI/SSH, a Home device, a HomeLab host, the edge VIP *(2026-12-18: Pi-hole (name and IP) and a homelab service tested: unreachable. Still to try: the UDR UI; the edge VIP once it exists)*
  - [ ] From a Home device: can't ping/RDP/SSH the Work device's IP *(Internal → Work Block All confirmed via the API; not yet tried by hand)*
- [x] `terraform plan` clean after each PR

**Gate:** Work traffic leaves only for the internet; nothing at home can open a connection to it. ✅ **Met 2026-12-18** (Wi-Fi and the wired port; the work laptop is on Work).

---

## Step 5 — Addressing & inventory as code (1 evening)

- [x] Fill `netbox/netbox-rpi-edge.yml` → set `site`; serials/MACs come in Step 6 *(done 2026-12-20: site `Home`, location `Upstairs office`; reads `addressing.yml`; adds device types, roles, the `edge` k3s cluster, the Edimax as `edge-sw1` with its cabling, VLAN, prefix, IP ranges and VIPs. Render-tested with a dummy domain; not yet run against a NetBox)*
- [x] Record the VLAN 90 plan (PREREQUISITES §6) in **one addressing file** in git (`addressing.yml`, 2026-12-20): `edge-cp1` `.11`, `edge-w1–w3` `.21–.23`, DNS/NTP VIP `.53`, LB pool `.240–.254`, k3s API VIP `.10` reserved
- [ ] Names: `edge-cp1.edge.lab.<your-domain>` etc. (Step 3), rendered from the same file. **Decided 2026-12-20:** keep `edge-cp1` / `edge-w1–3` (unique short names beat a tidy FQDN); VIPs get **service** names: `api` (.10), `dns` + `ntp` (.53), later `*.apps`
  - [x] Create `secrets/site.yaml` (SOPS) with `base_domain`: the playbooks and cloud-init read the domain from it *(2026-12-20; `.*domain.*` added to `encrypted_regex` so the name is encrypted)*
- [ ] Run the NetBox playbook (if NetBox exists); otherwise commit the YAML and move on
- [x] Generate an `age` key for SOPS; back up the private key in Bitwarden (a Secure note); add `.sops.yaml` (age **public** key as recipient) to `rpi-edge-cluster` (the `gitleaks` and SOPS pre-commit hooks are already in place) *(done 2026-12-20: a post-quantum `age1pq1…` key, age 1.4 / sops 3.13; `SOPS_AGE_KEY_FILE` set in `~/.zshrc` because sops on macOS looks in `~/Library/Application Support` by default)*
  - [x] Round trip: on the Mac, `sops -d gitops/secrets/sops-canary.yaml` prints the canary value (the file was encrypted without the private key) *(passed 2026-12-20)*

**Gate:** intended state for VLAN 90 exists in git.

---

## Step 6 — Flash & first boot (🔌 1 evening)

- [x] Render cloud-init per node: `make cloud-init` → `build/cloud-init/<node>/` (`user-data`, `network-config`, `meta-data`; admin user `tdawson`, the homelab key, the static IP, the domain from `secrets/site.yaml`)
- [x] Render `network-config` per node with its **static IP** from the addressing file (`/24`, gateway `.1`, DNS = Pi-hole for now). Static from first boot, so no DHCP step *(templates and `cloud-init/render.yml` added 2026-12-20)*
- [x] Pi 4 only: update the EEPROM bootloader first (Imager → Misc utility → Bootloader) using `cp1`'s card, then re-flash that card *(bootloader 2026-11-17, `rpi-eeprom-update`: up to date)*
- [x] Flash Raspberry Pi OS **Lite 64-bit** (Trixie) to each card; copy `user-data`, `network-config`, `meta-data` onto bootfs
- [x] Plug Edimax **port 1** → upstairs switch **port 7**. Insert cards. Plug the Anker into the wall
- [x] Each node appears in the UniFi client list on VLAN 90 at its **static IP** (`.11`, `.21–.23`), not from the `.100–.200` pool; SSH by key works; password login refused. A node in the pool means its `network-config` didn't apply *(2026-12-20: all four first time, behind upstairs port 7; `cloud-init status: done`; FQDNs correct; `Permission denied (publickey)` with password auth; no names on the UDR yet: they come from the fixed-IP entries in Step 7)*
- [x] Run README §1.3 on each node and record: model, **revision code (confirms Pi 4 RAM)**, serial, **MAC**, `get_throttled`, temperature
  - [x] `edge-cp1` · Pi 4 Model B Rev 1.4 · rev `c03114` · RAM **4 GB** (3.7 GiB usable; sticker confirmed) · serial `10000000f3bb03d3` · MAC `e4:5f:01:49:e6:da` · 1000 Mb/s · throttled `0x0` · 34.5 °C
  - [x] `edge-w1` · Pi 3 Model B+ Rev 1.3 · rev `a020d3` · serial `00000000f594aa7c` · MAC `b8:27:eb:94:aa:7c` · 1000 Mb/s · throttled `0x0` · 34.3 °C
  - [x] `edge-w2` · Pi 3 Model B Rev 1.2 · rev `a02082` · serial `000000009bf8b25a` · MAC `b8:27:eb:f8:b2:5a` · 100 Mb/s · throttled `0x0` · 38.1 °C
  - [x] `edge-w3` · Pi 3 Model B Rev 1.2 · rev `a02082` · serial `00000000b6b9dd46` · MAC `b8:27:eb:b9:dd:46` · 100 Mb/s · throttled `0x0` · 37.0 °C
- [x] Any `get_throttled` ≠ `0x0` → swap cable or port first (README §1.5) *(all `0x0` on the Anker)*

**Gate:** 4 nodes reachable by SSH key; MACs and serials captured. ✅ **Met 2026-12-20** (Debian 13, kernel 6.18.65, aarch64 on all four)

---

## Step 7 — Lock it to the known MACs (🌐 30 min)

- [x] `home-iac-udr`: **reserve** the static IPs: a `unifi_user` fixed-IP entry per node (MAC → `.11`, `.21–.23`, named `edge-cp1` etc.), so the UDR shows the names and never hands those IPs out
- [x] **UDR tidy-up** (found via API 2026-12-16; recheck once the MACs are known):
  - [x] No old UDR client entries match the 4 Pis' Raspberry Pi MAC prefixes (they were likely forgotten); confirm against the real MACs from Step 6 and remove any stale names or fixed IPs
  - [x] Two stale fixed IPs sit **inside the VLAN 90 dynamic pool**: the spare RPi-4's (last seen July) and an old Proxmox host entry (that host now lives on HomeLab). Remove both (the RPi-4 gets a new home per the Backlog)
  - [x] UDR local DNS records: none today; keep it that way (Pi-hole owns local DNS)
- [x] Port 7 profile: `port_security_enabled = true` + the 4 MACs (home-iac-udr #19, applied 2026-12-20)
- [ ] NetBox: serials, MACs, IPs, cables → status `active`
- [x] Reboot all 4 → each comes back on its static IP and shows by name in the UDR (passed 2026-12-20)
- [ ] Test: a laptop (personal, never the work one) plugged into a spare Edimax port gets **no** connectivity

**Gate:** only the 4 Pis can use port 7; addresses are fixed; NetBox matches reality.

### 7b. Node names in Pi-hole, as code + tidy the hand-made records (30–60 min)

- [x] Quiz answered 2026-12-16: **v6**; managed in the web UI only (SSH works); **no backup** → Step 2c first
- [ ] Take a **fresh Teleporter export** (Step 2c) before changing anything
- [ ] **Export and review every hand-made record** (A/AAAA "Local DNS" and CNAMEs). For each: keep (move into code), update, or delete. Watch for old names for these Pis, the old `homelab.local` names (N-09: never `.local`) and IPs that no longer exist
- [ ] **Records as code:** A + PTR records for `edge-cp1`, `edge-w1–w3` and the VIP, generated from the addressing file and pushed by **Ansible** (v6: `dns.hosts` in `pihole.toml` via `pihole-FTL --config`, or the API with the app password), from the private Pi-hole repo (Step 2c). Hand edits in the Pi-hole UI stop here
- [ ] Verify from Home: `edge-cp1.edge.lab.<your-domain>` resolves, and reverse lookup of `10.25.90.11` returns the name
- [ ] The full Pi-hole hygiene overhaul stays in Step 12; this step only covers the edge names and the clean-up of old records

---

## Step 8 — Host baseline with Ansible (🔌 2 evenings)

- [x] Inventory from NetBox (or a static `hosts.yml` for now): static `ansible/inventory/hosts.yml`, checked against `addressing.yml` on every run
- [x] `base` + `hardening`: Wi-Fi/BT off, unattended-upgrades, journald volatile, `noatime`, zram, sshd hardening, nftables host firewall, **avahi disabled**
  - Found at first boot (2026-12-20): an IPv6 link-local address is still on eth0 (NetworkManager `ipv6.method ignore`), so disable IPv6 with sysctl; sshd has `PermitRootLogin without-password` (root is locked, but set `no`); `wlan0` exists but is rfkill-blocked (turn it off in `config.txt`: `dtoverlay=disable-wifi`, `disable-bt`). All three fixed and checked after reboot
  - Already Pi OS defaults, now asserted: `noatime` on `/`, zram swap (`rpi-swap`), journald volatile (pinned, capped 48M)
  - Host firewall: own nftables table, SSH from Home + VLAN 90, `:9100` from Home, HomeLab and VLAN 90. The UDR still blocks `:9100` from other VLANs: add a HomeLab → RPi Cluster :9100 rule in `home-iac-udr` when Prometheus exists
- [x] `rpi_health`: temperature + throttle logging every 5 min (journald now, Prometheus later). This is the **Pi 4 heatsink tripwire**. Also exported as `rpi_*` node_exporter metrics. Idle 2026-12-21: 43–56 °C, `throttled=0x0` on all four
- [x] `node_exporter` (Debian package, textfile collector on)
- [x] Second run reports 0 changed (idempotent): 2026-12-21, all four nodes

**Gate:** all nodes converge; health logging visible in `journalctl`. ✅ Met 2026-12-21 (`make baseline`)

---

## Step 9 — Tier 0: DNS + NTP on the edge (1–2 evenings)

- [x] chrony on W1/W2 serving NTP; authoritative DNS for the edge zone (zone file from git); keepalived VIP `.53`
  - CoreDNS 1.15.0 (pinned, sha256), authoritative only (other names REFUSED); zones from `addressing.yml`; all four nodes use chrony (W1/W2 as sources). Unicast VRRP; VIP keeps the node MAC (port 7 lock holds). VPN rules left out until backlog F8 is decided
- [x] **PR 5 (N-06):** HomeLab → VIP 53/123; Home → RPi 6443; VPN → RPi 22/6443 (confirm VPN zone first); RPi → HomeLab ICMP/443/8006/6443; RPi → External 80/443/123 explicit
  - Applied 2026-12-22 (home-iac-udr #22, #23): 11 rules. The UDR refuses return-traffic policies towards External, so those two rely on connection tracking. VPN rules left out until backlog F8
- [x] Pi-hole: conditional forwarding for the edge zone + `90.25.10.in-addr.arpa` → VIP
  - One entry, `true,10.25.90.0/24,10.25.90.53,edge.lab.<domain>`, covers forward and reverse. Checked from the Mac: all 4 nodes, `dns` and `ntp` (CNAME) resolve, and PTRs come back. Querying the VIP directly from Home times out, which is by design (only Pi-hole and HomeLab may reach it)
- [x] Decide whether Pi-hole **keeps** the 4 node records from Step 7b (break-glass: you can still SSH by name if the edge DNS is down) or drops them so the edge zone is the only source. Default: keep the node records, forward everything else
  - Step 7b's Pi-hole records were never added, so the edge zone is the only source. Break-glass is SSH by IP (`addressing.yml`). Add the records later if that is not enough
- [x] Failover test: power off W1 → names still resolve via W2
  - 2026-12-22: rebooted W1 while querying the VIP once a second. One query missed during the handover; W2 held the VIP for about 45 s, then W1 took it back. Note: only the Tier 0 nodes have `dig`

**Gate:** lab and home can resolve edge names through Pi-hole; VIP fails over. ✅ Met 2026-12-22.

---

## Step 10 — k3s + Flux (1–2 evenings)

- [x] `k3s_server` on cp1 (`--disable traefik`, system-reserved), `k3s_agent` on W1–W3
  - 2026-12-22: k3s v1.37.4+k3s1 (pinned, sha256). The memory cgroup had to be turned on in `cmdline.txt` (Pi kernels ship with it off). servicelb off too (MetalLB later). Join token read from cp1 at run time, not stored. 4 Ready; a pod on W3 reaches cluster DNS, the API and GitHub; second run `changed=0`; Tier 0 unaffected; Pi 3 workers ~640 MB free
- [x] Kubeconfig merged as context `kedge`; `kubectl --context kedge get nodes` → 4 Ready
  - The playbook writes `~/.kube/kedge.yaml` (context `kedge`); you merge it into `~/.kube/config` (`ansible/README.md`)
- [x] Flux over **anonymous HTTPS** (public repo: no deploy key, no token): `flux install`, then a `GitRepository` → `https://github.com/tonydawson1000/rpi-edge-cluster` (branch `main`, no `secretRef`) and a `Kustomization` → `./gitops/clusters/edge` with SOPS decryption; age private key given to Flux as the `sops-age` Secret. ⚠️ The key is a post-quantum `age1pq1…` key: check that Flux's kustomize-controller can decrypt it (the `sops-canary` Secret appears in `flux-system`). If it can't, add a second, classic X25519 `age1…` recipient for the cluster to `.sops.yaml` and `sops updatekeys` the files
  - 2026-12-22: Flux v2.10.2 from the release install.yaml (unchanged, sha256 checked), 4 controllers on cp1. A **cluster-only** age key (also post-quantum: age 1.4's default) is the `sops-age` Secret; `gitops/secrets/` is encrypted to it and to the personal key. kustomize-controller (SOPS 3.13.3) decrypted the pq canary, so no classic key needed. Bootstrap: `gitops/README.md`
- [x] Commit a test change → Flux applies it; hand-edit the cluster → Flux reverts it
  - Hand edits reverted 2026-12-22: deleted `sops-canary` → back in 2 s; changed the GitRepository interval → back in 3 s (after a reconcile request). Test change: #40 added the `monitoring` namespace; Flux created it 4½ min after the merge, with no apply from anyone

**Gate:** cluster healthy; Git is the only way changes get in. ✅ Met 2026-12-22.

---

## Step 11 — Tier 1 + prove the rebuild (1 evening)

- [x] Uptime Kuma or blackbox exporter probing lab endpoints; alerts (e.g. ntfy) to your phone
  - 2026-12-22: Uptime Kuma 2.5.13 on cp1 (#42, #43), ntfy.sh with a random topic (not in git). Monitors: internet, Pi-hole DNS, edge DNS VIP, pve4-6, edge-w1..w3. Forced down/up test reached the locked phone once **Instant delivery** was on in the ntfy app (Android: Google push alone didn't wake the app). OKD API monitors: home-platform backlog
- [x] Alert rules: `EdgeUnderVoltage`, `EdgeHot` (> 75 °C for 10 m) → heatsink decision
  - `rpi-health` sends them to ntfy (start + clear, retried if offline; under-voltage between checks once per boot). Logic tested with fake readings on W3. 2026-12-22 (#45, #46): topic in SOPS, all four nodes' test alerts reached the phone. Heatsink decision: none needed yet (idle 45–55 °C, no throttling); revisit if `hot` fires
- [ ] **Chaos test:** wipe `w3`'s card (Step 1 script) → rebuild from repo → time it. Target **< 30 min, zero hand edits**
  - Runbook: [`docs/runbooks/chaos-test-edge-w3.md`](docs/runbooks/chaos-test-edge-w3.md) (timing points T0–T4, the k3s node-password gotcha, troubleshooting)
- [ ] Prepare the **hot-spare** card (README §9.2)
- [ ] README → v1.0; NetBox status reviewed

**Gate:** 🎉 edge is live and provably rebuildable.

---

## Step 12 — Network follow-ups (non-blocking, schedule after Step 11)

- [ ] 🌐 **PR 2 (N-01, everywhere):** `tagged_vlan_mgmt = "block_all"` on every other access-port profile (HomeLab pve4–6, Entertainment, Home, IoT), port by port at a quiet time
- [ ] **N-07:** import the Default network + UDR port overrides into Terraform; fix the "Not Used" comment
- [x] ~~**N-08:** Work VLAN into its own zone~~ → moved forward to **Step 4b** (Work Isolated network + Wi-Fi), 2026-12-16
- [ ] **N-12: give the UDR a trusted SSL cert, then turn TLS verification back on.** *When:* only once the infra exists. Prerequisites: step-ca running (not yet scheduled in this plan), the Step 3 domain decided, and a DNS name for the UDR (e.g. `udr.lab.<your-domain>`) in Pi-hole.
  - [ ] Issue the UDR a cert from step-ca, with SANs for its DNS name and its management IP
  - [ ] Install it on the UDR (UniFi OS; Terraform does not manage this), and document the method in `home-iac-udr`'s README
  - [ ] Plan renewal: step-ca's default certs last 24 h, so either set a longer lifetime for this one or automate renewal and reinstall
  - [ ] Trust the step-ca root on the Mac that runs Terraform
  - [ ] `home-iac-udr`: point `api_url` at the DNS name, then set `insecure = false` (PR: `plan` shows no diff and the API connection verifies)
  - [ ] Bitwarden: change the UDR item's website to `https://<DNS name>` and set its match detection back from **Host** to the default **Base domain**. *(2026-12-19: set to Host because Base domain never matches a bare hostname with no dot, so the extension found nothing)*
  - [ ] Rotate the UniFi API key, since until now it crossed an unverified connection
- [ ] **N-23: put the Pi-hole web UI and API behind HTTPS with a trusted cert.** *When:* straight after N-12, with the same prerequisites (step-ca running, the Step 3 domain, and a DNS name for Pi-hole, e.g. `pihole.lab.<your-domain>`, in Pi-hole itself). Pi-hole v6 already serves HTTPS, but with a self-signed cert, so today browsers warn and API calls (Ansible, the admin password, the app password) can't verify who they're talking to
  - [ ] Issue a cert from step-ca with SANs for the DNS name and the Pi-hole IP (`10.25.1.2`, or its new IP if it has already moved to the Infra VLAN)
  - [ ] Install it **as code** (Ansible, `pihole/` in the private repo): v6 reads a combined cert + key PEM file set in `pihole.toml` (`webserver.tls.cert`), plus `webserver.domain`; restart `pihole-FTL`; the key stays secret (SOPS/vault, never in git plaintext; note Teleporter exports may include it)
  - [ ] Automate renewal (step-ca ACME or `step ca renew` on a timer, then restart FTL); alert if it's close to expiry
  - [ ] Trust the step-ca root on the admin desk Mac (and any other admin device); never on the work laptop (Work boundary rule)
  - [ ] Point Ansible and any API calls at `https://<DNS name>` with verification **on**; then rotate the app password and the admin password, since until now they crossed HTTP or an unverified connection
  - [ ] Bitwarden: change the Pi-hole item's website to `https://<DNS name>` and set its match detection back from **Host** to the default **Base domain**. *(2026-12-19: set to Host because Base domain never matches a bare hostname with no dot, so the extension found nothing)*
  - [ ] Decide on plain HTTP for the UI: redirect to HTTPS, or leave port 80 only for blocked-domain responses. Check the household's devices still behave (no cert warnings on blocked sites)
- [ ] **N-13: review remote Terraform state options** (decided 2026-12-15: stay on **Terraform**, not OpenTofu; local state is fine while it is one person on one Mac)
  - [ ] Preferred candidate: **Azure Storage** (`azurerm` backend) on the MSDN subscription: blob lease locking, encryption at rest, Entra ID auth (no storage keys), versioning + soft delete on the container
  - [ ] Compare with S3 (native lock file, SSE-KMS) and HCP Terraform (local execution); rule out homelab-hosted backends (chicken and egg)
  - [ ] Plain Terraform does not encrypt state client-side: the Wi-Fi passphrases stay readable to anyone with access to the container, so lock down RBAC
  - [ ] Check what happens to the state if the MSDN subscription lapses (credits end, or the benefit ends with the job)
  - [ ] *Do it sooner* if Terraform runs from a second machine, or CI ever runs `plan`
- [ ] **N-24 · Secrets backup store** (decide alongside N-13: same Azure account). Today: one folder on one Mac. It holds UDR backups (`.unf`: the whole controller config, Wi-Fi keys included), **old Terraform state (plaintext Wi-Fi passphrases)**, Pi-hole Teleporter exports (password hash) and later the SD card images
  - [ ] **Rule:** encrypt **before** it leaves the Mac, with `age` (the same tool as SOPS, Step 5) using a *backup* key pair. The private key lives in the password manager, so a cloud provider only ever holds ciphertext
  - [ ] **Off-site (preferred):** an Azure Storage account on the MSDN subscription: a private container (no public or anonymous access), Entra ID auth, versioning + soft delete, optionally an immutability policy; the Cool/Archive tier for the SD images. A separate container from the Terraform state
  - [ ] **Second local copy:** an encrypted external drive (APFS encrypted), updated after each big change, kept unplugged
  - [ ] Small files (Teleporter `.zip`, a single `.unf`) can also go into Bitwarden as attachments (needs Premium, about $10 a year); SD images can't (too big)
  - [ ] Not: a bucket without client-side encryption, a synced consumer folder (iCloud/OneDrive/Drive) without `age` on top, or Keybase (not a long-term store). Nothing in any git repo
  - [ ] **Retention:** keep the last N of each kind; delete old Terraform state copies once remote state (N-13) is live and verified
  - [ ] **Restore test** once a year: decrypt one Teleporter export and one UDR backup and check they open; restore the SD image onto the spare card
  - [ ] Same MSDN-lapse question as N-13 → the external drive is the fallback
  - [ ] Later: automate the Pi-hole Teleporter export → `age` → upload (Step 2c "Later")
- [ ] **N-17 / N-18:** README auth notes; comment the Entertainment WPA2/PMF choice
- [ ] Pi-hole: hygiene overhaul + **everything as code** (Step 2c "Later"); then move to an **Infra VLAN**
- [ ] **N-25 · Rebuild Pi-hole on a current OS, as code** (first of the Pi-hole items: N-22 lists, the Infra VLAN move and N-23 HTTPS all land on the new build). Needs Step 2c (backups, SSH, `pihole/` folder)
  - [ ] **Quiz first:** reuse the current Pi (wipe + reinstall, DNS down during the build) or build on **separate hardware** side by side (recommended: build and test the new one, cut over by moving the IP, keep the old card untouched as instant rollback)? Which hardware (the current board is old and 32-bit only)? 64-bit Raspberry Pi OS Lite if the hardware allows
  - [ ] Ansible in `pihole/` (private repo): OS baseline (same `base`/`hardening` roles as the edge where they fit), SSH key-only, Pi-hole install pinned to a version, **Unbound** config, `pihole.toml` settings, local DNS records; then restore lists, groups and clients from Teleporter (later from code, N-22)
  - [ ] Decide on the admin user's `NOPASSWD` sudo rule (today it's convenient but means the SSH key alone gives root): recommended, require a password and let Ansible supply it from a SOPS-encrypted file
  - [ ] SSH on the new build offers a **post-quantum key exchange** (current OpenSSH does by default; newer SSH clients warn when the server doesn't)
  - [ ] Cut-over test: the household resolves normally (phones, TV, set-top box, consoles); blocked domains still blocked; the Pi-hole dashboard shows queries; rollback = put the old card back / move the IP back
  - [ ] **Hostname:** give the new build a role name, not a history name (the current one dates from when this Pi was a flight receiver). `pihole`, or `dns1` if a second resolver (`dns2`) may follow. Role names are fine on the LAN (DHCP already tells every client which IP is the DNS server); avoid owner names, locations, models or versions. Its certificate comes from the private step-ca (N-23), so the name never appears in public Certificate Transparency logs. Update the UDR client name, Pi-hole's own local record, NetBox and `~/.ssh/config`
  - [ ] Once stable for a week: re-image the old card and keep it as the spare
- [ ] **N-22 · Pi-hole blocklist overhaul (Claude: review, research, propose; you approve).** The current lists were added by hand long ago. Pi-hole is the **whole family's** internet path, so the rule is: **better protection without breaking sites or slowing lookups.** Needs Step 2c first (backups, SSH, app password, `pihole/` in the private repo)
  - [ ] **Review what's there** (read-only, API + Teleporter export): every adlist with its URL, enabled state, domain count, last update, and whether it's still maintained; allow/deny lists and regexes; groups and clients; gravity size; the Pi's RAM and load; query volume, block rate and top blocked/allowed domains over 7–30 days
  - [ ] **Research and compare** current, actively maintained lists in tiers: *security* (malware, phishing, scams, newly registered and threat-intel domains), *ads/tracking* (one well-curated general list rather than many overlapping ones), and *optional extras* (per-device telemetry, e.g. TVs). Note each list's maintainer, update frequency, false-positive reputation, licence and size; drop dead or duplicated lists
  - [ ] Bring the IoT network's no-block-lists group (added 2026-12-17 with PR 4b) onto lists in stages: security lists first, watch the IoT devices for a week
  - [ ] Seen 2026-12-17 in the FTL log: two lists failed to download at the last gravity update; an IPv6 upstream is configured although IPv6 is off; there are 2 upstreams, not only Unbound. Check and fix each
  - [ ] **Know the family's must-work services first:** streaming, the TV set-top box, consoles and game stores, banking and payments, school and work-from-home tools (the work laptop isn't on Pi-hole once Step 4b is done), Apple/Microsoft/Android updates, smart-home apps, shopping and deal links (affiliate redirects are a common false positive). Pre-allowlist the known breakers
  - [ ] **Propose** a target set with reasons, the expected gravity size and the risk for each change. **You approve before anything changes**
  - [ ] **Roll out in stages, using v6 groups:** new lists apply to a **test group** (the admin desk Mac first, then a volunteer device) for about a week; check the query log for new blocks of real sites; only then move them to the Default group. Security lists before ad lists
  - [ ] **Escape hatch for the family:** a known way to report "a site's broken" (time + device + site), a quick temporary disable, and a documented allowlist fix that goes through the repo
  - [ ] **Performance check:** response times before and after (`dig` timing from Home, Pi-hole's own stats), gravity update time, Pi memory headroom
  - [ ] **As code:** lists, groups, allow/deny entries and regexes in `pihole/` (private repo), applied by Ansible + the v6 API; a scheduled gravity update; a Teleporter export before every change
  - [ ] Review again every 6–12 months (lists die or change owners)
  - [ ] On Default today (API, 2026-12-15): Pi-hole (UDR port 1) and the Philips Hue Bridge (UDR port 2), both wired with fixed IPs; plus the Entertainment SSID's Wi-Fi clients (5 devices: set-top box, console, TV and two unidentified), which leave once that SSID is back on Entertainment
  - [ ] Infra VLAN candidates: Pi-hole, and later the edge DNS/NTP VIP's upstreams, step-ca, NetBox. **Not** the Hue Bridge: it is an IoT device and belongs on IoT (Home phones reach it through the mDNS reflector)
  - [ ] Goal: Default carries nothing but UniFi device management
- [ ] VPN (Teleport) access review: which zones and ports clients can reach
- [ ] HomeLab zone: mirror the N-03 scoping (DNS → Pi-hole IP only)

### N-21 · Admin desk network (home office dock) — decide before Step 12 PR 5 (N-06)

The home office dock (upstairs port 2) is the **driving seat** for all homelab, network and edge work: the personal Mac docks there (wired + 3 monitors). It needs cross-cutting reach into the lab, **except Work**. It sits on the Home VLAN today, which means either all of Home gets that reach or none of it does. The Infra VLAN doesn't feel right (Infra = servers, not a client desk).

- [ ] **Quiz (Claude to walk through these):**
  - [ ] Reach the **edge** (SSH, kubectl 6443, Grafana)? *(expected: yes)*
  - [ ] Reach **Proxmox / mini PCs / HomeLab** (8006, SSH, 443)? *(expected: yes)*
  - [ ] Reach **NetBox, Pi-hole admin, the UDR UI**? *(expected: yes)*
  - [ ] Reach **Work**? *(never: Work boundary rule)*
  - [ ] Does any **other Home device** (phones, family laptops, TV) need lab access (e.g. media, dashboards)? If not, Home can lose lab reach entirely
  - [ ] When the Mac is **on Wi-Fi** (sofa, travel), does it need the same reach? Wired-only admin, or Teleport/VPN as the remote path?
  - [ ] Does anything need to connect **into** the desk (Prometheus scraping, Ansible callbacks, file shares), or is it outbound-only?
  - [ ] Any other admin devices (iPad, second machine)? Just the one Mac → per-device controls are practical
  - [ ] Lock the dock port to the Mac's dock MAC (port security)? Is the dock shared with anything else?
- [ ] **Options to pick from:**
  - **A. Stay on Home, open Home → lab:** simplest; every Home device gets admin reach. Weakest
  - **B. Stay on Home, scope to the desk:** DHCP reservation for the dock's NIC + an "admin desk" IP group; only that IP is allowed into HomeLab/edge/Infra admin ports. Cheap; relies on IP (spoofable from Home)
  - **C. Dedicated Admin VLAN + zone** (e.g. "Admin"), on the dock port only: allow → HomeLab, edge, Infra/mgmt, internet; block → Work; Home has no lab reach. Cleanest boundary; Wi-Fi Mac stays on Home (no admin), with Teleport as the remote path
  - **D. Jump host:** desk stays on Home; admin goes through a bastion or Teleport in the lab. Strong audit; adds a hop to every action
  - *(Not Infra: that's for servers like Pi-hole and NetBox)*
- [ ] Record the decision in `PREREQUISITES-network.md` (N-21) and fold it into the N-06 rules (whose "admin source = Home" may become "admin source = desk")

---

- [ ] **N-26 · Flight feeder (ADS-B receiver) check-up.** A separate Pi on the **IoT** VLAN (`10.25.99.5`, UDR fixed IP, Pi-hole record `flight`), feeding FlightAware, and the feed is live. Its web UI (port 8754) can't be reached from Home: Internal → Untrusted is the built-in **Block All** (checked 2026-12-17), so that's by design, not a fault
  - [x] **Identified (2026-12-17): a self-built PiAware, all owner's kit** (nothing belongs to FlightAware): a Raspberry Pi (model TBC) + **FlightAware Pro Stick Plus** (USB RTL-SDR with a built-in 1090 MHz filter and amplifier) + a **3 dBi 1090 MHz ADS-B antenna** on a magnetic base (SMA). So the OS is ours to patch
  - [ ] **PiAware upkeep:** Pi model + OS version (`cat /proc/device-tree/model`, `/etc/os-release`), SSH key-only with the homelab key, updates, an SD image backup; then manage it with the same Ansible baseline as Pi-hole.
  - [ ] **Access to the UI:** SSH from Home is open (2026-12-20, `home-iac-udr` #18: Home network → the feeder only, TCP 22). Still blocked: port **8754 = `fr24feed`'s status page** and 80/8080 = the PiAware/SkyAware map (`lighttpd`). Open those to the same single host when wanted; narrow the source to the admin desk once N-21 decides
  - [ ] Its outbound needs (FlightAware and MLAT ports) are allowed; nothing on IoT can reach it except what it needs
  - [x] **2026-12-20 outage (after a power cut), fixed:** MLAT showed "disabled / not synchronised / location not set". Two causes: (1) the site location on FlightAware was unset (re-entered by hand); (2) `dump978-fa` (978 MHz UAT, **US only**) won the boot race for the single SDR stick, so `dump1090-fa` failed with "Device or resource busy" and neither PiAware nor `fr24feed` got data. Fixed with `systemctl disable --now dump978-fa skyaware978`. Also found: it feeds **Flightradar24** (`fr24feed`) as well as FlightAware; the OS is 32-bit from 2023; SSH login was forgotten (homelab key now added; sudo password goes into Bitwarden)
  - [ ] 🛠 **Weekend project: destroy and redeploy the feeder as code.** **Runbook: [`docs/runbooks/flight-feeder-rebuild.md`](docs/runbooks/flight-feeder-rebuild.md)** (2026-12-23: build on a new card, stage it on maker-pi4 with feeding off, swap cards for a ~5 min gap; old card = rollback; code in this repo with the identity in SOPS; Bookworm 32-bit unless FlightAware ships Trixie armhf). Original notes: Ansible in the private repo (its own folder, like `pihole/`), so a dead card is a 30-minute rebuild. **Hardware first:** it's a **Raspberry Pi 2 Model B** (1 GB, 32-bit only) on Raspbian 11 Bullseye (2026-12-20), so either a fresh **32-bit Raspberry Pi OS Lite (Trixie)** on the Pi 2, or move to newer kit (the old Pi-hole board once N-25 frees it, if it's newer). Keep the feeder lean either way: decode and send, with the extras below running on the edge:
    - [ ] **Before wiping, save what makes it *this* feeder** (into Bitwarden or SOPS, never this public repo): the PiAware feeder ID (`/var/cache/piaware/feeder_id`, keeps the FlightAware site and its history), the `fr24feed` sharing key and radar ID (`/etc/fr24feed.ini`), receiver location and antenna height, gain settings (`/etc/default/dump1090-fa`). Take an SD image of the old card first (Step 2c method) as the rollback
    - [ ] Roles: the shared `base`/`hardening` baseline (SSH key-only, homelab key), FlightAware's repo + `piaware` + `dump1090-fa` pinned, **`dump978-fa` not installed** (UK), `fr24feed` pointed at `dump1090-fa` (AVR-TCP 30002 as today, or Beast 30005), location and gain from vars, the feeder ID restored before first start
    - [ ] Role hostname, not the history name (`rpi-u1` → e.g. `adsb1`); update the UDR client name, the Pi-hole record, `~/.ssh/config`
    - [ ] Done when: `piaware-status` all green, `fr24feed-status` "Receiver: connected", MLAT synchronised on the stats page, the same site ID on both services, and a second run of the playbook reports 0 changed
  - [ ] **Inventory:** NetBox device + IP + cable/port (upstairs port 1), with the SDR stick and the antenna as inventory items on it; the Pi-hole record moves into code (Step 7b / N-25)
- [x] **Pi hardware swap? No** (decided 2026-12-17): N-25 rebuilds Pi-hole on separate, newer hardware, so the old Pi-hole board becomes a spare. Revisit the feeder's Pi model at N-26

## Backlog (only when needed)

- [ ] **pve5 and pve6: power on by themselves after a power cut.** Found in the 2026-12-19 power cut: `pve4` came back alone, `pve5` and `pve6` stayed off until pressed by hand (about 25 min later). Needs a keyboard and screen on each:
  - [ ] BIOS/UEFI: set **Restore on AC power loss** (also called *AC Power Recovery* or *After Power Failure*) to **Power On**, matching `pve4`; save and test by pulling the plug
  - [ ] Check in Proxmox that the VMs and containers meant to run have **Start at boot** on, with a sensible start order (e.g. `haproxy` before what depends on it); `haproxy-ocp` had no IP for a while after this cut
  - [ ] Later: a small UPS for the network and the always-on kit would ride through short cuts; record it here if bought
- [ ] **Wireless Meshing is off** (2026-12-18, so the UDR can carry 5 Wi-Fi networks). Any future access point must be **wired** (cable or PoE). Turning meshing back on drops the limit to 4 Wi-Fi networks per band
- [ ] **Upstairs access point (wired, ceiling)** for the weak upstairs Wi-Fi. Options reviewed 2026-12-18: **U7 Pro** (about £140, Wi-Fi 7 with 6 GHz; recommended), U7 Lite (about £90), or a second-hand Wi-Fi 6 model if well under £60. **Needs switch capacity first:** every upstairs switch port is in use. Either a bigger upstairs switch (e.g. a 16-port PoE model; cleanest) or move a Proxmox node behind a small extra switch to free a PoE port
- [ ] **Garden birdbox camera:** an outdoor-rated, gel-filled CAT6 cable to a **wired PoE camera** (no access point needed), a surge protector at the house end, UniFi Protect on the UDR (microSD of 128 GB or more). The port is reachable from outside, so put the camera on its own locked-down VLAN (IoT or a new Cameras VLAN). Optional garden Wi-Fi: U7 Outdoor (about £159), wired
- [ ] **Flight feeder projects** ⏸ **parked** (2026-12-17, extended 2026-12-20; pick up after N-26 and its rebuild; data stays on the IoT/edge side). Planned as phases 4–7 of [`docs/runbooks/flight-feeder-rebuild.md`](docs/runbooks/flight-feeder-rebuild.md):
  - [ ] **Design: the feeder only decodes; the edge does the rest.** The Pi 2 is too weak for maps, several feed clients and alerting. The feeder exposes its decoded data (Beast, TCP 30005) to the edge only (a narrow **edge → feeder 30005** rule in `home-iac-udr`); the extras run in k3s via Flux, e.g. the community `ultrafeeder` image (`readsb` + `tar1090` + feed and MLAT clients in one) and `plane-alert`/`planefence` for alerts
  - [ ] **UK vs US build audit** (it was set up from US-default packages): `dump978-fa`/`skyaware978` (978 MHz UAT, US only) disabled 2026-12-20, remove them in the rebuild; check the rest for US defaults: units (feet/knots are fine, they're aviation standard), the receiver location and antenna height match the FlightAware site, gain (`RECEIVER_GAIN=60` with adaptive range: tune from the range plot), anything else that expects UAT
  - [ ] **Feed the community aggregators that don't filter military aircraft**: FlightAware and Flightradar24 hide many military and blocked aircraft from their public maps; community networks such as **adsb.fi**, **airplanes.live** and **adsb.lol** show them (check each one's current terms and data policy before signing up). Each has its own MLAT network: many military aircraft send no position, so **MLAT is how they appear**. Keep FlightAware and Flightradar24 as they are
  - [ ] **Local map (`tar1090`)**: everything the receiver hears, unfiltered, from the home network; replaces the old SkyAware page. Access: Home → edge, like the other edge services
  - [ ] **Alerts via ntfy** to the phone:
    - [ ] **Aircraft of interest nearby**: military and historic aircraft (e.g. the Red Arrows, the Battle of Britain Memorial Flight's Lancaster and Spitfires) from the community **plane-alert** database of interesting airframes, plus our own watch-list of ICAO hex codes, registrations or callsigns
    - [ ] **Heading our way**: alert when an interesting aircraft is within N miles **and** its track brings its closest approach near home, not just when it's anywhere in range
    - [ ] Emergency squawks (7500/7600/7700) and very low aircraft overhead (from the original list)
    - [ ] Quiet hours and a rate limit, so a busy air display day doesn't flood the phone
  - [ ] Metrics into the edge's Grafana (Step 11): messages/sec, aircraft seen, max range, receiver gain
  - [ ] A "what's overhead" display: LED matrix or e-ink, a good Pico project for `maker-pi4`, fed from the edge's `tar1090` data
  - [ ] Range/coverage plot and a better antenna or position (gain vs. range); the current antenna is a 3 dBi magnetic one, so a proper 1090 MHz antenna up high is the biggest single upgrade for seeing more, earlier
- [x] **RPi-4 + Pico:** give the spare Pi (it powers the Pico: advent calendar, mini projects) a home: its own port, the IoT or a "projects" VLAN, never the edge VLAN 90 *(2026-12-17: card wiped and tested, PASS; running as `maker-pi4` on the IoT Wi-Fi, managed via Raspberry Pi Connect; its notes live in the `rpi-pico-maker-lab` repo)*
- [ ] **Christmas tree Pi Zeros (`tinsel`, `rudolph`) → IoT Wi-Fi** (after the season, when the decorations come down). Both sit on the **Home** Wi-Fi today; they are IoT devices, so move them to the IoT Wi-Fi alongside `maker-pi4`. Both kept working through the 2026-12-18 Wi-Fi reshuffle (they join by network name). Before moving: make sure neither Wi-Fi profile pins a **BSSID** (`nmcli -g 802-11-wireless.bssid connection show <conn>` prints nothing), the cause of `maker-pi4`'s outage (fixed 2026-12-19); then give each a fixed IoT IP in `home-iac-udr`. Signal on 2026-12-19: `tinsel` −55 dBm (downstairs), `rudolph` −73 dBm (upstairs, more evidence for the upstairs access point)
- [ ] **NetBox:** check whether it already runs as a VM on Proxmox; if not, build it (Step 5 YAML loads into it then)
- [ ] Pi 4 heatsink (if `EdgeHot` fires) · USB SSD for cp1 (needs its own 3 A PSU) · edge as PXE server for bare-metal OKD on the HP minis · register `kedge` in Backstage
