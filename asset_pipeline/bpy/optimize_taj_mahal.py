import bpy
import os
import sys
from mathutils import Vector

# Usage:
# blender --background --python optimize_taj_mahal.py -- <raw_glb> <tex_dir> <out_glb> [preview_png]

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from upgrade_assets import (
    clear_scene,
    project_box_uv,
    bake_vertex_cavity_ao,
    build_pbr_material,
    convert_ngons_to_tris,
)


def main():
    argv = sys.argv
    idx = argv.index("--") + 1
    raw_glb, tex_dir, out_glb = argv[idx], argv[idx + 1], argv[idx + 2]
    preview_png = argv[idx + 3] if len(argv) > idx + 3 else None

    clear_scene()
    bpy.ops.import_scene.gltf(filepath=raw_glb)
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    obj = objs[0]
    obj.name = "TajMahal"

    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Remove extra empties/meshes
    for o in list(bpy.data.objects):
        if o != obj:
            bpy.data.objects.remove(o, do_unlink=True)

    # Measure bounds & scale to heroic playable monument width (~36m wide across plinth, ~27m tall)
    verts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    mx = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    sz = mx - mn
    target_w = 36.0
    sc = target_w / max(1e-4, sz.x)
    obj.scale = (sc, sc, sc)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    # Center X/Y on main plinth and rest base cleanly at Z = 0.0
    verts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    mx = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    obj.location = (-0.5 * (mn.x + mx.x), -0.5 * (mn.y + mx.y), -mn.z)
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    # Weld split seam doubles & optimize polygon budget for smooth Android FPS (~28k tris)
    before_v = len(obj.data.vertices)
    dec = obj.modifiers.new(name="OptimizeTaj", type="DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = 0.075
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="OptimizeTaj")

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.015)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth()

    # Clear raw grey texture & build Makrana White Marble (Sangmarmar) PBR material
    obj.data.materials.clear()
    mat_marble = bpy.data.materials.new(name="MakranaWhiteMarble")
    build_pbr_material(
        mat_marble,
        tex_dir,
        "makrana_marble",
        (0.96, 0.94, 0.91),
        uv_scale=1.0,
        normal_strength=0.58,
        roughness_override=0.34,
    )
    obj.data.materials.append(mat_marble)

    # Metric box UVs (4.5m per marble block tile) + subtle cavity AO for carved pishtaq arches
    project_box_uv(obj, units_per_tile=4.5)
    bake_vertex_cavity_ao(obj, strength=0.28, floor_darkening=0.14)
    convert_ngons_to_tris(obj)

    after_v = len(obj.data.vertices)
    after_f = len(obj.data.polygons)
    print(f"TajMahal optimized: {before_v} -> {after_v} verts, {after_f} tris")

    if preview_png:
        scene = bpy.context.scene
        scene.render.engine = "BLENDER_WORKBENCH"
        scene.display.shading.light = "STUDIO"
        scene.display.shading.color_type = "TEXTURE"
        cam_data = bpy.data.cameras.new("Cam")
        cam = bpy.data.objects.new("Cam", cam_data)
        scene.collection.objects.link(cam)
        scene.camera = cam
        ctr = Vector((0.0, 0.0, 9.5))
        cam.location = Vector((26.0, -48.0, 18.0))
        cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x = 640
        scene.render.resolution_y = 480
        scene.render.filepath = preview_png
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam, do_unlink=True)

    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
    )
    print(f"EXPORTED {out_glb} ({os.path.getsize(out_glb)//1024}KB)")


if __name__ == "__main__":
    main()
