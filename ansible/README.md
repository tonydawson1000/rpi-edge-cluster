# ansible

Host configuration, Tier 0 (DNS, NTP) and k3s.

- `inventory/hosts.yml`: static for now, later generated from NetBox. `site.yml` checks the IPs against
  `../addressing.yml` before it changes anything.
- `inventory/group_vars/edge.yml`: SSH user and key, and which networks may reach the hosts.
- `site.yml`: the one playbook. One node at a time (`serial: 1`): change, reboot if needed, verify.
- `roles/`: `base`, `hardening`, `node_exporter`, `rpi_health` (Step 8); `chrony`, `dns`, `keepalived`
  (Step 9); `k3s_prereq`, `k3s_server`, `k3s_agent` (Step 10).

Encrypted variables go under `ansible/secrets/` (SOPS, see `CONTRIBUTING.md`).

## Run it

From the repo root:

```bash
make baseline LIMIT=edge-w3 CHECK=1   # dry run with diffs on one node
make baseline LIMIT=edge-w3           # apply to one node
make baseline                         # all nodes, one at a time
make baseline UPGRADE=1               # plus a full apt upgrade (reboots if the kernel changed)
make baseline TAGS=tier0              # only time + Tier 0 DNS
make baseline TAGS=hardening,k3s      # only the firewall openings + k3s (no secrets needed)
make baseline TAGS=rpi_health         # health checks + phone alerts (reads the ntfy topic from SOPS)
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

### Health alerts to the phone (Step 11)

`rpi-health` also sends an ntfy alert when a problem **starts** and when it **clears** (not on every check):

| Alert | When |
|---|---|
| `hot` (EdgeHot) | SoC at or above 75 °C on 2 checks in a row (~10 min) |
| `throttled` | the firmware is slowing the CPU now (heat or power) |
| `under-voltage` (EdgeUnderVoltage) | under-voltage now |
| `under-voltage-since-boot` | a dip between checks (the Pi's since-boot flag); once per boot |

If sending fails (no internet) it tries again on the next check. Alert state is in `/run/rpi-health`, so it
resets at boot. The topic is the edge topic from Uptime Kuma, kept in SOPS (`secrets/site.yaml`, key
`ntfy_topic_secret`) and written to `/etc/rpi-health/ntfy.env` (root only). Changing it sends one
"alerts configured" message per node. Runs that include `rpi_health` need your age key.

```bash
ssh edge-w3 sudo rpi-health --test-alert                 # one test message
ssh edge-w3 'journalctl -t rpi-health | grep alert'      # alerts raised and cleared
```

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

## k3s (Step 10)

| Role | Where | Does |
|---|---|---|
| `k3s_prereq` | all nodes | memory cgroup on in `cmdline.txt` (off by default on Pi kernels; reboots once); k3s binary from the upstream release, pinned + sha256 checked, under `/usr/local/lib/k3s/<version>/`; `kubectl`/`crictl` links |
| `k3s_server` | edge-cp1 | single server, embedded SQLite, secrets encrypted at rest; Traefik and servicelb off; writes `~/.kube/kedge.yaml` on the Mac (context `kedge`, mode 0600, never in git) |
| `k3s_agent` | workers | joins with the token read from cp1 at run time (not stored in git or on the Mac), one node at a time |

Kubelet keeps memory back for the OS (`k3s_system_reserved`: 256Mi on the Pi 3 workers, 512Mi on cp1) and
evicts pods below 100Mi free. Config lives in `/etc/rancher/k3s/config.yaml`; units are `k3s` / `k3s-agent`.
Host firewall openings (`hardening_fw_k3s_rules`): from pods (`10.42.0.0/16`), flannel VXLAN `8472/udp` and
kubelet `10250` from VLAN 90, and the API `6443` on cp1 from VLAN 90 and Home.

Merge the kubeconfig into your main one once (the first file's current context wins, so yours stays):

```bash
cp ~/.kube/config ~/.kube/config.bak
KUBECONFIG=~/.kube/config:~/.kube/kedge.yaml oc config view --flatten > ~/.kube/config.new
chmod 600 ~/.kube/config.new && mv ~/.kube/config.new ~/.kube/config
```

A rebuild of cp1 writes a new `kedge.yaml` (new certificates): delete the old `kedge` entries and merge again.

Upgrade: bump `k3s_version` and `k3s_sha256` in `roles/k3s_prereq/defaults/main.yml`, then
`make baseline TAGS=k3s` (server first, then the agents one at a time).

```bash
oc --kubeconfig ~/.kube/kedge.yaml get nodes      # or kubectl --context kedge once merged
ssh edge-cp1 sudo k3s kubectl get pods -A
ssh edge-w3 sudo journalctl -u k3s-agent -n 20
```
