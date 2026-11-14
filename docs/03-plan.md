# Phased plan with go/no-go gates

Each phase has one gate. Do not start the next phase until the gate passes —
the whole point is to find the dealbreaker cheaply.

## Phase 0 — Baseline (done)

Measure what the box does today so later numbers mean something.

- Gate: reproducible CPU Cycles and EEVEE/Vulkan timings on a fixed scene.
  → see `04-measurements.md`.

## Phase 1 — HIP runtime install

Full recipe with verified package versions and pitfalls:
**`06-hip-path-ps5.md`**. Short form:

```bash
# 0. SDMA microcode first: the shipped one fails transfers >16 KiB and the
#    boot log on this box already shows "Fence fallback timer expired on ring sdma0".
# 1. runtime from the Ubuntu 26.04 archive
sudo apt install hipcc rocminfo rocm-smi libamdhip64-dev
```

Then verify the device is actually enumerated:

```bash
rocminfo | grep -A2 gfx
```

- Gate: `rocminfo` shows `gfx1013`, 36 CUs (72 SIMD), and reports the agent as
  `cpu`/`gpu` correctly. If gfx1013 is absent, stop — that is a ROCm version
  problem, and the fix is a newer/patched ROCm, not Blender.

## Phase 1.5 — KFD correctness (only if gate 1 returns wrong numbers)

This kernel has **no `bc250_*` module parameters**, so the PASID-flush and
runlist-flush workarounds are not present. Wrong results with no error is the
known signature. Headers for `7.3.0-rc6` are installed, so building `amdgpu`
from source with the two patch scripts from `bc250-rocm` is possible without a
new kernel. `amdgpu.gpu_recovery=0` should be added to the cmdline at the same
time: a reset on this chip takes the host down.

## Phase 2 — minimal kernel (the first real risk)

`src/hip_probe.cpp`, built with `hipcc --offload-arch=gfx1013`.
Checks: allocation, host↔device copy, a vector add, and `hipDeviceSynchronize`.

- Gate: vector add is bit-exact and the call returns without a GPU hang.
- **Hard rule: never set `HSA_OVERRIDE_GFX_VERSION=10.3.0`.** On this chip it
  hangs the GPU on a one-line kernel and the reset does not bring it back —
  recovery needs a power cycle.

## Phase 3 — texture objects (the dealbreaker)

Same probe, second mode: create a small 2D `hipTextureObject_t` and sample it
from the kernel.

- Gate: sampled value matches the uploaded image.
- If this fails, Cycles-on-GPU is blocked: every image texture in Cycles goes
  through `hipTexObjectCreate`. Fallback at that point is route 3 (CPU) or
  route 1 (EEVEE), not heroics.

## Phase 4 — point Cycles at the runtime

Blender 4.5.9 is a release build; its HIP device code is compiled in, so if the
runtime passes the version gate, Cycles will offer the device and compile
kernels at runtime with `hipcc --offload-arch=gfx1013 --genco`.

Watch for: `hipSupportsDriver()` requiring HIP ≥ 60342131 (ROCm 6.3 — 7.1.1 is
fine), and `hipSupportsDevice()` requiring compute capability ≥ 10.1
(gfx1013 reports 10.1, so no whitelist patch expected).

- Gate: `blender -b --python-expr` enumerates the GPU under Cycles devices, and
  a 64×64 low-sample render completes without artefacts.

## Phase 5 — real scene, real tuning

- Compare against the CPU baseline on the same frame/samples.
- Tune: `ttm.pages_limit`, VRAM carveout in `vram.txt`, tile size, whether to
  keep the GPU off display duty, `amdgpu.gpu_recovery=0` and the BC-250
  runlist-flush flags (device ID `13DB`).
- Measure with medians over ≥3 runs; the console throttles under sustained load
  (93 °C → ~1000 MHz observed in earlier work).

## Operational rules for this box

- **Never set `HSA_OVERRIDE_GFX_VERSION`.** It hangs this GPU.
- **After a GPU hang, cold power cycle — do not warm reboot.** kexec does not
  reset the GPU, so the next kernel's `amdgpu` init inherits the wedged block
  and the box never reaches the network. Learned the hard way on 2026-11-14.

- **Reboot with `sudo /usr/local/sbin/ps5-linux-warm-reboot`**, not `reboot`. It
  kexecs into the installed kernel from the ESP without a firmware POST, so the
  exploit is never re-run and kernel args in `/boot/efi/cmdline.txt` take effect
  in seconds.
- After any reboot, restore the render with `~/resume.sh`. It refuses when a
  render is already running, prints the existing frame count, and relaunches
  detached against `anim15` at 15 samples. `use_overwrite=False` plus
  placeholders mean it picks up where it stopped.
- Remember the initramfs on the ESP (`/boot/efi/initrd.img`) is authoritative —
  `update-initramfs -u` alone does not change what boots.

## Phase 2b is now the likely destination

Phase 1 (microcode + userspace ROCm) got HSA to enumerate gfx1013, but the first
kernel dispatch wedged the GPU. The BC-250 reference work attributes exactly that to
an unpatched KFD: the stock driver's PASID flush is sent to the KIQ as one packet,
which times out on this chip, and without the runlist-rebuild flush the probe returns
wrong results from the second dispatch on. Their module parameters
(`bc250_flush_pasid_kiq=0`, `bc250_flush_by_runlist=3`, `bc250_cc_write_mode=3`) plus
`amdgpu.gpu_recovery=0` are not present in this kernel.

So the realistic path to Cycles is a patched `amdgpu` module on a PS5 7.3.0-rc6
tree. That is a much bigger ask than phase 1 and should be scoped before promising
anything: it needs the PS5 kernel source, and the three patch scripts from
`akandr/bc250-rocm` ported onto it. Details and the free experiments that come first
are in `08-phase1-hip-results.md`.

## Phase 6 (optional, later) — extras

- HIP RT re-enable for gfx1013 (ray instructions exist; 4.4 removed RDNA1 support).
- Multi-device: CPU + GPU in one Cycles render (`--cycles-device`), which hides
  the small VRAM pool behind the CPU's ability to take overflow tiles.
