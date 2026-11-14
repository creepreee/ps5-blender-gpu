#!/usr/bin/env bash
# Build and run the HIP probe. Runs ON the PS5, from a copy of this repo.
#
#   ./scripts/ps5.sh 'cd ~/ps5-blender-gpu && ./scripts/build_hip_probe.sh'
#
# Prereqs (phase 1):
#   sudo apt install hipcc rocminfo rocm-smi libamdhip64-dev
set -euo pipefail

ARCH="${ARCH:-gfx1013}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/../src/hip_probe.cpp"
OUT="${OUT:-/tmp/hip_probe}"

if [ -n "${HSA_OVERRIDE_GFX_VERSION:-}" ]; then
  echo "HSA_OVERRIDE_GFX_VERSION is set — unset it. It hangs this GPU." >&2
  exit 2
fi

command -v hipcc >/dev/null || { echo "hipcc not found; see phase 1 in docs/03-plan.md" >&2; exit 1; }

echo "== rocminfo gfx target"
rocminfo 2>/dev/null | grep -m2 -E "gfx[0-9]+" || echo "(rocminfo did not report a gfx target)"

echo "== compiling for $ARCH"
hipcc --offload-arch="$ARCH" -O2 "$SRC" -o "$OUT"

echo "== running"
"$OUT" "$@"
