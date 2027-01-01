import bpy
import os
import sys
from mathutils import Vector, Matrix

# Usage:
# blender --background --python retarget_mixamo.py -- <hero_glb> <fbx_dir> <out_glb> [preview_png]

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

# Topological parent-first order for HumanArmature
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


def main():
    argv = sys.argv
    idx = argv.index("--") + 1
    hero_glb, fbx_dir, out_glb = argv[idx], argv[idx + 1], argv[idx + 2]
    preview_png = argv[idx + 3] if len(argv) > idx + 3 else None

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=hero_glb)
    dst_arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    hero_mesh = next((o for o in bpy.data.objects if o.type == "MESH"), None)

    # Clear existing Man_* actions so output only contains clean Mixamo actions
    if dst_arm.animation_data:
        dst_arm.animation_data.action = None
    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act, do_unlink=True)

    bpy.context.view_layer.update()
    dst_rest_rot = {bn: get_rest_world_rot(dst_arm, bn) for bn in BONE_ORDER if bn in dst_arm.data.bones}
    dst_hips_rest_pos = (dst_arm.matrix_world @ dst_arm.data.bones["Hips"].head_local).copy()

    # Check dst_arm scale/height from Hips to Foot
    dst_leg_h = max(0.5, dst_hips_rest_pos.z - (dst_arm.matrix_world @ dst_arm.data.bones["Foot.L"].head_local).z)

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
        src_hips_rest_pos = (src_arm.matrix_world @ src_arm.data.bones["mixamorig:Hips"].head_local).copy()
        src_leg_h = max(0.1, src_hips_rest_pos.z - (src_arm.matrix_world @ src_arm.data.bones["mixamorig:LeftFoot"].head_local).z)
        h_scale = dst_leg_h / src_leg_h

        new_act = bpy.data.actions.new(name=clip_name)
        if not dst_arm.animation_data:
            dst_arm.animation_data_create()
        dst_arm.animation_data.action = new_act

        # Step 2 frames on longer clips (>36 frames) to keep APK tiny while preserving fluid 30fps interpolation
        step = 2 if (f_end - f_start) > 36 else 1
        frames = list(range(f_start, f_end + 1, step))
        if frames[-1] != f_end:
            frames.append(f_end)

        for dst_f_idx, src_f in enumerate(frames):
            scene.frame_set(src_f)
            bpy.context.view_layer.update()
            out_f = (src_f - f_start) + 1

            for bn in BONE_ORDER:
                s_bn = BONE_MAP.get(bn)
                if not s_bn or bn not in dst_arm.pose.bones or s_bn not in src_arm.pose.bones:
                    continue
                src_pb = src_arm.pose.bones[s_bn]
                dst_pb = dst_arm.pose.bones[bn]

                src_pose_wrot = (src_arm.matrix_world.to_3x3() @ src_pb.matrix.to_3x3()).normalized()
                delta_w = src_pose_wrot @ src_rest_rot[s_bn].inverted()
                target_wrot = (delta_w @ dst_rest_rot[bn]).normalized()

                # Convert target world rotation to armature-space matrix for dst_pb
                arm_rot = (dst_arm.matrix_world.to_3x3().inverted() @ target_wrot).to_4x4()
                cur_arm_m = dst_pb.matrix.copy()
                arm_rot.translation = cur_arm_m.translation
                if bn == "Hips":
                    src_hips_w = src_arm.matrix_world @ src_pb.head
                    dz = (src_hips_w.z - src_hips_rest_pos.z) * h_scale
                    arm_rot.translation = Vector((0.0, 0.0, dst_hips_rest_pos.z + dz))
                dst_pb.matrix = arm_rot
                bpy.context.view_layer.update()

                dst_pb.rotation_mode = "QUATERNION"
                dst_pb.keyframe_insert(data_path="rotation_quaternion", frame=out_f)
                if bn == "Hips":
                    dst_pb.keyframe_insert(data_path="location", frame=out_f)

        # Push action to NLA track or keep in actions list; clean up imported FBX
        new_act.use_fake_user = True
        baked_actions.append(new_act)
        print(f"BAKED {clip_name}: frames={len(frames)} (1..{frames[-1]-f_start+1})")

        for o in new_objs:
            bpy.data.objects.remove(o, do_unlink=True)
        for a in list(bpy.data.actions):
            if a not in before_acts and a != new_act and a not in baked_actions:
                bpy.data.actions.remove(a, do_unlink=True)

    # Render preview of RifleIdle if requested
    if preview_png and baked_actions:
        rifle_act = next((a for a in baked_actions if a.name == "RifleIdle"), baked_actions[0])
        dst_arm.animation_data.action = rifle_act
        scene.frame_set(15)
        bpy.context.view_layer.update()
        scene.render.engine = "BLENDER_WORKBENCH"
        scene.display.shading.light = "STUDIO"
        scene.display.shading.color_type = "TEXTURE"
        cam_data = bpy.data.cameras.new("Cam")
        cam = bpy.data.objects.new("Cam", cam_data)
        scene.collection.objects.link(cam)
        scene.camera = cam
        cam.location = (4.2, -5.8, 3.2)
        cam.rotation_euler = (Vector((0.0, 0.0, 2.4)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x = 512
        scene.render.resolution_y = 512
        scene.render.filepath = preview_png
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam, do_unlink=True)

    # Replace heavy Hero mesh with a 1-triangle dummy skinned to Hips so mixamo_humanoid.glb is tiny (~1.2MB)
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

    # Push all baked actions to NLA tracks so glTF exporter exports EVERY clip!
    for idx_a, act in enumerate(baked_actions):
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
