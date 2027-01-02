# A30s first-boot build

This is a bring-up recipe and status note, not a report of a successful normal
boot. CI built the pinned kernel and packaged the checked-in static fixer. The
fixer boot was flashed, but PID 1 panicked with SIGBUS before the fixer could
halt. The normal boot image remains unflashed.

## Kernel and fixer CI

Run `.github/workflows/xnu-a30s.yml` with `workflow_dispatch` (or push the
branch and let its path-filtered workflow run). After target and LSE checks,
`a30s-kernel-verified-<commit>` uploads the kernel on its own, before any fixer
checks or packaging. On full success, `a30s-kernel-<commit>` contains
`kernel.development.sweet`, the checked-in `launchd.a40fix`, `SHA256SUMS`, and
build provenance. If verification fails, the kernel is instead uploaded as
`a30s-kernel-unverified-<commit>` for diagnosis; it is not boot-ready.
The workflow fetches the pinned ios-sweet `0001`–`0081` patch series, applies
the local Xcode and A40 port patches afterward, targets Cortex-A73 without
LSE, and scans the built kernel with `llvm-objdump`. Do not substitute an A40
boot image.
The early-screen assembly change is applied separately before the remaining
port patch so a hunk-offset mismatch cannot silently skip the entire port.
CI does not build the fixer: it packages the repository's static
`fixer/launchd.a40fix` and checks that it has `LC_UNIXTHREAD`, with no
`LC_MAIN` or `LC_LOAD_DYLINKER`. This keeps fixer compilation or validation
from preventing the already-verified kernel upload.
The successful CI run is
[53246419570](https://github.com/xJezykk/iOS16-on-A30s/actions/runs/53246419570).
Its kernel SHA-256 is
`4755a8be8efa1d19782acc24c433fd4da70632671a3217044a53775fc14ea961`; the
static fixer SHA-256 is
`031d18c9942f2ce91c32ddce747f4f9cc4c63d3161e565c462bf54caecd9433d`.

## Extract the D22AP tree in WSL

Install `unzip` and the `ipsw` command-line tool in WSL. With the iPhone X
16.7.16 IPSW saved locally:

```bash
mkdir -p ipsw
unzip -Z1 /path/to/iPhone10,3_16.7.16_Restore.ipsw |
  grep -F 'Firmware/all_flash/DeviceTree.d22ap.im4p'
unzip -p /path/to/iPhone10,3_16.7.16_Restore.ipsw \
  Firmware/all_flash/DeviceTree.d22ap.im4p > ipsw/DeviceTree.d22ap.im4p
ipsw img4 im4p extract ipsw/DeviceTree.d22ap.im4p -o ipsw/d22ap.adt
```

If the exact member is absent, inspect the `unzip -Z1` output and use the
matching `DeviceTree.d22ap.im4p`; do not feed the `.im4p` container directly
to `mkadt.py`.

## Package normal and fixer boot images

Copy the downloaded CI kernel to `kernel.development.sweet` in the repository
root. In WSL, set `BOOT` to the user's supplied Windows backup path through
`/mnt/c`; `loader/build.sh` passes it to `pack.py --like`:

```bash
BOOT="/mnt/c/Users/Kotorola/Documents/ios-a30s stuff/working_shim_boot_a30s.img"
mkdir -p loader/out
D22AP_ADT=ipsw/d22ap.adt python3 tools/mkadt.py loader/out/a30s.adt

CMD='debug=0xc keepsyms=1 -enable_kprintf_spam -noprogress rd=ufsroot0 unentitled_ios_sim_launch=1 ignition_level=1 wdt_test=no_user_checkin ufsrw=1 rootrw=1 launchd_unsecure_cache=1 wdt=-1 cpus=2 sweetusb=0 sweetbattery=0 sweetfb_hz=30 sweetfb_noconsole=1 sweetfb_lw=1125 sweetfb_lh=2436'
python3 tools/mkpayload.py kernel.development.sweet loader/out/a30s.adt \
  loader/out/payload-normal.bin --cmdline "$CMD"
(cd loader && PROG=loader16 BLOB=out/payload-normal.bin ./build.sh "$BOOT")
mv loader/out/boot.img loader/out/boot-ios16-a30s-normal.img

python3 tools/mkpayload.py kernel.development.sweet loader/out/a30s.adt \
  loader/out/payload-fixer.bin --cmdline "$CMD launchdsuffix=a40fix"
(cd loader && PROG=loader16 BLOB=out/payload-fixer.bin ./build.sh "$BOOT")
mv loader/out/boot.img loader/out/boot-ios16-a30s-fixer.img

sha256sum loader/out/boot-ios16-a30s-normal.img \
  loader/out/boot-ios16-a30s-fixer.img
```

The fixer boot only works after a *separate copy* of the root image contains
both `/a40fix.manifest` and the CI-built
`/usr/appleinternal/sbin/launchd.a40fix`. The existing A30s names reported by
the owner (`/a30sfix.manifest` and `launchd.a30sfix`) do not satisfy the A40
fixer's path contract. The fixer applies ownership/modes and halts; the normal
boot omits `launchdsuffix=a40fix`.

The supplied HFSX image was prepared on a separate copy with the
pure-Go [go-filesystems/hfsplus](https://github.com/go-filesystems/hfsplus)
driver. The copy has `/a40fix.manifest` (with the fixer path updated) and
`/usr/appleinternal/sbin/launchd.a40fix` mode 0755; the installed binary
matches the CI fixer hash above. The prepared image SHA-256 is
`C04A6C957667E9C697DA4535A57FD405FDCE8D5F7B3BB807BAB6DDD9B6CF2B31`.
The original `root.img` remains unchanged.

The visible dyld-cache entries that 7-Zip reported as zero-length are HFS+
hard-link aliases: `tools/mkroot.py` deliberately creates those links. Large
backing files exist under `[HFS+ Private Data]/iNode*`, so the alias sizes
alone do not show that the shared cache is missing. The panic's
`namespace 2 subcode 0xa` identifies `OS_REASON_SIGNAL`/SIGBUS for initproc.
The `handshake structure not initialized` line is from XNU's hardware
shared-memory coredump debugger path, not a launchd handshake. The exact fault
is not yet known. A diagnostic kernel patch logs the initproc exception
details and user backtrace on the next boot; flashing that image changes boot
only, not userdata or recovery.

## Device and screen checks

The partition number is intentionally not guessed. In recovery, identify it
with:

```bash
adb shell readlink -f /dev/block/by-name/userdata
```

`tools/flash-userdata.sh` performs that lookup. The supplied raw HFSX image has
its volume header at byte zero, so it was written to the resolved userdata
partition with offset `0` (not the script's default offset of 1 MiB). All 64
chunks were read back and SHA-1 verified on the device. The resolved userdata
was `/dev/block/mmcblk0p32`; the boot partition was `/dev/block/mmcblk0p15`.
The generated fixer and normal boot images are
`loader/out/boot-ios16-a30s-fixer.img` (SHA-256
`B6B2C3861880F87F1DEFF9A31AFF0B620D9CF66CAAA9FC45B45C955564DC64E2`) and
`loader/out/boot-ios16-a30s-normal.img` (SHA-256
`CDB214C762BBCAC8C704E23B935C2F439CB6D46B96F9E3524A42F2FC342C309B`).
The fixer boot image was written to boot and its image-length prefix read back
with a matching SHA-256. The remaining boot-partition bytes match the saved
pre-flash backup. Recovery was not written.

The normal boot image is built but has not been flashed. After the fixer has
halted, return the phone to recovery and install the normal image:

```bash
adb push loader/out/boot-ios16-a30s-normal.img /tmp/boot.img
adb shell 'dd if=/tmp/boot.img of=/dev/block/by-name/boot bs=1048576 && sync'
adb reboot
```

Before XNU starts, the loader should show `A30S IOS16 LOADER` and an A73
activity band in the lower part of the 720x1560 panel. The fixer should report
`A40 FIX: done, ... entries, ... errors` and halt. After flashing the normal
image, the kernel should draw its early white band and Apple boot UI;
SpringBoard and touch are not yet verified on the A30s.

## Remaining work

- Verify on-screen that the fixer completed and halted; ADB no longer listed
  the device after the reboot, so its output has not been observed remotely.
- Return to recovery, flash the normal boot image, verify its read-back, and
  check whether the kernel reaches the early white band and Apple boot UI.
- Check the DECON software-trigger behavior, display, and touch on the A30s.
  Do not write recovery.
