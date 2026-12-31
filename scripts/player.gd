extends CharacterBody3D

const TRACER_SCRIPT := preload("res://scripts/bullet_tracer.gd")

const WALK_SPEED := 6.2
const SPRINT_SPEED := 10.4
const CROUCH_SPEED := 3.6
const JUMP_VELOCITY := 7.6
const GRAVITY := 22.0

var _head: Node3D
var _cam_fps: Camera3D
var _spring_arm: SpringArm3D
var _cam_tps: Camera3D
var _viewmodel_root: Node3D
var _weapon_pivot: Node3D
var _weapon_instance: Node3D
var _weapon_anim: AnimationPlayer
var _muzzle_light: OmniLight3D
var _body_visual: Node3D
var _body_anim: AnimationPlayer
var _body_anim_prefix: String = "Man_"
var _current_body_anim: String = ""
var _tps_weapon_pivot: Node3D

var _pitch: float = 0.0
var _fire_timer: float = 0.0
var _is_reloading: bool = false
var _reload_timer: float = 0.0
var _recoil_offset: Vector3 = Vector3.ZERO
var _bob_time: float = 0.0
var _footstep_timer: float = 0.0
var _muzzle_flash_timer: float = 0.0
var _crouching: bool = false
var _was_in_air: bool = false

var _weapon_base_pos := Vector3(0.22, -0.18, -0.38)
var _weapon_ads_pos := Vector3(0.0, -0.13, -0.30)

func _ready() -> void:
	add_to_group("player")
	collision_layer = 2 # Layer 2: Player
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
	_cam_fps.far = 500.0
	_cam_fps.current = true
	_head.add_child(_cam_fps)

	# Third-person spring arm + over-the-shoulder TPS camera
	_spring_arm = SpringArm3D.new()
	_spring_arm.position = Vector3(0.55, 0.18, 0)
	_spring_arm.spring_length = 3.1
	_spring_arm.collision_mask = 1
	_head.add_child(_spring_arm)

	_cam_tps = Camera3D.new()
	_cam_tps.fov = GameState.base_fov
	_cam_tps.far = 500.0
	_spring_arm.add_child(_cam_tps)

	# First-person viewmodel container
	_viewmodel_root = Node3D.new()
	_viewmodel_root.position = _weapon_base_pos
	_cam_fps.add_child(_viewmodel_root)

	_weapon_pivot = Node3D.new()
	_viewmodel_root.add_child(_weapon_pivot)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color(1.0, 0.78, 0.38)
	_muzzle_light.light_energy = 4.0
	_muzzle_light.omni_range = 8.0
	_muzzle_light.position = Vector3(0, 0.05, -0.55)
	_muzzle_light.visible = false
	_viewmodel_root.add_child(_muzzle_light)

	# Third-person character body visual + held weapon pivot
	_body_visual = Node3D.new()
	_body_visual.scale = Vector3(0.375, 0.375, 0.375)
	_body_visual.rotation_degrees.y = 180.0
	add_child(_body_visual)

	_tps_weapon_pivot = Node3D.new()
	_tps_weapon_pivot.position = Vector3(-0.78, 2.55, 0.85)
	_tps_weapon_pivot.rotation_degrees = Vector3(0, -90, 0)
	_tps_weapon_pivot.scale = Vector3(0.48, 0.48, 0.48)
	_body_visual.add_child(_tps_weapon_pivot)

	GameState.weapon_changed.connect(_on_weapon_changed)
	GameState.character_changed.connect(_on_character_changed)
	_load_character_mesh(GameState.get_selected_character_path())
	_load_weapon_viewmodel(GameState.current_weapon_slot)
	_apply_camera_mode()

func _exit_tree() -> void:
	if GameState.player_node == self:
		GameState.player_node = null

func _on_character_changed(model_path: String) -> void:
	_load_character_mesh(model_path)

func _load_character_mesh(model_path: String) -> void:
	for c in _body_visual.get_children():
		if c != _tps_weapon_pivot:
			c.queue_free()
	_body_anim = null
	_current_body_anim = ""
	if ResourceLoader.exists(model_path):
		var ps := load(model_path) as PackedScene
		if ps:
			var inst := ps.instantiate()
			_body_visual.add_child(inst)
			GameState.calibrate_realistic_materials(inst, false)
			_body_anim = _find_anim_player(inst)
			_body_anim_prefix = "Female_" if model_path.contains("Female_") else "Man_"
			_play_body_anim("Idle")

func _on_weapon_changed(slot_index: int) -> void:
	_is_reloading = false
	_reload_timer = 0.0
	_load_weapon_viewmodel(slot_index)

func _load_weapon_viewmodel(slot_index: int) -> void:
	for c in _weapon_pivot.get_children():
		c.queue_free()
	for c in _tps_weapon_pivot.get_children():
		c.queue_free()
	_weapon_instance = null
	_weapon_anim = null

	var w: Dictionary = GameState.weapons[slot_index]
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

	# Normalize armature root orientation & scale per Quaternius FPS gun rig
	# Most guns (Revolver, P90, Rifle, Shotgun, SniperRifle) have Y-up barrels in their rest pose,
	# so rotating -90 deg on X aims them straight forward along -Z toward the crosshair.
	var wid: String = w["id"]
	for child in _weapon_instance.get_children():
		if child is Node3D and not (child is AnimationPlayer):
			(child as Node3D).position = Vector3.ZERO
			if wid == "pistol":
				(child as Node3D).rotation_degrees = Vector3(0, 90, 0)
			else:
				(child as Node3D).rotation_degrees = Vector3(-90, 0, 0)

	if wid == "pistol":
		_weapon_instance.scale = Vector3(0.032, 0.032, 0.032)
	elif wid == "revolver":
		_weapon_instance.scale = Vector3(0.034, 0.034, 0.034)
	elif wid == "p90":
		_weapon_instance.scale = Vector3(0.044, 0.044, 0.044)
	else:
		_weapon_instance.scale = Vector3(0.052, 0.052, 0.052)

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
	GameState.push_notice("Third-Person View" if GameState.is_third_person else "First-Person View", Color(0.8, 0.9, 1.0))

func trigger_interact() -> void:
	_try_interact()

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

	# Consume mobile touch look delta
	if GameState.touch_look_delta.length_squared() > 0.0:
		var t_sens := GameState.mouse_sensitivity * 1.35
		if GameState.touch_aim_held:
			t_sens *= 0.55
		rotate_y(-GameState.touch_look_delta.x * t_sens)
		_pitch = clampf(_pitch - GameState.touch_look_delta.y * t_sens, deg_to_rad(-82.0), deg_to_rad(82.0))
		_head.rotation.x = _pitch
		GameState.touch_look_delta = Vector2.ZERO

	_fire_timer = maxf(0.0, _fire_timer - delta)
	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0:
			_muzzle_light.visible = false

	# Reload timer
	if _is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_finish_reload()

	# Automatic fire while mouse button or touch fire button held
	var w := GameState.get_current_weapon()
	var desktop_auto := Input.is_action_pressed("fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not GameState.touch_controls_enabled
	if w["auto"] and (desktop_auto or GameState.touch_fire_held):
		_try_fire()

	# Gravity & Jump
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
		_was_in_air = true
		GameState.touch_jump_queued = false
	else:
		if _was_in_air:
			AudioSynth.play_sfx("footstep", -12.0)
			_was_in_air = false
		if Input.is_action_just_pressed("jump") or GameState.touch_jump_queued:
			velocity.y = JUMP_VELOCITY
			GameState.touch_jump_queued = false

	_crouching = Input.is_action_pressed("crouch") or GameState.touch_crouch
	var target_head_y := 1.08 if _crouching else 1.62
	_head.position.y = lerpf(_head.position.y, target_head_y, delta * 12.0)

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

	# Keep player inside 420x420 open world boundaries
	position.x = clampf(position.x, -198.0, 198.0)
	position.z = clampf(position.z, -198.0, 198.0)

	# Footstep SFX + viewmodel bob
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz_speed > 1.2:
		_bob_time += delta * horiz_speed * 1.45
		_footstep_timer -= delta
		if _footstep_timer <= 0.0:
			AudioSynth.play_sfx("footstep", -18.0, 0.14)
			_footstep_timer = 0.34 if is_sprinting else 0.48
	else:
		_bob_time += delta * 1.5

	# ADS & Weapon bob / recoil recovery
	var aiming := is_ads and not _is_reloading
	var target_fov: float = w["ads_fov"] if aiming else (GameState.base_fov + (6.0 if is_sprinting else 0.0))
	_cam_fps.fov = lerpf(_cam_fps.fov, target_fov, delta * 12.0)
	_cam_tps.fov = lerpf(_cam_tps.fov, target_fov, delta * 12.0)
	_spring_arm.spring_length = lerpf(_spring_arm.spring_length, 1.9 if aiming else 3.1, delta * 10.0)

	var bob_amp := 0.016 if (is_on_floor() and horiz_speed > 1.2) else 0.003
	if aiming:
		bob_amp *= 0.25
	var bob_vec := Vector3(cos(_bob_time * 0.5) * bob_amp, absf(sin(_bob_time)) * bob_amp, 0.0)
	_recoil_offset = _recoil_offset.lerp(Vector3.ZERO, delta * 14.0)
	var base_target := _weapon_ads_pos if aiming else _weapon_base_pos
	_viewmodel_root.position = _viewmodel_root.position.lerp(base_target + bob_vec + _recoil_offset, delta * 16.0)

	# Third-person character animation state
	if not is_on_floor():
		_play_body_anim("Jump")
	elif horiz_speed > 7.2:
		_play_body_anim("Run")
	elif horiz_speed > 0.8:
		_play_body_anim("Walk")
	else:
		_play_body_anim("Idle")

func _play_body_anim(short_name: String) -> void:
	if not _body_anim:
		return
	var full := _body_anim_prefix + short_name
	if not _body_anim.has_animation(full) or _current_body_anim == full:
		return
	_current_body_anim = full
	var anim := _body_anim.get_animation(full)
	if anim:
		anim.loop_mode = Animation.LOOP_LINEAR if short_name in ["Idle", "Walk", "Run"] else Animation.LOOP_NONE
	_body_anim.play(full, 0.14)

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

	# Play FPS weapon fire animation
	if _weapon_anim:
		for candidate in ["Fire", "FireWBullet", "FireWOBullet"]:
			if _weapon_anim.has_animation(candidate):
				_weapon_anim.stop()
				_weapon_anim.play(candidate)
				break

	# Muzzle flash & recoil kick
	_muzzle_light.visible = true
	_muzzle_flash_timer = 0.055
	var rec: float = w["recoil"]
	_recoil_offset += Vector3(0.0, rec * 0.45, rec * 1.4)
	_pitch = clampf(_pitch + rec * 0.38, deg_to_rad(-82.0), deg_to_rad(82.0))
	_head.rotation.x = _pitch

	# Hitscan raycasts from active camera center
	var active_cam := _cam_tps if GameState.is_third_person else _cam_fps
	var space := get_world_3d().direct_space_state
	var spread: float = w["spread"] * (0.35 if Input.is_action_pressed("aim") else 1.0)
	var pellets: int = w["pellets"]
	var muzzle_world := _muzzle_light.global_position if not GameState.is_third_person else (global_position + Vector3(0, 1.45, 0) - global_transform.basis.z * 0.5)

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
			if hit_obj and hit_obj.has_method("take_damage"):
				hit_obj.take_damage(float(w["damage"]))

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
	_reload_timer = w["reload_time"]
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
