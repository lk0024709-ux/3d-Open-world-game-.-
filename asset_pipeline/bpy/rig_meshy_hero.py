import bpy
import os
import sys
from mathutils import Vector

# Usage:
# blender --background --python rig_meshy_hero.py -- <ref_casual_glb> <meshy_glb> <out_glb> [preview_png]


def get_world_bounds(obj):
    bpy.context.view_layer.update()
    verts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    mx = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    return mn, mx


def main():
    argv = sys.argv
    idx = argv.index("--") + 1
    ref_glb, meshy_glb, out_glb = argv[idx], argv[idx + 1], argv[idx + 2]
    preview_png = argv[idx + 3] if len(argv) > idx + 3 else None

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=ref_glb)

    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    base_human = next((o for o in bpy.data.objects if o.type == "MESH" and "BaseHuman" in o.name), None)
    if base_human is None:
        base_human = next(o for o in bpy.data.objects if o.type == "MESH")

    # Remove helper icosphere meshes if present
    for o in list(bpy.data.objects):
        if o.type == "MESH" and o != base_human:
            bpy.data.objects.remove(o, do_unlink=True)

    ref_mn, ref_mx = get_world_bounds(base_human)
    ref_h = ref_mx.z - ref_mn.z

    before_objs = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=meshy_glb)
    meshy_objs = [o for o in bpy.data.objects if o not in before_objs and o.type == "MESH"]
    meshy_obj = meshy_objs[0]
    meshy_obj.name = "HeroMeshy"

    # Bake any root parent transform on meshy_obj and unparent
    bpy.context.view_layer.objects.active = meshy_obj
    meshy_obj.select_set(True)
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    meshy_obj.select_set(False)

    # Remove any extra non-mesh empties imported from meshy
    for o in list(bpy.data.objects):
        if o not in before_objs and o != meshy_obj:
            bpy.data.objects.remove(o, do_unlink=True)

    # Scale and position HeroMeshy to match BaseHuman exact armature height & Y center
    m_mn, m_mx = get_world_bounds(meshy_obj)
    m_h = m_mx.z - m_mn.z
    scale_f = ref_h / max(1e-5, m_h)
    meshy_obj.scale = (scale_f, scale_f, scale_f)
    bpy.context.view_layer.objects.active = meshy_obj
    meshy_obj.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    m_mn, m_mx = get_world_bounds(meshy_obj)
    # Match foot Z to ref_mn.z and center X to 0, Y aligned with torso/arm plane (~0.02)
    dx = -0.5 * (m_mn.x + m_mx.x)
    dy = 0.02 - 0.5 * (m_mn.y + m_mx.y)
    dz = ref_mn.z - m_mn.z
    meshy_obj.location = (dx, dy, dz)
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0003)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth()

    # Optimize mesh vertex count for mobile + WebGL (113k -> ~25k verts, UVs preserved)
    dec = meshy_obj.modifiers.new(name="OptimizeHero", type="DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = 0.21
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="OptimizeHero")
    print(f"Optimized HeroMeshy verts: {len(meshy_obj.data.vertices)}")

    # Refine Principled BSDF material for natural non-plastic cloth/skin look & resize huge texture if >1024
    for mat in meshy_obj.data.materials:
        if mat and mat.use_nodes:
            for n in mat.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    if "Metallic" in n.inputs:
                        n.inputs["Metallic"].default_value = 0.0
                    if "Roughness" in n.inputs and not n.inputs["Roughness"].is_linked:
                        n.inputs["Roughness"].default_value = 0.88
                    if "Specular IOR Level" in n.inputs:
                        n.inputs["Specular IOR Level"].default_value = 0.32
                elif n.type == "TEX_IMAGE" and n.image:
                    w, h = n.image.size[0], n.image.size[1]
                    if max(w, h) > 1024:
                        n.image.scale(1024, 1024)

    # Create all vertex groups matching BaseHuman and bind cleanly
    for vg in base_human.vertex_groups:
        if vg.name not in meshy_obj.vertex_groups:
            meshy_obj.vertex_groups.new(name=vg.name)

    # Parent to HumanArmature first, try ARMATURE_AUTO; if any vertex is unweighted, fill via DATA_TRANSFER
    meshy_obj.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    heat_ok = True
    try:
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    except Exception as e:
        print("ARMATURE_AUTO warning:", e)
        heat_ok = False

    # Check if ARMATURE_AUTO left significant unweighted vertices
    unweighted = sum(1 for v in meshy_obj.data.vertices if len(v.groups) == 0)
    print(f"After ARMATURE_AUTO: heat_ok={heat_ok}, unweighted={unweighted}/{len(meshy_obj.data.vertices)}")

    if not heat_ok or unweighted > 200:
        # Ensure clean Armature modifier & transfer smooth weights from BaseHuman
        if meshy_obj.parent != arm:
            meshy_obj.parent = arm
        if not any(m.type == "ARMATURE" for m in meshy_obj.modifiers):
            am = meshy_obj.modifiers.new(name="Armature", type="ARMATURE")
            am.object = arm
        bpy.ops.object.select_all(action="DESELECT")
        meshy_obj.select_set(True)
        bpy.context.view_layer.objects.active = meshy_obj
        dt = meshy_obj.modifiers.new(name="TransferWeights", type="DATA_TRANSFER")
        dt.object = base_human
        dt.use_vert_data = True
        dt.data_types_verts = {"VGROUP_WEIGHTS"}
        dt.vert_mapping = "POLYINTERP_NEAREST"
        bpy.ops.object.datalayout_transfer(modifier="TransferWeights")
        bpy.ops.object.modifier_apply(modifier="TransferWeights")
        bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
        bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.45, repeat=2)
        bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        bpy.ops.object.mode_set(mode="OBJECT")
        print("Applied DATA_TRANSFER + smooth weights from BaseHuman.")
    else:
        bpy.ops.object.select_all(action="DESELECT")
        meshy_obj.select_set(True)
        bpy.context.view_layer.objects.active = meshy_obj
        bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
        bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.25, repeat=1)
        bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        bpy.ops.object.mode_set(mode="OBJECT")

    # Remove BaseHuman now that weights are bound
    bpy.data.objects.remove(base_human, do_unlink=True)

    # Optional posed render preview (mid-walk animation) to visually verify deformation!
    if preview_png:
        scene = bpy.context.scene
        walk_act = next((a for a in bpy.data.actions if "Walk" in a.name), None)
        if walk_act and arm.animation_data:
            arm.animation_data.action = walk_act
            scene.frame_set(int((walk_act.frame_range[0] + walk_act.frame_range[1]) * 0.35))
        scene.render.engine = "BLENDER_WORKBENCH"
        scene.display.shading.light = "STUDIO"
        scene.display.shading.color_type = "TEXTURE"
        cam_data = bpy.data.cameras.new("Cam")
        cam = bpy.data.objects.new("Cam", cam_data)
        scene.collection.objects.link(cam)
        scene.camera = cam
        cam.location = (4.5, -5.8, 3.0)
        direction = Vector((0.0, 0.0, 2.3)) - cam.location
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x = 512
        scene.render.resolution_y = 512
        scene.render.filepath = preview_png
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam, do_unlink=True)
        # Reset pose back to frame 0
        idle_act = next((a for a in bpy.data.actions if "Idle" in a.name), None)
        if idle_act and arm.animation_data:
            arm.animation_data.action = idle_act
            scene.frame_set(0)

    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_animations=True,
        export_skins=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
    )
    print(f"EXPORTED {out_glb} ({os.path.getsize(out_glb)//1024}KB)")


if __name__ == "__main__":
    main()
