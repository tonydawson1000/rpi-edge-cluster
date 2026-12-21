# ansible

Host configuration, Tier 0 (DNS, NTP) and k3s.

- `inventory/hosts.yml`: static for now, later generated from NetBox. `site.yml` checks the IPs against
  `../addressing.yml` before it changes anything.
- `inventory/group_vars/edge.yml`: SSH user and key, and which networks may reach the hosts.
- `site.yml`: the one playbook. One node at a time (`serial: 1`): change, reboot if needed, verify.
- `roles/`: `base`, `hardening`, `node_exporter`, `rpi_health` (Step 8); `chrony`, `dns`, `keepalived`
  (Step 9); `k3s_server`, `k3s_agent` to come.

Encrypted variables go under `ansible/secrets/` (SOPS, see `CONTRIBUTING.md`).

## Run it

From the repo root:

```bash
make baseline LIMIT=edge-w3 CHECK=1   # dry run with diffs on one node
make baseline LIMIT=edge-w3           # apply to one node
make baseline                         # all nodes, one at a time
make baseline UPGRADE=1               # plus a full apt upgrade (reboots if the kernel changed)
make baseline TAGS=tier0              # only time + Tier 0 DNS
```

The Tier 0 play reads the base domain from `secrets/site.yaml` (SOPS), so run it where your age key is.
To test without the key: `cd ansible && ansible-playbook site.yml -e base_domain=example.org`.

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

## Tier 0: DNS and NTP (Step 9)

Plain host services on `edge-w1` and `edge-w2` (group `edge_tier0`), not k3s, so they keep working when
the cluster is down.

| Role | Where | Does |
|---|---|---|
| `chrony` | all nodes | Tier 0 nodes: time from `uk.pool.ntp.org` and each other, served to VLAN 90, Home, HomeLab and Pi-hole (stratum 10 orphan if upstream is lost). Other nodes: both Tier 0 nodes (their own IPs) plus the pool |
| `dns` | Tier 0 | CoreDNS (pinned upstream release, sha256 checked), **authoritative only** for `edge.lab.<domain>` and `90.25.10.in-addr.arpa`; anything else gets `REFUSED` (Pi-hole is the resolver). Zones generated from `addressing.yml`; the SOA serial is a hash of the records |
| `keepalived` | Tier 0 | VIP `10.25.90.53` (`dns`, `ntp`), unicast VRRP, held by edge-w1 (priority 150) while CoreDNS answers and chrony runs, else edge-w2. Uses the node's own MAC, so the switch port MAC lock still holds |

Node resolvers stay on Pi-hole (a node never depends on its own cluster to resolve). How it all fits, with diagrams: [`docs/tier0-dns-ntp.md`](../docs/tier0-dns-ntp.md).

```bash
ssh edge-w2 dig +short @10.25.90.53 edge-cp1.edge.lab.<domain>   # 10.25.90.11
ssh edge-w2 dig +short @10.25.90.53 -x 10.25.90.11              # edge-cp1.edge.lab.<domain>.
ssh edge-cp1 chronyc -n sources                                  # .21 and .22 listed
ssh edge-w1 ip -br -4 addr show eth0                             # .53 on the VIP holder
```
