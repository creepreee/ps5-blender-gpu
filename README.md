# ps5-blender-gpu

**Getting Blender to render on a PlayStation 5's AMD GPU — documented, measured, reproducible.**

The PS5 APU is not a supported ROCm target. But the hardware is a GFX10.1-class RDNA1 chip
(`gfx1013`, PCI `1002:13db`) and it *does* work when driven correctly. This repo records what
has been proven on a real console, what still doesn't work, and the smallest experiments that
decide each unknown — so the next person doesn't start from zero.

> **Status: GPU rendering works today. Cycles-on-GPU is the remaining goal.**

---

## TL;DR

Frame 50 of `cofeee_packed.blend`, 1920×1080, Blender 4.5.9 LTS, measured on the console:

| Path | Status | Time |
|---|---|---|
| **Cycles — CPU** (8C/16T) | ✅ working, in production | **~75 s/frame** @ 15 samples |
| **EEVEE Next — GPU** via RADV/Vulkan | ✅ working | **24.8 s** @ 32 TAA (incl. shader compile) |
| **EEVEE Next — GPU**, raytraced | ✅ working | **41.4 s** @ 64 TAA + raytracing |
| **Cycles — GPU** via HIP/ROCm | 🚧 in progress | — |

The important reading: most of EEVEE's wall time is **one-time shader compilation**
(~14.7 s cold, ~35 s with raytracing). In an animation that cost is paid once and frames land
in **single-digit seconds** — against ~75 s/frame on the CPU.

---

## Why this is not just "install ROCm"

| Fact | Consequence |
|---|---|
| GPU is `gfx1013`, a GFX10.1 patchwork — not a shipping ROCm target | No stock `rocm-llvm` for it; needs a patched driver or `HSA_OVERRIDE` (see warning below) |
| `HSA_OVERRIDE_GFX_VERSION=10.3.0` **hangs the GPU** on this chip | Never use it here. A one-line kernel wedges the card and the reset does not recover |
| Wrong SDMA microcode is loaded in the stock install | HIP work dies at SDMA0; the boot log proves it (see `docs/08`) |
| VRAM carveout is **512 MiB**; the rest is GTT (**12 GiB**) shared with the OS | Cycles tile memory comes out of that pool, not "VRAM" |
| **No GPU telemetry** in Linux on this box | No `gpu_busy_percent`, no `hwmon`, no `pp_dpm_*`. GPU load has to be inferred indirectly |
| The GPU also drives the display | A long render competes with the desktop |
| A GPU reset is expected to take the host down | Save work before any compute experiment |

CPU boost is two separate knobs (`ps5_control --boost on` and
`/sys/devices/system/cpu/cpufreq/boost`) — and **neither speeds up a 16-thread Cycles render**.
All-core clocks stay ~3.05 GHz; the 3.5 GHz step only appears at low thread counts.

---

## Hardware as measured

```
CPU     AMD Custom Zen 2 (Oberon), 8C/16T, ~3.05 GHz all-core
GPU     AMD Cyan Skillfish [PlayStation 5 APU] 1002:13db, gfx1013 (GFX10.1)
RAM     14 GiB + 7 GiB swap
Disk    917 GB
OS      Ubuntu 26.04.1 LTS, kernel 7.3.0-rc6
```

Full dump: [`bench/results/survey-2026-11-14.txt`](bench/results/survey-2026-11-14.txt)

---

## Repo layout

```
docs/
  00-machine-state.md      the console as found over SSH
  01-hardware.md           GPU/CPU/PCI facts, GFX10.1 vs its patchwork
  02-options.md            every route to GPU rendering, ranked
  03-plan.md               phased plan with go/no-go gates
  04-measurements.md       measured baselines (CPU vs EEVEE/Vulkan)
  05-sources.md            links and prior art
  06-hip-path-ps5.md       concrete HIP install recipe for this exact box
  07-capabilities-and-limits.md  what the kernel does and does not expose
  08-phase1-hip-results.md HSA sees gfx1013, SDMA0 still wedges the GPU
  09-ps5-rocm-prior-art.md BC-250 evidence: this is a kernel problem

scripts/
  ps5.sh                   SSH wrapper for the console
  survey.sh                read-only remote inventory dump
  bench_cycles_cpu.sh      CPU baseline
  bench_eevee_vulkan.sh    EEVEE/Vulkan baseline
  build_hip_probe.sh       builds the HIP gate on the console
  recover.sh               run after power-cycling the console
  local_render_anim15*.py  local render mirrors (CPU / Arc iGPU)

src/
  hip_probe.cpp            the make-or-break gate: minimal gfx1013 HIP kernel

bench/results/             captured benchmark output (committed as evidence)
```

---

## Quick start

```bash
git clone https://github.com/creepreee/ps5-blender-gpu
cd ps5-blender-gpu

./scripts/ps5.sh                 # interactive shell on the console
./scripts/survey.sh              # dump the machine inventory
./scripts/ps5.sh 'uname -a'      # one-off command

./scripts/bench_cycles_cpu.sh    # CPU baseline (long)
./scripts/bench_eevee_vulkan.sh  # GPU baseline via Vulkan
```

Set `PS5_HOST` / `PS5_USER` if your console is not reachable as `ps5@ps5`.
Key-based SSH is assumed (`ssh-copy-id ps5@ps5`).

**Reading the numbers correctly:**

- Warm the shader cache once before timing — a cold EEVEE run took **104.9 s** for the same
  frame that later took **24.8 s**.
- Take the median of ≥3 runs; the console throttles on sustained load.
- Never benchmark while a CPU animation job is running.
- `use_placeholder=True` leaves zero-byte files for in-flight frames — do not count file count
  as completed frames. Only consecutive mtime deltas are trustworthy.

---

## The HIP gate (the real goal)

`src/hip_probe.cpp` is a deliberately tiny `gfx1013` HIP kernel: if it runs, Cycles-on-GPU is
a packaging problem; if it hangs, the blocker is in the kernel/driver and no amount of Blender
configuration will help.

Current blocker, fully mapped in [`docs/08`](docs/08-phase1-hip-results.md) and
[`docs/06`](docs/06-hip-path-ps5.md):

1. Install the 7.x HIP runtime.
2. Swap the SDMA microcode — the *wrong* one is in this install and the boot log proves it.
3. Run `src/hip_probe.cpp`.

Related prior art from BC-250 (same `gfx1013` family) is collected in
[`docs/09`](docs/09-ps5-rocm-prior-art.md) and reframes phase 1 as a kernel problem, not a
Blender problem.

---

## Roadmap

- [x] Machine inventory and capability matrix
- [x] Cycles CPU baseline (~75 s/frame)
- [x] EEVEE Next on GPU via RADV/Vulkan (24.8 s / 41.4 s raytraced)
- [x] HSA recognises `gfx1013`
- [ ] **Cycles on GPU via HIP/ROCm** ← current blocker: SDMA microcode
- [ ] Sustained-render thermal characterisation (no GPU sensors — infer only)

---

## Scope and caveats

This repo is research notes plus reproducible benchmarks. It assumes:

- A PS5 already running Linux (see the community wiki at <https://guide.rmux.eu>).
- Blender 4.5.x built or installed on the console.
- Root on the console for driver work.

Numbers are from **one** console on **one** kernel build. Treat them as an existence proof and
a baseline, not a spec sheet. Every fps/frame-time claim in this repo is backed by a capture in
`bench/results/` or `docs/`.

## License

MIT — see [LICENSE](LICENSE).
