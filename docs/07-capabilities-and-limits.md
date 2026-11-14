# What this GPU can and cannot accelerate, on this machine

Measured on 2026-11-14, on the box as it stands (Mesa 26.0.8, kernel
7.3.0-rc6, no ROCm). Split into capability (what the stack exposes) and
limitation (what still stops work), because they are different questions.

## Correction to earlier assumptions

Two things assumed false turned out true:

1. **Hardware ray tracing IS reachable from Vulkan on this console.** RADV
   exposes and enables it:

   ```
   VK_KHR_acceleration_structure        VK_KHR_ray_query
   VK_KHR_ray_tracing_pipeline          VK_KHR_ray_tracing_position_fetch
   rayQuery                          = true
   rayTracingPipeline                = true
   rayTracingPipelineTraceRaysIndirect = true
   maxRayRecursionDepth              = 31
   ```

   This contradicts the common claim that RADV only exposes RT on gfx10.3+.
   Either this Mesa carries PS5-specific enablement, or RADV's gfx1013 path is
   newer than the claim. Either way, on *this* box the extension is present and
   the features are enabled.

   Caveat: exposed and enabled does not prove traversal runs in fixed-function
   hardware. On base PS5 the intersection tests are hardware but BVH traversal
   is software on the CUs, so "RT works" here means usable, not free.

2. **OpenCL 3.0 works today** through Mesa's rusticl, no ROCm needed:

   ```
   RUSTICL_ENABLE=radeonsi clinfo
   Device Name     AMD Custom Zen 2 (Oberon) (radeonsi, gfx1013, ACO, ...)
   Device Version  OpenCL 3.0
   Max compute units 36
   Global memory  12.5 GiB
   ```

   Without `RUSTICL_ENABLE=radeonsi` the platform exists but exposes no device.

## Capability matrix

| Surface | State | Evidence |
|---|---|---|
| Vulkan 1.4 | **works** | RADV GFX1013, 1.4.335 |
| Vulkan compute + graphics | **works** | EEVEE renders in ~4 s/frame |
| Vulkan ray queries / RT pipelines | **works** | features true, recursion depth 31 |
| Vulkan mesh shaders | extension listed, feature off | `meshShader = ` absent from features |
| Vulkan cooperative matrix | extension listed, no properties reported | empty `cooperativeMatrixProperties` |
| fp16 / int8 / 8-bit / 16-bit storage | **works** | `VK_KHR_shader_float16_int8`, `8bit_storage`, `16bit_storage` |
| Buffer device address / descriptor buffer | **works** | `VK_KHR_buffer_device_address`, `VK_EXT_descriptor_buffer` |
| OpenCL 3.0 | **works with env var** | rusticl, 36 CU, 12.5 GiB |
| Video encode/decode (VCN 2.0) | **hardware present** | `vcn_v2_0`, `vcn_enc0/1`, `vcn_dec` rings, FW ENC 1.24 |
| HIP / ROCm | **absent** | no `/opt/rocm`, no packages |
| GPU clocks / temp / fan readout | **absent** | no `pp_dpm_*`, no `hwmon`, no `amdgpu_pm_info` |
| GPU reset / recovery | **absent and dangerous** | reset takes the host down |
| SDMA engine correctness | **broken for >16 KiB** | fence fallback timeouts in boot log |

## Applications, ranked by "works right now"

**Works out of the box**

- Blender EEVEE Next and Workbench (`--gpu-backend vulkan`).
- llama.cpp / stable-diffusion.cpp Vulkan backends — llama.cpp binaries already
  on the box (`~/llama-b12211`).
- Any Vulkan game or emulator that runs under RADV.
- OpenCL workloads, with `RUSTICL_ENABLE=radeonsi` (hashcat, clpeak, PyOpenCL,
  darktable-class image processing, some renderers).

**Works after a small install**

- Hardware video encode/decode: needs `mesa-va-drivers`, `vainfo`, `ffmpeg`.
  VCN 2.0 is up; nothing userspace is installed.
- Vulkan RT apps: the feature is there, but few Linux apps consume it.
  Radeon ProRender and some game ports do; Blender does **not** — EEVEE's
  "raytracing" is screen-space, and Cycles has no Vulkan backend.

**Blocked on HIP/ROCm**

- **Blender Cycles on the GPU** — the headline goal.
- PyTorch / CUDA-ported code (proven possible on BC-250, needs a gfx1013 build).
- HIP-based renderers and DCC plugins (Radeon ProRender's HIP path).
- Anything using rocBLAS/rocFFT/hipSPARSE.

**Blocked outright on this box**

- Anything needing GPU telemetry, clock or fan control from the OS.
- Anything that assumes a large dedicated VRAM pool (carveout is 512 MiB).
- Anything needing `v_dot*` dot-product instructions (RDNA2+ only).
- Long unattended GPU compute: one fault wedges the queue until reboot.

## The hard limits, in plain terms

1. **36 CUs, RDNA1 class, no Infinity Cache.** Reported ~5.3 TFLOPS fp32 on the
   sibling BC-250. That is roughly an RX 6600 minus the cache, i.e. fine for
   rendering, unremarkable for training.
2. **Memory shape is the real constraint.** 512 MiB VRAM carveout, 12 GiB GTT
   shared with the OS. A renderer that asks for "VRAM" gets a small pool; one
   that uses host-visible memory gets 12 GiB at lower bandwidth.
3. **No fan/clock/temperature control from Linux.** `ps5_control` reaches the
   firmware fan and boost bits; there is nothing else. Throttling is invisible —
   you see it only as slower wall-clock numbers.
4. **No recovery path.** A GPU fault means a reboot. Save before experiments.
5. **The display shares the GPU.** Rendering competes with whatever draws the
   desktop.
6. **CPU is the other half.** 8C/16T Zen 2 at ~3.05 GHz all-core. For Cycles it
   is the fallback and, with `--cycles-device HIP+CPU`, a partner.

## What this means for scope

The project title says "Blender", but the acceleration surface is wider:

- **Vulkan** is the healthy path and needs no work — EEVEE, llama.cpp,
  stable-diffusion.cpp, games all sit on it.
- **OpenCL** is a one-line unlock and was previously believed unusable.
- **HIP** is the only broken path, and it is broken for reasons outside Blender
  (firmware + kernel + ROCm policy), so fixing it benefits every HIP consumer,
  not just Cycles.

So the work splits cleanly: nothing to do for Vulkan users, a one-line note for
OpenCL users, and the entire HIP effort justified by Cycles plus PyTorch plus
HIP-based renderers.
