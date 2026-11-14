# Measurements

Scene: `cofeee_packed.blend`, frame 50, 1920×1080, Blender 4.5.9 LTS on the PS5.
All numbers read off the console on 2026-11-14.

## CPU — Cycles (production job, still running)

Job: 250 frames, 15 samples, adaptive sampling, `threads_mode=AUTO`,
`-F PNG`, output `renders/anim15/`.

- Per-frame wall time from file mtimes: the first frames measured 71 s apart,
  later ones 72–81 s (sample of 12 consecutive deltas: 72, 73, 75, 76, 74, 78,
  74, 77, 74, 74, 80, 81). **Use ~75 s/frame**, and treat 71 s as a best case.
- Caveat worth knowing: the job was restarted part-way (a wrapper script
  relaunches blender if it died), so frame-count ÷ process-uptime is misleading
  — 58 files in 50 minutes of uptime looks like 52 s/frame and is wrong. Only
  consecutive mtime deltas are trustworthy here.
- `use_placeholder=True` leaves zero-byte files for frames in flight; two were
  present. Do not count file count as completed frames.
- 16 threads saturated (`ps` showed ~1400 % CPU).
- Memory: ~1.1–1.4 GB RSS for the renderer, ~5.2/14 GiB system.
- CPU temp during the job: 53.2 °C, fan target 70 °C.

Projected full animation: 250 × 75 s ≈ **5.2 h**.

## GPU — EEVEE Next via RADV/Vulkan

Command shape:

```
blender -b scene.blend --gpu-backend vulkan --python eevee_test.py
```

| Setting | Wall time | Notes |
|---|---|---|
| 32 TAA samples, no raytracing | **24.8 s** | first progress line at 14.66 s (shader compile), render itself ~4.5 s |
| 64 TAA, `use_raytracing=True`, `ray_tracing_method=SCREEN`, `use_fast_gi`, denoise | **41.4 s** | first progress line at 35.32 s, 64/64 at 38.81 s → **~3.5 s of actual render** |

The important reading: **most of the wall time is one-time shader compilation.**
In an animation, that cost is paid once and frames land in single-digit seconds.
Compare with 71 s/frame on CPU.

The very first (cold shader cache) EEVEE run took **104.9 s** for the same frame;
after the cache was warm it dropped to 24.8 s. Always note cache state.

- Confirmed via Blender's own log that the engine switched to
  `BLENDER_EEVEE_NEXT` and rendered on `RADV GFX1013`.
- `use_fast_gi` exists; `fast_gi_method` enum is
  `('AMBIENT_OCCLUSION_ONLY', 'GLOBAL_ILLUMINATION')` — not `AMBIENT_OCCLUSION`.
- `ray_tracing_options.denoise` and `resolution_scale` are settable.

## What could NOT be measured

- **GPU utilisation / clocks / temperature.** This kernel exposes no
  `gpu_busy_percent`, no `pp_dpm_*`, no `amdgpu_pm_info`, and no GPU `hwmon`.
  Both monitoring scripts written earlier produced empty files for this reason.
  Do not cite GPU load percentages from this box.
- The only indirect evidence of GPU execution available today is: the Vulkan
  device string in the log, wall-clock collapse vs CPU, and the fact that
  `--gpu-backend vulkan` is the difference between 71 s and 4 s.

## Method notes for future runs

- Warm up once before timing: shader cache lives in `~/.cache`.
- Take the median of ≥3 runs; the console throttles on sustained load.
- Never benchmark while the CPU animation job is running.
