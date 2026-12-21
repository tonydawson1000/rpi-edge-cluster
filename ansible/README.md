# ansible

Host configuration, Tier 0 (DNS, NTP) and k3s.

- `inventory/hosts.yml`: static for now, later generated from NetBox. `site.yml` checks the IPs against
  `../addressing.yml` before it changes anything.
- `inventory/group_vars/edge.yml`: SSH user and key, and which networks may reach the hosts.
- `site.yml`: the one playbook. One node at a time (`serial: 1`): change, reboot if needed, verify.
- `roles/`: `base`, `hardening`, `node_exporter`, `rpi_health` (Step 8); `chrony`, `dns`, `keepalived`,
  `k3s_server`, `k3s_agent` to come.

Encrypted variables go under `ansible/secrets/` (SOPS, see `CONTRIBUTING.md`).

## Run it

From the repo root:

```bash
make baseline LIMIT=edge-w3 CHECK=1   # dry run with diffs on one node
make baseline LIMIT=edge-w3           # apply to one node
make baseline                         # all nodes, one at a time
make baseline UPGRADE=1               # plus a full apt upgrade (reboots if the kernel changed)
```

A second run must report `changed=0`.

## What the baseline does (Step 8)

| Role | Does | Checks |
|---|---|---|
| `base` | unattended-upgrades (Debian security only, never reboots by itself); journald in RAM, capped at 48M | `/` is `noatime`; swap is zram (Pi OS defaults) |
| `hardening` | Wi-Fi + Bluetooth off in `config.txt`; avahi, bluetooth, wpa_supplicant masked; sysctls (IPv6 off, no redirects, `dmesg`/`kptr` restricted); sshd keys-only, one user, no forwarding, root login `no`; nftables host firewall | a new SSH connection still works after the firewall and sshd change |
| `node_exporter` | Debian's `prometheus-node-exporter` on `:9100`, textfile collector on | |
| `rpi_health` | every 5 min: temperature, throttle bits, core voltage, ARM clock to the journal (`rpi-health` tag, warning when hot/throttled/under-voltage) and to node_exporter (`rpi_*` metrics) | |

After a reboot `site.yml` checks: no `wlan0`, no IPv6 address, root login `no`, firewall loaded, swap on
zram, services masked, `rpi_soc_temperature_celsius` exported.

### Host firewall

Its own nftables table `inet edge_host`, input hook only, default drop. SSH from Home (`admin_cidrs`) and
VLAN 90; `:9100` also from HomeLab (`metrics_cidrs`). Later steps add their ports with
`hardening_fw_extra_rules`. It never runs `flush ruleset`, so k3s's own tables survive a reload. Don't
`systemctl stop nftables` (its stop action flushes everything); to open a host for a test,
`sudo nft delete table inet edge_host` (the next run puts it back).

### Health logs

```bash
ssh edge-cp1 journalctl -t rpi-health -n 12          # the last hour
ssh edge-cp1 journalctl -t rpi-health -p warning     # only problems
curl -s http://10.25.90.11:9100/metrics | grep ^rpi_
```
