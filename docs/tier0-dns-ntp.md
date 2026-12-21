# Tier 0: DNS and NTP on the edge

How names and time work for the edge cluster (CHECKLIST Step 9), and why it's built this way.
The code is in `ansible/roles/{chrony,dns,keepalived}`; addresses come from `addressing.yml`.
`<domain>` stands for the real base domain, which lives only in `secrets/site.yaml` (SOPS).

## The pieces

| Piece | Runs on | Job |
|---|---|---|
| **Pi-hole** (`10.25.1.2`) | its own Pi | The house **resolver**: every device asks it first. Blocks ads, answers its own local records, asks the internet for everything else, and (once set) **forwards** edge names to the VIP |
| **CoreDNS** | edge-w1, edge-w2 | **Authoritative** for the edge only: `edge.lab.<domain>` and `90.25.10.in-addr.arpa`. It owns those answers; it refuses everything else |
| **keepalived** | edge-w1, edge-w2 | Keeps the **VIP** `10.25.90.53` on exactly one healthy node |
| **chrony** | all four Pis | Time. edge-w1/w2 take it from the internet and serve it; edge-cp1/w3 take it from them |

### Resolver vs authoritative

- A **resolver** (Pi-hole) answers *any* question by asking around and caching: it doesn't own the answers.
- An **authoritative server** (CoreDNS here) is the source of truth for *its* zones only. Ask it about
  `google.com` and it says `REFUSED`: not its zone, and it won't go and ask for you. That keeps it small and
  impossible to abuse as an open resolver.

## What a VIP is, and why we need one

A **VIP** (virtual IP) is an address that belongs to a **service, not a machine**. `10.25.90.53` means "edge
DNS/NTP", whichever Pi is providing it right now.

Without it, Pi-hole would forward to `10.25.90.21` (edge-w1). When edge-w1 reboots or dies, edge names stop
resolving, even though edge-w2 is healthy with the same data. Clients can't be relied on to try a second
server quickly (and Pi-hole's conditional forward takes one address).

With it, everyone points at `.53`. If edge-w1 fails, the address **moves** to edge-w2 in about 3 seconds
and nobody has to change anything. The same idea gives the names `dns` and `ntp` in `addressing.yml`:
clients use service names, so the service can move.

## What keepalived does

keepalived implements **VRRP** (Virtual Router Redundancy Protocol): the two nodes agree which one holds the VIP.

- Each node has a **priority**: edge-w1 150, edge-w2 100. The highest healthy node is **MASTER** and adds
  `10.25.90.53` to its `eth0`; the other is **BACKUP**.
- The MASTER sends a small "I'm alive" advert to its peer every second (**unicast** to the peer's IP, not
  multicast; the host firewall only accepts VRRP from the peer).
- Every 3 s each node runs `/usr/local/sbin/tier0-check`: *does CoreDNS answer its health check, and is chrony
  running?* Two failures in a row and the node steps down.
- If the BACKUP stops hearing adverts (node dead) or the MASTER fails its check, the BACKUP takes the VIP
  and sends a **gratuitous ARP** ("10.25.90.53 is now at my MAC") so the switch and UDR update straight away.
- The VIP uses the node's **own MAC** (no virtual MAC), so the MAC lock on upstairs port 7 (Step 7) still holds.

```mermaid
stateDiagram-v2
    direction LR
    state "edge-w1 MASTER<br/>holds .53" as W1
    state "edge-w2 MASTER<br/>holds .53" as W2
    [*] --> W1: both healthy<br/>(150 beats 100)
    W1 --> W2: edge-w1 down, or its<br/>check fails twice
    W2 --> W1: edge-w1 healthy again<br/>(higher priority takes it back)
```

## A lookup, end to end

Someone on Home (or the lab) wants `edge-cp1.edge.lab.<domain>`:

```mermaid
sequenceDiagram
    autonumber
    participant C as Mac / lab VM
    participant P as Pi-hole 10.25.1.2
    participant U as UDR firewall
    participant V as VIP 10.25.90.53<br/>(edge-w1 now)
    participant D as CoreDNS on edge-w1
    C->>P: A? edge-cp1.edge.lab.#lt;domain#gt;
    Note over P: conditional forward:<br/>edge.lab.#lt;domain#gt; → 10.25.90.53
    P->>U: query to .53 port 53
    Note over U: allowed: Pi-hole → edge VIP, DNS only<br/>(home-iac-udr #22)
    U->>V: forwarded
    V->>D: Pi's host firewall allows 53 from Pi-hole
    D-->>P: 10.25.90.11 (authoritative, from the zone file)
    P-->>C: 10.25.90.11 (and caches it for 5 min)
```

Anything else (`github.com`) never touches the edge: Pi-hole asks its upstream resolver as before.

## Where the answers come from

```mermaid
flowchart LR
    A[addressing.yml<br/>nodes + VIPs] --> R[Ansible dns role]
    S[secrets/site.yaml<br/>base_domain, SOPS] --> R
    R --> F["forward zone<br/>edge.lab.#lt;domain#gt;"]
    R --> B["reverse zone<br/>90.25.10.in-addr.arpa"]
    R --> CF[Corefile]
    F --> D[CoreDNS<br/>edge-w1 + edge-w2]
    B --> D
    CF --> D
```

Both nodes get identical files from git, so whichever holds the VIP gives the same answers. There's no
primary/secondary and no zone transfer. The SOA serial is a hash of the records, so it changes only when
a record does, and CoreDNS reloads the zone by itself within 30 s.

The records, generated from `addressing.yml`:

| Forward zone `edge.lab.<domain>` | Reverse zone `90.25.10.in-addr.arpa` |
|---|---|
| `edge-cp1 A 10.25.90.11` | `11 PTR edge-cp1.edge.lab.<domain>.` |
| `edge-w1 A 10.25.90.21` | `21 PTR edge-w1…` |
| `edge-w2 A 10.25.90.22` | `22 PTR edge-w2…` |
| `edge-w3 A 10.25.90.23` | `23 PTR edge-w3…` |
| `dns A 10.25.90.53` | `53 PTR dns…` |
| `ntp CNAME dns` | |

VIPs marked `reserved` (`api` at `.10`) get no record until they're used.

### Forward and reverse lookups

- **Forward**: name → address. "Where is `edge-cp1`?" → `10.25.90.11`. What you use every day (`ssh`,
  browsers, k3s joining the server).
- **Reverse**: address → name. "Who is `10.25.90.11`?" → `edge-cp1…`. Used by logs and tools to show names
  instead of numbers (UDR client list, `ss`, `last`, Prometheus targets), and by some services as a sanity
  check. The odd zone name is the IP's first three octets **backwards** under `in-addr.arpa`: `10.25.90.x` →
  `90.25.10.in-addr.arpa`, then `11` inside it.

## CoreDNS configuration

`/etc/coredns/Corefile` on edge-w1/w2 (rendered by Ansible):

```text
edge.lab.<domain>:53 {
    file /etc/coredns/zones/edge.lab.<domain>.zone {
        reload 30s            # re-read the zone when its serial changes
    }
    errors                    # log failures to the journal
    prometheus :9153          # metrics for Prometheus later
    health 127.0.0.1:8080     # what keepalived's check asks
}

90.25.10.in-addr.arpa:53 {
    file /etc/coredns/zones/90.25.10.in-addr.arpa.zone {
        reload 30s
    }
    errors
    prometheus :9153
}
```

There's no `.:53` block and no `forward` plugin: anything outside the two zones gets `REFUSED`.

How it runs:

- **Binary:** upstream release, pinned in `roles/dns/defaults/main.yml` (`coredns_version`, `coredns_sha256`),
  unpacked to `/usr/local/lib/coredns/<version>/`, linked from `/usr/local/bin/coredns`. Upgrading = change both
  values and rerun; rolling back = change them back.
- **Service:** `coredns.service` as the unprivileged `coredns` user, allowed only to bind port 53
  (`CAP_NET_BIND_SERVICE`), read-only filesystem, no home, no devices.
- **Listens** on every address, so it answers on the VIP as soon as keepalived adds it.

## Time (chrony)

```mermaid
flowchart TB
    I[uk.pool.ntp.org] --> W1[edge-w1 chrony]
    I --> W2[edge-w2 chrony]
    W1 <--> W2
    W1 --> CP[edge-cp1]
    W2 --> CP
    W1 --> W3[edge-w3]
    W2 --> W3
    V((VIP .53 / ntp)) -.-> L[HomeLab, Pi-hole, Home]
```

- edge-cp1/w3 use edge-w1 and edge-w2 by their **own** IPs, not the VIP: NTP clients compare several
  sources to spot a bad clock, and two addresses that are really one server defeat that.
- Other networks use `ntp` (the VIP): one address that keeps working.
- If the internet drops, edge-w1/w2 keep serving at stratum 10 (`orphan` mode) so the edge stays in step.
- Pis have no battery clock, so `makestep` lets chrony jump the clock at boot instead of crawling.

## DNSSEC and why it matters here

**DNSSEC** adds signatures to DNS answers. A **validating** resolver checks each answer's signature against
a chain of trust from the root (`.` → `uk.` → `co.uk.` → `<domain>`). If an answer is forged or the chain
says the name shouldn't exist, the resolver returns `SERVFAIL` instead of a possibly fake answer.

The catch for us: `edge.lab.<domain>` is an **internal-only** zone, deliberately never published in Cloudflare.
If `<domain>` is signed, the public chain of trust *proves* `edge.lab` doesn't exist. A resolver that validated
our CoreDNS answers would treat them as forgeries and fail them.

Why it's fine in this setup:

- Pi-hole itself doesn't validate (its answers carry no `ad` flag); its **upstream** resolver does (a
  known-bad test domain gets `SERVFAIL`).
- The conditional forward sends edge names **straight to the VIP**, never via the upstream, so nothing
  validates them.
- **Keep it that way:** leave "Use DNSSEC" off in Pi-hole, or edge names will break. If we ever want
  validation inside the house, the edge zone needs a negative trust anchor or its own signatures.

## The firewall layers

| Layer | Allows to `.53` | Where |
|---|---|---|
| UDR (between VLANs) | Pi-hole → VIP: DNS. HomeLab → VIP: DNS + NTP | `home-iac-udr` #22 |
| Host (nftables on edge-w1/w2) | DNS + NTP from VLAN 90, Home, HomeLab, Pi-hole; VRRP from the peer only | `group_vars/edge_tier0.yml` |

Home devices don't query `.53` directly through the UDR: they ask Pi-hole, which forwards.

## Checks

```bash
ssh edge-w1 ip -br -4 addr show eth0                              # which node holds .53
ssh edge-w2 dig +short @10.25.90.53 edge-cp1.edge.lab.<domain>    # 10.25.90.11
ssh edge-w2 dig +short @10.25.90.53 -x 10.25.90.11                # edge-cp1.edge.lab.<domain>.
dig +short edge-cp1.edge.lab.<domain>                             # from the Mac, via Pi-hole
ssh edge-cp1 chronyc -n sources                                   # .21 and .22 listed
ssh edge-w1 journalctl -u keepalived -n 20                        # MASTER/BACKUP changes
```

Failover by hand: `ssh edge-w1 sudo systemctl stop coredns` → the VIP moves to edge-w2 within about 6 s;
`start` it again → edge-w1 takes it back.
