extends CharacterBody3D

const TRACER_SCRIPT := preload("res://scripts/bullet_tracer.gd")
const FX_SCRIPT := preload("res://scripts/impact_fx.gd")
const FPS_ARMS_SCENE_PATH := "res://assets/models/props/fps_arms.glb"
const FPS_ARMS_RIFLE_SCENE_PATH := "res://assets/models/props/fps_arms_rifle.glb"

const WALK_SPEED := 6.4
const SPRINT_SPEED := 10.6
const CROUCH_SPEED := 3.6
const JUMP_VELOCITY := 7.6
const GRAVITY := 22.0

var _head: Node3D
var _cam_fps: Camera3D
var _spring_arm: SpringArm3D
var _cam_tps: Camera3D
var _viewmodel_root: Node3D
var _weapon_pivot: Node3D
var _arms_instance: Node3D
var _arms_pistol_instance: Node3D
var _arms_rifle_instance: Node3D
var _weapon_instance: Node3D
var _weapon_anim: AnimationPlayer
var _muzzle_light: OmniLight3D
var _muzzle_flash_mesh: MeshInstance3D

var _body_visual: Node3D
var _body_anim: AnimationPlayer
var _body_skel: Skeleton3D
var _body_anim_prefix: String = "Man_"
var _current_body_anim: String = ""
var _tps_hand_attach: BoneAttachment3D
var _tps_weapon_pivot: Node3D

var _pitch: float = 0.0
var _fire_timer: float = 0.0
var _is_reloading: bool = false
var _reload_timer: float = 0.0
var _reload_duration: float = 1.2
var _draw_timer: float = 0.0
var _recoil_offset: Vector3 = Vector3.ZERO
var _recoil_rot: Vector3 = Vector3.ZERO
var _tps_recoil_kick: float = 0.0
var _bob_time: float = 0.0
var _footstep_timer: float = 0.0
var _muzzle_flash_timer: float = 0.0
var _crouching: bool = false
var _crouch_blend: float = 0.0
var _aim_blend: float = 0.0
var _sprint_blend: float = 0.0
var _was_in_air: bool = false
var _air_time: float = 0.0
var _look_sway := Vector2.ZERO
var _combat_stance_blend: float = 0.0

var _weapon_base_pos := Vector3(0.16, -0.13, -0.35)
var _weapon_ads_pos := Vector3(0.0, -0.095, -0.26)

# Bone indices cached per character model
var _b_hips: int = -1
var _b_abdomen: int = -1
var _b_torso: int = -1
var _b_neck: int = -1
var _b_head: int = -1
var _b_uarm_r: int = -1
var _b_larm_r: int = -1
var _b_palm_r: int = -1
var _b_uarm_l: int = -1
var _b_larm_l: int = -1
var _b_uleg_l: int = -1
var _b_lleg_l: int = -1
var _b_uleg_r: int = -1
var _b_lleg_r: int = -1

func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1 | 4 | 8 | 16
	GameState.player_node = self

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.40
	cap.height = 1.78
	col.shape = cap
	col.position = Vector3(0, 0.89, 0)
	add_child(col)

	_head = Node3D.new()
	_head.position = Vector3(0, 1.62, 0)
	add_child(_head)

	_cam_fps = Camera3D.new()
	_cam_fps.fov = GameState.base_fov
	_cam_fps.far = 420.0
	_cam_fps.current = true
	_head.add_child(_cam_fps)

	# Over-the-shoulder TPS camera with crisp obstacle pull-in
	_spring_arm = SpringArm3D.new()
	_spring_arm.position = Vector3(0.58, 0.22, 0)
	_spring_arm.spring_length = 2.95
	_spring_arm.collision_mask = 1
	_head.add_child(_spring_arm)

	_cam_tps = Camera3D.new()
	_cam_tps.fov = GameState.base_fov
	_cam_tps.far = 420.0
	_spring_arm.add_child(_cam_tps)

	# First-person viewmodel container (tactical arms + calibrated gun + muzzle flash)
	_viewmodel_root = Node3D.new()
	_viewmodel_root.position = _weapon_base_pos
	_cam_fps.add_child(_viewmodel_root)

	_weapon_pivot = Node3D.new()
	_viewmodel_root.add_child(_weapon_pivot)

	if ResourceLoader.exists(FPS_ARMS_SCENE_PATH):
		var arms_ps := load(FPS_ARMS_SCENE_PATH) as PackedScene
		if arms_ps:
			_arms_pistol_instance = arms_ps.instantiate() as Node3D
			_arms_pistol_instance.position = Vector3.ZERO
			_weapon_pivot.add_child(_arms_pistol_instance)
			GameState.calibrate_realistic_materials(_arms_pistol_instance, false)
			_arms_instance = _arms_pistol_instance

	if ResourceLoader.exists(FPS_ARMS_RIFLE_SCENE_PATH):
		var arms_rps := load(FPS_ARMS_RIFLE_SCENE_PATH) as PackedScene
		if arms_rps:
			_arms_rifle_instance = arms_rps.instantiate() as Node3D
			_arms_rifle_instance.position = Vector3.ZERO
			_arms_rifle_instance.visible = false
			_weapon_pivot.add_child(_arms_rifle_instance)
			GameState.calibrate_realistic_materials(_arms_rifle_instance, false)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color(1.0, 0.78, 0.38)
	_muzzle_light.light_energy = 4.2
	_muzzle_light.omni_range = 8.5
	_muzzle_light.position = Vector3(0, 0.05, -0.58)
	_muzzle_light.visible = false
	_weapon_pivot.add_child(_muzzle_light)

	_muzzle_flash_mesh = _build_muzzle_flash_mesh()
	_muzzle_flash_mesh.position = Vector3(0.0, 0.04, -0.52)
	_muzzle_flash_mesh.visible = false
	_weapon_pivot.add_child(_muzzle_flash_mesh)

	# Third-person character body visual
	_body_visual = Node3D.new()
	_body_visual.scale = Vector3(0.375, 0.375, 0.375)
	_body_visual.rotation_degrees.y = 180.0
	add_child(_body_visual)

	_tps_weapon_pivot = Node3D.new()
	# Calibrated so +X barrel points straight forward (-Z_world) and +Y upright inside Palm.R aiming stance
	_tps_weapon_pivot.position = Vector3(-0.02, 0.08, 0.05)
	_tps_weapon_pivot.rotation_degrees = Vector3(11.0, 17.3, 92.3)
	_tps_weapon_pivot.scale = Vector3(0.46, 0.46, 0.46)

	GameState.weapon_changed.connect(_on_weapon_changed)
	GameState.character_changed.connect(_on_character_changed)
	_load_character_mesh(GameState.get_selected_character_path())
	_load_weapon_viewmodel(GameState.current_weapon_slot)
	_apply_camera_mode()

func _build_muzzle_flash_mesh() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.11
	for rot_z in [0.0, PI * 0.25, PI * 0.5, PI * 0.75]:
		var right := Vector3(cos(rot_z), sin(rot_z), 0.0) * r
		var fwd := Vector3(0, 0, -r * 1.45)
		var back := Vector3(0, 0, r * 0.35)
		st.add_vertex(-right + back)
		st.add_vertex(right + back)
		st.add_vertex(fwd)
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(1.0, 0.85, 0.42, 0.92)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.24)
	mat.emission_energy_multiplier = 4.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _exit_tree() -> void:
	if GameState.player_node == self:
		GameState.player_node = null

func _on_character_changed(model_path: String) -> void:
	_load_character_mesh(model_path)

func _load_character_mesh(model_path: String) -> void:
	if _tps_weapon_pivot.get_parent():
		_tps_weapon_pivot.get_parent().remove_child(_tps_weapon_pivot)
	if is_instance_valid(_tps_hand_attach):
		_tps_hand_attach.queue_free()
		_tps_hand_attach = null
	for c in _body_visual.get_children():
		c.queue_free()
	_body_anim = null
	_body_skel = null
	_current_body_anim = ""
	if ResourceLoader.exists(model_path):
		var ps := load(model_path) as PackedScene
		if ps:
			var inst := ps.instantiate()
			_body_visual.add_child(inst)
			GameState.calibrate_realistic_materials(inst, false)
			_body_anim = _find_anim_player(inst)
			if _body_anim:
				GameState.attach_mixamo_animations(_body_anim)
			_body_skel = _find_skeleton(inst)
			if _body_skel:
				_cache_skeleton_bones(_body_skel)
				_tps_hand_attach = BoneAttachment3D.new()
				_tps_hand_attach.bone_name = "Palm.R"
				_body_skel.add_child(_tps_hand_attach)
				_tps_hand_attach.add_child(_tps_weapon_pivot)
				_body_skel.skeleton_updated.connect(_on_skeleton_updated)
			else:
				_body_visual.add_child(_tps_weapon_pivot)
			_body_anim_prefix = "Female_" if model_path.contains("Female_") else "Man_"
			_play_body_anim("Idle", 1.0)

func _cache_skeleton_bones(sk: Skeleton3D) -> void:
	_b_hips = sk.find_bone("Hips")
	_b_abdomen = sk.find_bone("Abdomen")
	_b_torso = sk.find_bone("Torso")
	_b_neck = sk.find_bone("Neck")
	_b_head = sk.find_bone("Head")
	_b_uarm_r = sk.find_bone("UpperArm.R")
	_b_larm_r = sk.find_bone("LowerArm.R")
	_b_palm_r = sk.find_bone("Palm.R")
	_b_uarm_l = sk.find_bone("UpperArm.L")
	_b_larm_l = sk.find_bone("LowerArm.L")
	_b_uleg_l = sk.find_bone("UpperLeg.L")
	_b_lleg_l = sk.find_bone("LowerLeg.L")
	_b_uleg_r = sk.find_bone("UpperLeg.R")
	_b_lleg_r = sk.find_bone("LowerLeg.R")

func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for c in root.get_children():
		var s := _find_skeleton(c)
		if s:
			return s
	return null

func _on_weapon_changed(slot_index: int) -> void:
	_is_reloading = false
	_reload_timer = 0.0
	_draw_timer = 0.24
	_load_weapon_viewmodel(slot_index)

func _load_weapon_viewmodel(slot_index: int) -> void:
	for c in _weapon_pivot.get_children():
		if c != _arms_pistol_instance and c != _arms_rifle_instance and c != _muzzle_light and c != _muzzle_flash_mesh:
			c.queue_free()
	for c in _tps_weapon_pivot.get_children():
		c.queue_free()
	_weapon_instance = null
	_weapon_anim = null

	var w: Dictionary = GameState.weapons[slot_index]
	var is_long: bool = w.get("arm_style", "rifle") == "rifle"
	if is_instance_valid(_arms_pistol_instance):
		_arms_pistol_instance.visible = not is_long
	if is_instance_valid(_arms_rifle_instance):
		_arms_rifle_instance.visible = is_long
	_arms_instance = _arms_rifle_instance if (is_long and is_instance_valid(_arms_rifle_instance)) else _arms_pistol_instance

	var tps_path: String = w.get("tps_model", "")
	if tps_path != "" and ResourceLoader.exists(tps_path):
		var tps_ps := load(tps_path) as PackedScene
		if tps_ps:
			var tps_gun := tps_ps.instantiate() as Node3D
			_tps_weapon_pivot.add_child(tps_gun)
			GameState.calibrate_realistic_materials(tps_gun, true)

	var path: String = w["fps_model"]
	if not ResourceLoader.exists(path):
		return
	var ps := load(path) as PackedScene
	if not ps:
		return
	_weapon_instance = ps.instantiate() as Node3D
	_weapon_pivot.add_child(_weapon_instance)
	GameState.calibrate_realistic_materials(_weapon_instance, true)
	_weapon_anim = _find_anim_player(_weapon_instance)
	_reset_weapon_rest_pose()

	# Apply calibrated rotation on the wrapper node so glTF root armature quaternions stay intact!
	var rot_deg: Vector3 = w.get("fps_rot", Vector3.ZERO)
	var sc: float = w.get("fps_scale", 0.038)
	var off: Vector3 = w.get("fps_offset", Vector3.ZERO)
	_weapon_instance.rotation_degrees = rot_deg
	_weapon_instance.scale = Vector3(sc, sc, sc)
	_weapon_instance.position = off

	# Update muzzle flash placement for rifles vs sidearms
	_muzzle_flash_mesh.position = Vector3(0.0, 0.045, -0.56 if is_long else -0.26)
	_muzzle_light.position = Vector3(0.0, 0.05, -0.58 if is_long else -0.28)

func _reset_weapon_rest_pose() -> void:
	if not is_instance_valid(_weapon_anim):
		return
	# Seeking Fire frame 0 and pausing hides Revolver's off-frame Quick speedloader & loose Bullets!
	for candidate in ["Fire", "FireWBullet", "FireWOBullet"]:
		if _weapon_anim.has_animation(candidate):
			_weapon_anim.play(candidate)
			_weapon_anim.seek(0.0, true)
			_weapon_anim.pause()
			return

func _find_anim_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for c in root.get_children():
		var f := _find_anim_player(c)
		if f:
			return f
	return null

func _apply_camera_mode() -> void:
	var tps := GameState.is_third_person
	_cam_fps.current = not tps
	_cam_tps.current = tps
	_viewmodel_root.visible = not tps
	_body_visual.visible = tps
	AutoGraphics._apply_tier(AutoGraphics.current_tier)

func trigger_fire() -> void:
	_try_fire()

func trigger_reload() -> void:
	_start_reload()

func trigger_toggle_camera() -> void:
	GameState.is_third_person = not GameState.is_third_person
	_apply_camera_mode()
	GameState.push_notice("Third-Person View" if GameState.is_third_person else "First-Person View", Color(0.82, 0.92, 1.0))

func trigger_interact() -> void:
	_try_interact()

func get_reload_progress() -> float:
	if not _is_reloading or _reload_duration <= 0.01:
		return 0.0
	return clampf(1.0 - (_reload_timer / _reload_duration), 0.0, 1.0)

func _unhandled_input(event: InputEvent) -> void:
	if not GameState.is_game_started or GameState.is_paused or GameState.is_game_over:
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := GameState.mouse_sensitivity
		if Input.is_action_pressed("aim") or GameState.touch_aim_held:
			sens *= 0.6
		rotate_y(-event.relative.x * sens)
		_pitch = clampf(_pitch - event.relative.y * sens, deg_to_rad(-82.0), deg_to_rad(82.0))
		_head.rotation.x = _pitch
		_look_sway += Vector2(-event.relative.x, -event.relative.y) * 0.00075

	elif event is InputEventMouseButton and event.pressed and not GameState.touch_controls_enabled:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			GameState.cycle_weapon(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			GameState.cycle_weapon(1)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_try_fire()

	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: GameState.select_weapon(0)
			KEY_2: GameState.select_weapon(1)
			KEY_3: GameState.select_weapon(2)
			KEY_4: GameState.select_weapon(3)
			KEY_5: GameState.select_weapon(4)
			KEY_6: GameState.select_weapon(5)
			KEY_R: _start_reload()
			KEY_V: trigger_toggle_camera()
			KEY_E: _try_interact()

func _physics_process(delta: float) -> void:
	if not GameState.is_game_started or GameState.is_paused or GameState.is_game_over:
		return

	if GameState.touch_look_delta.length_squared() > 0.0:
		var t_sens := GameState.mouse_sensitivity * 1.35
		if GameState.touch_aim_held:
			t_sens *= 0.55
		rotate_y(-GameState.touch_look_delta.x * t_sens)
		_pitch = clampf(_pitch - GameState.touch_look_delta.y * t_sens, deg_to_rad(-82.0), deg_to_rad(82.0))
		_head.rotation.x = _pitch
		_look_sway += Vector2(-GameState.touch_look_delta.x, -GameState.touch_look_delta.y) * 0.00055
		GameState.touch_look_delta = Vector2.ZERO

	_fire_timer = maxf(0.0, _fire_timer - delta)
	_draw_timer = maxf(0.0, _draw_timer - delta)
	_tps_recoil_kick = lerpf(_tps_recoil_kick, 0.0, delta * 14.0)

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0:
			_muzzle_light.visible = false
			_muzzle_flash_mesh.visible = false

	if _is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_finish_reload()

	var w := GameState.get_current_weapon()
	var desktop_auto := Input.is_action_pressed("fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not GameState.touch_controls_enabled
	var firing_now := desktop_auto or GameState.touch_fire_held
	if w["auto"] and firing_now:
		_try_fire()

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
		_was_in_air = true
		_air_time += delta
		GameState.touch_jump_queued = false
	else:
		if _was_in_air:
			AudioSynth.play_sfx("footstep", -12.0)
			_was_in_air = false
		_air_time = 0.0
		if Input.is_action_just_pressed("jump") or GameState.touch_jump_queued:
			velocity.y = JUMP_VELOCITY
			_air_time = 0.20
			GameState.touch_jump_queued = false

	_crouching = Input.is_action_pressed("crouch") or GameState.touch_crouch
	_crouch_blend = lerpf(_crouch_blend, 1.0 if _crouching else 0.0, delta * 12.0)
	var target_head_y := lerpf(1.62, 1.12, _crouch_blend)
	_head.position.y = target_head_y

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	if GameState.touch_move_vec.length_squared() > 0.01:
		input_dir = GameState.touch_move_vec
	var move_dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	var is_ads := Input.is_action_pressed("aim") or GameState.touch_aim_held
	var is_sprinting := (Input.is_action_pressed("sprint") or GameState.touch_sprint) and move_dir.length() > 0.1 and not _crouching and GameState.stamina > 3.0 and not is_ads
	if is_sprinting:
		GameState.stamina = maxf(0.0, GameState.stamina - 22.0 * delta)
	else:
		GameState.stamina = minf(GameState.max_stamina, GameState.stamina + 16.0 * delta)
	GameState.emit_signal("stamina_changed", GameState.stamina, GameState.max_stamina)

	var speed := WALK_SPEED
	if _crouching:
		speed = CROUCH_SPEED
	elif is_sprinting:
		speed = SPRINT_SPEED

	if move_dir.length() > 0.05:
		velocity.x = lerpf(velocity.x, move_dir.x * speed, delta * 14.0)
		velocity.z = lerpf(velocity.z, move_dir.z * speed, delta * 14.0)
	else:
		velocity.x = lerpf(velocity.x, 0.0, delta * 14.0)
		velocity.z = lerpf(velocity.z, 0.0, delta * 14.0)

	move_and_slide()
	position.x = clampf(position.x, -198.0, 198.0)
	position.z = clampf(position.z, -198.0, 198.0)

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz_speed > 1.0:
		_bob_time += delta * horiz_speed * 1.48
		_footstep_timer -= delta
		if _footstep_timer <= 0.0:
			AudioSynth.play_sfx("footstep", -18.0, 0.14)
			_footstep_timer = 0.34 if is_sprinting else 0.48
	else:
		_bob_time += delta * 1.6

	# Blends & Viewmodel procedural locomotion
	var aiming := is_ads and not _is_reloading
	_aim_blend = lerpf(_aim_blend, 1.0 if aiming else 0.0, delta * 13.0)
	_sprint_blend = lerpf(_sprint_blend, 1.0 if (is_sprinting and not aiming) else 0.0, delta * 10.0)
	_combat_stance_blend = lerpf(_combat_stance_blend, 1.0 if (aiming or firing_now or _tps_recoil_kick > 0.02) else 0.42, delta * 10.0)

	var target_fov: float = lerpf(GameState.base_fov + (5.5 if is_sprinting else 0.0), w["ads_fov"], _aim_blend)
	_cam_fps.fov = lerpf(_cam_fps.fov, target_fov, delta * 12.0)
	_cam_tps.fov = lerpf(_cam_tps.fov, target_fov, delta * 12.0)
	_spring_arm.spring_length = lerpf(2.95, 1.85, _aim_blend)

	_look_sway = _look_sway.clamp(Vector2(-0.04, -0.04), Vector2(0.04, 0.04)).lerp(Vector2.ZERO, delta * 10.0)
	_recoil_offset = _recoil_offset.lerp(Vector3.ZERO, delta * 15.0)
	_recoil_rot = _recoil_rot.lerp(Vector3.ZERO, delta * 14.0)

	var bob_amp := lerpf(0.0025, 0.015, clampf(horiz_speed / WALK_SPEED, 0.0, 1.0)) * lerpf(1.0, 0.22, _aim_blend)
	var bob_vec := Vector3(cos(_bob_time * 0.5) * bob_amp, absf(sin(_bob_time)) * bob_amp * 1.1, 0.0)
	var sway_vec := Vector3(_look_sway.x * 0.45, _look_sway.y * 0.35, 0.0)
	var sprint_off := Vector3(-0.04, -0.045, 0.04) * _sprint_blend
	var draw_off := Vector3(0.0, -0.22 * (_draw_timer / 0.24), 0.06 * (_draw_timer / 0.24))
	var reload_off := Vector3(-0.05, -0.10, 0.05) if _is_reloading else Vector3.ZERO

	var base_target := _weapon_base_pos.lerp(_weapon_ads_pos, _aim_blend)
	_viewmodel_root.position = _viewmodel_root.position.lerp(base_target + bob_vec + sway_vec + sprint_off + draw_off + reload_off + _recoil_offset, delta * 18.0)

	var target_rot := Vector3(
		_recoil_rot.x - (_draw_timer / 0.24) * 0.55 - (0.35 if _is_reloading else 0.0) - 0.14 * _sprint_blend,
		0.28 * _sprint_blend + _look_sway.x * 0.65 + (0.28 if _is_reloading else 0.0),
		0.18 * _sprint_blend + _look_sway.x * 0.45 - (0.30 if _is_reloading else 0.0)
	)
	_weapon_pivot.rotation = _weapon_pivot.rotation.lerp(target_rot, delta * 16.0)

	# Velocity & stance-matched Mixamo character locomotion (zero ice-skating, debounced jump!)
	var has_mixamo := _body_anim != null and _body_anim.has_animation_library("mixamo")
	if _air_time > 0.14:
		_play_body_anim("Jump", 1.0)
	elif _is_reloading and has_mixamo and horiz_speed < 0.8:
		_play_body_anim("Reload", 1.65)
	elif _tps_recoil_kick > 0.25 and has_mixamo and horiz_speed < 0.8:
		_play_body_anim("Fire", 1.2)
	elif _crouching and has_mixamo:
		if horiz_speed > 0.4:
			_play_body_anim("CrouchWalk", clampf(horiz_speed / 2.6, 0.75, 1.35))
		else:
			_play_body_anim("CrouchIdle", 1.0)
	elif is_sprinting and has_mixamo:
		_play_body_anim("Sprint", clampf(horiz_speed / 8.8, 0.85, 1.35))
	elif horiz_speed > 7.2:
		_play_body_anim("RifleRun" if (has_mixamo and w.get("arm_style", "rifle") == "rifle") else "Run", clampf(horiz_speed / 7.8, 0.85, 1.35))
	elif horiz_speed > 0.7:
		if has_mixamo and absf(input_dir.x) > absf(input_dir.y) * 1.15:
			_play_body_anim("StrafeRight" if input_dir.x > 0.0 else "StrafeLeft", clampf(horiz_speed / 3.4, 0.75, 1.4))
		elif has_mixamo and input_dir.y > 0.35:
			_play_body_anim("WalkBack", clampf(horiz_speed / 3.4, 0.75, 1.4))
		else:
			_play_body_anim("Walk", clampf(horiz_speed / 3.4, 0.75, 1.45))
	else:
		if has_mixamo:
			_play_body_anim("RifleIdle" if (w.get("arm_style", "rifle") == "rifle" or is_ads) else "IdleAim", 1.0)
		else:
			_play_body_anim("Idle", 1.0)

func _on_skeleton_updated() -> void:
	if not is_instance_valid(_body_skel) or not GameState.is_third_person:
		return
	var sk := _body_skel
	# Pitch spine & head smoothly with camera aim pitch (positive pitch looks up -> negative X rotation)
	if _b_torso >= 0:
		var q_t := sk.get_bone_pose_rotation(_b_torso)
		var aim_pitch := clampf(-_pitch * 0.30 + _tps_recoil_kick * 0.18, -0.45, 0.45)
		sk.set_bone_pose_rotation(_b_torso, q_t * Quaternion(Vector3.RIGHT, aim_pitch))
	if _b_head >= 0:
		var q_h := sk.get_bone_pose_rotation(_b_head)
		sk.set_bone_pose_rotation(_b_head, q_h * Quaternion(Vector3.RIGHT, clampf(-_pitch * 0.25, -0.35, 0.35)))

	# Skip legacy Man_Idle arm/crouch overrides when retargeted Mixamo animation is driving full body!
	if _current_body_anim.begins_with("mixamo/"):
		return

	# Tactical Right Shoulder & Forearm aiming stance over base AnimationPlayer (verified Palm.R forward -Z)
	var k := _combat_stance_blend
	if _b_uarm_r >= 0:
		var q_ur := sk.get_bone_pose_rotation(_b_uarm_r)
		var target_r := Quaternion(Vector3(0.0, 0.0, 1.0), 0.95) * Quaternion(Vector3(1.0, 0.0, 0.0), 0.14 - _tps_recoil_kick * 0.22)
		sk.set_bone_pose_rotation(_b_uarm_r, q_ur.slerp(q_ur * target_r, k))
	if _b_larm_r >= 0:
		var q_lr := sk.get_bone_pose_rotation(_b_larm_r)
		var target_lr := Quaternion(Vector3(0.0, 0.0, 1.0), 0.45)
		sk.set_bone_pose_rotation(_b_larm_r, q_lr.slerp(q_lr * target_lr, k))

	# Support Left Arm cradles foregrip for two-handed weapons or when ADS aiming
	var w: Dictionary = GameState.get_current_weapon()
	var two_hand: bool = (w.get("arm_style", "rifle") == "rifle") or (_aim_blend > 0.2)
	if two_hand and _b_uarm_l >= 0:
		var q_ul := sk.get_bone_pose_rotation(_b_uarm_l)
		var target_ul := Quaternion(Vector3(0.0, 0.0, -1.0), 0.85) * Quaternion(Vector3(1.0, 0.0, 0.0), 0.18)
		sk.set_bone_pose_rotation(_b_uarm_l, q_ul.slerp(q_ul * target_ul, k))

	# Crouch knee bend & hip drop in TPS
	if _crouch_blend > 0.02:
		if _b_hips >= 0:
			var hp := sk.get_bone_pose_position(_b_hips)
			sk.set_bone_pose_position(_b_hips, hp + Vector3(0.0, -0.58 * _crouch_blend, 0.0))
		for leg_idx in [_b_uleg_l, _b_uleg_r]:
			if leg_idx >= 0:
				sk.set_bone_pose_rotation(leg_idx, sk.get_bone_pose_rotation(leg_idx) * Quaternion(Vector3.RIGHT, 0.65 * _crouch_blend))
		for knee_idx in [_b_lleg_l, _b_lleg_r]:
			if knee_idx >= 0:
				sk.set_bone_pose_rotation(knee_idx, sk.get_bone_pose_rotation(knee_idx) * Quaternion(Vector3.RIGHT, -1.05 * _crouch_blend))

func _play_body_anim(short_name: String, spd: float = 1.0) -> void:
	if not _body_anim:
		return
	var full := "mixamo/" + short_name if _body_anim.has_animation("mixamo/" + short_name) else (_body_anim_prefix + short_name)
	if not _body_anim.has_animation(full):
		return
	_body_anim.speed_scale = spd
	if _current_body_anim == full:
		return
	_current_body_anim = full
	var anim := _body_anim.get_animation(full)
	if anim and not full.begins_with("mixamo/"):
		anim.loop_mode = Animation.LOOP_LINEAR if short_name in ["Idle", "Walk", "Run"] else Animation.LOOP_NONE
	_body_anim.play(full, 0.18)

func _try_fire() -> void:
	if _fire_timer > 0.0 or _is_reloading:
		return
	var w := GameState.get_current_weapon()
	if w["mag"] <= 0:
		AudioSynth.play_sfx("empty", -6.0)
		_fire_timer = 0.25
		if w["reserve"] > 0:
			_start_reload()
		return

	w["mag"] -= 1
	_fire_timer = w["fire_rate"]
	GameState.emit_signal("ammo_changed")
	AudioSynth.play_sfx(w["sound"], -5.0, 0.07)

	if _weapon_anim:
		for candidate in ["Fire", "FireWBullet", "FireWOBullet"]:
			if _weapon_anim.has_animation(candidate):
				_weapon_anim.stop()
				_weapon_anim.play(candidate)
				break

	_muzzle_light.visible = true
	_muzzle_flash_mesh.visible = true
	_muzzle_flash_mesh.rotation.z = randf() * TAU
	_muzzle_flash_timer = 0.055
	var rec: float = w["recoil"]
	_recoil_offset += Vector3(0.0, rec * 0.40, rec * 1.45)
	_recoil_rot += Vector3(rec * 2.2, randf_range(-rec * 0.4, rec * 0.4), randf_range(-rec * 0.5, rec * 0.5))
	_tps_recoil_kick = clampf(_tps_recoil_kick + rec * 12.0, 0.0, 1.0)
	_pitch = clampf(_pitch + rec * 0.34, deg_to_rad(-82.0), deg_to_rad(82.0))
	_head.rotation.x = _pitch

	var active_cam := _cam_tps if GameState.is_third_person else _cam_fps
	var space := get_world_3d().direct_space_state
	var spread: float = w["spread"] * (0.30 if (Input.is_action_pressed("aim") or GameState.touch_aim_held) else 1.0)
	var pellets: int = w["pellets"]
	var muzzle_world := _muzzle_flash_mesh.global_position if not GameState.is_third_person else (global_position + Vector3(0, 1.42, 0) - global_transform.basis.z * 0.55)

	for _i in range(pellets):
		var forward := -active_cam.global_transform.basis.z
		var right := active_cam.global_transform.basis.x
		var up := active_cam.global_transform.basis.y
		var dir := (forward + right * randf_range(-spread, spread) + up * randf_range(-spread, spread)).normalized()
		var from_p := active_cam.global_position
		var to_p := from_p + dir * float(w["range"])

		var q := PhysicsRayQueryParameters3D.create(from_p, to_p, 1 | 4 | 8)
		q.exclude = [get_rid()]
		var res := space.intersect_ray(q)
		var end_pt := to_p
		if not res.is_empty():
			end_pt = res["position"]
			var hit_obj: Object = res["collider"]
			var nrm: Vector3 = res.get("normal", Vector3.UP)
			var is_enemy := hit_obj != null and hit_obj.has_method("take_damage")
			if is_enemy:
				hit_obj.take_damage(float(w["damage"]))
			if get_parent():
				var fx := Node3D.new()
				fx.set_script(FX_SCRIPT)
				get_parent().add_child(fx)
				fx.spawn_impact(end_pt, nrm, Color(1.0, 0.35, 0.22) if is_enemy else Color(1.0, 0.85, 0.45), 6 if is_enemy else 4)

		var tracer := Node3D.new()
		tracer.set_script(TRACER_SCRIPT)
		get_parent().add_child(tracer)
		tracer.setup(muzzle_world, end_pt, Color(1.0, 0.90, 0.45))

func _start_reload() -> void:
	if _is_reloading:
		return
	var w := GameState.get_current_weapon()
	if w["mag"] >= w["mag_size"] or w["reserve"] <= 0:
		return
	_is_reloading = true
	_reload_duration = w["reload_time"]
	_reload_timer = _reload_duration
	AudioSynth.play_sfx("reload", -4.0)
	if _weapon_anim and _weapon_anim.has_animation("Reload"):
		_weapon_anim.stop()
		_weapon_anim.play("Reload")
	GameState.push_notice("Reloading " + w["name"] + "...", Color(0.85, 0.9, 0.98))

func _finish_reload() -> void:
	_is_reloading = false
	var w := GameState.get_current_weapon()
	var needed: int = w["mag_size"] - w["mag"]
	var take := mini(needed, w["reserve"])
	w["mag"] += take
	w["reserve"] -= take
	_reset_weapon_rest_pose()
	GameState.emit_signal("ammo_changed")

func _try_interact() -> void:
	var best_npc: Node3D = null
	var best_d := 4.5
	for npc in GameState.active_npcs:
		if not is_instance_valid(npc):
			continue
		var d := global_position.distance_to(npc.global_position)
		if d < best_d:
			best_d = d
			best_npc = npc
	if best_npc and best_npc.has_method("interact"):
		var msg: String = best_npc.interact()
		GameState.push_notice(msg, Color(1.0, 0.92, 0.55))

func get_nearest_interact_prompt() -> String:
	for npc in GameState.active_npcs:
		if is_instance_valid(npc) and global_position.distance_to(npc.global_position) < 4.5:
			return "[E] Talk to " + npc.display_name
	return ""
