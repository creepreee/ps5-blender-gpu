#!/usr/bin/env bash
# Run this from the laptop after power-cycling the PS5.
#
#   ./scripts/recover.sh
#
# It waits for SSH, checks the GPU came up clean, drops any zero-byte
# placeholder frames left by an interrupted render, then restarts the render
# with ~/resume.sh (15 samples, into anim15, skipping finished frames).
set -uo pipefail

HOST="${HOST:-ps5@ps5}"

echo "== waiting for $HOST"
for i in $(seq 1 60); do
  if ssh -o ConnectTimeout=3 -o BatchMode=yes "$HOST" 'echo up' 2>/dev/null | grep -q up; then
    echo "   back after ~$((i * 3))s"
    break
  fi
  sleep 3
  if [ "$i" -eq 60 ]; then
    echo "   still unreachable after 3 minutes" >&2
    exit 1
  fi
done

ssh "$HOST" 'bash -s' <<'REMOTE'
set -u
echo "== boot"
echo "   uptime  : $(cut -d. -f1 /proc/uptime)s"
echo "   kernel  : $(uname -r)"
echo "== GPU state"
grep -cE "GPU reset|MODE1" <(sudo -n dmesg 2>/dev/null) >/dev/null 2>&1 || true
echo "   sdma fence timeouts : $(sudo -n dmesg 2>/dev/null | grep -c 'Fence fallback timer expired')"
echo "   kfd opens           : $(head -c0 /dev/kfd 2>/dev/null && echo yes || echo no)"
echo "== render"
echo "   finished frames : $(ls -1 /home/ps5/renders/anim15/*.png 2>/dev/null | wc -l)/250"
echo "   zero-byte files : $(find /home/ps5/renders/anim15 -name '*.png' -size 0 | wc -l) (deleting)"
find /home/ps5/renders/anim15 -name '*.png' -size 0 -delete
if pgrep -x blender >/dev/null; then
  echo "   blender already running (pid $(pgrep -x blender)) - not starting another"
else
  ~/resume.sh
fi
REMOTE
