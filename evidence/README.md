# Build log

Audit trail for the physical build, newest first: SD card wipe and health-test logs (`sd-*.log`), photos (`photos/`)
and what each milestone proved. One entry per milestone; the work order is [`CHECKLIST.md`](../CHECKLIST.md).

Before committing anything here: no secrets in logs, and photos go through the
[photo rules](#adding-photos) (no location data, no serials or labels with passwords in shot).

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
Not yet in these photos: the Edimax switch, the Anker charger and cabling.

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
   exiftool -all= -overwrite_original evidence/photos/<yyyy-mm-dd>-<what>.jpg
   exiftool -a -G1 -s evidence/photos/<yyyy-mm-dd>-<what>.jpg   # check: no GPS, camera or serial fields left
   ```

3. Look at the photo itself: no serial-number stickers, Wi-Fi or router password labels, screens or post in shot.
4. Add it to this log under its milestone's entry.
