# Concrete HIP path for this console

Everything here is specific to the box as probed on 2026-11-14: Ubuntu 26.04.1,
kernel 7.3.0-rc6, `CYAN_SKILLFISH 0x1002:0x13DB`, no ROCm installed. Sources are
`akandr/bc250-rocm` (same gfx1013, ROCm 7.1.1) adapted to Ubuntu's packaging.

## What the Blender binary actually requires

Read straight out of `/home/ps5/blender-4.5.9-linux-x64/blender` with `strings`:

| String found | Meaning |
|---|---|
| `libamdhip64.so.6`, `libamdhip64.so.7` | HIP runtime, loaded by soname |
| `/opt/rocm/lib/libamdhip64.so.7`, `/opt/rocm/hip/lib/libamdhip64.so.7` | preferred explicit paths, tried first |
| `which hipcc`, `Found hipcc` | the compiler is discovered through `PATH` |
| `-m%d -DHIPCC -I"%s"` | kernel compile command line |
| `gfx1030`, `gfx1100`, `gfx1101`, `gfx1102`, `gfx1200`, `gfx1201` | the only archs with **precompiled** kernels |
| `HIP hipcc compiler not found.` | fallback failure message |

Two consequences:

1. **`gfx1013` is not in the precompiled list**, and that is fine — Cycles
   compiles kernels at runtime with `hipcc --offload-arch=gfx1013 --genco`, so
   the requirement is a working `hipcc` on `PATH`, not a Blender rebuild.
2. **Ubuntu puts ROCm in `/usr`, not `/opt/rocm`.** The soname fallback means
   `dlopen("libamdhip64.so.7")` will still succeed once the package is installed,
   but a symlink under `/opt/rocm` costs nothing and removes a failure mode.

## Package mapping (Ubuntu 26.04 archive)

| Need | Package | Version in archive |
|---|---|---|
| compiler | `hipcc` | 7.1.1+dfsg-0ubuntu1 (pulls clang-21, llvm-21, lld-21) |
| HIP runtime | `libamdhip64-7` | 7.1.0-0ubuntu2 |
| HIP headers | `libamdhip64-dev` | 7.1.0-0ubuntu2 |
| code object compiler service | `libamd-comgr3` | 7.1.1+dfsg-0ubuntu1 |
| HSA runtime | `libhsa-runtime64-1` | 7.1.0-0ubuntu9 |
| device enumeration | `rocminfo` | 7.1.1-0ubuntu1 |
| monitoring | `rocm-smi` | 7.1.1-0ubuntu1 |

Note: `libamdhip64-7` depends on `libamd-comgr3`, **not** the stale
`libamd-comgr2` (6.0) that `apt-cache policy libamd-comgr2` advertises. Install
the 7.x set, not whatever name `apt search` suggests first.

## Step 0 — SDMA microcode (do this before any HIP work)

The boot log on this console already shows the known failure:

```
[   44.708495] amdgpu 0000:20:00.0: Fence fallback timer expired on ring sdma0
[   45.212550] amdgpu 0000:20:00.0: Fence fallback timer expired on ring sdma1
```

Per `bc250-rocm`: with the shipped `cyan_skillfish2` SDMA microcode, **no
transfer above 16384 bytes completes**; navi12's microcode fixes it. Cycles moves
buffers far larger than 16 KiB, so this is a hard prerequisite, not tuning.

```bash
sudo cp /lib/firmware/amdgpu/cyan_skillfish2_sdma.bin.zst  /lib/firmware/amdgpu/cyan_skillfish2_sdma.bin.zst.orig
sudo cp /lib/firmware/amdgpu/cyan_skillfish2_sdma1.bin.zst /lib/firmware/amdgpu/cyan_skillfish2_sdma1.bin.zst.orig
sudo cp /lib/firmware/amdgpu/navi12_sdma.bin.zst  /lib/firmware/amdgpu/cyan_skillfish2_sdma.bin.zst
sudo cp /lib/firmware/amdgpu/navi12_sdma1.bin.zst /lib/firmware/amdgpu/cyan_skillfish2_sdma1.bin.zst
sudo update-initramfs -u    # Ubuntu, not dracut
# CRITICAL: the booted initramfs is the one on the ESP, not /boot.
sudo cp /boot/initrd.img-$(uname -r) /boot/efi/initrd.img
sudo /usr/local/sbin/ps5-linux-warm-reboot   # kexec, no firmware POST
```

Skipping the ESP copy is the classic way this silently does nothing: the warm
reboot loads `/boot/efi/initrd.img`, which would still hold the old microcode.
Verify after boot — the `Fence fallback timer expired on ring sdma0` lines
should be gone from `dmesg`.

Both firmware files exist in this install, and both are already `.zst`, so the
copies are format-compatible. Redo after any `linux-firmware` upgrade.

Alternative that needs no reboot: `HSA_ENABLE_SDMA=0` disables the SDMA engine
for copies. Worth trying first to confirm the diagnosis, not as the final state.

## Step 1 — install the runtime

```bash
sudo apt install hipcc rocminfo rocm-smi libamdhip64-dev
rocminfo | grep -A2 -m1 gfx     # expect gfx1013, 72 SIMD
```

Optional insurance for Blender's explicit `/opt/rocm` probes:

```bash
sudo mkdir -p /opt/rocm/lib /opt/rocm/hip/lib /opt/rocm/bin
sudo ln -sf /usr/lib/x86_64-linux-gnu/libamdhip64.so.7 /opt/rocm/lib/libamdhip64.so.7
sudo ln -sf /usr/lib/x86_64-linux-gnu/libamdhip64.so.7 /opt/rocm/hip/lib/libamdhip64.so.7
sudo ln -sf /usr/bin/hipcc /opt/rocm/bin/hipcc
```

## Step 2 — gates

```bash
# on the console, from a copy of this repo
./scripts/build_hip_probe.sh
```

Gate 1 (vector add) proves dispatch works. Gate 2 (`hipTexObjectCreate` +
`tex2D`) is the one that decides whether Cycles can sample images — if it
fails, stop and reconsider.

## Step 3 — Cycles

```bash
blender -b scene.blend --python-expr "
import bpy
s=bpy.context.scene; s.render.engine='CYCLES'; s.cycles.device='GPU'
s.cycles.samples=16; s.render.filepath='/tmp/gpu_test.png'
bpy.ops.render.render(write_still=True)"
```

Watch for: `HIP hipcc compiler not found` (PATH), `No HIP device found`
(`hipSupportsDevice`), and a multi-minute first render (kernel compilation).

## Things that are already known to be different on this box

| Item | BC-250 recipe | This console |
|---|---|---|
| `bc250_*` module parameters | present, required | **absent** — `ls /sys/module/amdgpu/parameters` has no `bc250_*` |
| GPU clock control | `oberon-governor`, `pp_dpm_sclk` | **no `pp_dpm_sclk` at all**, clocks are firmware-managed |
| CPU clock | enabled boost | `Frequency boost: disabled`, max 3200 MHz; `ps5_control --boost on` raises it |
| TTM | `ttm.pages_limit=4194304` (16 GiB) | `3145728` (12 GiB) — adequate, not maximal |
| comgr VGPR bug | present in 7.1.1, patched | 7.1.1 here too; **probably irrelevant to Cycles**, which has no `max_blocks_per_sm` assertion. Patch only if a kernel-compile/occupancy error appears |

The missing `bc250_*` parameters matter: the PASID-flush and runlist-flush
workarounds are what make **KFD compute** correct on this silicon. Vulkan does
not need them; HIP likely does. If dispatches return wrong data with no error
(the failure mode bc250-rocm describes), the next step is building `amdgpu` from
source with `apply_flush_pasid_param.py` / `apply_runlist_flush.py` applied —
kernel headers for `7.3.0-rc6` are present at `/usr/src`.

A GPU reset here is expected to take the host down (`gpu_recovery=0` only avoids
the attempt). Never run a compute experiment without a save-first habit.

Also: this kernel advertises virtual memory management, and `bc250-rocm` reports
the first pool allocation aborting with `HipVMM Failure: invalid argument`
(`GGML_HIP_NO_VMM=ON` works around it). Cycles does not use HIP VMM, so this
should not bite — but it explains the class of failure to expect.
