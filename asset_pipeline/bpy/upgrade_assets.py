import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector

# Usage: blender --background --python upgrade_assets.py -- <raw_fbx_dir> <pbr_tex_dir> <out_glb_dir>

IMAGE_CACHE = {}

NON_METAL_SETS = {
    "skin", "cloth_cotton", "cloth_denim", "cloth_suit", "leather",
    "hair", "eye", "walnut", "polymer", "stucco", "brick", "concrete",
    "granite_ashlar", "cliff_granite", "shingle", "timber", "pine_bark",
    "pine_needle", "sandbag_burlap", "rubber_tire",
}


def load_tex(filepath, colorspace="sRGB"):
    key = (filepath, colorspace)
    if key in IMAGE_CACHE:
        return IMAGE_CACHE[key]
    img = bpy.data.images.load(filepath, check_existing=True)
    img.colorspace_settings.name = colorspace
    IMAGE_CACHE[key] = img
    return img


def clear_scene():
    IMAGE_CACHE.clear()
    bpy.ops.wm.read_factory_settings(use_empty=True)


def pack_nla_animations(armatures):
    actions = list(bpy.data.actions)
    if not (armatures and actions):
        return []
    arm = armatures[0]
    if not arm.animation_data:
        arm.animation_data_create()
    while arm.animation_data.nla_tracks:
        arm.animation_data.nla_tracks.remove(arm.animation_data.nla_tracks[0])
    names = []
    for act in actions:
        short = act.name.split("|")[-1].strip()
        act.name = short
        names.append(short)
        track = arm.animation_data.nla_tracks.new()
        track.name = short
        track.strips.new(short, int(act.frame_range[0]), act)
    arm.animation_data.action = None
    return names


def project_box_uv(mesh_obj, units_per_tile=1.0):
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    uv_layer = bm.loops.layers.uv.verify()
    inv = 1.0 / max(units_per_tile, 0.05)
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if ay >= ax and ay >= az:
                u, v = co.x * inv, co.z * inv
            elif ax >= az:
                u, v = co.z * inv, co.y * inv
            else:
                u, v = co.x * inv, co.y * inv
            loop[uv_layer].uv = (u, v)
    bm.to_mesh(mesh_obj.data)
    bm.free()


def bake_vertex_cavity_ao(mesh_obj, strength=0.30, floor_darkening=0.0):
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    bm.verts.ensure_lookup_table()
    bm.normal_update()

    xs = [v.co.y for v in bm.verts]
    min_y = min(xs) if xs else 0.0
    max_y = max(xs) if xs else 1.0
    span_y = max(max_y - min_y, 0.001)

    color_layer = bm.loops.layers.color.get("Col") or bm.loops.layers.color.new("Col")
    vert_ao = {}
    for v in bm.verts:
        # Approximate cavity AO from dihedral / neighbor normal convexity
        concavity = 0.0
        n_edges = len(v.link_edges)
        if n_edges > 0:
            avg_dir = Vector((0.0, 0.0, 0.0))
            for e in v.link_edges:
                other = e.other_vert(v)
                diff = other.co - v.co
                ln = diff.length
                if ln > 1e-6:
                    avg_dir += diff / ln
            avg_dir /= float(n_edges)
            # Positive dot means surrounding vertices lie in front of normal -> concave crevice
            concavity = max(0.0, avg_dir.dot(v.normal))
        ao = 1.0 - min(0.42, concavity * strength * 1.45)
        if floor_darkening > 0.0:
            h_norm = max(0.0, min(1.0, (v.co.y - min_y) / (span_y * 0.18)))
            ao *= (1.0 - floor_darkening * (1.0 - h_norm))
        vert_ao[v.index] = max(0.58, min(1.0, ao))

    for f in bm.faces:
        for loop in f.loops:
            c = vert_ao.get(loop.vert.index, 1.0)
            loop[color_layer] = (c, c, c, 1.0)
    bm.to_mesh(mesh_obj.data)
    bm.free()


def build_pbr_material(mat, tex_dir, tex_set, tint_rgba, uv_scale=1.0, normal_strength=0.65,
                       emissive_rgb=None, emissive_strength=0.0, roughness_override=None):
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    uv = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    nt.links.new(uv.outputs["UV"], mp.inputs["Vector"])

    alb_path = os.path.join(tex_dir, f"{tex_set}_albedo.png")
    orm_path = os.path.join(tex_dir, f"{tex_set}_orm.png")
    nrm_path = os.path.join(tex_dir, f"{tex_set}_normal.png")

    tex_a = nt.nodes.new("ShaderNodeTexImage")
    tex_a.image = load_tex(alb_path, "sRGB")
    nt.links.new(mp.outputs["Vector"], tex_a.inputs["Vector"])

    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    mix.inputs[7].default_value = (tint_rgba[0], tint_rgba[1], tint_rgba[2], 1.0)
    nt.links.new(tex_a.outputs["Color"], mix.inputs[6])
    nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])

    if tex_set in NON_METAL_SETS and roughness_override is None:
        # Link Green Roughness ONLY — keep Metallic explicitly 0.0 so mobile ETC2 never bleeds specular sheen
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.image = load_tex(orm_path, "Non-Color")
        nt.links.new(mp.outputs["Vector"], tex_orm.inputs["Vector"])
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        bsdf.inputs["Metallic"].default_value = 0.0
    elif tex_set in NON_METAL_SETS:
        bsdf.inputs["Roughness"].default_value = roughness_override
        bsdf.inputs["Metallic"].default_value = 0.0
    else:
        tex_orm = nt.nodes.new("ShaderNodeTexImage")
        tex_orm.image = load_tex(orm_path, "Non-Color")
        nt.links.new(mp.outputs["Vector"], tex_orm.inputs["Vector"])
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    tex_n = nt.nodes.new("ShaderNodeTexImage")
    tex_n.image = load_tex(nrm_path, "Non-Color")
    nt.links.new(mp.outputs["Vector"], tex_n.inputs["Vector"])
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = normal_strength
    nt.links.new(tex_n.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    if emissive_rgb is not None and emissive_strength > 0.0:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (emissive_rgb[0], emissive_rgb[1], emissive_rgb[2], 1.0)
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emissive_strength


def get_orig_color(mat):
    if mat and mat.use_nodes:
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            c = bsdf.inputs["Base Color"].default_value
            return (c[0], c[1], c[2])
    return (0.5, 0.5, 0.5)


def soften_color(rgb, max_v=0.78, sat_keep=0.84):
    r, g, b = rgb
    r = max(r, 0.05)
    g = max(g, 0.05)
    b = max(b, 0.05)
    mx = max(r, g, b)
    if mx > max_v:
        k = max_v / mx
        r, g, b = r * k, g * k, b * k
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    r = lum + (r - lum) * sat_keep
    g = lum + (g - lum) * sat_keep
    b = lum + (b - lum) * sat_keep
    return (r, g, b)


def upgrade_character_mesh(mesh_obj, fname, tex_dir):
    bpy.context.view_layer.objects.active = mesh_obj
    mesh_obj.select_set(True)

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0002)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    crease_layer = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.link_faces[0].material_index != e.link_faces[1].material_index:
            e[crease_layer] = 0.65
    bm.to_mesh(mesh_obj.data)
    bm.free()

    sub = mesh_obj.modifiers.new(name="Subsurf", type="SUBSURF")
    sub.levels = 1
    sub.render_levels = 1
    bpy.ops.object.modifier_move_to_index(modifier="Subsurf", index=0)
    bpy.ops.object.modifier_apply(modifier="Subsurf")
    bpy.ops.object.shade_smooth()

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.015)
    bpy.ops.object.mode_set(mode="OBJECT")

    bake_vertex_cavity_ao(mesh_obj, strength=0.22, floor_darkening=0.0)

    is_suit = "Suit" in fname
    for mat in mesh_obj.data.materials:
        if not mat:
            continue
        mname = mat.name.lower()
        orig = get_orig_color(mat)
        tint = soften_color(orig, max_v=0.80, sat_keep=0.88)
        if "skin" in mname:
            skin_tint = (
                max(0.26, min(0.86, orig[0] * 1.15)),
                max(0.18, min(0.72, orig[1] * 1.12)),
                max(0.13, min(0.62, orig[2] * 1.10)),
            )
            build_pbr_material(mat, tex_dir, "skin", skin_tint, uv_scale=4.0, normal_strength=0.32)
        elif "eye" in mname and "brow" not in mname:
            build_pbr_material(mat, tex_dir, "eye", (0.94, 0.94, 0.94), uv_scale=1.0, normal_strength=0.18, roughness_override=0.15)
        elif "hair" in mname or "brow" in mname:
            build_pbr_material(mat, tex_dir, "hair", tint, uv_scale=5.0, normal_strength=0.55)
        elif "shoe" in mname:
            build_pbr_material(mat, tex_dir, "leather", soften_color(orig, max_v=0.52), uv_scale=4.5, normal_strength=0.65)
        elif "pant" in mname:
            tset = "cloth_suit" if is_suit else "cloth_denim"
            build_pbr_material(mat, tex_dir, tset, tint, uv_scale=6.5, normal_strength=0.50)
        elif "jacket" in mname:
            build_pbr_material(mat, tex_dir, "leather", tint, uv_scale=5.0, normal_strength=0.50)
        else:
            tset = "cloth_suit" if is_suit else "cloth_cotton"
            build_pbr_material(mat, tex_dir, tset, tint, uv_scale=6.5, normal_strength=0.45)


def upgrade_gun_mesh(mesh_obj, fname, tex_dir, is_animated):
    bpy.context.view_layer.objects.active = mesh_obj
    mesh_obj.select_set(True)

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.00015)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    bev = mesh_obj.modifiers.new(name="Bevel", type="BEVEL")
    bev.width = 0.020 if is_animated else 0.011
    bev.segments = 2
    bev.limit_method = "ANGLE"
    bev.angle_limit = 0.55
    bev.use_clamp_overlap = True
    bpy.ops.object.modifier_move_to_index(modifier="Bevel", index=0)
    bpy.ops.object.modifier_apply(modifier="Bevel")
    bpy.ops.object.shade_smooth()

    if not is_animated:
        if hasattr(mesh_obj.data, "use_auto_smooth"):
            mesh_obj.data.use_auto_smooth = True
            mesh_obj.data.auto_smooth_angle = 0.65
        wn = mesh_obj.modifiers.new(name="WeightedNormal", type="WEIGHTED_NORMAL")
        wn.keep_sharp = True
        bpy.ops.object.modifier_apply(modifier="WeightedNormal")

    # World-object texel-consistent box UV projection -> zero stretched metallic stripes!
    dims = mesh_obj.dimensions
    ref_len = max(dims.x, dims.y, dims.z, 1.0)
    project_box_uv(mesh_obj, units_per_tile=ref_len * 0.35)
    bake_vertex_cavity_ao(mesh_obj, strength=0.35, floor_darkening=0.0)

    for mat in mesh_obj.data.materials:
        if not mat:
            continue
        mn = mat.name.lower()
        if "wood" in mn:
            tint = (0.68, 0.48, 0.32) if "dark" in mn else (0.88, 0.70, 0.50)
            build_pbr_material(mat, tex_dir, "walnut", tint, uv_scale=1.2, normal_strength=0.60)
        elif "bulletyellow" in mn or "bullettip" in mn or "material.003" in mn:
            build_pbr_material(mat, tex_dir, "brass", (0.90, 0.74, 0.34), uv_scale=1.0, normal_strength=0.30)
        elif "bulletorange" in mn or "bulletred" in mn:
            build_pbr_material(mat, tex_dir, "brass", (0.76, 0.34, 0.20), uv_scale=1.0, normal_strength=0.30)
        elif "barrel" in mn or "muzzle" in mn or "lightmetal" in mn:
            build_pbr_material(mat, tex_dir, "chrome", (0.64, 0.67, 0.70), uv_scale=1.4, normal_strength=0.35)
        elif "green" in mn:
            build_pbr_material(mat, tex_dir, "polymer", (0.22, 0.28, 0.18), uv_scale=1.6, normal_strength=0.55)
        elif "glass" in mn:
            build_pbr_material(mat, tex_dir, "glass", (0.30, 0.58, 0.75), uv_scale=1.0, normal_strength=0.15,
                               emissive_rgb=(0.15, 0.55, 0.22), emissive_strength=0.4)
        elif "darkermetal" in mn or "darkmetal" in mn or "black" in mn or "magazine" in mn or "maindark" in mn or "material.004" in mn:
            build_pbr_material(mat, tex_dir, "blued_steel", (0.22, 0.24, 0.27), uv_scale=1.6, normal_strength=0.40)
        elif "material.001" in mn or "main" in mn or "grey" in mn:
            build_pbr_material(mat, tex_dir, "polymer", (0.20, 0.21, 0.24), uv_scale=1.8, normal_strength=0.55)
        else:
            build_pbr_material(mat, tex_dir, "gunmetal", (0.44, 0.46, 0.50), uv_scale=1.5, normal_strength=0.42)


def upgrade_building_mesh(mesh_obj, fname, tex_dir):
    bpy.context.view_layer.objects.active = mesh_obj
    mesh_obj.select_set(True)

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0002)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    bev = mesh_obj.modifiers.new(name="Bevel", type="BEVEL")
    bev.width = 0.012
    bev.segments = 1
    bev.limit_method = "ANGLE"
    bev.angle_limit = 0.65
    bev.use_clamp_overlap = True
    bpy.ops.object.modifier_apply(modifier="Bevel")
    bpy.ops.object.shade_smooth()
    if hasattr(mesh_obj.data, "use_auto_smooth"):
        mesh_obj.data.use_auto_smooth = True
        mesh_obj.data.auto_smooth_angle = 0.65
    wn = mesh_obj.modifiers.new(name="WeightedNormal", type="WEIGHTED_NORMAL")
    wn.keep_sharp = True
    bpy.ops.object.modifier_apply(modifier="WeightedNormal")

    # World-metric box UV projection -> consistent brick/stucco/shingle sizes across all facades!
    project_box_uv(mesh_obj, units_per_tile=1.1)
    bake_vertex_cavity_ao(mesh_obj, strength=0.34, floor_darkening=0.22)

    for mat in mesh_obj.data.materials:
        if not mat:
            continue
        mn = mat.name.lower()
        orig = get_orig_color(mat)
        tint = soften_color(orig, max_v=0.68, sat_keep=0.78)
        if "brick" in mn:
            build_pbr_material(mat, tex_dir, "brick", (0.58, 0.28, 0.20), uv_scale=1.0, normal_strength=0.90)
        elif "darkred" in mn:
            build_pbr_material(mat, tex_dir, "shingle", (0.46, 0.18, 0.16), uv_scale=1.15, normal_strength=0.85)
        elif "darkgrey" in mn:
            build_pbr_material(mat, tex_dir, "shingle", (0.20, 0.22, 0.25), uv_scale=1.15, normal_strength=0.85)
        elif "brown" in mn:
            build_pbr_material(mat, tex_dir, "timber", (0.44, 0.29, 0.18), uv_scale=1.0, normal_strength=0.75)
        elif "lightblue" in mn or "whiteblue" in mn:
            # Warm inhabited golden window glow + reflection
            build_pbr_material(
                mat, tex_dir, "glass", (0.48, 0.60, 0.72), uv_scale=0.6, normal_strength=0.20,
                emissive_rgb=(0.95, 0.68, 0.30), emissive_strength=1.15
            )
        elif "greyblue" in mn:
            build_pbr_material(mat, tex_dir, "granite_ashlar", (0.36, 0.40, 0.44), uv_scale=0.9, normal_strength=0.75)
        elif "grey" in mn:
            build_pbr_material(mat, tex_dir, "concrete", soften_color(orig, max_v=0.58), uv_scale=0.85, normal_strength=0.75)
        elif "lightyellow" in mn or "beige" in mn:
            build_pbr_material(mat, tex_dir, "stucco", (0.64, 0.59, 0.50), uv_scale=0.85, normal_strength=0.72)
        else:
            # Crisp stone-white plaster (not blown-out blinding pure white!)
            build_pbr_material(mat, tex_dir, "stucco", (0.66, 0.65, 0.62), uv_scale=0.85, normal_strength=0.72)


def convert_ngons_to_tris(mesh_obj):
    bpy.context.view_layer.objects.active = mesh_obj
    mesh_obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.mesh.select_face_by_sides(number=4, type="GREATER")
    bpy.ops.mesh.quads_convert_to_tris(quad_method="BEAUTY", ngon_method="BEAUTY")
    bpy.ops.object.mode_set(mode="OBJECT")


def process_one(cat, fbx_path, tex_dir, out_glb_path):
    clear_scene()
    bpy.ops.import_scene.fbx(filepath=fbx_path, automatic_bone_orientation=True)
    fname = os.path.basename(fbx_path)
    armatures = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    anims = pack_nla_animations(armatures)

    before_verts = sum(len(m.data.vertices) for m in meshes)
    for obj in meshes:
        if cat in ("characters_men", "characters_women"):
            upgrade_character_mesh(obj, fname, tex_dir)
        elif cat in ("fps_guns", "guns_pack"):
            upgrade_gun_mesh(obj, fname, tex_dir, is_animated=(cat == "fps_guns"))
        else:
            upgrade_building_mesh(obj, fname, tex_dir)
        convert_ngons_to_tris(obj)
    after_verts = sum(len(m.data.vertices) for m in meshes)

    os.makedirs(os.path.dirname(out_glb_path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb_path,
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_animations=True,
        export_animation_mode="ACTIONS" if anims else "SCENE",
        export_anim_slide_to_zero=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
    )
    size_kb = os.path.getsize(out_glb_path) // 1024
    print(f"UPGRADED [{cat}] {fname}: verts {before_verts} -> {after_verts}, anims={len(anims)}, size={size_kb}KB")


if __name__ == "__main__":
    argv = sys.argv
    idx = argv.index("--") + 1
    raw_dir, tex_dir, out_dir = argv[idx], argv[idx + 1], argv[idx + 2]
    cats = ["characters_men", "characters_women", "fps_guns", "guns_pack", "buildings"]
    for cat in cats:
        cdir = os.path.join(raw_dir, cat)
        if not os.path.isdir(cdir):
            continue
        for f in sorted(os.listdir(cdir)):
            if not f.lower().endswith(".fbx"):
                continue
            fbx_p = os.path.join(cdir, f)
            glb_p = os.path.join(out_dir, cat, os.path.splitext(f)[0] + ".glb")
            process_one(cat, fbx_p, tex_dir, glb_p)
