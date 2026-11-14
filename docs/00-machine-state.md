# Machine state — console as found

Probed over SSH (`ps5@ps5`) on 2026-11-14. Everything below was read from the
running system, not assumed.

## Identity

| Item | Value |
|---|---|
| OS | Ubuntu 26.04.1 LTS (resolute) |
| Kernel | `7.3.0-rc6` — custom build, `#1 SMP PREEMPT_DYNAMIC Tue Oct 20 11:43:04 UTC 2026` |
| Firmware | jailbroken, Linux loader installed (exact FW version not yet recorded) |
| Hostname | `ps5` (resolution works only from inside the LAN; the PC needs the IP) |
| User | `ps5` / uid 1000, member of `video`, `render`, `sudo` |
| Disk | `/dev/sda1`, 917 G, 118 G used, 799 G free |
| RAM | 14 GiB visible + 7 GiB swap |

## GPU

| Item | Value |
|---|---|
| PCI | `1002:13db` — "Cyan Skillfish [PlayStation 5 APU]" |
| KFD report | `gfx_target_version 100103` → **gfx1013**, device_id 5083 (0x13DB), vendor 4098 |
| SIMD count | 72 (= 36 CUs) |
| VRAM carveout | 512 MiB (`mem_info_vram_total` = 536870912) |
| GTT | 12 GiB (`mem_info_gtt_total` = 12884901888) |
| `/dev/kfd` | present; `CONFIG_HSA_AMD=y` (built-in) |
| `/dev/dri/renderD128`, `card0` | present |
| Mesa | 26.0.8-1ubuntu0.3, Vulkan **1.4.335**, device "AMD Custom Zen 2 (Oberon) (RADV GFX1013)" |
| GL | no display (`glxinfo` fails headless; expected over SSH) |

Note: earlier research used PCI `1002:13FC` for Oberon. The real ID on this
console is **`13DB`**. Any patch keyed on the device ID (e.g. the BC-250 runlist
flush workaround) must match `13DB`.

### Kernel command line (already tuned)

```
root=LABEL=ubuntu2604 rw rootwait console=ttyTitania0 console=tty0
video=DP-1:1920x1080@60 mitigations=off idle=halt preempt=full
amdgpu.gttsize=12288 ttm.pages_limit=3145728 ttm.page_pool_size=3145728
```

`gttsize=12288` + `ttm.pages_limit=3145728` (= 12 GiB of 4 KiB pages) is the
BC-250/PS5 memory recipe: without it the TTM pool is far too small for a
renderer. `mitigations=off` and `preempt=full` are CPU-side tuning.

Missing compared to the aggressive BC-250 recipe:
`amdgpu.gpu_recovery=0 amdgpu.bc250_flush_pasid_kiq=0 amdgpu.bc250_flush_by_runlist=3`.
Those matter for compute/ROCm stability, not for Vulkan.

## What is NOT available

- **No ROCm**: `/opt/rocm` absent, zero `rocm`/`hip-` packages installed.
  Ubuntu 26.04 archive has `hipcc 7.1.1`, `rocminfo 7.1.1`, `rocm-smi 7.1.1`.
- **No GPU telemetry**: `amdgpu_pm_info` does not exist, no `hwmon` under the
  card device, no `gpu_busy_percent`, no `pp_dpm_sclk` / `pp_od_clk_voltage`.
  So no clock control and no GPU temperature. Do not trust "GPU is idle" claims.
- **CPU telemetry does work**: `/sys/class/hwmon/hwmon0/temp1_input` and
  `/sys/devices/platform/ps5-fan/target_temp` via the `ps5-temp` helper
  (53.2 °C idle, fan target 70 °C observed).
- `ps5_control` lives at `/usr/local/sbin/ps5_control` (fan / boost control).

## Blender install

- `/home/ps5/blender-4.5.9-linux-x64/` — **Blender 4.5.9 LTS**, hash
  `8bf95cbd38d1`, built 2026-04-21. Not 5.x, so the Vulkan backend is still
  opt-in via `--gpu-backend vulkan` rather than default.
- No Cycles HIP kernels prebuilt for gfx1013 in `4.5/datafiles`; no `libokl`/
  `libhip` runtime bundled — HIP support would have to be compiled at runtime by
  `hipcc` (Cycles does this automatically when a supported HIP runtime is found).
- Existing assets: `cofeee_packed.blend` (49.7 MB), `renders/` with CPU stills
  and an active 250-frame animation job.
