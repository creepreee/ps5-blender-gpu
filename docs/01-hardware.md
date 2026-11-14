# The hardware, and why it is awkward

## What the chip actually is

- **Oberon** (codename "Cyan Skillfish", also seen as Ariel in the PCI tree).
  AMD Semi-Custom, Zen 2 CPU + RDNA GPU on one die.
- **CPU**: 8C/16T Zen 2, `AMD Custom Zen 2 (Oberon)`, family 23 model 72.
  Max 3200 MHz observed, boost disabled at the moment (`Frequency boost:
  disabled`, `CPU(s) scaling MHz: 94%`).
- **GPU**: 36 CUs (KFD reports 72 SIMD), 2.23 GHz peak in game mode.
- **Memory**: 16 GiB GDDR6, unified. Linux sees 14 GiB RAM + a 512 MiB VRAM
  carveout, with the rest handed to GTT.

## The instruction set problem

The GPU identifies as **gfx1013**: GFX10.1, RDNA1 class. It is not a stock
RDNA1 part — it is a Sony/AMD semi-custom die with a mix of generations:

| Feature | RDNA1 (gfx1010) | This chip (gfx1013) | RDNA2 (gfx1030) |
|---|---|---|---|
| GFX10.1 ISA / GC 10.1.3 block | yes | **yes** | no (10.3) |
| Ray-intersect instructions | no | **yes (inherited)** | yes |
| `v_dot*` dot-product | no | **no** | yes |
| Infinity Cache | no | no | yes |

Consequences:

- **Dot products being absent is a real performance tax** for anything that
  wants `dot4`/`dot8` (some ML paths, some BVH code). Cycles' BVH traversal does
  not require them, so this is a speed issue, not a correctness one.
- **Ray instructions exist, and on this box RADV actually exposes them** —
  `VK_KHR_ray_query`, `ray_tracing_pipeline` and `acceleration_structure` are
  present with `rayQuery = true` and `maxRayRecursionDepth = 31`. That is a
  correction to the usual "RADV only does RT on gfx10.3+" claim; see
  `07-capabilities-and-limits.md`.
  Blender 4.4 still removed HIP RT support for RDNA1 (no measurable win,
  stability problems), and Blender's Vulkan backend does not run Cycles at all,
  so Cycles cannot consume this RT hardware today. Re-enabling HIP RT here is a
  *later* experiment, not a starting point.

## Which driver/API story is true

Two independent stacks exist for this GPU in Linux, and they are separate:

1. **Mesa RADV** (Vulkan) — already works. That's how EEVEE renders today.
   - Blender's Vulkan backend covers workbench/EEVEE/UI. It is *not* a Cycles
     backend, and Blender's own docs describe a Vulkan Cycles backend as neither
     planned nor viable in the near term.
2. **AMDGPU + KFD** (HIP compute) — hardware is fine, *policy* is missing.
   - `gfx1013` is not in ROCm's supported list, so `hipcc`/`rocm` refuse to
     target it and PyTorch etc. have to be rebuilt.
   - The community has already forced this to work on the sibling BC-250
     (also gfx1013): `akandr/bc250-rocm` and `LEE-CHENYU/ps5-rocm` report
     `rocminfo` seeing gfx1013 with 36 CUs, correct vector math, ~5.3 TFLOPS
     fp32, and a working PyTorch 2.9.1 build.
   - So "HIP doesn't work on PS5" is a **support-policy gap**, not silicon.

## Why this matters for Blender specifically

Cycles' HIP device only needs a small slice of ROCm:

- `hipModuleLoadData` (runtime-compiled kernel binaries)
- `hipTexObjectCreate` / `hipTexObjectGetResourceDesc` (bindless textures)
- `hipHostMalloc`, `hipMalloc`, `hipMemcpy*`, streams, events
- It does **not** need rocBLAS, MIOpen, rocSOLVER, hipFFT, or hipSPARSE.

That makes Cycles a *much easier* HIP target than PyTorch, which is why the
ps5-rocm project's hardest work (BLAS/conv kernels) is off our critical path.

The one genuinely untested piece is **`hipTexObjectCreate`** (bindless texture
objects). Every Cycles image texture goes through it. If that path is broken on
this chip, Cycles-on-GPU is blocked regardless of anything else — hence the
probe in `src/hip_probe.hip.cpp`.
