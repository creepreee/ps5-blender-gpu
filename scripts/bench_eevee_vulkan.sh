#!/usr/bin/env bash
# EEVEE render on the PS5 GPU (RADV/Vulkan). Runs ON the PS5:
#
#   ./scripts/ps5.sh 'bash -s' -- --scene /home/ps5/cofeee_packed.blend \
#       --frame 50 --samples 64 < scripts/bench_eevee_vulkan.sh
#
# Note: `bash -s` takes the extra args after `--`, so they land in "$@" here.
#
# Warm-up matters: the first run pays ~30-100 s of shader compilation into
# ~/.cache. Run twice and read the second number.
set -euo pipefail

BLENDER="${BLENDER:-/home/ps5/blender-4.5.9-linux-x64/blender}"
SCENE="${SCENE:-/home/ps5/cofeee_packed.blend}"
FRAME="${FRAME:-50}"
SAMPLES="${SAMPLES:-64}"
OUT="${OUT:-/tmp/eevee_bench_${FRAME}.png}"
RT="${RT:-1}"

echo "== blender: $BLENDER"
echo "== scene:   $SCENE  frame=$FRAME samples=$SAMPLES rt=$RT"

START=$(date +%s)
"$BLENDER" -b "$SCENE" --gpu-backend vulkan --python-expr "
import bpy, time
s = bpy.context.scene
print('ENGINE_BEFORE:', s.render.engine)
s.render.engine = 'BLENDER_EEVEE_NEXT'
s.eevee.taa_render_samples = $SAMPLES
if $RT:
    s.eevee.use_raytracing = True
    s.eevee.ray_tracing_method = 'SCREEN'
    s.eevee.use_fast_gi = True
    if hasattr(s.eevee, 'ray_tracing_options'):
        s.eevee.ray_tracing_options.use_denoise = True
s.frame_set($FRAME)
s.render.resolution_percentage = 100
s.render.image_settings.file_format = 'PNG'
s.render.filepath = '$OUT'
t0 = time.time()
bpy.ops.render.render(write_still=True)
print('EEVEE_RENDER_SECONDS: %.1f' % (time.time() - t0))
" 2>&1 | grep -E "ENGINE_BEFORE|Rendering [0-9]+ /|Saved:|^Time:|EEVEE_RENDER_SECONDS|GPU backend|Error"
END=$(date +%s)

echo "== wall: $((END-START))s   output: $OUT"
