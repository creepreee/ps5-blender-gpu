#!/usr/bin/env bash
# Cycles on CPU baseline for the PS5. Runs ON the PS5:
#
#   ./scripts/ps5.sh 'bash -s' -- --scene /home/ps5/cofeee_packed.blend \
#       --frame 50 --samples 15 < scripts/bench_cycles_cpu.sh
#
# Do not run this while another animation job is rendering: the numbers become
# meaningless and the console throttles harder.
set -euo pipefail

BLENDER="${BLENDER:-/home/ps5/blender-4.5.9-linux-x64/blender}"
SCENE="${SCENE:-/home/ps5/cofeee_packed.blend}"
FRAME="${FRAME:-50}"
SAMPLES="${SAMPLES:-15}"
OUT="${OUT:-/tmp/cycles_cpu_bench_${FRAME}.png}"

echo "== blender: $BLENDER"
echo "== scene:   $SCENE  frame=$FRAME samples=$SAMPLES"

START=$(date +%s)
"$BLENDER" -b "$SCENE" --python-expr "
import bpy, time
s = bpy.context.scene
s.render.engine = 'CYCLES'
s.cycles.device = 'CPU'
s.cycles.samples = $SAMPLES
s.cycles.use_adaptive_sampling = True
s.render.threads_mode = 'AUTO'
s.frame_set($FRAME)
s.render.resolution_percentage = 100
s.render.image_settings.file_format = 'PNG'
s.render.filepath = '$OUT'
t0 = time.time()
bpy.ops.render.render(write_still=True)
print('CYCLES_CPU_SECONDS: %.1f' % (time.time() - t0))
" 2>&1 | grep -E "Saved:|^Time:|CYCLES_CPU_SECONDS|Fra:$FRAME|Error"
END=$(date +%s)

echo "== wall: $((END-START))s   output: $OUT"
