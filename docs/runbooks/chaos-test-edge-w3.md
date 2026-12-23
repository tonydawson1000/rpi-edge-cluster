# Runbook: chaos test, rebuild edge-w3 from the repo

CHECKLIST Step 11. Simulate a dead SD card on `edge-w3`, rebuild the node from git only, and time it.

**Pass:** card blank → node back in the cluster and verified in **under 30 minutes**, with **zero hand edits on
the node**: no SSH-in-and-fix, no UI clicks. Mac-side housekeeping (known_hosts) is allowed but recorded.

**Why edge-w3:** it holds no Tier 0 role (DNS, NTP and the VIP live on w1/w2) and no pinned workloads (Flux and
Uptime Kuma run on cp1). Losing it costs nothing but its share of capacity.

**Who runs what:** you run every step: `make cloud-init` and the `rpi_health` part of `make baseline` need your
age key. Claude can check results between steps.

---

## 0. Before the day (not timed)

- [ ] `main` is clean and up to date: `git switch main && git pull`
- [ ] A Raspberry Pi OS **Lite 64-bit (Trixie)** image is downloaded, dated 2025-11-24 or later (earlier ones
      have no cloud-init). Note its date: ______
- [ ] Raspberry Pi Imager installed, or the image ready for `dd`
- [ ] The cluster is healthy: `oc --context kedge get nodes` → 4 Ready; Uptime Kuma all green
- [ ] Decide how to wipe the card (§2): **quick erase** (recommended, seconds) or the Step 1 `f3` script
      (~1 h, also re-tests the card)
- [ ] Have a stopwatch or note the clock time at each **T** mark below

Expected noise: Uptime Kuma sends **edge-w3 Down**, later **Up**. That's part of the test: the alerting gets
exercised too.

---

## 1. Kill the node (not timed)

```bash
ssh edge-w3 sudo poweroff            # or just pull its power: a dead card gives no warning
```

Wait for the green LED to stop, then take the card out. `oc --context kedge get nodes` shows `edge-w3 NotReady`
after about 40 s.

## 2. Wipe the card (not timed)

Card in the Mac. **Triple-check the disk ID**: `disk0` is the Mac's own SSD.

```bash
diskutil list physical                                   # find the 32 GB card, e.g. disk4
diskutil eraseDisk FAT32 BLANK MBRFormat /dev/diskN      # quick erase: the card is now blank
# or the full wipe + health test (~1 h):  ./scripts/sd-wipe-verify.sh diskN edge-w3
```

The card is now "a new, empty card". **Start the clock.**

---

## 3. Timed rebuild

| Mark | Step | Expect | Time |
|---|---|---|---|
| **T0** | Card blank, in the Mac | | ____ |

### 3a. Remove the dead node from the cluster

```bash
oc --context kedge delete node edge-w3
```

k3s keeps a per-node password; deleting the node also deletes it, so the rebuilt w3 (same name, new identity)
can rejoin. Skipping this gives `Node password rejected` in the agent's log.

### 3b. Render and flash

```bash
make cloud-init NODE=edge-w3         # → build/cloud-init/edge-w3/ (age key)
```

Flash the image with Imager: **Raspberry Pi OS Lite (64-bit)**, the card, **no OS customisation**. Then copy
`build/cloud-init/edge-w3/{user-data,network-config,meta-data}` onto the card's `bootfs` volume, replacing
Imager's. Eject.

| **T1** | Card flashed, cloud-init copied | | ____ |
|---|---|---|---|

### 3c. First boot

Card into w3, power on. cloud-init sets the hostname, user, key and the static IP `10.25.90.23`, then reboots.

```bash
ssh-keygen -R 10.25.90.23 && ssh-keygen -R edge-w3      # Mac housekeeping: w3 has new SSH host keys
until ssh -o ConnectTimeout=3 edge-w3 cloud-init status --wait; do sleep 10; done
```

| **T2** | SSH by key works, `cloud-init status: done` | static IP, not the DHCP pool | ____ |
|---|---|---|---|

### 3d. Host baseline + k3s join

```bash
make baseline LIMIT=edge-w3          # baseline, firewall, rpi_health (age key), chrony, k3s agent
```

This runs: base and hardening (with a reboot for radios off), node_exporter, rpi_health, chrony, then the k3s
agent (another reboot for the memory cgroup, then the join, with the token read from cp1). The Tier 0 play and
the k3s server play skip w3. Expect **two reboots** along the way.

| **T3** | Playbook finished, `failed=0` | "edge-w3: alerts configured" arrives on the phone | ____ |
|---|---|---|---|

### 3e. Verify

```bash
oc --context kedge get nodes                               # edge-w3 Ready, v1.37.4+k3s1
oc --context kedge get pods -A -o wide | grep edge-w3      # its DaemonSet pods (e.g. svclb if any) Running
make baseline LIMIT=edge-w3          # second run: changed=0
ssh edge-w3 chronyc -n sources       # .21 and .22 listed
```

| **T4** | Node Ready, second run `changed=0` | Uptime Kuma: edge-w3 **Up** | ____ |
|---|---|---|---|

**Stop the clock at T4.** Total = T4 − T0 = ______ min (target < 30).

---

## 4. Record the result

In CHECKLIST Step 11 (chaos test item):

- Date, image date, wipe method, T0–T4 times and the total
- **Hand edits on the node:** should be none. List any, and turn each into code
- **Mac-side steps** (known_hosts, anything else) and anything that surprised you
- Whether the Down/Up alerts and the "alerts configured" message arrived

---

## If it goes wrong

| Symptom | Likely cause | Fix |
|---|---|---|
| w3 gets a `.100–.200` address | `network-config` didn't apply (wrong file, or Imager customisation on) | Re-copy the three files; flash with no customisation |
| SSH: `REMOTE HOST IDENTIFICATION HAS CHANGED` | New host keys, expected | `ssh-keygen -R` (3c) |
| SSH: `Permission denied (publickey)` | Wrong key in `user-data`, or rendered for another node | Check `build/cloud-init/edge-w3/` and re-render |
| k3s agent: `Node password rejected` | The old node object is still there | `oc --context kedge delete node edge-w3`, then `sudo systemctl restart k3s-agent` on w3 |
| Playbook stops at "memory cgroup is on" | The cmdline change didn't apply before the check | Re-run `make baseline LIMIT=edge-w3` |
| `throttled` / under-voltage alert | Cable or port | README §1.5 |
| Card won't boot at all | Card really dead | Use the hot spare (Step 11) and log the failure in README §7 |

Rollback isn't needed: w3 carries no state the cluster depends on. Worst case it stays out of the cluster
until fixed, and the other three nodes carry on.

## Ideas to make it faster (after the first run)

- **Hot spare:** a card pre-flashed with the image, so 3b is just "copy three files" (README §9.2)
- **`make card NODE=…`:** script the flash + copy (`rpi-imager --cli` or `dd`), as README §9.2 imagines
- **Stable SSH host keys:** store w3's host keys in SOPS and have cloud-init install them, so no known_hosts step
- **`make node NODE=…`:** wrap 3a + 3d + the checks in one target
