"""Same job as local_render_anim15.py, but on the Intel Arc iGPU through oneAPI.

Runs alongside the CPU pass over a disjoint frame range, so both devices are busy
without either one overwriting the other's frames.
"""
import bpy
import os

OUT = r"D:\Projects\ps5-blender-gpu\renders\anim15_local"

prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "ONEAPI"
prefs.get_devices()
for dev in prefs.devices:
    dev.use = dev.type == "ONEAPI"

scene = bpy.context.scene
scene.cycles.device = "GPU"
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
print("GPU RENDER SETUP ->", scene.render.filepath,
      [(d.name, d.type, d.use) for d in prefs.devices])
