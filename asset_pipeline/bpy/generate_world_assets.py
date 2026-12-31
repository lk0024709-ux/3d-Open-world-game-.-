import bpy
import bmesh
import math
import os
import random
import sys
from mathutils import Vector, Matrix, noise

# Usage: blender --background --python generate_world_assets.py -- <pbr_tex_dir> <out_props_dir>

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from upgrade_assets import (
    clear_scene,
    project_box_uv,
    bake_vertex_cavity_ao,
    build_pbr_material,
    convert_ngons_to_tris,
    IMAGE_CACHE,
)


def make_mat(name, tex_dir, tex_set, tint, uv_scale=1.0, normal_str=0.65,
             emissive_rgb=None, emissive_str=0.0, roughness_override=None):
    mat = bpy.data.materials.new(name=name)
    build_pbr_material(
        mat, tex_dir, tex_set, tint, uv_scale=uv_scale, normal_strength=normal_str,
        emissive_rgb=emissive_rgb, emissive_strength=emissive_str,
        roughness_override=roughness_override,
    )
    return mat


def new_mesh_obj(name):
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def finish_and_export(objs, out_path, tex_scale=1.0, bake_ao=True, bevel_w=0.0):
    for obj in objs:
        bpy.context.view_layer.objects.active = obj
        obj.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.normals_make_consistent(inside=False)
        bpy.ops.object.mode_set(mode="OBJECT")
        if bevel_w > 0.0:
            bev = obj.modifiers.new(name="Bevel", type="BEVEL")
            bev.width = bevel_w
            bev.segments = 1
            bev.limit_method = "ANGLE"
            bev.angle_limit = 0.72
            bev.use_clamp_overlap = True
            bpy.ops.object.modifier_apply(modifier="Bevel")
        bpy.ops.object.shade_smooth()
        project_box_uv(obj, units_per_tile=tex_scale)
        if bake_ao:
            bake_vertex_cavity_ao(obj, strength=0.34, floor_darkening=0.18)
        convert_ngons_to_tris(obj)
        obj.select_set(False)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
    )
    print(f"GENERATED {os.path.basename(out_path)} ({os.path.getsize(out_path)//1024}KB)")


def add_box(bm, center, size, mat_idx=0, rot_euler=None):
    m = Matrix.Translation(Vector(center))
    if rot_euler:
        m = m @ Matrix.Rotation(rot_euler[2], 4, "Z") @ Matrix.Rotation(rot_euler[1], 4, "Y") @ Matrix.Rotation(rot_euler[0], 4, "X")
    m = m @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    verts = set(ret["verts"])
    for f in bm.faces:
        if all(v in verts for v in f.verts):
            f.material_index = mat_idx
    return ret["verts"]


def add_cyl(bm, center, r1, r2, height, segs=12, mat_idx=0, rot_euler=None):
    m = Matrix.Translation(Vector(center))
    if rot_euler:
        m = m @ Matrix.Rotation(rot_euler[2], 4, "Z") @ Matrix.Rotation(rot_euler[1], 4, "Y") @ Matrix.Rotation(rot_euler[0], 4, "X")
    ret = bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segs,
        radius1=r1, radius2=r2, depth=height, matrix=m
    )
    verts = set(ret["verts"])
    for f in bm.faces:
        if all(v in verts for v in f.verts):
            f.material_index = mat_idx
    return ret["verts"]


def add_limb(bm, p0, p1, r0, r1, segs=14, mat_idx=0):
    v0, v1 = Vector(p0), Vector(p1)
    d = v1 - v0
    length = d.length
    if length < 1e-5:
        return []
    mid = (v0 + v1) * 0.5
    rot = d.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segs,
        radius1=r0, radius2=r1, depth=length, matrix=Matrix.Translation(mid) @ rot
    )
    verts = set(ret["verts"])
    for f in bm.faces:
        if all(v in verts for v in f.verts):
            f.material_index = mat_idx
    return ret["verts"]


# ---------------------------------------------------------------------------
# 1. FPS Tactical Gloved Forearms & Hands (glTF forward = Blender +Y, up = Blender +Z)
# ---------------------------------------------------------------------------
def build_fps_arms(tex_dir, out_dir):
    clear_scene()
    obj = new_mesh_obj("FPSTacticalArms")
    mat_sleeve = make_mat("SleeveMat", tex_dir, "cloth_cotton", (0.23, 0.27, 0.21), uv_scale=3.8, normal_str=0.60)
    mat_glove = make_mat("GloveMat", tex_dir, "leather", (0.12, 0.12, 0.13), uv_scale=4.2, normal_str=0.68)
    mat_knuckle = make_mat("KnuckleArmor", tex_dir, "polymer", (0.18, 0.19, 0.21), uv_scale=4.0, normal_str=0.60)
    for m in (mat_sleeve, mat_glove, mat_knuckle):
        obj.data.materials.append(m)

    bm = bmesh.new()
    # Continuous Right Shooting Forearm Sleeve -> Tactile Ribbed Glove Cuff -> Palm
    add_limb(bm, (0.25, -0.35, -0.19), (0.048, -0.052, -0.036), 0.056, 0.037, segs=14, mat_idx=0)
    add_limb(bm, (0.054, -0.060, -0.039), (0.020, -0.015, -0.028), 0.039, 0.032, segs=14, mat_idx=1)
    # Right gloved palm + armored knuckles + trigger finger + thumb + curled grip fingers
    add_box(bm, (0.014, -0.010, -0.026), (0.052, 0.088, 0.052), mat_idx=1, rot_euler=(math.radians(-12), 0, math.radians(-8)))
    add_box(bm, (0.022, 0.002, -0.002), (0.054, 0.034, 0.018), mat_idx=2, rot_euler=(math.radians(-12), 0, math.radians(-8)))
    add_box(bm, (0.022, 0.046, -0.006), (0.016, 0.048, 0.015), mat_idx=1, rot_euler=(math.radians(-8), 0, math.radians(-5)))
    add_box(bm, (-0.014, 0.016, -0.006), (0.020, 0.044, 0.018), mat_idx=1, rot_euler=(math.radians(-6), 0, math.radians(16)))
    for fi in range(3):
        add_box(bm, (-0.015, -0.010 - fi * 0.017, -0.030), (0.026, 0.015, 0.036), mat_idx=1, rot_euler=(0, math.radians(15), 0))

    # Continuous Left Support Forearm Sleeve -> Ribbed Glove Cuff -> Palm
    add_limb(bm, (-0.31, -0.22, -0.18), (-0.070, 0.064, -0.046), 0.056, 0.036, segs=14, mat_idx=0)
    add_limb(bm, (-0.076, 0.056, -0.049), (-0.030, 0.128, -0.034), 0.038, 0.031, segs=14, mat_idx=1)
    # Left gloved palm + armored knuckles + thumb cradle under trigger guard / foregrip
    add_box(bm, (-0.020, 0.145, -0.032), (0.060, 0.084, 0.042), mat_idx=1, rot_euler=(math.radians(-6), 0, math.radians(22)))
    add_box(bm, (-0.034, 0.155, -0.024), (0.020, 0.062, 0.022), mat_idx=2, rot_euler=(0, 0, math.radians(22)))
    add_box(bm, (-0.008, 0.142, -0.006), (0.046, 0.022, 0.020), mat_idx=1, rot_euler=(0, math.radians(-16), 0))

    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, "fps_arms.glb"), tex_scale=0.18, bake_ao=True, bevel_w=0.004)


# ---------------------------------------------------------------------------
# 2. Sculpted 3D Conifer Pine Trees (tall & medium, multi-tier drooping needles)
# ---------------------------------------------------------------------------
def build_pine_tree(name, total_h, base_r, tiers, seed_val, tex_dir, out_dir):
    clear_scene()
    random.seed(seed_val)
    obj = new_mesh_obj(name)
    mat_bark = make_mat("PineBark", tex_dir, "pine_bark", (0.76, 0.65, 0.56), uv_scale=1.2, normal_str=0.85)
    mat_needle = make_mat("PineNeedle", tex_dir, "pine_needle", (0.48, 0.66, 0.44), uv_scale=1.8, normal_str=0.65)
    obj.data.materials.append(mat_bark)
    obj.data.materials.append(mat_needle)

    bm = bmesh.new()
    trunk_h = total_h * 0.78
    add_cyl(bm, (0, 0, trunk_h * 0.5), 0.24 * (base_r / 1.8), 0.05, trunk_h, segs=9, mat_idx=0)

    for t in range(tiers):
        frac = t / max(1, tiers - 1)
        tier_z = total_h * (0.24 + frac * 0.66)
        tier_r = base_r * (1.0 - frac * 0.78) * random.uniform(0.92, 1.08)
        tier_h = (total_h * 0.24) * (1.0 - frac * 0.42)
        rot_z = t * 0.75 + random.uniform(-0.2, 0.2)
        ret = bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=9,
            radius1=tier_r, radius2=0.06, depth=tier_h,
            matrix=Matrix.Translation((0, 0, tier_z)) @ Matrix.Rotation(rot_z, 4, "Z")
        )
        verts = set(ret["verts"])
        for v in verts:
            # Organic drooping branch asymmetry on outer skirt vertices
            dist_xy = math.hypot(v.co.x, v.co.y)
            if dist_xy > tier_r * 0.45:
                ang = math.atan2(v.co.y, v.co.x)
                branch_scallop = 0.86 + 0.22 * math.cos(ang * 5.0 + t)
                v.co.x *= branch_scallop
                v.co.y *= branch_scallop
                v.co.z -= (0.14 + 0.12 * math.sin(ang * 4.0)) * (1.0 - frac * 0.5)
        for f in bm.faces:
            if all(v in verts for v in f.verts):
                f.material_index = 1

    # Top crown spire
    add_cyl(bm, (0, 0, total_h * 0.94), 0.28, 0.02, total_h * 0.14, segs=7, mat_idx=1)

    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, f"{name}.glb"), tex_scale=1.2, bake_ao=True, bevel_w=0.0)


# ---------------------------------------------------------------------------
# 3. Sculpted Multifractal Cliff Outcrop & Mossy Boulder
# ---------------------------------------------------------------------------
def build_cliff_and_boulder(tex_dir, out_dir):
    # Jagged Waterfall Gorge Cliff Cluster
    clear_scene()
    obj = new_mesh_obj("CliffGorge")
    mat_cliff = make_mat("CliffGranite", tex_dir, "cliff_granite", (0.72, 0.70, 0.67), uv_scale=0.35, normal_str=0.95)
    obj.data.materials.append(mat_cliff)

    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    for v in bm.verts:
        p = Vector((v.co.x * 1.4, v.co.y * 1.8, v.co.z * 2.4))
        n1 = noise.noise(p * 1.6 + Vector((3.1, 7.4, 1.9)))
        n2 = abs(noise.noise(p * 3.8 + Vector((9.2, 2.5, 5.1))))
        ledge = math.floor(v.co.z * 4.0) * 0.06
        disp = 0.78 + n1 * 0.34 - n2 * 0.24 + ledge
        v.co.x *= disp * 5.4
        v.co.y *= disp * 4.6
        v.co.z *= disp * 7.8
        if v.co.z < -4.2:
            v.co.z = -4.2
    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, "cliff_gorge.glb"), tex_scale=2.8, bake_ao=True)

    # Mossy Lakeside / Hillside Boulder
    clear_scene()
    bobj = new_mesh_obj("MossyBoulder")
    bmat = make_mat("BoulderMat", tex_dir, "cliff_granite", (0.68, 0.67, 0.64), uv_scale=0.65, normal_str=0.90)
    bobj.data.materials.append(bmat)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    for v in bm.verts:
        n1 = noise.noise(v.co * 2.1 + Vector((11.0, 4.3, 8.7)))
        disp = 0.80 + n1 * 0.30
        v.co.x *= disp * 1.15
        v.co.y *= disp * 0.95
        v.co.z *= disp * 0.72
        if v.co.z < -0.45:
            v.co.z = -0.45
    bm.to_mesh(bobj.data)
    bm.free()
    finish_and_export([bobj], os.path.join(out_dir, "boulder_mossy.glb"), tex_scale=1.6, bake_ao=True)


# ---------------------------------------------------------------------------
# 4. Lakeside Glowing Log Cabin + Cedar Canoe
# ---------------------------------------------------------------------------
def build_log_cabin_and_canoe(tex_dir, out_dir):
    clear_scene()
    obj = new_mesh_obj("LogCabin")
    m_log = make_mat("CabinTimber", tex_dir, "timber", (0.48, 0.30, 0.17), uv_scale=0.9, normal_str=0.80)
    m_roof = make_mat("CabinRoof", tex_dir, "shingle", (0.28, 0.18, 0.14), uv_scale=1.0, normal_str=0.85)
    m_stone = make_mat("CabinStone", tex_dir, "granite_ashlar", (0.42, 0.43, 0.45), uv_scale=0.9, normal_str=0.85)
    m_win = make_mat("CabinWindowGlow", tex_dir, "glass", (0.90, 0.52, 0.16), uv_scale=1.0, normal_str=0.15,
                     emissive_rgb=(1.0, 0.56, 0.18), emissive_str=1.65, roughness_override=0.16)
    m_trim = make_mat("CabinTrim", tex_dir, "timber", (0.20, 0.34, 0.20), uv_scale=1.0, normal_str=0.55)
    for m in (m_log, m_roof, m_stone, m_win, m_trim):
        obj.data.materials.append(m)

    bm = bmesh.new()
    # Stone foundation plinth + Porch deck
    add_box(bm, (0, 0, 0.28), (6.4, 5.4, 0.56), mat_idx=2)
    add_box(bm, (0, -3.2, 0.24), (6.4, 1.4, 0.48), mat_idx=0)
    # Main cabin log box (stacked logs silhouette)
    add_box(bm, (0, 0, 1.95), (5.8, 4.8, 2.8), mat_idx=0)
    # Corner log ends jutting out
    for cx in (-2.95, 2.95):
        for cy in (-2.45, 2.45):
            for lz in (0.9, 1.5, 2.1, 2.7, 3.2):
                add_cyl(bm, (cx, cy, lz), 0.16, 0.16, 0.35, segs=8, mat_idx=0, rot_euler=(0, math.radians(90), 0))
    # Stone chimney
    add_box(bm, (-2.1, 1.4, 3.3), (0.95, 0.95, 4.2), mat_idx=2)
    # Pitched Shingle Gable Roof (left & right sloped panels + ridge beam)
    add_box(bm, (-1.65, -0.35, 4.15), (4.15, 6.4, 0.24), mat_idx=1, rot_euler=(0, math.radians(-30), 0))
    add_box(bm, (1.65, -0.35, 4.15), (4.15, 6.4, 0.24), mat_idx=1, rot_euler=(0, math.radians(30), 0))
    add_box(bm, (0, -0.35, 5.05), (0.36, 6.5, 0.32), mat_idx=0)
    # Porch columns
    for px in (-2.8, 2.8):
        add_cyl(bm, (px, -3.6, 1.85), 0.14, 0.14, 2.8, segs=8, mat_idx=0)

    def add_framed_win(cx, cy, cz, span, h, face_dir):
        sx, sy, sz = face_dir
        fw = 0.09
        if abs(sy) > 0:
            add_box(bm, (cx, cy + sy * 0.05, cz), (span, 0.12, h), mat_idx=3)
            add_box(bm, (cx, cy + sy * 0.11, cz), (span + fw * 1.4, 0.07, 0.07), mat_idx=0)
            add_box(bm, (cx, cy + sy * 0.11, cz), (0.07, 0.07, h + fw * 1.4), mat_idx=0)
            add_box(bm, (cx, cy + sy * 0.11, cz + h * 0.5 + fw * 0.4), (span + fw * 2.0, 0.10, fw), mat_idx=0)
            add_box(bm, (cx, cy + sy * 0.11, cz - h * 0.5 - fw * 0.4), (span + fw * 2.0, 0.12, fw * 1.1), mat_idx=0)
            add_box(bm, (cx - span * 0.5 - fw * 0.4, cy + sy * 0.11, cz), (fw, 0.10, h), mat_idx=0)
            add_box(bm, (cx + span * 0.5 + fw * 0.4, cy + sy * 0.11, cz), (fw, 0.10, h), mat_idx=0)
        else:
            add_box(bm, (cx + sx * 0.05, cy, cz), (0.12, span, h), mat_idx=3)
            add_box(bm, (cx + sx * 0.11, cy, cz), (0.07, span + fw * 1.4, 0.07), mat_idx=0)
            add_box(bm, (cx + sx * 0.11, cy, cz), (0.07, 0.07, h + fw * 1.4), mat_idx=0)
            add_box(bm, (cx + sx * 0.11, cy, cz + h * 0.5 + fw * 0.4), (0.10, span + fw * 2.0, fw), mat_idx=0)
            add_box(bm, (cx + sx * 0.11, cy, cz - h * 0.5 - fw * 0.4), (0.12, span + fw * 2.0, fw * 1.1), mat_idx=0)
            add_box(bm, (cx + sx * 0.11, cy - span * 0.5 - fw * 0.4, cz), (0.10, fw, h), mat_idx=0)
            add_box(bm, (cx + sx * 0.11, cy + span * 0.5 + fw * 0.4, cz), (0.10, fw, h), mat_idx=0)

    # Framed glowing amber windows on ALL 4 exterior walls
    add_framed_win(-1.55, -2.40, 1.95, 1.12, 1.02, (0, -1, 0))
    add_framed_win(1.55, -2.40, 1.95, 1.12, 1.02, (0, -1, 0))
    add_framed_win(0.0, 2.40, 1.95, 1.32, 1.02, (0, 1, 0))
    add_framed_win(2.90, 0.0, 1.95, 1.24, 1.02, (1, 0, 0))
    add_framed_win(-2.90, -0.3, 1.95, 1.16, 1.02, (-1, 0, 0))
    # Forest green front door with timber jamb
    add_box(bm, (0.0, -2.43, 1.50), (0.95, 0.14, 1.95), mat_idx=4)
    add_box(bm, (-0.52, -2.45, 1.50), (0.10, 0.16, 2.02), mat_idx=0)
    add_box(bm, (0.52, -2.45, 1.50), (0.10, 0.16, 2.02), mat_idx=0)
    add_box(bm, (0.0, -2.45, 2.52), (1.14, 0.16, 0.10), mat_idx=0)

    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, "log_cabin.glb"), tex_scale=1.3, bake_ao=True, bevel_w=0.015)

    # Cedar Canoe
    clear_scene()
    cobj = new_mesh_obj("WoodCanoe")
    m_hull = make_mat("CanoeHull", tex_dir, "car_paint", (0.76, 0.19, 0.12), uv_scale=1.0, normal_str=0.2, roughness_override=0.24)
    m_seat = make_mat("CanoeSeat", tex_dir, "walnut", (0.68, 0.45, 0.25), uv_scale=1.2, normal_str=0.55)
    cobj.data.materials.append(m_hull)
    cobj.data.materials.append(m_seat)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    for v in bm.verts:
        t = v.co.y  # length axis
        taper = max(0.08, 1.0 - (t * t) * 0.85)
        v.co.x *= 0.48 * taper
        v.co.y *= 1.85
        v.co.z = min(0.28, v.co.z * 0.36)
        if v.co.z > 0.14 and abs(v.co.x) < 0.36 * taper:
            v.co.z -= 0.24  # hollow canoe interior
    add_box(bm, (0, -0.55, 0.18), (0.62, 0.22, 0.05), mat_idx=1)
    add_box(bm, (0, 0.55, 0.18), (0.62, 0.22, 0.05), mat_idx=1)
    bm.to_mesh(cobj.data)
    bm.free()
    finish_and_export([cobj], os.path.join(out_dir, "wood_canoe.glb"), tex_scale=0.8, bake_ao=True)


# ---------------------------------------------------------------------------
# 5. Ornate Town Plaza Granite Fountain (replaces blue box monolith!)
# ---------------------------------------------------------------------------
def build_plaza_fountain(tex_dir, out_dir):
    clear_scene()
    obj = new_mesh_obj("PlazaFountain")
    m_stone = make_mat("FountainGranite", tex_dir, "granite_ashlar", (0.72, 0.72, 0.70), uv_scale=0.9, normal_str=0.75)
    m_water = make_mat("FountainWater", tex_dir, "glass", (0.20, 0.66, 0.86), uv_scale=0.8, normal_str=0.25,
                       emissive_rgb=(0.12, 0.52, 0.74), emissive_str=0.9)
    m_bronze = make_mat("FountainBronze", tex_dir, "brass", (0.64, 0.52, 0.34), uv_scale=1.0, normal_str=0.35)
    for m in (m_stone, m_water, m_bronze):
        obj.data.materials.append(m)

    bm = bmesh.new()
    # Stepped circular granite platform + rim walls
    add_cyl(bm, (0, 0, 0.16), 3.6, 3.4, 0.32, segs=16, mat_idx=0)
    add_cyl(bm, (0, 0, 0.52), 2.8, 2.75, 0.55, segs=16, mat_idx=0)
    # Glowing pool water surface
    add_cyl(bm, (0, 0, 0.72), 2.55, 2.55, 0.12, segs=16, mat_idx=1)
    # Pedestal & Lower bowl + Upper bowl + Bronze finial
    add_cyl(bm, (0, 0, 1.35), 0.75, 0.55, 1.30, segs=12, mat_idx=0)
    add_cyl(bm, (0, 0, 2.02), 1.45, 1.55, 0.28, segs=16, mat_idx=0)
    add_cyl(bm, (0, 0, 2.15), 1.35, 1.35, 0.08, segs=16, mat_idx=1)
    add_cyl(bm, (0, 0, 2.68), 0.44, 0.30, 1.05, segs=12, mat_idx=0)
    add_cyl(bm, (0, 0, 3.22), 0.75, 0.80, 0.20, segs=16, mat_idx=2)
    add_cyl(bm, (0, 0, 3.62), 0.22, 0.04, 0.65, segs=10, mat_idx=2)

    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, "plaza_fountain.glb"), tex_scale=1.1, bake_ao=True, bevel_w=0.015)


# ---------------------------------------------------------------------------
# 6. Realistic Sculpted Parked Vehicles (Sedan, SUV, Pickup)
# ---------------------------------------------------------------------------
def build_vehicle(name, body_rgb, is_suv, is_truck, tex_dir, out_dir):
    clear_scene()
    obj = new_mesh_obj(name)
    m_paint = make_mat("CarPaint", tex_dir, "car_paint", body_rgb, uv_scale=1.0, normal_str=0.15)
    m_glass = make_mat("CarGlass", tex_dir, "glass", (0.12, 0.17, 0.22), uv_scale=1.0, normal_str=0.05)
    m_tire = make_mat("CarTire", tex_dir, "rubber_tire", (0.28, 0.28, 0.30), uv_scale=1.2, normal_str=0.75)
    m_rim = make_mat("CarChrome", tex_dir, "chrome", (0.82, 0.84, 0.86), uv_scale=1.0, normal_str=0.25)
    m_head = make_mat("Headlight", tex_dir, "glass", (1.0, 0.96, 0.82), uv_scale=1.0, normal_str=0.05,
                      emissive_rgb=(1.0, 0.94, 0.78), emissive_str=2.4)
    m_tail = make_mat("Taillight", tex_dir, "glass", (0.9, 0.12, 0.10), uv_scale=1.0, normal_str=0.05,
                      emissive_rgb=(0.95, 0.15, 0.12), emissive_str=1.9)
    for m in (m_paint, m_glass, m_tire, m_rim, m_head, m_tail):
        obj.data.materials.append(m)

    bm = bmesh.new()
    length = 4.65 if is_truck else (4.45 if is_suv else 4.25)
    width = 1.92 if (is_suv or is_truck) else 1.82
    clearance = 0.34 if (is_suv or is_truck) else 0.24
    lower_h = 0.78 if (is_suv or is_truck) else 0.66

    # Lower Chassis + Front & Rear Bumpers + Grille
    add_box(bm, (0, 0, clearance + lower_h * 0.5), (width, length, lower_h), mat_idx=0)
    add_box(bm, (0, length * 0.5 + 0.06, clearance + 0.18), (width * 0.98, 0.18, 0.24), mat_idx=3)
    add_box(bm, (0, -length * 0.5 - 0.06, clearance + 0.18), (width * 0.98, 0.18, 0.24), mat_idx=3)
    add_box(bm, (0, length * 0.5 + 0.02, clearance + lower_h * 0.52), (width * 0.52, 0.08, 0.28), mat_idx=2)

    # Cabin upper greenhouse
    if is_truck:
        cab_y, cab_len, cab_h = 0.35, 1.85, 0.72
        add_box(bm, (0, cab_y, clearance + lower_h + cab_h * 0.45), (width * 0.86, cab_len, cab_h), mat_idx=0)
        add_box(bm, (0, cab_y, clearance + lower_h + cab_h * 0.45), (width * 0.88, cab_len * 0.84, cab_h * 0.74), mat_idx=1)
        # Pickup open bed liner
        add_box(bm, (0, -1.25, clearance + lower_h - 0.04), (width * 0.82, 1.75, 0.18), mat_idx=2)
    elif is_suv:
        add_box(bm, (0, -0.35, clearance + lower_h + 0.34), (width * 0.86, 2.75, 0.68), mat_idx=0)
        add_box(bm, (0, -0.35, clearance + lower_h + 0.34), (width * 0.88, 2.38, 0.52), mat_idx=1)
    else:
        add_box(bm, (0, -0.18, clearance + lower_h + 0.29), (width * 0.84, 2.15, 0.58), mat_idx=0)
        add_box(bm, (0, -0.18, clearance + lower_h + 0.29), (width * 0.86, 1.86, 0.44), mat_idx=1)

    # 4 Wheels (Rubber Tires + Chrome Rims)
    wheel_r = 0.38 if (is_suv or is_truck) else 0.33
    wheel_w = 0.24
    for wx in (-width * 0.48, width * 0.48):
        for wy in (length * 0.31, -length * 0.31):
            add_cyl(bm, (wx, wy, wheel_r), wheel_r, wheel_r, wheel_w, segs=16, mat_idx=2, rot_euler=(0, math.radians(90), 0))
            add_cyl(bm, (wx, wy, wheel_r), wheel_r * 0.58, wheel_r * 0.58, wheel_w + 0.02, segs=12, mat_idx=3, rot_euler=(0, math.radians(90), 0))

    # Glowing Headlights & Taillights
    for lx in (-width * 0.34, width * 0.34):
        add_box(bm, (lx, length * 0.5 + 0.02, clearance + lower_h * 0.62), (0.34, 0.08, 0.18), mat_idx=4)
        add_box(bm, (lx, -length * 0.5 - 0.02, clearance + lower_h * 0.62), (0.34, 0.08, 0.18), mat_idx=5)

    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, f"{name}.glb"), tex_scale=1.2, bake_ao=True, bevel_w=0.03)


# ---------------------------------------------------------------------------
# 7. Tactile Outpost & Town Props (Sandbags, Watchtower, Explosive Barrel, Bench, Barrier)
# ---------------------------------------------------------------------------
def build_outpost_and_street_props(tex_dir, out_dir):
    # Sandbag Bunker Crescent Wall
    clear_scene()
    obj = new_mesh_obj("SandbagBunker")
    m_bag = make_mat("SandbagMat", tex_dir, "sandbag_burlap", (0.72, 0.64, 0.50), uv_scale=1.2, normal_str=0.85)
    obj.data.materials.append(m_bag)
    bm = bmesh.new()
    for row in range(3):
        z = 0.16 + row * 0.28
        n_bags = 5 - row % 2
        for i in range(n_bags):
            x = (i - (n_bags - 1) * 0.5) * 0.68
            y = abs(x) * 0.18
            ret = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
            for v in ret["verts"]:
                v.co.x = v.co.x * 0.36 + x
                v.co.y = v.co.y * 0.24 + y
                v.co.z = v.co.z * 0.15 + z
    bm.to_mesh(obj.data)
    bm.free()
    finish_and_export([obj], os.path.join(out_dir, "sandbag_bunker.glb"), tex_scale=0.6, bake_ao=True)

    # Timber & Steel Watchtower
    clear_scene()
    wobj = new_mesh_obj("Watchtower")
    m_timb = make_mat("TowerTimber", tex_dir, "timber", (0.50, 0.34, 0.21), uv_scale=1.0, normal_str=0.75)
    m_roof = make_mat("TowerRoof", tex_dir, "shingle", (0.28, 0.26, 0.24), uv_scale=1.0, normal_str=0.80)
    wobj.data.materials.append(m_timb)
    wobj.data.materials.append(m_roof)
    bm = bmesh.new()
    for px in (-1.2, 1.2):
        for py in (-1.2, 1.2):
            add_box(bm, (px, py, 3.0), (0.24, 0.24, 6.0), mat_idx=0)
    add_box(bm, (0, 0, 3.2), (2.9, 2.9, 0.22), mat_idx=0)
    add_box(bm, (0, -1.35, 3.85), (2.9, 0.16, 1.05), mat_idx=0)
    add_box(bm, (0, 1.35, 3.85), (2.9, 0.16, 1.05), mat_idx=0)
    add_box(bm, (-1.35, 0, 3.85), (0.16, 2.9, 1.05), mat_idx=0)
    add_box(bm, (1.35, 0, 3.85), (0.16, 2.9, 1.05), mat_idx=0)
    add_box(bm, (0, 0, 6.05), (3.4, 3.4, 0.22), mat_idx=1)
    bm.to_mesh(wobj.data)
    bm.free()
    finish_and_export([wobj], os.path.join(out_dir, "watchtower.glb"), tex_scale=1.2, bake_ao=True, bevel_w=0.015)

    # Explosive Fuel Barrel (ribbed painted steel cylinder + yellow hazard ring)
    clear_scene()
    fobj = new_mesh_obj("FuelBarrel")
    m_red = make_mat("BarrelRed", tex_dir, "gunmetal", (0.78, 0.14, 0.10), uv_scale=1.2, normal_str=0.45, roughness_override=0.42)
    m_yel = make_mat("BarrelHazard", tex_dir, "polymer", (0.94, 0.72, 0.12), uv_scale=1.2, normal_str=0.4,
                     emissive_rgb=(0.85, 0.45, 0.08), emissive_str=0.45)
    fobj.data.materials.append(m_red)
    fobj.data.materials.append(m_yel)
    bm = bmesh.new()
    add_cyl(bm, (0, 0, 0.58), 0.36, 0.36, 1.16, segs=16, mat_idx=0)
    add_cyl(bm, (0, 0, 0.26), 0.385, 0.385, 0.07, segs=16, mat_idx=0)
    add_cyl(bm, (0, 0, 0.90), 0.385, 0.385, 0.07, segs=16, mat_idx=0)
    add_cyl(bm, (0, 0, 0.58), 0.37, 0.37, 0.16, segs=16, mat_idx=1)
    bm.to_mesh(fobj.data)
    bm.free()
    finish_and_export([fobj], os.path.join(out_dir, "fuel_barrel.glb"), tex_scale=0.8, bake_ao=True)

    # Park Bench + Concrete Barrier
    clear_scene()
    bobj = new_mesh_obj("BenchPark")
    m_wood = make_mat("BenchWood", tex_dir, "walnut", (0.62, 0.40, 0.24), uv_scale=1.0, normal_str=0.6)
    m_iron = make_mat("BenchIron", tex_dir, "blued_steel", (0.16, 0.17, 0.19), uv_scale=1.0, normal_str=0.35)
    bobj.data.materials.append(m_wood)
    bobj.data.materials.append(m_iron)
    bm = bmesh.new()
    for lx in (-0.82, 0.82):
        add_box(bm, (lx, 0.0, 0.44), (0.08, 0.56, 0.88), mat_idx=1)
    for sy in (-0.15, 0.0, 0.15):
        add_box(bm, (0, sy, 0.48), (1.92, 0.11, 0.06), mat_idx=0)
    for bz in (0.68, 0.85):
        add_box(bm, (0, -0.24, bz), (1.92, 0.06, 0.12), mat_idx=0)
    bm.to_mesh(bobj.data)
    bm.free()
    finish_and_export([bobj], os.path.join(out_dir, "bench_park.glb"), tex_scale=0.8, bake_ao=True, bevel_w=0.008)

    clear_scene()
    jobj = new_mesh_obj("ConcreteBarrier")
    m_conc = make_mat("BarrierConc", tex_dir, "concrete", (0.68, 0.67, 0.64), uv_scale=1.0, normal_str=0.80)
    jobj.data.materials.append(m_conc)
    bm = bmesh.new()
    add_box(bm, (0, 0, 0.18), (2.4, 0.68, 0.36), mat_idx=0)
    add_box(bm, (0, 0, 0.58), (2.36, 0.32, 0.54), mat_idx=0)
    bm.to_mesh(jobj.data)
    bm.free()
    finish_and_export([jobj], os.path.join(out_dir, "concrete_barrier.glb"), tex_scale=1.0, bake_ao=True, bevel_w=0.025)


if __name__ == "__main__":
    argv = sys.argv
    idx = argv.index("--") + 1
    tex_dir, out_dir = argv[idx], argv[idx + 1]
    only = set(argv[idx + 2].split(",")) if len(argv) > idx + 2 else None
    if not only or "fps_arms" in only:
        build_fps_arms(tex_dir, out_dir)
    if not only or "pine_tall" in only:
        build_pine_tree("pine_tall", 8.4, 2.35, 7, 101, tex_dir, out_dir)
    if not only or "pine_med" in only:
        build_pine_tree("pine_med", 5.8, 1.80, 6, 202, tex_dir, out_dir)
    if not only or "cliff_boulder" in only:
        build_cliff_and_boulder(tex_dir, out_dir)
    if not only or "log_cabin" in only:
        build_log_cabin_and_canoe(tex_dir, out_dir)
    if not only or "plaza_fountain" in only:
        build_plaza_fountain(tex_dir, out_dir)
    if not only or "vehicles" in only:
        build_vehicle("car_sedan", (0.64, 0.16, 0.14), False, False, tex_dir, out_dir)
        build_vehicle("car_suv", (0.14, 0.25, 0.42), True, False, tex_dir, out_dir)
        build_vehicle("truck_pickup", (0.24, 0.30, 0.22), False, True, tex_dir, out_dir)
    if not only or "props" in only:
        build_outpost_and_street_props(tex_dir, out_dir)
