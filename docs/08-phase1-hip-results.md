# Phase 1 results — HIP on gfx1013 (2026-11-14, 18:30–19:05)

Status: **partially successful, and it cost a wedged GPU.** Written from the
console's logs before it became unreachable; see the end.

## What worked

1. **Microcode swap landed.** `cyan_skillfish2_sdma{,1}.bin.zst` replaced with
   the `navi12` blobs (backups kept as `*.bin.zst.orig`, md5 verified equal to
   navi12). No initramfs rebuild was needed: neither initrd on this box contains
   `amdgpu.ko` or any amdgpu firmware, so the module loads from rootfs and reads
   `/lib/firmware` directly. Loaded microcode after boot reported
   `SDMA0 feature version: 50, firmware version: 0x2c` on both rings.

2. **Kexec warm reboot works and is the way to reboot this thing.**
   `sudo /usr/local/sbin/ps5-linux-warm-reboot` went from down to SSH in ~41 s,
   new `boot_id`, new boot time, exploit untouched. Kernel args are read from
   `/boot/efi/cmdline.txt`.

3. **ROCm installs and HSA sees the chip.** `hipcc rocminfo rocm-smi
   libamdhip64-dev` from Ubuntu 26.04 (ROCm 7.1.1 packages, runtime 7.1.152).
   `rocminfo` reported:

   ```
   Name: gfx1013         Compute Unit: 36      Memory Properties: APU
   Agent: amdgcn-amd-amdhsa--gfx1013:xnack-
   Agent: amdgcn-amd-amdhsa--gfx10-1-generic:xnack-
   ```

   No `HSA_OVERRIDE_GFX_VERSION` needed. That is gate 0 passed — the part most
   write-ups say is impossible on this chip.

4. **Kernels compile for gfx1013.** `hipcc --offload-arch=gfx1013 -O2` built the
   probe in 12 s with `libamd-comgr3` 7.1.1. No VGPR-limit compiler error.

## What broke

- **SDMA0 still times out at init.** The boot log still shows
  `Fence fallback timer expired on ring sdma0` twice, even with navi12
  microcode loaded. Notably there are **no more sdma1 timeouts** — so the swap
  fixed one engine and not the other. The twoSDMA0 timeouts happen between
  `detected ip block number 5 <sdma_v5_0_0>` and the ring VM setup, i.e. during
  the ring test.

- **The first probe run wedged the GPU.** Exit was silent (output buffered and
  lost when the process died). The kernel log afterwards:

  ```
  [drm] *ERROR* dal_irq_service_dummy_set: called for non-implemented irq source
  amdgpu: MODE1 reset
  amdgpu: GPU psp mode1 reset
  amdgpu: GPU reset succeeded, trying to resume
  amdgpu: Timeout waiting for VM flush hub: 0!
  amdgpu: VRAM is lost due to GPU reset!
  amdgpu: ring kiq_0.2.1.0 test failed (-110)
  amdgpu: KCQ enable failed
  amdgpu: resume of IP block <gfx_v10_0> failed -110
  amdgpu: GPU reset end with ret = -110
  ```

  After that, `rocminfo` said `Unable to open /dev/kfd read-write: Invalid
  argument`, `vulkaninfo` hung, `hipGetDevice` returned 100 (no device). No
  recovery from userspace; a reboot was required.

- **A warm reboot after that hang did not come back.** The console dropped off
  the network and stayed off (ARP unreachable at 192.168.0.18). Interpretation:
  kexec does not reset the GPU, so the next kernel's `amdgpu` init inherits the
  wedged block and hangs before the NIC comes up. **After a GPU hang, the
  console needs a cold power cycle, not a warm reboot.** That is a new hard
  rule and it should go in the plan next to "never set
  HSA_OVERRIDE_GFX_VERSION".

## Reading of the failure

The sequence `hipGetDevice` → `hipGetDeviceProperties` → `hipMalloc` →
`hipMemcpy` is the likely hang. `hipMemcpy` host→device on an APU goes through
the SDMA engine by default, and SDMA0 is the engine still timing out at boot.
That is a coherent story: **the probe died on the first copy because SDMA0 is
still broken**, not because gfx1013 can't run kernels.

## Next attempts, in order, once the console is back

1. Re-run the probe with `HSA_ENABLE_SDMA=0`, which makes the runtime use
   compute blit kernels instead of the SDMA engine for copies. If that passes
   gate 1, the whole blocker is one broken engine and a userspace workaround
   exists.
2. Rebuild with `setvbuf(stdout, nullptr, _IONBF, 0)` (or run under
   `stdbuf -oL`) so a wedge doesn't swallow the progress lines.
3. Split the gates: `--device-info`, `--gate1-only`, `--gate2-only`, so a hang
   is attributable to one call.
4. If `hipMalloc` is the hang rather than the copy, test a tiny allocation
   (4 KiB) before the 4 MiB one — the 512 MiB VRAM carveout with
   `local_mem_size 0` is the suspicious part.
5. Only then attempt Cycles enumeration (`--cycles-device HIP --debug-cycles`).

## Console state at time of writing

- GPU wedged, warm reboot hung, box unreachable — waiting on a cold power cycle.
- Render job stopped at **108/250 complete frames** in
  `/home/ps5/renders/anim15` (`coffee_0001..0109`, hole at 17). `~/resume.sh`
  will pick it up and re-render the missing frames.
