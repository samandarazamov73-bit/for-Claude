"""Рендер импосторов с фотосканов Poly Haven (альфа + альбедо). usage: BLEND OBJECT OUT.png"""
import bpy, sys, mathutils
b, name, out = sys.argv[1:4]; bpy.ops.wm.open_mainfile(filepath=b); sc = bpy.context.scene; o = bpy.data.objects[name]
for x in bpy.data.objects: x.hide_render = x is not o
for l in list(bpy.data.objects):
    if l.type == "LIGHT": bpy.data.objects.remove(l)
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 1.15
o.hide_set(False); o.location = (0, 0, 0); h = o.dimensions.z; cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = h; cam.location = (0, -40, h / 2); cam.rotation_euler = (1.5707963, 0, 0); cam.data.clip_end = 200
sc.render.engine = "CYCLES"; sc.cycles.samples = 20; sc.cycles.use_denoising = False; sc.cycles.max_bounces = 3; sc.render.film_transparent = True; sc.render.resolution_x = 512; sc.render.resolution_y = 1024; sc.render.resolution_percentage = 100
sc.view_settings.view_transform = "Standard"; sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"; sc.render.threads_mode = "FIXED"; sc.render.threads = 1; sc.render.filepath = out; bpy.ops.render.render(write_still=True); print("OK", name, h)
