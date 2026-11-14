# ps5-blender-gpu

Getting Blender to render on the PlayStation 5's AMD GPU.

The PS5 APU is not a supported ROCm target out of the box, but the hardware is a
GFX10.1-class RDNA1 chip (`gfx1013`, PCI `1002:13DB`) and it *does* work when
driven correctly. This repo tracks what has been proven on a real console, what
still doesn't work, and the smallest experiments that decide each unknown.

## TL;DR of current state (2026-11-14)

| Path | Status | Frame 50, `cofeee_packed.blend` |
|---|---|---|
| Cycles on CPU (8C/16T) | **working, in production** | ~71 s/frame @ 15 samples |
| EEVEE Next on GPU via RADV/Vulkan | **working** | 24.8 s incl. compile @ 32 TAA; 41.4 s @ 64 TAA + raytracing |
| Cycles on GPU via HIP/ROCm | **not started** — the actual goal | unknown |

So the GPU is already rendering with Blender today; what is missing is
**Cycles on the GPU**, which needs a working `gfx1013` HIP runtime.

## Repo layout

```
docs/                  research notes and measurements
  00-machine-state.md  the console as found over SSH
  01-hardware.md       GPU/CPU/PCI facts, GFX10.1 vs its patchwork
  02-options.md        every route to GPU rendering, ranked
  03-plan.md           phased plan with go/no-go gates
  04-measurements.md   measured baselines (CPU vs EEVEE/Vulkan)
  05-sources.md        links and prior art
  06-hip-path-ps5.md   concrete HIP install recipe for this exact box
scripts/               helpers that run locally or on the console
  ps5.sh               ssh wrapper for ps5@ps5
  survey.sh            read-only remote inventory dump
  bench_eevee_vulkan.sh
  bench_cycles_cpu.sh
src/
  hip_probe.hip.cpp    the make-or-break gate: minimal gfx1013 HIP kernel
  build_hip_probe.sh   builds it on the console
bench/results/         captured benchmark output
```

## Next action

The blocker for Cycles-on-GPU is now fully mapped: install the 7.x HIP runtime,
swap the SDMA microcode (the *wrong* one is in this install and the boot log
proves it), then run `src/hip_probe.cpp`. See `docs/06-hip-path-ps5.md`.

## Quick start

```bash
./scripts/ps5.sh                 # shell on the console
./scripts/survey.sh              # dump the machine inventory
./scripts/ps5.sh -c 'ps5_control --fan on --boost on'
```

## Constraints to keep in mind

- The console has **no GPU telemetry** in Linux: no `gpu_busy_percent`, no
  `hwmon` for the GPU, no `pp_dpm_*` tables. CPU temperature and fan target are
  exposed (`ps5-temp`), GPU temperature is not. GPU utilisation has to be
  inferred indirectly.
- VRAM carveout is **512 MiB**; everything else is GTT (**12 GiB**) shared with
  the OS. Cycles' tile memory comes out of that pool.
- `HSA_OVERRIDE_GFX_VERSION=10.3.0` is **fatal** on this chip: it hangs the GPU
  on a one-line kernel and the reset doesn't recover. Never use it here.
- The GPU also drives the display, so a long render competes with the desktop.
- CPU boost is two separate knobs: `ps5_control --boost on` (firmware, `/dev/mp1`)
  and `/sys/devices/system/cpu/cpufreq/boost`. Measured: neither speeds up a
  16-thread Cycles render — all-core clocks stay ~3.05 GHz, the 3.5 GHz step is
  for low thread counts.
- A GPU reset on this chip is expected to take the host down. Save work before
  any compute experiment.
