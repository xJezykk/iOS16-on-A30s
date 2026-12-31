# Galaxy A30s (SM-A307FN) hardware notes

This branch adapts the A40 Exynos 7904 port. Values explicitly confirmed by the
owner or A30s Samsung device-tree sources are distinguished from inherited
bring-up assumptions. No A30s first boot has been verified yet.

## Boot and memory

* Target: Galaxy A30s SM-A307FN, Exynos 7904, 4 GB RAM (owner-confirmed).
* XNU uses the owner-confirmed RAM range `PHYS_BASE=0x880000000`,
  `MEM_SIZE=0x80000000`. There is no `HIGH_PHYS_BASE`.
* The A73 PMU wake sequence, GIC-400 setup, and timer configuration are kept
  from the working A73 setup; no alternate sequence is introduced here.
* eMMC `dwmmc` base remains `0x13500000`. The userdata partition is located by
  GPT name; `tools/flash-userdata.sh` resolves
  `/dev/block/by-name/userdata` at runtime instead of assuming `mmcblk0p32`.

## Display

* Owner-confirmed panel framebuffer: `0xEC000000`, `720x1560`, stride `2880`.
* The A30s Samsung DTS configures the panel for video mode with
  `trig_mode = <1>` (software trigger). Samsung's DECON driver uses the
  software-trigger control at offset `0x70` from DECON `0x14860000`, matching
  register address `0x14860070`.
* This confirms software-trigger mode, but the sources do not establish that
  the panel requires the exact A40 write value `0x1281` after every update.
  That inherited value is retained and triggered after framebuffer updates;
  its A30s behavior still needs on-device confirmation.
* The iOS D22AP render canvas remains `1125x2436`. `sweetfb_lw=1125
  sweetfb_lh=2436` enables the kernel's downscale path to the physical panel;
  scaled mode reports dot pitch `1125`.

## Input

* Samsung's A30s DTS confirms the GPA1 key register at `0x11CB0060`, with
  power on bit 7, volume-up on bit 5, and volume-down on bit 6. The matching
  key node remains in the ADT.
* The A40 Zinitix touch node is omitted. The A30s touch controller has not been
  confirmed to match it.

## CPU and LSE

* The target Exynos 7904 has Cortex-A73 cores for the 16 KiB XNU kernel.
  A73 is ARMv8.0; the kernel and `libfirehose_kernel` must not emit LSE
  atomics. The CI workflow builds for Cortex-A73 and checks the kernel with
  `llvm-objdump`.

## Current verification limits

* ADB did not report a connected phone during this work, so the actual
  `/dev/block/by-name/userdata` partition number is unknown.
* The supplied root image's HFSX contents, `/a30sfix.manifest`, and
  `launchd.a30sfix` could not be independently inspected with the available
  WSL HFS tools. The owner reports that the A30s fixer faults with SIGBUS on
  the 16 KiB kernel.
* The A40 fixer source reads `/a40fix.manifest` and runs as
  `/usr/appleinternal/sbin/launchd.a40fix`; adapting a *copy* of the root
  image requires a verified HFSX-capable writer. Do not modify the source
  `root.img` or userdata until that copy is verified.
