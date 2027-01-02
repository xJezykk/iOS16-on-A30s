# A30s first-boot build

This is a bring-up recipe, not a report of a successful boot. No A30s boot
images or hashes are checked in. The CI workflow builds the pinned kernel and
packages the checked-in static fixer; the Android boot images still need your
D22AP ADT and local boot backup.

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

The current WSL setup has no `hfsplus` kernel module and its `hpmount` rejects
the supplied HFSX image. HFSExplorer supports reading HFSX but is read-only.
A possible no-Mac route is a local, disposable-copy editing helper built on
the pure-Go [go-filesystems/hfsplus](https://github.com/go-filesystems/hfsplus)
driver, whose upstream documentation claims HFSX and journaled-volume write
support. The helper would copy the image first, then rename
`/a30sfix.manifest` to `/a40fix.manifest` and install the CI binary at
`/usr/appleinternal/sbin/launchd.a40fix` with execute permissions. It has not
been tested against this specific root image, so no fixer root copy was
created. Keep `root.img` untouched; verify the edited copy, both paths, and
the binary hash before using it.

## Device and screen checks

The partition number is intentionally not guessed. In recovery, identify it
with:

```bash
adb shell readlink -f /dev/block/by-name/userdata
```

`tools/flash-userdata.sh` now performs that lookup itself. It was not run; no
userdata or recovery partition has been written. The boot image commands are
also not run. Only use them after checking the generated hashes and confirming
the resolved partition/device:

```bash
adb push loader/out/boot-ios16-a30s-fixer.img /tmp/boot.img
adb shell dd if=/tmp/boot.img of=/dev/block/by-name/boot
# First reboot: the A40 fixer should print its apply/done/halt messages.
# Return to recovery, install the normal boot image, then reboot again.
adb push loader/out/boot-ios16-a30s-normal.img /tmp/boot.img
adb shell dd if=/tmp/boot.img of=/dev/block/by-name/boot
```

Before XNU starts, the loader should show `A30S IOS16 LOADER` and an A73
activity band in the lower part of the 720x1560 panel. The fixer boot should
then report that it applied `/a40fix.manifest` and halted. On the normal boot,
the kernel should draw its early white band and Apple boot UI; SpringBoard and
touch are not yet verified on the A30s.

## Remaining work

- The kernel target and LSE verification passed in
  [run 53241223037](https://github.com/xJezykk/iOS16-on-A30s/actions/runs/53241223037),
  but its iOS fixer link was not the static `LC_UNIXTHREAD` executable needed
  here. CI now packages and checks the repository binary, and uploads a
  verified kernel before fixer steps. The first run with this change is
  [in progress](https://github.com/xJezykk/iOS16-on-A30s/actions/runs/53246419570);
  retrieve its verified kernel artifact when ready.
- Extract `d22ap.adt` from the local IPSW, download the CI artifacts, build both
  boot images with the supplied boot backup, and record their SHA-256 hashes.
- Prepare and verify a disposable HFSX root-image copy for the A40 fixer. The
  proposed HFSX writer has not been validated against the supplied image; keep
  the original `root.img` and device userdata unchanged.
- Connect the A30s and verify
  `adb shell readlink -f /dev/block/by-name/userdata`; do not assume a
  partition number.
- Check the DECON software-trigger value and first-boot screen on the device.
  No boot, userdata, or recovery write has been performed. Only write the boot
  partition after reviewing the generated images and hashes.
