# Build log

Audit trail for the physical build, newest first: SD card wipe and health-test logs (`sd-*.log`), photos (`photos/`)
and what each milestone proved. One entry per milestone; the work order is [`CHECKLIST.md`](../CHECKLIST.md).

Before committing anything here: no secrets in logs, and photos go through the
[photo rules](#adding-photos) (no location data, no serials or labels with passwords in shot).

## 2026-12-15: Step 1b, switch and power cabled (unpowered)

**Network:** Pis on Edimax ports 8 to 5, uplink port 1 left unplugged. Checked against the photos, cable by cable:

| Edimax port | Cable | Pi end | Checked in |
|---|---|---|---|
| 8 | black | `edge-cp1` (Pi 4, top) | ports photo, network photo |
| 7 | red | `edge-w1` | ports photo, network photo |
| 6 | blue | `edge-w2` | ports photo, network photo |
| 5 | grey | `edge-w3` (bottom) | ports photo, network photo |
| 4 to 1 | none | — | ports photo: empty |

The port map lives in [README §4.3](../README.md#43-edimax-port-map).

**Power:** Anker PowerPort 6 → white USB-C to `edge-cp1`, black micro-USB to W1, W2 and W3 (power photo). The Edimax
DC-in jack has its barrel cable in (network photo). The Anker stays unplugged at the wall until Step 6.

<p>
  <img src="photos/2026-12-15-edimax-ports.jpg" alt="Edimax rear: black cable in port 8, red in 7, blue in 6, grey in 5; ports 4 to 1 empty" width="520">
</p>
<p>
  <img src="photos/2026-12-15-edimax-top.jpg" alt="Edimax from above with the black, red, blue and grey cables in its left-hand ports" width="260">
  <img src="photos/2026-12-15-cabling-network.jpg" alt="Network cables at the stack: black to CP1, red to W1, blue to W2, grey to W3" width="240">
  <img src="photos/2026-12-15-cabling-power.jpg" alt="Power cables at the stack: white USB-C to CP1, black micro-USB to W1, W2 and W3" width="240">
</p>

## 2026-12-14: Step 1, SD cards wiped and tested, cluster stacked

**SD cards (Step 1a):** all four wiped and health-tested with `scripts/sd-wipe-verify.sh`. All **PASS**.

| Node | Card | Result | Verified | Log |
|---|---|---|---|---|
| `edge-cp1` | SanDisk Edge 32 GB | PASS, 0 sectors lost | 99.9% | [log](sd-edge-cp1-20261214-113058.log) |
| `edge-w1` | Kingston Canvas Select Plus 32 GB | PASS, 0 sectors lost | 99.9% | [log](sd-edge-w1-20261214-132623.log) |
| `edge-w2` | Kingston Canvas Select Plus 32 GB | PASS, 0 sectors lost | 99.9% | [log](sd-edge-w2-20261214-145617.log) |
| `edge-w3` | Kingston Canvas Select Plus 32 GB | PASS, 0 sectors lost | 99.9% | [log](sd-edge-w3-20261214-155615.log) |

Cards are blank (wiped), labelled per node and paired with their original Pi. Nothing is flashed until Step 6.

**Physical stack (Step 1b):** relabelled with hostnames, `edge-cp1` (Pi 4) on top for airflow, then W1, W2, W3.
The Edimax, the Anker and cabling followed on 2026-12-15 (entry above).

<p>
  <img src="photos/2026-12-14-stack-ports.jpg" alt="Stack from the USB and Ethernet end: edge-cp1 (Pi 4, blue USB 3 ports) on top, three Pi 3s below" width="260">
  <img src="photos/2026-12-14-stack-hdmi-side.jpg" alt="Stack from the HDMI side, hostname labels RPi4 4GB CP1, W1, W2, W3" width="260">
  <img src="photos/2026-12-14-stack-gpio-side.jpg" alt="Stack from the GPIO side, hostname labels visible on each layer" width="260">
</p>

## Adding photos

1. Drop the originals into `images/` at the repo root. It's git-ignored, so originals with location data never get committed.
2. Strip metadata, convert and shrink (the pre-commit check rejects files over 500 KB):

   ```bash
   sips -s format jpeg -s formatOptions 85 -Z 1600 images/<original> --out evidence/photos/<yyyy-mm-dd>-<what>.jpg
   # -Z 1600 also enlarges smaller images: leave it out when the original is under 1600 px
   exiftool -all= -overwrite_original evidence/photos/<yyyy-mm-dd>-<what>.jpg
   exiftool -a -G1 -s evidence/photos/<yyyy-mm-dd>-<what>.jpg   # check: no GPS, camera or serial fields left
   ```

3. Look at the photo itself: no serial-number stickers, Wi-Fi or router password labels, screens or post in shot.
4. Add it to this log under its milestone's entry.
