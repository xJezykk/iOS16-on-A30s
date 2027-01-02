#!/bin/bash
# Writes the HFS root (disk-fixed.img from 1 MiB, 16 GiB) to userdata in TWRP:
# 256 MiB gz chunks via adb push (exec-in is broken on this TWRP), sha1-verified.
set -eo pipefail
A="${ADB:-adb}${SERIAL:+ -s $SERIAL}"
IMG=${1:?usage: flash-userdata.sh ROOT.img [OFFSET_MIB]}
OFF=${2:-1}
DEV=${DEV:-$($A shell 'readlink -f /dev/block/by-name/userdata' | tr -d '\r')}
if [[ ! "$DEV" =~ ^/dev/block/mmcblk[0-9]+p[0-9]+$ ]]; then
	echo "cannot resolve userdata to an eMMC partition: $DEV" >&2
	exit 1
fi
echo "resolved userdata: $DEV"
T=$(mktemp -t a40chunk.XXXXXXXX)
trap 'rm -f "$T"' EXIT
PUSH_T=$T
if [[ "${ADB:-adb}" == *.exe ]]; then
	PUSH_T=$(wslpath -w "$T")
fi
N=64; C=256
for i in $(seq ${START:-0} $((N-1))); do
  want=$(dd if=$IMG bs=1M skip=$((OFF + i*C)) count=$C 2>/dev/null | shasum | cut -d' ' -f1)
  dd if=$IMG bs=1M skip=$((OFF + i*C)) count=$C 2>/dev/null | gzip -1 > "$T"
  for try in 1 2 3; do
    got=
    if $A push "$PUSH_T" /tmp/c.gz >/dev/null; then
      got=$($A shell "zcat /tmp/c.gz | dd of=$DEV bs=1048576 seek=$((i*C)) 2>/dev/null; dd if=$DEV bs=1048576 skip=$((i*C)) count=$C 2>/dev/null | sha1sum" | cut -d' ' -f1) || got=
    fi
    if [ "$got" = "$want" ]; then echo "chunk $i/$((N-1)) OK"; break; fi
    echo "chunk $i try $try MISMATCH"
    [ "$try" = 3 ] && { echo FAILED; exit 1; }
  done
done
$A shell 'rm -f /tmp/c.gz; sync'; echo ALL DONE
