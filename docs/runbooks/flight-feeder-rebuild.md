# Runbook: rebuild the flight feeder as code, with a card swap

CHECKLIST N-26 (weekend project) and the start of the parked flight feeder projects. Rebuild the ADS-B feeder
(`flight`, the Pi 2 with the FlightAware Pro Stick Plus) from git onto a **new SD card**, then swap cards.

**Pass:**

- the feeder is back on the **same** FlightAware site and Flightradar24 radar (no new site, history kept);
- **data gap under 10 minutes** (the card swap only);
- **zero hand edits on the feeder**: everything comes from the playbook, and a second run reports 0 changed;
- the old card is untouched until the new one has run for a week: it is the rollback.

**Who runs what:** you run every step that needs your age key or sudo on the feeder (capturing the identity,
`sops edit`, the playbook). Claude writes the code (phase 1 PR) and checks results between steps.

**Login reminder:** the feeder's SSH user is `tdawson` (`ssh flight`); sudo needs the password (Bitwarden).

**Never in this repo in plain text:** the FlightAware feeder ID and site number, the Flightradar24 sharing key
and radar ID, the receiver's latitude, longitude and antenna height. They live in SOPS
(`secrets/flight-feeder.yaml`), like `base_domain`.

---

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Hardware | Keep the **Pi 2** and the one SDR stick | It only decodes and feeds two clients (about 75 MB in use). The extras run on the edge |
| OS | **Raspberry Pi OS Lite 32-bit, Bookworm** ("Legacy"), unless phase 0 confirms FlightAware ships **armhf** packages for Trixie | The Pi 2 v1.1 is 32-bit only. FlightAware's Bookworm armhf repo is known good; Trixie armhf is unconfirmed. Bookworm is supported to mid-2028 |
| Where the code lives | **This repo**: `ansible/roles/flight_feeder`, identity in SOPS | Reuses the `base`, `hardening` and `rpi_health` roles and the SOPS setup. (The earlier note said "the private repo"; nothing secret is in plain text either way) |
| Hostname | `adsb1` (role name, replaces the history name `rpi-u1`) | Same naming as the edge nodes |
| Network | **DHCP**; the UDR's fixed IP for the Pi 2's MAC stays | Same Pi, same MAC, same IP: no UDR change for the swap |
| Packages | `dump1090-fa`, `piaware`, `fr24feed`. **Not** `dump978-fa` / `skyaware978` | 978 MHz UAT is US only; it stole the SDR after the 2026-12-20 power cut |
| Map | Keep SkyAware for now; `tar1090` on the edge replaces it in phase 5 | One change at a time |
| Feeding during staging | **Off** (`flight_feeder_feeding: false`) | Two receivers on one feeder ID at once double-counts and confuses MLAT |

## Hardware

| Item | Status |
|---|---|
| New SD card, 32 GB, A1/A2 (endurance type if possible) | **Needed** |
| Pi 2, Pro Stick Plus, 3 dBi antenna, PSU | Have; reused |
| A Pi to stage the card on for an hour: **maker-pi4** on its wired port (Home, dock port 2) | Have. A 32-bit card boots on a Pi 4 |
| Second SDR + splitter for true zero downtime | **Not worth it** (see the feeding row above) |
| Proper 1090 MHz antenna mounted high + low-loss coax | Optional, later: the biggest range upgrade |

---

## Phase 0: prepare (no downtime)

- [ ] **Confirm the OS** (Claude): check FlightAware's repo for Trixie armhf packages; record the choice above
- [ ] **Homelab SSH key and sudo password** for `tdawson` in Bitwarden (key already added 2026-12-20)
- [ ] **Capture the identity into SOPS.** On the feeder, read each value into your clipboard (`| pbcopy` from
      your own terminal), then paste it into `sops edit secrets/flight-feeder.yaml`. Never paste into chat.

      | SOPS key | Where it is on the feeder |
      |---|---|
      | `piaware_feeder_id` | `/var/cache/piaware/feeder_id` (keeps the FlightAware site) |
      | `fr24_sharing_key` | `fr24key=` in `/etc/fr24feed.ini` |
      | `feeder_lat`, `feeder_lon` | FlightAware site settings / `piaware-config -show` |
      | `feeder_alt_m` | Antenna height above sea level, metres (MLAT needs it) |

      Non-secret settings go in `ansible/inventory/host_vars/adsb1.yml`: gain (`RECEIVER_GAIN` from
      `/etc/default/dump1090-fa`), adaptive range on/off, `fr24feed` receiver type and port.
- [ ] **Download** Raspberry Pi OS Lite 32-bit (the chosen release) with cloud-init support
- [ ] Tell Claude the values are in; Claude checks the file decrypts **structure only** (key names), never values

## Phase 1: the code (Claude, one PR)

- [ ] Inventory: host `adsb1` in a new `flight_feeders` group (`ansible_host` = the feeder's IP, user `tdawson`)
- [ ] `cloud-init` render for `adsb1`: user `tdawson` + homelab key, hostname, **DHCP**, no Wi-Fi
- [ ] Role `flight_feeder`:
  - FlightAware repo (`piaware-release` for the chosen release), `dump1090-fa`, `piaware` pinned
  - `piaware_feeder_id` written **before** PiAware first starts (`piaware-config feeder-id …`)
  - location, altitude and gain from SOPS and host vars; `dump978-fa`/`skyaware978` absent (`state: absent`)
  - `fr24feed` from the Flightradar24 repo, `/etc/fr24feed.ini` templated (key from SOPS, Beast from
    `dump1090-fa` on 30005 or AVR on 30002 as today)
  - `flight_feeder_feeding` (default `true`): when `false`, `piaware` and `fr24feed` are installed but
    stopped and disabled
  - all secret tasks `no_log: true`
- [ ] Site play: `base`, `hardening` (SSH key-only), `rpi_health` (phone alerts), `flight_feeder`. Host firewall:
      SSH from Home, 30005 from the edge (for phase 4), nothing else in
- [ ] Makefile: `make cloud-init NODE=adsb1` works; `make baseline` gains `EXTRA="…"` (passed to
      `ansible-playbook`) for the staging run
- [ ] `ansible-lint` and `--check` clean

## Phase 2: stage the new card on maker-pi4 (no feeder downtime)

maker-pi4 is offline for about an hour. **Pause its Uptime Kuma monitor** first, or the phone gets Down/Up.

1. `make cloud-init NODE=adsb1`; flash the new card with Imager, **no customisation**; copy the rendered files
   to the boot partition (same as the edge nodes)
2. Shut down maker-pi4, take out its card (keep it safe), put the new card in, **cable it to dock port 2**
   (Home), power on. It gets a Home DHCP address: find it in the UDR client list or ask Claude
3. Run the playbook against that address with feeding off:
   `make baseline LIMIT=adsb1 EXTRA="-e ansible_host=<staging-ip> -e flight_feeder_feeding=false"`.
   Expect `dump1090-fa` to complain (no SDR on maker-pi4): that's fine.
4. Run it again: **0 changed** (the idempotence check)
5. Check: `dpkg -l | grep -E 'dump978|skyaware978'` prints nothing; `piaware-config -show feeder-id`
   matches (Claude compares, masked); `systemctl is-enabled piaware fr24feed` → disabled
6. `sudo poweroff`, take the new card out, put maker-pi4's own card back, cable off, power on;
   **resume its Kuma monitor** and check it goes green

## Phase 3: the swap (timed, about 5 minutes of no data)

Note the clock at each **T**.

- [ ] **T0** `ssh flight 'sudo poweroff'`; wait for the green LED to stop flashing (about 20 s); pull power
- [ ] Swap cards; **label the old card** "flight old: rollback, do not wipe"
- [ ] **T1** Power on. Wait about 2 minutes (Pi 2 boot)
- [ ] `ssh-keygen -R flight` and `ssh-keygen -R <feeder-ip>` on the Mac (new host keys; recorded, allowed)
- [ ] **T2** Turn feeding on: `make baseline LIMIT=adsb1` (default `flight_feeder_feeding: true`)
- [ ] **T3** Data flowing:
  - `piaware-status`: dump1090 connected, FlightAware connected, MLAT enabled
  - `fr24feed-status`: Receiver connected
  - FlightAware stats page: **same site**, receiver live; Flightradar24 radar shows online
- [ ] **T4** (5–15 min later) MLAT synchronised on the FlightAware stats page
- [ ] Second playbook run: 0 changed

**Rollback (any time in the first week):** power off, put the old card back, power on. It comes up exactly as
before; nothing on it was changed. Then `ssh-keygen -R` again.

## Phase 3b: afterwards

- [ ] After a week of normal stats: image the old card (Step 2c method) for the archive, then it's a spare
- [ ] Update: UDR client name (`adsb1`), Pi-hole record, `~/.ssh/config` (`flight` → alias of `adsb1`),
      NetBox device; Uptime Kuma ping monitor for the feeder (needs an edge → feeder ICMP rule, like maker-pi4)
- [ ] Tick N-26 in the CHECKLIST

---

## Phase 4: send the data to the edge (UDR, `home-iac-udr`)

- [ ] Rule **RPi Cluster → feeder, TCP 30005** (Beast) and ICMP, to that one host. Same direction as the
      maker-pi4 ping: the edge reaches out; nothing on IoT gets into the edge

## Phase 5: `ultrafeeder` on the edge (Flux)

- [ ] `ultrafeeder` (readsb + tar1090 + feed and MLAT clients) in a `flight` namespace, pinned to **edge-cp1**
      (the Pi 3 workers are about 60% full), reading Beast from the feeder's 30005
- [ ] Location and altitude from `gitops/secrets/` (SOPS, cluster key); MLAT needs them
- [ ] Feeds: **adsb.fi**, **airplanes.live**, **adsb.lol**, each with its MLAT client. Read each one's current
      terms and data policy before turning it on. FlightAware and Flightradar24 stay on the Pi 2, so they don't
      depend on the edge
- [ ] `tar1090` map from Home: needs MetalLB or an ingress first (backlog), or a port-forward meanwhile

## Phase 6: alerts (Flux)

- [ ] `plane-alert` (community database of interesting airframes: military, Red Arrows, BBMF) plus our watch-list
- [ ] "Heading our way" (closest approach near home), emergency squawks 7500/7600/7700
- [ ] Its own ntfy topic (random, in SOPS), quiet hours and a rate limit (ntfy free tier: 250/day for the house)

## Phase 7: extras

Grafana stats, range plot, antenna upgrade, a "what's overhead" Pico display on maker-pi4.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| FlightAware shows a **new** site | PiAware started before the feeder ID was set | Stop `piaware`, `piaware-config feeder-id <id>` (from SOPS), start; ask FlightAware to merge if a site was created |
| `usb_claim_interface error -6` / "Device or resource busy" | Something else holds the SDR (a 978 package) | `dpkg -l \| grep 978`; the role should have removed them |
| MLAT "not synchronised" for over 30 min | Location or altitude wrong or missing; clock not synced | Check SOPS values; `timedatectl` shows synchronised |
| `fr24feed` "Receiver: not connected" | Wrong receiver type or port in `fr24feed.ini` | Match what `dump1090-fa` serves (30005 Beast / 30002 AVR) |
| Aircraft count low after the swap | Gain setting lost | `RECEIVER_GAIN` in host vars matches the old card's |
| Pi 2 reboots or `throttled` ≠ 0x0 | Weak PSU (the Pro Stick Plus draws power) | Use a 2.5 A supply; `rpi_health` will alert |
