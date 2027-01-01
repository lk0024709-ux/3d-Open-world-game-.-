import bpy
import os
import sys
from mathutils import Vector, Matrix

# Usage:
# blender --background --python retarget_mixamo.py -- <hero_glb> <fbx_dir> <out_glb> [preview_sheet_png]

BONE_MAP = {
    "Hips": "mixamorig:Hips",
    "Abdomen": "mixamorig:Spine",
    "Torso": "mixamorig:Spine2",
    "Neck": "mixamorig:Neck",
    "Head": "mixamorig:Head",
    "Shoulder.L": "mixamorig:LeftShoulder",
    "UpperArm.L": "mixamorig:LeftArm",
    "LowerArm.L": "mixamorig:LeftForeArm",
    "Palm.L": "mixamorig:LeftHand",
    "Shoulder.R": "mixamorig:RightShoulder",
    "UpperArm.R": "mixamorig:RightArm",
    "LowerArm.R": "mixamorig:RightForeArm",
    "Palm.R": "mixamorig:RightHand",
    "UpperLeg.L": "mixamorig:LeftUpLeg",
    "LowerLeg.L": "mixamorig:LeftLeg",
    "Foot.L": "mixamorig:LeftFoot",
    "UpperLeg.R": "mixamorig:RightUpLeg",
    "LowerLeg.R": "mixamorig:RightLeg",
    "Foot.R": "mixamorig:RightFoot",
}

CLIPS = [
    ("Idle", "idle.fbx"),
    ("IdleAim", "idle aiming.fbx"),
    ("RifleIdle", "rifle aiming idle.fbx"),
    ("Walk", "walk forward.fbx"),
    ("WalkBack", "walk backward.fbx"),
    ("StrafeLeft", "strafe left.fbx"),
    ("StrafeRight", "strafe right.fbx"),
    ("Run", "run forward.fbx"),
    ("Sprint", "sprint forward.fbx"),
    ("RifleRun", "rifle run.fbx"),
    ("CrouchIdle", "idle crouching aiming.fbx"),
    ("CrouchWalk", "Crouch Walking.fbx"),
    ("Jump", "rifle jump.fbx"),
    ("Fire", "firing rifle.fbx"),
    ("Reload", "reloading.fbx"),
    ("Hit", "hit reaction.fbx"),
    ("Death", "death from the front.fbx"),
]

# Topological parent-first order for HumanArmature:
# Note: Body is parent of Hips, UpperLeg.L, AND UpperLeg.R!
# Foot.L & Foot.R are parented to Bone (root), NOT LowerLeg.L/R,
# so we MUST keyframe Body.location for pelvis height and Foot.L/R.location = LowerLeg.tail!
BONE_ORDER = [
    "Hips", "Abdomen", "Torso", "Neck", "Head",
    "Shoulder.L", "UpperArm.L", "LowerArm.L", "Palm.L",
    "Shoulder.R", "UpperArm.R", "LowerArm.R", "Palm.R",
    "UpperLeg.L", "LowerLeg.L", "Foot.L",
    "UpperLeg.R", "LowerLeg.R", "Foot.R",
]


def get_rest_world_rot(arm, bone_name):
    b = arm.data.bones[bone_name]
    return (arm.matrix_world.to_3x3() @ b.matrix_local.to_3x3()).normalized()


def set_bone_world_pose(arm, bone_name, target_wrot, target_wpos=None):
    pb = arm.pose.bones[bone_name]
    arm_m3 = arm.matrix_world.to_3x3()
    m = (arm_m3.inverted() @ target_wrot).to_4x4()
    if target_wpos is not None:
        m.translation = arm.matrix_world.inverted() @ target_wpos
    else:
        m.translation = pb.matrix.translation.copy()
    pb.matrix = m
    pb.rotation_mode = "QUATERNION"


def main():
    argv = sys.argv
    idx = argv.index("--") + 1
    hero_glb, fbx_dir, out_glb = argv[idx], argv[idx + 1], argv[idx + 2]
    preview_png = argv[idx + 3] if len(argv) > idx + 3 else None

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=hero_glb)
    dst_arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    hero_mesh = next((o for o in bpy.data.objects if o.type == "MESH"), None)

    if dst_arm.animation_data:
        dst_arm.animation_data.action = None
    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act, do_unlink=True)

    bpy.context.view_layer.update()
    dst_rest_rot = {bn: get_rest_world_rot(dst_arm, bn) for bn in BONE_ORDER if bn in dst_arm.data.bones}
    dst_body_rest_rot = get_rest_world_rot(dst_arm, "Body")
    dst_body_rest_wpos = (dst_arm.matrix_world @ dst_arm.data.bones["Body"].head_local).copy()
    dst_hips_rest_wpos = (dst_arm.matrix_world @ dst_arm.data.bones["Hips"].head_local).copy()
    dst_foot_l_rest_wpos = (dst_arm.matrix_world @ dst_arm.data.bones["Foot.L"].head_local).copy()
    dst_leg_h = max(0.5, dst_hips_rest_wpos.z - dst_foot_l_rest_wpos.z)
    floor_z = dst_foot_l_rest_wpos.z

    # Exact rest ankle offset inside armature space: LowerLeg tail vs Foot head (verify almost zero!)
    ll_tail = dst_arm.data.bones["LowerLeg.L"].tail_local
    fl_head = dst_arm.data.bones["Foot.L"].head_local
    ankle_gap_l = (dst_arm.matrix_world @ ll_tail - dst_arm.matrix_world @ fl_head).length
    print(f"Rest leg_h={dst_leg_h:.3f}, floor_z={floor_z:.3f}, ankle_gap_L={ankle_gap_l:.4f}")

    scene = bpy.context.scene
    scene.render.fps = 30
    baked_actions = []

    for clip_name, fbx_name in CLIPS:
        fbx_path = os.path.join(fbx_dir, fbx_name)
        if not os.path.exists(fbx_path):
            print(f"SKIP missing {fbx_path}")
            continue

        before_objs = set(bpy.data.objects)
        before_acts = set(bpy.data.actions)
        bpy.ops.import_scene.fbx(filepath=fbx_path)
        new_objs = [o for o in bpy.data.objects if o not in before_objs]
        src_arm = next((o for o in new_objs if o.type == "ARMATURE"), None)
        if not src_arm or not src_arm.animation_data or not src_arm.animation_data.action:
            for o in new_objs:
                bpy.data.objects.remove(o, do_unlink=True)
            continue

        src_act = src_arm.animation_data.action
        f_start = int(round(src_act.frame_range[0]))
        f_end = int(round(src_act.frame_range[1]))
        bpy.context.view_layer.update()

        src_rest_rot = {s_bn: get_rest_world_rot(src_arm, s_bn) for s_bn in BONE_MAP.values() if s_bn in src_arm.data.bones}
        src_hips_rest_wpos = (src_arm.matrix_world @ src_arm.data.bones["mixamorig:Hips"].head_local).copy()
        src_foot_l_rest_z = (src_arm.matrix_world @ src_arm.data.bones["mixamorig:LeftFoot"].head_local).z
        src_leg_h = max(0.1, src_hips_rest_wpos.z - src_foot_l_rest_z)
        h_scale = dst_leg_h / src_leg_h

        # Measure clip's minimum foot Z on frame 1..end so grounded stance never sinks or floats
        step = 2 if (f_end - f_start) > 36 else 1
        frames = list(range(f_start, f_end + 1, step))
        if frames[-1] != f_end:
            frames.append(f_end)

        min_src_foot_z = 1e9
        if clip_name not in ("Jump", "Death"):
            for sf in frames:
                scene.frame_set(sf)
                bpy.context.view_layer.update()
                flz = (src_arm.matrix_world @ src_arm.pose.bones["mixamorig:LeftFoot"].head).z
                frz = (src_arm.matrix_world @ src_arm.pose.bones["mixamorig:RightFoot"].head).z
                min_src_foot_z = min(min_src_foot_z, flz, frz)
        else:
            min_src_foot_z = src_foot_l_rest_z

        new_act = bpy.data.actions.new(name=clip_name)
        if not dst_arm.animation_data:
            dst_arm.animation_data_create()
        dst_arm.animation_data.action = new_act

        # Reset pose bones to rest before baking this clip
        for pb in dst_arm.pose.bones:
            pb.matrix_basis.identity()
        bpy.context.view_layer.update()

        dst_arm_inv3 = dst_arm.matrix_world.to_3x3().inverted()
        dst_arm_inv = dst_arm.matrix_world.inverted()
        bones_data = dst_arm.data.bones

        def apply_arm_pose(bn_name, target_wrot, target_wpos, arm_mats):
            b = bones_data[bn_name]
            pb = dst_arm.pose.bones[bn_name]
            p_name = b.parent.name if b.parent else None
            p_arm = arm_mats.get(p_name) if p_name else None
            if p_arm is None:
                p_arm = dst_arm.pose.bones[p_name].matrix.copy() if p_name else Matrix.Identity(4)
            # Desired matrix in armature space
            m_arm = (dst_arm_inv3 @ target_wrot).to_4x4()
            rest_arm = b.matrix_local
            if target_wpos is not None:
                m_arm.translation = dst_arm_inv @ target_wpos
            else:
                if b.parent:
                    rel_t = b.parent.matrix_local.inverted() @ rest_arm.translation
                    m_arm.translation = p_arm @ rel_t
                else:
                    m_arm.translation = rest_arm.translation.copy()
            # Convert armature-space pose to Blender pose-bone matrix_basis
            if b.parent:
                rest_rel = b.parent.matrix_local.inverted() @ rest_arm
                basis = rest_rel.inverted() @ (p_arm.inverted() @ m_arm)
            else:
                basis = rest_arm.inverted() @ m_arm
            pb.rotation_mode = "QUATERNION"
            loc, rot, _ = basis.decompose()
            pb.location = loc
            pb.rotation_quaternion = rot
            arm_mats[bn_name] = m_arm
            return pb, m_arm

        for src_f in frames:
            scene.frame_set(src_f)
            bpy.context.view_layer.update()
            out_f = (src_f - f_start) + 1
            arm_mats = {"Bone": dst_arm.data.bones["Bone"].matrix_local.copy()}

            # 1. Move Body (parent of BOTH Hips and UpperLeg.L/R!) so pelvis + legs stay 100% attached!
            src_hips_pb = src_arm.pose.bones["mixamorig:Hips"]
            src_hips_wpos = src_arm.matrix_world @ src_hips_pb.head
            dz = (src_hips_wpos.z - src_hips_rest_wpos.z) * h_scale
            z_bias = (src_foot_l_rest_z - min_src_foot_z) * h_scale if clip_name not in ("Jump", "Death") else 0.0
            body_wpos = Vector((
                dst_body_rest_wpos.x,
                dst_body_rest_wpos.y,
                dst_body_rest_wpos.z + dz + z_bias,
            ))
            body_pb, _ = apply_arm_pose("Body", dst_body_rest_rot, body_wpos, arm_mats)
            body_pb.keyframe_insert(data_path="location", frame=out_f)

            # 2. Retarget world-space rotation deltas in topological parent-first order
            for bn in BONE_ORDER:
                s_bn = BONE_MAP.get(bn)
                if not s_bn or bn not in dst_arm.pose.bones or s_bn not in src_arm.pose.bones:
                    continue
                src_pb = src_arm.pose.bones[s_bn]
                src_pose_wrot = (src_arm.matrix_world.to_3x3() @ src_pb.matrix.to_3x3()).normalized()
                delta_w = src_pose_wrot @ src_rest_rot[s_bn].inverted()
                target_wrot = (delta_w @ dst_rest_rot[bn]).normalized()

                if bn == "Foot.L":
                    ll = bones_data["LowerLeg.L"]
                    ll_tail_arm = arm_mats["LowerLeg.L"] @ Vector((0.0, ll.length, 0.0))
                    ankle_wpos = dst_arm.matrix_world @ ll_tail_arm
                    dst_pb, _ = apply_arm_pose(bn, target_wrot, ankle_wpos, arm_mats)
                    dst_pb.keyframe_insert(data_path="location", frame=out_f)
                    dst_pb.keyframe_insert(data_path="rotation_quaternion", frame=out_f)
                elif bn == "Foot.R":
                    lr = bones_data["LowerLeg.R"]
                    lr_tail_arm = arm_mats["LowerLeg.R"] @ Vector((0.0, lr.length, 0.0))
                    ankle_wpos = dst_arm.matrix_world @ lr_tail_arm
                    dst_pb, _ = apply_arm_pose(bn, target_wrot, ankle_wpos, arm_mats)
                    dst_pb.keyframe_insert(data_path="location", frame=out_f)
                    dst_pb.keyframe_insert(data_path="rotation_quaternion", frame=out_f)
                else:
                    dst_pb, _ = apply_arm_pose(bn, target_wrot, None, arm_mats)
                    dst_pb.keyframe_insert(data_path="rotation_quaternion", frame=out_f)

        new_act.use_fake_user = True
        baked_actions.append(new_act)
        print(f"BAKED {clip_name}: frames={len(frames)} (1..{frames[-1]-f_start+1})", flush=True)

        for o in new_objs:
            bpy.data.objects.remove(o, do_unlink=True)
        for a in list(bpy.data.actions):
            if a not in before_acts and a != new_act and a not in baked_actions:
                bpy.data.actions.remove(a, do_unlink=True)

    # Render multi-clip verification frames on Hero mesh before replacing with RigDummy
    if preview_png and baked_actions:
        preview_dir = os.path.dirname(preview_png)
        scene.render.engine = "BLENDER_WORKBENCH"
        scene.display.shading.light = "STUDIO"
        scene.display.shading.color_type = "TEXTURE"
        scene.display.shading.background_type = "VIEWPORT"
        scene.display.shading.background_color = (0.28, 0.34, 0.42)
        cam_data = bpy.data.cameras.new("Cam")
        cam = bpy.data.objects.new("Cam", cam_data)
        scene.collection.objects.link(cam)
        scene.camera = cam
        cam.location = (5.6, -5.2, 2.7)
        cam.rotation_euler = (Vector((0.0, 0.0, 2.1)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x = 320
        scene.render.resolution_y = 320
        for cname in ["Idle", "Walk", "Run", "RifleRun", "CrouchWalk", "Death"]:
            act = next((a for a in baked_actions if a.name == cname), None)
            if not act:
                continue
            dst_arm.animation_data.action = act
            mid_f = int(round((act.frame_range[0] + act.frame_range[1]) * (0.85 if cname == "Death" else 0.35)))
            scene.frame_set(mid_f)
            bpy.context.view_layer.update()
            scene.render.filepath = os.path.join(preview_dir, f"anim_fixed_{cname}.png")
            bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam, do_unlink=True)

    # Replace heavy Hero mesh with a tiny 1-triangle RigDummy skinned to Hips
    if hero_mesh:
        bpy.data.objects.remove(hero_mesh, do_unlink=True)
    dummy_mesh = bpy.data.meshes.new("RigDummy")
    dummy_mesh.from_pydata([(0, 0, 0), (0.01, 0, 0), (0, 0.01, 0)], [], [(0, 1, 2)])
    dummy_obj = bpy.data.objects.new("RigDummy", dummy_mesh)
    bpy.context.collection.objects.link(dummy_obj)
    vg = dummy_obj.vertex_groups.new(name="Hips")
    vg.add([0, 1, 2], 1.0, "REPLACE")
    dummy_obj.parent = dst_arm
    am = dummy_obj.modifiers.new(name="Armature", type="ARMATURE")
    am.object = dst_arm

    for act in baked_actions:
        tr = dst_arm.animation_data.nla_tracks.new()
        tr.name = act.name
        st = tr.strips.new(act.name, 1, act)
        st.mute = False
    dst_arm.animation_data.action = None

    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format="GLB",
        export_yup=True,
        export_animations=True,
        export_nla_strips=True,
        export_nla_strips_merged_animation_name="",
        export_skins=True,
        export_materials="NONE",
    )
    print(f"EXPORTED {out_glb} ({os.path.getsize(out_glb)//1024}KB) with {len(baked_actions)} clips")


if __name__ == "__main__":
    main()
