"""Match the PS5 render job exactly so local frames cut with the existing ones.

The scene file ships at 4096 samples on GPU; render_full.sh on the console overrode
that to 15 samples on CPU, 1920x1080, PNG RGBA, denoised, 15 samples.
"""
import bpy
import os
import sys

OUT = r"D:\Projects\ps5-blender-gpu\renders\anim15_local"

scene = bpy.context.scene
scene.cycles.device = "CPU"
scene.cycles.samples = 15
scene.cycles.use_denoising = True
scene.render.use_overwrite = False
scene.render.use_placeholder = True
scene.render.resolution_x = 1920
scene.render.resolution_y = 1080
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"

os.makedirs(OUT, exist_ok=True)
scene.render.filepath = os.path.join(OUT, "coffee_")
print("LOCAL RENDER SETUP ->", scene.render.filepath, scene.frame_start, scene.frame_end)
