#!/usr/bin/env bash
# Read-only inventory of the console. Runs ON the PS5:
#
#   ./scripts/ps5.sh 'bash -s' < scripts/survey.sh
#
# Nothing here writes to the system; safe to run mid-job.
set -u

echo "===== system"
uname -a
grep -E '^(PRETTY_NAME|VERSION_ID)' /etc/os-release
uptime

echo "===== cpu"
lscpu | grep -E 'Model name|^CPU\(s\)|Thread|Core|max MHz|scaling MHz|boost'

echo "===== memory"
free -h
df -h / | tail -1

echo "===== gpu (pci + kfd)"
lspci -nn | grep -iE 'vga|display'
for p in /sys/class/kfd/kfd/topology/nodes/*/properties; do
  echo "-- $p"
  grep -E 'gfx_target_version|simd_count|device_id|vendor_id|local_mem_size|num_sdma_engines' "$p" 2>/dev/null
done
echo "vram total: $(cat /sys/class/drm/card0/device/mem_info_vram_total 2>/dev/null)"
echo "gtt  total: $(cat /sys/class/drm/card0/device/mem_info_gtt_total 2>/dev/null)"

echo "===== kernel cmdline"
cat /proc/cmdline

echo "===== vulkan"
vulkaninfo 2>/dev/null | grep -E 'deviceName|driverName|driverInfo|apiVersion' | head -8

echo "===== drivers present"
command -v hipcc rocminfo rocm-smi blender vulkaninfo glxinfo 2>/dev/null || true
ls /opt/rocm* 2>/dev/null || echo "no /opt/rocm"

echo "===== thermals (cpu only; gpu is not exposed)"
ps5-temp 2>/dev/null || true

echo "===== blender installs"
ls -d /home/ps5/blender-*-linux-x64 2>/dev/null || echo none
./blender-4.5.9-linux-x64/blender --version 2>/dev/null | head -2

echo "===== running renders"
ps aux | grep -E '[b]lender' | head -5
