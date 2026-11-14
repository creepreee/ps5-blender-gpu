# Prior art: ROCm on a PS5 (gfx1013) — the recipe we should follow

Found while the console was offline. Someone has already done this on the same
console and the same distro, and published it:

- **[LEE-CHENYU/ps5-rocm](https://github.com/LEE-CHENYU/ps5-rocm)** — "Native ROCm/HIP compute on
  the PS5 GPU (gfx1013) under Linux: patched amdgpu, rocBLAS for gfx1013, Ubuntu 26.04 build notes".
  This is our exact configuration: PS5 Linux, Ubuntu 26.04, ROCm 7.1 from the archive, 512 MB VRAM
  carve-out, everything else through GTT.
- **[akandr/bc250-rocm](https://github.com/akandr/bc250-rocm)** — the BC-250 work it adapts.
- **[GabriWar/bc250-rocm-working](https://github.com/GabriWar/bc250-rocm-working)** — origin of the
  runlist-rebuild flush.
- **[ps5-linux/ps5-linux-patches](https://github.com/ps5-linux/ps5-linux-patches)** — the PS5 kernel
  patch set and `.config` for the kernel we are running.

## Their headline result

ROCm works on the PS5 GPU. Vector add exact, 1024³ SGEMM max error 2.15e-6, rocBLAS fp32 5.3 TFLOPS
at 4096³, PyTorch 2.9 training that matches the CPU to 2.1e-7, a 20-minute allocation-churn soak with
0 bad results. No `HSA_OVERRIDE_GFX_VERSION` anywhere.

They also record our exact mistake as the thing not to do: pretending to be an RX 6000 card
(`HSA_OVERRIDE_GFX_VERSION=10.3.0`) *"hung the GPU on a one-line `x + 1`, the reset failed and the
whole machine needed a power cycle."* That is the rule we already wrote down, independently confirmed.

## Why our stock setup wedged (their explanation)

> *"Without it, the KIQ fence times out and the GPU wedges beyond recovery:*
> `timeout waiting for kiq fence` … `TLB flush failed for PASID 5` … `GPU reset begin!` …
> *`*ERROR* ring sdma1 test failed (-110)` … `resume of IP block <sdma_v5_0> failed -110`"*

And on the reset specifically: *"with `gpu_recovery=0`, a GPU fault means a reboot."* Their status
table marks the **patched `amdgpu` module as step 1**, before any ROCm work. Stock packages alone do
not run compute on this chip — which is precisely what we measured.

## The recipe, mapped onto this machine

### 1. Patched `amdgpu` module

Their note: the running PS5 kernel's `amdgpu` is *vanilla plus the PS5 patch*. Rebuild that same
module with the PS5 patch **and** the BC-250 TLB-flush fixes, and **extend the runlist-flush device
check to our PCI ID**. They extended `0x13FE` (BC-250) to `0x13FC` (their PS5). Ours is
**`1002:13DB`** — a third ID, so the check needs `0x13DB` added or the flush stays compiled out.

Never install a plain vanilla `amdgpu`: it loses the PS5 GPU ID and the 1080p/HDMI handling, and
the console comes up with no picture.

Three changes, each behind a module parameter:

| parameter | file | what it does |
|---|---|---|
| `bc250_flush_pasid_kiq=0` | `gmc_v10_0.c` | `adev->gmc.flush_pasid_uses_kiq = false;` — PASID flushes over MMIO instead of the KIQ packet that times out here |
| `bc250_flush_by_runlist=3` | `kfd_device_queue_manager.c` + call sites in `kfd_chardev.c`, `kfd_svm.c` | rebuild the runlist on KFD map and unmap (bitmask: 1 = unmap, 2 = map, 3 = both); under HWS the PASID sweep finds no VMID, so this is the only invalidation that works |
| `bc250_cc_write_mode` | `gfx_v10_0.c` | BC-250 CU unlock; **not** needed on PS5 (36 CU already reported) |

`amdgpu.sched_policy=2` must stay off — it wedges sustained compute once the flush is fixed.

### 2. Boot parameters

```
amdgpu.gpu_recovery=0 amdgpu.bc250_flush_pasid_kiq=0 amdgpu.bc250_flush_by_runlist=3
ttm.pages_limit=3145728
```

We already run the GTT and `ttm.pages_limit` half of this. Also worth checking whether
`/etc/modprobe.d/ps5-amdgpu.conf` exists with `options amdgpu dpm=0 gpu_recovery=0` — the PS5 Linux
wiki says every working image ships it, and that without it the GPU comes up without a picture. Our
crash log shows recovery **was** enabled, so on this box it is missing or overridden.

### 3. `HSA_ENABLE_SDMA=0`

Independent confirmation from both projects: the stock SDMA microcode for this chip family never
completes copies above 16 KB. Their Ubuntu table lists *"Copies above 16 KB never complete → stock
SDMA microcode → `HSA_ENABLE_SDMA=0`"*. We already swapped in navi12 microcode; keep both, since the
environment variable is free and the microcode fixes everything else.

### 4. Ubuntu-specific traps (worth knowing before we build)

- Don't export `ROCM_PATH=/usr` — clang then looks for gfx1013 device libraries in the wrong place.
- Ubuntu's HIP 7.1 runtime **cannot read `--offload-compress` code objects** (segfault after "Failed
  to unbundle code object"). Build everything with offload compression **off**.
- ROCm 7.1.1 comgr reports 256 VGPRs instead of 1024 for gfx10, so occupancy comes back 0 for large
  kernels; the BC-250 `fix_comgr_gfx10_vgprs.py` matches Ubuntu's build too.
- rocBLAS from the archive has no gfx101x kernels; a native gfx1013 build is needed for GEMM-heavy
  work (~19 min on the console for them).
- Their HIP reports 18 "multiprocessors" — RDNA counts dual-CU work-group processors, so that is the
  expected 36 CUs. Do not read 18 as half the GPU.

## What this means for Cycles specifically

Blender's HIP backend does its own launches and its own copies; it dlopens `libamdhip64`, so the
runtime fixes apply, but the **driver** has to be right first. Blender 4.5.9 ships gfx1030/1100/1101/
1102/1200/1201 kernels only, so we still need a gfx1013 Cycles kernel build — but that is now the
*second* problem, not the first.

Order of work from here:

1. Get a patched `amdgpu` module running (device check extended to `0x13DB`).
2. `HSA_ENABLE_SDMA=0 ./hip_probe --gate1-only` → gate 2.
3. Build Cycles for gfx1013 against that, and render one frame on HIP to compare with the 75 s/frame
   CPU baseline.

## Caveats, honestly stated

- One board, one console, and their measurements are months of work. Our kernel is 7.3.0-rc6, newer
  than what they document (7.2.3 vanilla + PS5 patch), so the patches may need porting.
- Building a matching module needs the **exact** kernel configuration and, if `CONFIG_MODVERSIONS` is
  on, matching `Module.symvers` — check `/boot/config-$(uname -r)` before counting on a drop-in build.
- A GPU fault still means a reboot even with `gpu_recovery=0`; it just stops the driver from faking a
  reset that kills the host.
