#!/usr/bin/env bash
# Wipe and health-test ONE SD card in a single pass (README §8, CHECKLIST Step 1a). macOS only.
#
# f3write fills the card with pseudo-random data and dd tops up the free space it leaves (f3 10 stops tens of
# MB short of full): together, the wipe. f3read reads f3write's data back and verifies it (bad sectors +
# counterfeit capacity). Erasing the wrong disk is unrecoverable, so this script
# refuses anything that doesn't look like exactly one SD card:
#   - not macOS, run as root (sudo is never needed), f3 not installed
#   - a disk ID that isn't a whole disk (`disk4`, not `disk4s1` or `/dev/disk4`), or doesn't exist
#   - the boot disk, or any disk behind the boot volume's APFS container
#   - disk images / virtual disks, read-only media
#   - internal disks, unless the bus is "Secure Digital" (a MacBook's built-in SD slot)
#   - anything that is neither an SD-bus device nor removable media (so: no external SSDs or HDDs)
#   - anything over 64 GB or under 1 GB
#   - a disk with macOS partitions (APFS, HFS+, Apple boot/recovery), or a volume mounted outside /Volumes
#   - more than one SD / removable / external disk attached: insert ONE card, unplug other drives
# Then it asks for three confirmations:
#   1. type the disk ID back
#   2. physically remove the card and reinsert it: the disk must disappear, then come back with the same
#      ID, size and name (proves the disk you named is the card in your hand)
#   3. type "WIPE <node>"; the identity is checked once more immediately before the erase
#
# Usage:
#   scripts/sd-wipe-verify.sh [--check] <diskN> <node>
#   scripts/sd-wipe-verify.sh disk4 edge-cp1
#   scripts/sd-wipe-verify.sh --check disk4 edge-cp1    # run every check, ask nothing, change nothing
#   <node>: edge-cp1, edge-w1 .. edge-w9, spare / spare1 .. spare9 (hot-spare cards),
#           or maker-pi4 (the spare Pi 4 for Pico projects, rpi-pico-maker-lab; never on VLAN 90)
#
# Output: evidence/sd-<node>-<timestamp>.log (no secrets: disk name, size, bus, f3 results). Commit it.
# Exit: 0 = PASS · 1 = FAIL, bin the card · 2 = refused or aborted (the card was not touched unless it says so)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAX_BYTES=64000000000 # 64 GB: every edge card is 32 GB; larger is probably not an SD card
MIN_BYTES=1000000000
MIN_OK_RATIO=90       # f3read must verify at least this % of the card's size (counterfeit check)
LABEL="PIWIPE"
SEAT_TIMEOUT=180      # seconds to wait for the card to be removed / reinserted

refuse() { echo "REFUSED: $*" >&2; echo "Nothing was written to any disk." >&2; exit 2; }
abort() { echo "ABORTED: $*" >&2; echo "Nothing was written to any disk." >&2; exit 2; }
usage() { sed -n '/^# Usage:/,/^#   <node>/p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

# pkey <plist-text> <key path> → value ("" if absent). Arrays give their length.
pkey() { printf '%s' "$1" | plutil -extract "$2" raw -o - - 2>/dev/null || true; }
disk_plist() { diskutil info -plist "$1" 2>/dev/null; }
whole_of() { pkey "$(disk_plist "$1")" ParentWholeDisk; }

# f3read summary → checks. Prints a reason and returns 1 on FAIL.
f3_verdict() { # <f3read output file> <card bytes>
  local out="$1" bytes="$2" ok_sectors lost_sectors k n ok_pct
  lost_sectors="$(sed -nE 's/^ *Data LOST:.*\(([0-9]+) sectors\).*/\1/p' "$out" | tail -1)"
  ok_sectors="$(sed -nE 's/^ *Data OK:.*\(([0-9]+) sectors\).*/\1/p' "$out" | tail -1)"
  if [[ -z "$lost_sectors" || -z "$ok_sectors" ]]; then
    echo "f3read summary not found in its output"; return 1
  fi
  for k in "Corrupted" "Slightly changed" "Overwritten"; do
    n="$(sed -nE "s/^[[:space:]]*${k}:.*\(([0-9]+) sectors\).*/\1/p" "$out" | tail -1)"
    if [[ "${n:-0}" != "0" ]]; then echo "${k}: ${n} sectors"; return 1; fi
  done
  if [[ "$lost_sectors" != "0" ]]; then echo "Data LOST: ${lost_sectors} sectors"; return 1; fi
  ok_pct=$(( ok_sectors * 512 * 100 / bytes ))
  if (( ok_pct < MIN_OK_RATIO )); then
    echo "only ${ok_pct}% of the card's ${bytes} bytes verified (< ${MIN_OK_RATIO}%): counterfeit or failing"
    return 1
  fi
  echo "0 sectors lost, ${ok_pct}% of the card verified"
}

# Internal hook for testing the verdict parser: scripts/sd-wipe-verify.sh --self-test-verdict <file> <bytes>
if [[ "${1:-}" == "--self-test-verdict" ]]; then
  if f3_verdict "$2" "$3"; then exit 0; else exit 1; fi
fi

# ---- Arguments --------------------------------------------------------------
CHECK_ONLY=0
if [[ "${1:-}" == "--check" ]]; then CHECK_ONLY=1; shift; fi
[[ $# -eq 2 ]] || usage
DISK="$1"
NODE="$2"

[[ "$DISK" =~ ^disk[0-9]+$ ]] || refuse "'$DISK' is not a whole-disk ID. Use the form disk4 (not disk4s1 or /dev/disk4)."
[[ "$NODE" =~ ^(edge-(cp1|w[1-9])|spare[1-9]?|maker-pi4)$ ]] || refuse "'$NODE' is not a node name (edge-cp1, edge-w1..edge-w9, spare, spare1..spare9, maker-pi4)."

# ---- Environment ------------------------------------------------------------
[[ "$(uname -s)" == "Darwin" ]] || refuse "macOS only. On Linux use README §8.4."
[[ "$(id -u)" -ne 0 ]] || refuse "do not run as root: sudo is not needed, and it would lift macOS's own safety checks."
for t in diskutil plutil f3write f3read caffeinate; do
  command -v "$t" >/dev/null || refuse "'$t' not found (f3: brew install f3)."
done

# ---- Identity checks --------------------------------------------------------
INFO="$(disk_plist "$DISK")" || refuse "$DISK does not exist. Run: diskutil list physical"
[[ "$(pkey "$INFO" WholeDisk)" == "true" ]] || refuse "$DISK is not a whole disk."

BOOT_DISKS="$(whole_of /)"
n="$(pkey "$(disk_plist /)" APFSPhysicalStores)"
for (( i = 0; i < ${n:-0}; i++ )); do
  store="$(pkey "$(disk_plist /)" "APFSPhysicalStores.$i.APFSPhysicalStore")"
  BOOT_DISKS="$BOOT_DISKS $(whole_of "$store")"
done
for b in $BOOT_DISKS; do
  [[ "$b" != "$DISK" ]] || refuse "$DISK is (or backs) the macOS boot disk."
done

INTERNAL="$(pkey "$INFO" Internal)"
BUS="$(pkey "$INFO" BusProtocol)"
REMOVABLE="$(pkey "$INFO" RemovableMedia)"
WRITABLE="$(pkey "$INFO" WritableMedia)"
VIRTUAL="$(pkey "$INFO" VirtualOrPhysical)"
BYTES="$(pkey "$INFO" TotalSize)"
NAME="$(pkey "$INFO" MediaName)"

[[ "$VIRTUAL" != "Virtual" && "$BUS" != "Disk Image" ]] || refuse "$DISK is a disk image / virtual disk."
[[ "$WRITABLE" == "true" ]] || refuse "$DISK is read-only (is the SD adapter's lock switch on?)."
if [[ "$INTERNAL" == "true" && "$BUS" != "Secure Digital" ]]; then
  refuse "$DISK is an internal disk (bus: ${BUS:-unknown}) and not the built-in SD slot."
fi
if [[ "$BUS" != "Secure Digital" && "$REMOVABLE" != "true" ]]; then
  refuse "$DISK is neither on the SD bus nor removable media (bus: ${BUS:-unknown}): looks like an external drive, not a card."
fi
[[ "$BYTES" =~ ^[0-9]+$ ]] || refuse "could not read the size of $DISK."
(( BYTES <= MAX_BYTES )) || refuse "$DISK is $((BYTES / 1000000000)) GB: over the 64 GB limit for an edge SD card."
(( BYTES >= MIN_BYTES )) || refuse "$DISK is under 1 GB: no card inserted?"

LAYOUT="$(diskutil list -plist "$DISK")"
parts="$(pkey "$LAYOUT" AllDisksAndPartitions.0.Partitions)"
for (( i = 0; i < ${parts:-0}; i++ )); do
  content="$(pkey "$LAYOUT" "AllDisksAndPartitions.0.Partitions.$i.Content")"
  mnt="$(pkey "$LAYOUT" "AllDisksAndPartitions.0.Partitions.$i.MountPoint")"
  case "$content" in
    Apple_APFS* | Apple_HFS* | Apple_Boot | Apple_CoreStorage | Apple_KernelCoreDump)
      refuse "$DISK has a macOS partition ($content): a Pi card never does. Wrong disk?" ;;
  esac
  if [[ -n "$mnt" && "$mnt" != /Volumes/* ]]; then
    refuse "$DISK has a volume mounted at $mnt (outside /Volumes)."
  fi
done

# Exactly one candidate attached: every external physical disk, plus the built-in SD slot if it holds a card
# (which macOS lists as internal).
CANDIDATES=""
all="$(diskutil list -plist physical)"
n="$(pkey "$all" WholeDisks)"
for (( i = 0; i < ${n:-0}; i++ )); do
  d="$(pkey "$all" "WholeDisks.$i")"
  q="$(disk_plist "$d")" || continue
  if [[ "$(pkey "$q" Internal)" != "true" || "$(pkey "$q" BusProtocol)" == "Secure Digital" ]]; then
    CANDIDATES="$CANDIDATES $d"
  fi
done
CANDIDATES="${CANDIDATES# }"
if [[ "$CANDIDATES" != "$DISK" ]]; then
  diskutil list physical >&2 || true
  refuse "exactly one SD/removable/external disk must be attached, found: ${CANDIDATES:-none}. Unplug other drives and insert ONE card."
fi

FINGERPRINT="$BYTES|$NAME|$BUS"
fingerprint() { local q; q="$(disk_plist "$DISK")" || return 1; echo "$(pkey "$q" TotalSize)|$(pkey "$q" MediaName)|$(pkey "$q" BusProtocol)"; }

# ---- Summary ----------------------------------------------------------------
if (( CHECK_ONLY )); then HEADLINE="WOULD DESTROY EVERYTHING ON THIS DISK (--check: nothing will be written)"
else HEADLINE="ABOUT TO DESTROY EVERYTHING ON THIS DISK"; fi
GB="$(awk -v b="$BYTES" 'BEGIN { printf "%.1f", b / 1e9 }')"
cat <<EOF

================================================================================
  $HEADLINE
    Disk:       /dev/$DISK
    Size:       $BYTES bytes ($GB GB)
    Name:       ${NAME:-<none>}
    Bus:        ${BUS:-unknown}   internal: ${INTERNAL:-?}   removable media: ${REMOVABLE:-?}
    For node:   $NODE
================================================================================
EOF
diskutil list "$DISK"

if (( CHECK_ONLY )); then
  echo "Check only (--check): every guardrail passed. Nothing was written."
  exit 0
fi

# ---- Confirmation 1: type the disk ID ---------------------------------------
echo
read -r -p "Confirmation 1/3. Type the disk ID shown above to continue: " typed
[[ "$typed" == "$DISK" ]] || abort "you typed '$typed', not '$DISK'."

# ---- Confirmation 2: physical remove + reinsert -----------------------------
diskutil unmountDisk "$DISK" >/dev/null || abort "could not unmount $DISK (a volume on it is in use?)."
echo
echo "Confirmation 2/3. REMOVE the card (or the reader) now. Waiting up to ${SEAT_TIMEOUT}s for $DISK to disappear..."
gone=0
for (( t = 0; t < SEAT_TIMEOUT; t++ )); do
  q="$(disk_plist "$DISK")" || { gone=1; break; }
  # A USB reader can stay attached with no media: size 0 also counts as removed.
  [[ "$(pkey "$q" TotalSize)" == "0" ]] && { gone=1; break; }
  sleep 1
done
(( gone )) || abort "$DISK did not disappear. The disk you named is not the card you removed."
echo "  $DISK is gone. Now REINSERT the same card. Waiting up to ${SEAT_TIMEOUT}s..."
back=0
for (( t = 0; t < SEAT_TIMEOUT; t++ )); do
  if fp="$(fingerprint)" && [[ "${fp%%|*}" != "0" && -n "${fp%%|*}" ]]; then back=1; break; fi
  sleep 1
done
(( back )) || abort "$DISK did not come back. If the card got a new ID, run: diskutil list physical, then start again."
sleep 3 # let macOS finish attaching before re-reading it
[[ "$(fingerprint)" == "$FINGERPRINT" ]] || abort "the disk that came back as $DISK has a different size, name or bus. Start again."
echo "  Same card is back as $DISK."

# ---- Confirmation 3: type WIPE <node> ---------------------------------------
echo
read -r -p "Confirmation 3/3. Type 'WIPE $NODE' to erase /dev/$DISK: " typed
[[ "$typed" == "WIPE $NODE" ]] || abort "you typed '$typed'."
echo "Erasing in 10 seconds. Ctrl-C to stop."
for s in 10 9 8 7 6 5 4 3 2 1; do printf '%s ' "$s"; sleep 1; done; echo
[[ "$(fingerprint)" == "$FINGERPRINT" ]] || abort "$DISK changed during the countdown. Start again."

# ---- Point of no return -----------------------------------------------------
mkdir -p "$ROOT/evidence"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$ROOT/evidence/sd-$NODE-$STAMP.log"
F3OUT="$(mktemp)"
trap 'rm -f "$F3OUT"' EXIT
trap 'echo; echo "INTERRUPTED: /dev/$DISK is partly wiped and NOT tested. Run the script again for this card." >&2; exit 2' INT TERM

{
  echo "sd-wipe-verify $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "date:    $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "node:    $NODE"
  echo "card:    ${NAME:-<none>} · $BYTES bytes · bus ${BUS:-unknown} (as /dev/$DISK)"
  echo "tool:    $(f3write --version 2>&1 | head -1)"
  echo
} >"$LOG"

echo "== Erasing /dev/$DISK as one FAT32 volume ($LABEL)"
diskutil eraseDisk FAT32 "$LABEL" MBRFormat "/dev/$DISK"

VOL="${DISK}s1"
VINFO="$(disk_plist "$VOL")" || { echo "FAIL: $VOL missing after erase" >&2; exit 1; }
MNT="$(pkey "$VINFO" MountPoint)"
[[ "$(pkey "$VINFO" ParentWholeDisk)" == "$DISK" && "$MNT" == /Volumes/* ]] \
  || { echo "FAIL: unexpected volume after erase ($VOL at '${MNT:-not mounted}'); stopping before f3." >&2; exit 1; }

echo "== f3write $MNT  (the wipe: ~45-60 min for 32 GB; the Mac is kept awake)"
caffeinate -i f3write "$MNT" | tee -a "$LOG" \
  || { echo "RESULT: FAIL (f3write stopped with an error)" | tee -a "$LOG" >&2; exit 1; }

# f3write leaves some free space unwritten (seen with f3 10.0: ~40-75 MB). Overwrite it too, or old data survives there.
echo "== Overwriting the free space f3write left"
dd if=/dev/urandom of="$MNT/zz-fill-1m.bin" bs=1m 2>/dev/null || true # stops with "no space left": expected
dd if=/dev/urandom of="$MNT/zz-fill-4k.bin" bs=4k 2>/dev/null || true
FREE_KB="$(df -k "$MNT" | awk 'NR == 2 {print $4}')"
echo "wipe:    ${FREE_KB} KB left unwritten after the fill" | tee -a "$LOG"
if (( FREE_KB > 1024 )); then
  echo "RESULT: FAIL (wipe incomplete: ${FREE_KB} KB unwritten). Run the script again; if it repeats, bin the card." | tee -a "$LOG" >&2
  exit 1
fi

echo "== f3read $MNT  (the health test: ~20-30 min)"
caffeinate -i f3read "$MNT" | tee "$F3OUT" | tee -a "$LOG" \
  || echo "(f3read exited with an error; judging from its summary)" | tee -a "$LOG" >&2

if reason="$(f3_verdict "$F3OUT" "$BYTES")"; then
  RESULT=PASS
  CODE=0
else
  RESULT=FAIL
  CODE=1
fi
printf '\nRESULT: %s (%s)\n' "$RESULT" "$reason" | tee -a "$LOG"

# macOS (loginwindow, Finder, Spotlight) can hold a freshly written volume for a few seconds: retry, then explain.
ejected=0
for attempt in 1 2 3 4 5 6; do
  if diskutil eject "/dev/$DISK" >/dev/null 2>&1; then ejected=1; break; fi
  sleep 5
done
if (( ejected )); then
  echo "Card ejected: safe to remove."
else
  echo "Could not eject /dev/$DISK: macOS is still using the $LABEL volume. This does NOT affect the result below."
  echo "Eject it before removing the card: Finder sidebar, eject button next to $LABEL, or run: diskutil eject $DISK"
fi
echo
echo "Log: ${LOG#"$ROOT"/}"
if (( CODE == 0 )); then
  echo "PASS: label the card '$NODE $(date +%Y-%m-%d)'. Leave it as is: Imager overwrites it at Step 6."
else
  echo "FAIL: bin this card (physically destroy it) and note it in README §7."
fi
exit "$CODE"
