# Sources and prior art

Collected 2026-11-14. Everything here was read, not assumed; numbers quoted from
these sources are marked "reported" where they were not reproduced on this box.

## PS5 Linux / software

- `github.com/ps5-linux/ps5-linux-loader` — the loader used for this console.
  Firmware 3.00–13.60 (Phat/Slim), PS5 Pro 11.00–13.60; 14.00+ will never be
  supported. No dual-boot/standby. `cmdline.txt`, `vram.txt`, and
  `ps5_control --fan on --boost on`.
- `github.com/mihawk-99/PS5_Vulkan` and `PS5_Mesa` — native PS5 Vulkan port
  (Mesa 26.2.0 RADV, Vulkan 1.4, full CTS runs; ray queries work; no VRS, no
  RGB9E5 RT, no dot products; geometry/tessellation run as compute). Not used by
  this project, but confirms the RADV gfx1013 story.

## gfx1013 + ROCm (the hard part)

- `github.com/akandr/bc250-rocm` — the original recipe for gfx1013 on BC-250
  (Fedora). Source of the TLB-flush workarounds (anrp, GabriWar) and the 40-CU
  unlock (duggasco).
- `github.com/LEE-CHENYU/ps5-rocm` — PS5-specific ROCm, status 2026-10-31.
  Reports: `rocminfo` lists gfx1013, 36 CU, 12 GiB; vector add exact; 1024³
  SGEMM max err 2.15e-6; 5.3 / 5.1 / 4.4 TFLOPS fp32/fp16/bf16 at 4096³;
  PyTorch 2.9.1 built for gfx1013.
- Operational detail from that repo that changes our plan:

- **SDMA microcode**: the `cyan_skillfish2` SDMA firmware cannot complete any
  transfer above 16384 bytes; navi12's microcode replaces it. Confirmed here by
  `Fence fallback timer expired on ring sdma0` in this console's boot log.
- **comgr VGPR bug**: ROCm 7.0–7.1.1 comgr reports 256 total VGPRs for every
  gfx10 part instead of 1024, which breaks occupancy checks
  (`GGML_ASSERT(max_blocks_per_sm > 0)`) and is fixed in 7.2.0. A 13-byte patch
  script exists. Cycles does not assert on occupancy, so this is probably not on
  our path.
- **HIP VMM** is advertised but broken on this device: first pool allocation
  aborts with `HipVMM Failure: invalid argument`. Cycles does not use HIP VMM.
- **GPU reset does not work**: it takes the host down. `amdgpu.gpu_recovery=0`
  only stops the driver attempting it.
- KFD caps a context at about 13.1 GiB on a 14 GiB board.

Required kernel params for compute stability (BC-250 lineage):
  `amdgpu.gpu_recovery=0 amdgpu.bc250_flush_pasid_kiq=0
  amdgpu.bc250_flush_by_runlist=3 ttm.pages_limit=3145728`.
- The runlist-flush device check is keyed on `0x13FE` (BC-250) upstream and must
  be extended to this console's `0x13DB`.
- `comgr` on gfx10 reports VGPR count as 256 instead of 1024, so occupancy for
  large kernels computes to 0 blocks. Fixed in ROCm 7.2. Ubuntu 26.04 ships
  7.1.1.

## Blender

- Blender manual / release notes 4.4: HIP RT support removed for RDNA1
  (no hardware RT benefit on those parts + stability). Relevant because gfx1013
  *does* have ray instructions — a later experiment, not a baseline.
- Blender developer docs: Vulkan is the supported backend for UI/EEVEE/Workbench
  (default on Linux from 5.3); a Vulkan **Cycles** backend is explicitly
  described as not planned / not viable short term.
- Cycles source, `src/device/hip/device_impl.cpp` and `src/device/hip/util.cpp`:
  - `hipSupportsDevice()` gates on compute capability ≥ 10.1 → gfx1013 reports
    10.1, so no whitelist patch is expected.
  - `hipSupportsDriver()` requires HIP driver ≥ 60342131 (ROCm 6.3).
  - On Linux, `compile_kernel()` falls through to runtime
    `hipcc --offload-arch=gfx1013 --genco`; official builds only ship prebuilt
    `lib/<kernel>_<arch>.fatbin.zst` for officially supported archs.
  - Device code needs only `hipModuleLoadData`, `hipTexObjectCreate`,
    `hipHostMalloc` and friends — no rocBLAS/MIOpen/rocSOLVER.

## Community data points on thermals

- Sustained load on this class of console hits ~93 °C and clocks down to about
  1000 MHz. Cycles is a sustained load, so use medians, not best-of runs.
