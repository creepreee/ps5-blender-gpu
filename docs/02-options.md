# Routes to GPU rendering, ranked

Five ways to get the PS5 GPU to produce Blender pixels. Ranked by
value-per-unit-risk, with what is already proven marked.

## 1. EEVEE / Workbench via RADV + Vulkan — **DONE, working today**

Status: verified on this console 2026-11-14.

```
blender -b scene.blend --gpu-backend vulkan --python set_engine_eevee.py
```

- Needs zero extra drivers: Mesa RADV already reports
  `RADV GFX1013`, Vulkan 1.4.335.
- Real cost profile: one-time shader compile ~30 s, then ~3.5 s for 64 TAA
  samples with raytracing on the test scene. Frame-to-frame in an animation
  amortises the compile to nothing.
- Limitation: no path tracing. It is a rasteriser with screen-space tricks, so
  it will not match a Cycles look. Volumetrics, shadows and raytraced
  reflections are approximations.

**This is the pragmatic route for anything that can live with EEVEE.** If the
goal is "render my animation faster this week", this is the answer and the rest
of this repo is optional.

## 2. Cycles on GPU via HIP/ROCm — **the actual goal, not started**

Status: blocked on installing a gfx1013-capable HIP runtime.

Required stack, from the proven BC-250/ps5-rocm recipes:

1. `clang`/`hipcc` from Ubuntu 26.04 (`hipcc 7.1.1` is in the archive).
2. `rocminfo` reporting `gfx1013` with 36 CUs (sanity gate).
3. Compile a minimal kernel for `gfx1013` and run it (gate 1).
4. Exercise `hipTexObjectCreate` (gate 2 — the real risk).
5. Point Cycles at the runtime; it compiles its kernels at runtime with
   `hipcc --offload-arch=gfx1013 --genco`.
6. Only if needed: patch Blender's HIP device list, or provide a prebuilt
   fatbin.

Expected performance: the BC-250 numbers (5.3 TFLOPS fp32 at 4096³) put this
roughly in "RX 6600 with no Infinity Cache" territory for Cycles — likely a
2–5× win over 8c/16t Zen 2 for path tracing, depending on how well the tiny
512 MiB VRAM carveout is avoided.

Risks, in order of severity:

- `hipTexObjectCreate` may be broken/unimplemented on this chip.
- `comgr` misreports VGPR count as 256 instead of 1024 on gfx10, which makes
  occupancy computation report 0 blocks for large kernels (fixed in ROCm 7.2;
  we have 7.1.1 in the archive). Cycles kernels are large.
- TLB-flush bugs need the BC-250 kernel workarounds keyed to our device ID
  (`13DB`, not `13FE`).
- 512 MiB VRAM: Cycles' device memory comes from there first. May need
  `HIP_VISIBLE_DEVICES`/GTT tuning or a VRAM carveout increase in `vram.txt`.

## 3. Cycles on CPU — **DONE, current production path**

8C/16T Zen 2. Measured ~71 s/frame at 15 samples on the test scene. Slow but
completely reliable. Keep it as the fallback and the correctness reference for
anything route 2 produces.

## 4. Vulkan-compute Cycles backend (clspv / clvk) — **not for v1**

Compile Cycles kernels to SPIR-V and run them on RADV, bypassing HIP entirely.
Attractive because RADV already works, but:

- Cycles' kernels are HIP/C++; between clspv's C dialect limits and clvk's
  incomplete feature set, this is a large port, not a build flag.
- Blender upstream considers a Vulkan Cycles backend not viable short-term.

Keep as a long-shot research thread, not a plan.

## 5. Native PS5 homebrew Blender — **out of scope**

`mihawk-99/PS5_Vulkan` + `PS5_Mesa` prove a native Vulkan stack can exist on the
console's own OS. Irrelevant here: Blender is a huge desktop app, and we already
have Linux on the box. Worth watching only for the RADV patches.

## Upstream positions, re-checked 2026-11-14

- Cycles HIP: "RDNA1 or newer", Linux minimum **ROCm HIP Runtime 6.3**. Our
  hardware claims RDNA1, so we are inside the documented envelope — the gap is
  that the runtime has no gfx1013 support, not that Blender excludes it.
- `--cycles-device HIP+CPU` is a documented CLI flag (append `+CPU` to a GPU
  device to render on both). This is the cheap answer to the 12 GiB memory pool:
  let the CPU absorb the tiles that do not fit.
- HIP RT from Blender 5.1 is on by default but supported only on RX 6000 and
  newer. gfx1013 will not get it through any configuration change.
- Vulkan backend docs still say, verbatim, it "doesn't (and isn't planned or
  viable to) use Vulkan for running Cycles". Route 4 stays a research thread.
- Blender 5.3 makes Vulkan the default backend on Linux. The console runs 4.5.9
  LTS, so `--gpu-backend vulkan` remains required until an upgrade.

## Recommendation

Run route 1 now for anything that can be EEVEE. In parallel, spend one session
on route 2 gates 1 and 2 — those two scripts decide whether Cycles-on-GPU is a
weekend or a research project. Do not start route 4.
