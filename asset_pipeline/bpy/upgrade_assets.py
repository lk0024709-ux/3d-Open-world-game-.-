import bpy
import bmesh
import os
import sys

# Usage: blender --background --python upgrade_assets.py -- <raw_fbx_dir> <pbr_tex_dir> <out_glb_dir>

IMAGE_CACHE = {}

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

def build_pbr_material(mat, tex_dir, tex_set, tint_rgba, uv_scale=4.0, normal_strength=0.75, emissive_rgb=None):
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

    if emissive_rgb is not None:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (emissive_rgb[0], emissive_rgb[1], emissive_rgb[2], 1.0)
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = 0.65

def get_orig_color(mat):
    if mat and mat.use_nodes:
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            c = bsdf.inputs["Base Color"].default_value
            return (c[0], c[1], c[2])
    return (0.5, 0.5, 0.5)

def soften_color(rgb, max_v=0.78, sat_keep=0.82):
    r, g, b = rgb
    # Boost ultra-dark blacks slightly so details remain visible under PBR lighting
    r = max(r, 0.045)
    g = max(g, 0.045)
    b = max(b, 0.045)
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

    # Weld duplicate seam vertices & fix normals before subdividing
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0002)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Crease edges between different material zones so clothing seams, cuffs, shoes & eyes stay tailored
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    crease_layer = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.link_faces[0].material_index != e.link_faces[1].material_index:
            e[crease_layer] = 0.65
    bm.to_mesh(mesh_obj.data)
    bm.free()

    # Catmull-Clark Subdivision Level 1 (above Armature modifier so bone skinning weights interpolate cleanly)
    sub = mesh_obj.modifiers.new(name="Subsurf", type="SUBSURF")
    sub.levels = 1
    sub.render_levels = 1
    bpy.ops.object.modifier_move_to_index(modifier="Subsurf", index=0)
    bpy.ops.object.modifier_apply(modifier="Subsurf")
    bpy.ops.object.shade_smooth()

    # Clean Smart UV Unwrap
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.015)
    bpy.ops.object.mode_set(mode="OBJECT")

    is_suit = "Suit" in fname
    for mat in mesh_obj.data.materials:
        if not mat:
            continue
        mname = mat.name.lower()
        orig = get_orig_color(mat)
        tint = soften_color(orig, max_v=0.82, sat_keep=0.86)
        if "skin" in mname:
            # Keep rich realistic skin tones with epidermal pore texture
            skin_tint = (max(0.20, min(0.88, orig[0] * 1.15)), max(0.13, min(0.72, orig[1] * 1.12)), max(0.09, min(0.62, orig[2] * 1.10)))
            build_pbr_material(mat, tex_dir, "skin", skin_tint, uv_scale=4.5, normal_strength=0.45)
        elif "eye" in mname and "brow" not in mname:
            build_pbr_material(mat, tex_dir, "eye", (0.95, 0.95, 0.95), uv_scale=1.0, normal_strength=0.25)
        elif "hair" in mname or "brow" in mname:
            build_pbr_material(mat, tex_dir, "hair", tint, uv_scale=5.0, normal_strength=0.70)
        elif "shoe" in mname:
            build_pbr_material(mat, tex_dir, "leather", soften_color(orig, max_v=0.55), uv_scale=5.0, normal_strength=0.75)
        elif "pant" in mname:
            tset = "cloth_suit" if is_suit else "cloth_denim"
            build_pbr_material(mat, tex_dir, tset, tint, uv_scale=6.0, normal_strength=0.65)
        elif "jacket" in mname:
            build_pbr_material(mat, tex_dir, "leather", tint, uv_scale=5.5, normal_strength=0.60)
        else:
            tset = "cloth_suit" if is_suit else "cloth_cotton"
            build_pbr_material(mat, tex_dir, tset, tint, uv_scale=6.0, normal_strength=0.60)

def upgrade_gun_mesh(mesh_obj, fname, tex_dir, is_animated):
    bpy.context.view_layer.objects.active = mesh_obj
    mesh_obj.select_set(True)

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.00015)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Chamfered beveled edges for realistic specular highlights on receivers/slides
    bev = mesh_obj.modifiers.new(name="Bevel", type="BEVEL")
    bev.width = 0.024 if is_animated else 0.012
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

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.015)
    bpy.ops.object.mode_set(mode="OBJECT")

    for mat in mesh_obj.data.materials:
        if not mat:
            continue
        mn = mat.name.lower()
        if "wood" in mn:
            tint = (0.72, 0.52, 0.36) if "dark" in mn else (0.95, 0.78, 0.58)
            build_pbr_material(mat, tex_dir, "walnut", tint, uv_scale=4.5, normal_strength=0.65)
        elif "bulletyellow" in mn or "bullettip" in mn or "material.003" in mn:
            build_pbr_material(mat, tex_dir, "brass", (0.92, 0.76, 0.34), uv_scale=3.0, normal_strength=0.4)
        elif "bulletorange" in mn or "bulletred" in mn:
            build_pbr_material(mat, tex_dir, "brass", (0.78, 0.34, 0.20), uv_scale=3.0, normal_strength=0.4)
        elif "barrel" in mn or "muzzle" in mn or "lightmetal" in mn:
            build_pbr_material(mat, tex_dir, "chrome", (0.58, 0.61, 0.65), uv_scale=4.5, normal_strength=0.45)
        elif "green" in mn:
            build_pbr_material(mat, tex_dir, "polymer", (0.20, 0.27, 0.16), uv_scale=6.0, normal_strength=0.70)
        elif "glass" in mn:
            build_pbr_material(mat, tex_dir, "glass", (0.35, 0.55, 0.72), uv_scale=2.0, normal_strength=0.2)
        elif "darkermetal" in mn or "darkmetal" in mn or "black" in mn or "magazine" in mn or "maindark" in mn or "material.004" in mn:
            build_pbr_material(mat, tex_dir, "blued_steel", (0.19, 0.21, 0.24), uv_scale=5.0, normal_strength=0.55)
        elif "material.001" in mn or "main" in mn or "grey" in mn:
            build_pbr_material(mat, tex_dir, "polymer", (0.18, 0.19, 0.21), uv_scale=6.5, normal_strength=0.70)
        else:
            # Metal / Trigger / Receiver
            build_pbr_material(mat, tex_dir, "gunmetal", (0.38, 0.41, 0.45), uv_scale=5.0, normal_strength=0.55)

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

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.015)
    bpy.ops.object.mode_set(mode="OBJECT")

    for mat in mesh_obj.data.materials:
        if not mat:
            continue
        mn = mat.name.lower()
        orig = get_orig_color(mat)
        tint = soften_color(orig, max_v=0.72, sat_keep=0.76)
        if "brick" in mn:
            build_pbr_material(mat, tex_dir, "brick", (0.58, 0.28, 0.21), uv_scale=7.0, normal_strength=0.95)
        elif "darkred" in mn:
            build_pbr_material(mat, tex_dir, "shingle", (0.48, 0.18, 0.16), uv_scale=7.5, normal_strength=0.90)
        elif "darkgrey" in mn:
            build_pbr_material(mat, tex_dir, "shingle", (0.20, 0.21, 0.23), uv_scale=7.5, normal_strength=0.90)
        elif "brown" in mn:
            build_pbr_material(mat, tex_dir, "timber", (0.44, 0.30, 0.19), uv_scale=6.0, normal_strength=0.80)
        elif "lightblue" in mn or "whiteblue" in mn:
            build_pbr_material(mat, tex_dir, "glass", (0.36, 0.48, 0.60), uv_scale=3.0, normal_strength=0.25, emissive_rgb=(0.24, 0.20, 0.12))
        elif "greyblue" in mn:
            build_pbr_material(mat, tex_dir, "concrete", (0.34, 0.38, 0.42), uv_scale=6.5, normal_strength=0.75)
        elif "grey" in mn:
            build_pbr_material(mat, tex_dir, "concrete", tint, uv_scale=6.5, normal_strength=0.80)
        else:
            # White / Beige / LightYellow -> weathered stucco plaster
            build_pbr_material(mat, tex_dir, "stucco", tint, uv_scale=6.5, normal_strength=0.75)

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
