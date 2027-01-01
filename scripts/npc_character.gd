extends CharacterBody3D

@export var is_hostile: bool = false
@export var model_path: String = "res://assets/models/characters_men/Male_Casual.glb"
@export var display_name: String = "Citizen"
@export var outpost_index: int = -1
@export var is_quest_giver: bool = false
@export var patrol_origin: Vector3 = Vector3.ZERO
@export var patrol_radius: float = 16.0

var max_hp: float = 90.0
var hp: float = 90.0
var move_speed: float = 3.2
var chase_speed: float = 5.4
var detect_range: float = 35.0
var attack_range: float = 25.0

var _visual_root: Node3D
var _anim_player: AnimationPlayer
var _skel: Skeleton3D
var _anim_prefix: String = "Man_"
var _current_anim: String = ""
var _hp_bar_bg: MeshInstance3D
var _hp_bar_fill: MeshInstance3D
var _marker: MeshInstance3D

var _patrol_target: Vector3 = Vector3.ZERO
var _wait_timer: float = 0.0
var _fire_cooldown: float = 0.0
var _alerted: bool = false
var _dead: bool = false
var _death_timer: float = 0.0
var _recoil_kick: float = 0.0
var _aim_blend: float = 0.0

var _b_torso: int = -1
var _b_uarm_r: int = -1
var _b_larm_r: int = -1
var _b_uarm_l: int = -1

const TRACER_SCRIPT := preload("res://scripts/bullet_tracer.gd")
const PICKUP_SCRIPT := preload("res://scripts/pickup.gd")
const FX_SCRIPT := preload("res://scripts/impact_fx.gd")

func _ready() -> void:
	if is_hostile:
		collision_layer = 4
		add_to_group("enemy")
		GameState.active_enemies.append(self)
		max_hp = 90.0
		hp = max_hp
	else:
		collision_layer = 8
		add_to_group("npc")
		GameState.active_npcs.append(self)
	collision_mask = 1 | 2 | 4 | 8

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.75
	col.shape = cap
	col.position = Vector3(0, 0.88, 0)
	add_child(col)

	_visual_root = Node3D.new()
	_visual_root.scale = Vector3(0.375, 0.375, 0.375)
	add_child(_visual_root)

	if ResourceLoader.exists(model_path):
		var ps := load(model_path) as PackedScene
		if ps:
			var inst := ps.instantiate()
			_visual_root.add_child(inst)
			GameState.calibrate_realistic_materials(inst, false)
			_anim_player = _find_anim_player(inst)
			if _anim_player:
				GameState.attach_mixamo_animations(_anim_player)
			_skel = _find_skeleton(inst)
			if model_path.contains("Female_"):
				_anim_prefix = "Female_"
			else:
				_anim_prefix = "Man_"
			if _skel:
				_b_torso = _skel.find_bone("Torso")
				_b_uarm_r = _skel.find_bone("UpperArm.R")
				_b_larm_r = _skel.find_bone("LowerArm.R")
				_b_uarm_l = _skel.find_bone("UpperArm.L")
				_skel.skeleton_updated.connect(_on_skeleton_updated)
			if is_hostile:
				_attach_raider_prop(inst)

	if is_hostile:
		_create_hp_bar()
	elif is_quest_giver:
		_create_quest_marker()

	patrol_origin = global_position if patrol_origin == Vector3.ZERO else patrol_origin
	_pick_new_patrol_point()
	_play_anim("Idle", 1.0)

func _exit_tree() -> void:
	if is_hostile:
		GameState.active_enemies.erase(self)
	else:
		GameState.active_npcs.erase(self)

func _find_anim_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for c in root.get_children():
		var found := _find_anim_player(c)
		if found:
			return found
	return null

func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for c in root.get_children():
		var found := _find_skeleton(c)
		if found:
			return found
	return null

func _attach_raider_prop(char_inst: Node3D) -> void:
	var gun_paths := [
		"res://assets/models/guns_pack/AssaultRifle_1.glb",
		"res://assets/models/guns_pack/SubmachineGun_1.glb",
		"res://assets/models/guns_pack/Shotgun_1.glb",
	]
	var gp: String = gun_paths[randi() % gun_paths.size()]
	if ResourceLoader.exists(gp):
		var ps := load(gp) as PackedScene
		if ps:
			var gun := ps.instantiate() as Node3D
			GameState.calibrate_realistic_materials(gun, true)
			if _skel:
				var ba := BoneAttachment3D.new()
				ba.bone_name = "Palm.R"
				_skel.add_child(ba)
				var grip_pivot := Node3D.new()
				grip_pivot.position = Vector3(0.08, 0.20, 0.08)
				grip_pivot.rotation_degrees = Vector3(0.0, -90.0, -82.0)
				grip_pivot.scale = Vector3(0.46, 0.46, 0.46)
				ba.add_child(grip_pivot)
				grip_pivot.add_child(gun)
			else:
				gun.position = Vector3(-0.75, 2.55, 0.7)
				gun.rotation_degrees = Vector3(0, -90, 0)
				gun.scale = Vector3(0.45, 0.45, 0.45)
				char_inst.add_child(gun)

func _create_hp_bar() -> void:
	_hp_bar_bg = MeshInstance3D.new()
	var bg_m := BoxMesh.new()
	bg_m.size = Vector3(0.92, 0.075, 0.025)
	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.08, 0.09, 0.12, 0.85)
	bg_m.material = bg_mat
	_hp_bar_bg.mesh = bg_m
	_hp_bar_bg.position = Vector3(0, 2.12, 0)
	add_child(_hp_bar_bg)

	_hp_bar_fill = MeshInstance3D.new()
	var fg_m := BoxMesh.new()
	fg_m.size = Vector3(0.88, 0.05, 0.03)
	var fg_mat := StandardMaterial3D.new()
	fg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fg_mat.albedo_color = Color(0.95, 0.24, 0.24)
	fg_m.material = fg_mat
	_hp_bar_fill.mesh = fg_m
	_hp_bar_fill.position = Vector3(0, 2.12, 0)
	add_child(_hp_bar_fill)

func _create_quest_marker() -> void:
	# Sleek floating golden diamond ring beacon (instead of giant flat box!)
	_marker = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.26
	sm.radial_segments = 6
	sm.rings = 2
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.86, 0.28)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.82, 0.25)
	mat.emission_energy_multiplier = 2.2
	sm.material = mat
	_marker.mesh = sm
	_marker.position = Vector3(0, 2.22, 0)
	add_child(_marker)

func _play_anim(short_name: String, spd: float = 1.0, force: bool = false) -> void:
	if not _anim_player:
		return
	var full := "mixamo/" + short_name if _anim_player.has_animation("mixamo/" + short_name) else (_anim_prefix + short_name)
	if not _anim_player.has_animation(full):
		return
	_anim_player.speed_scale = spd
	if _current_anim == full and not force:
		return
	_current_anim = full
	var anim := _anim_player.get_animation(full)
	if anim and not full.begins_with("mixamo/"):
		if short_name in ["Idle", "Walk", "Run", "Clapping", "Standing"]:
			anim.loop_mode = Animation.LOOP_LINEAR
		else:
			anim.loop_mode = Animation.LOOP_NONE
	_anim_player.play(full, 0.18)

func _on_skeleton_updated() -> void:
	if not is_instance_valid(_skel) or _dead or not is_hostile:
		return
	if _current_anim.begins_with("mixamo/"):
		return
	if _aim_blend <= 0.05:
		return
	var k := _aim_blend
	if _b_uarm_r >= 0:
		var q_ur := _skel.get_bone_pose_rotation(_b_uarm_r)
		var aim_r := Quaternion(Vector3(0.0, 0.0, 1.0), 0.72) * Quaternion(Vector3(1.0, 0.0, 0.0), -0.35 - _recoil_kick * 0.30)
		_skel.set_bone_pose_rotation(_b_uarm_r, q_ur.slerp(q_ur * aim_r, k))
	if _b_larm_r >= 0:
		var q_lr := _skel.get_bone_pose_rotation(_b_larm_r)
		_skel.set_bone_pose_rotation(_b_larm_r, q_lr.slerp(q_lr * Quaternion(Vector3(0.0, 0.0, 1.0), 0.55), k))
	if _b_uarm_l >= 0:
		var q_ul := _skel.get_bone_pose_rotation(_b_uarm_l)
		var aim_l := Quaternion(Vector3(0.0, 0.0, -1.0), 0.76) * Quaternion(Vector3(0.0, 1.0, 0.0), 0.42)
		_skel.set_bone_pose_rotation(_b_uarm_l, q_ul.slerp(q_ul * aim_l, k))

var _sleep_check_timer: float = 0.0
var _sleeping_far: bool = false

func _physics_process(delta: float) -> void:
	if GameState.is_paused or not GameState.is_game_started:
		return

	if _dead:
		_death_timer += delta
		if _death_timer >= 3.2:
			queue_free()
		return

	# Sleep distant NPCs/Raiders (>95m) so off-chunk characters cost near-zero CPU/GPU/RAM!
	var p := GameState.player_node
	if is_instance_valid(p):
		if _sleeping_far:
			_sleep_check_timer -= delta
			if _sleep_check_timer > 0.0:
				return
			_sleep_check_timer = 0.45
		var dist_sq := global_position.distance_squared_to(p.global_position)
		if dist_sq > 95.0 * 95.0 and not _alerted:
			if not _sleeping_far:
				_sleeping_far = true
				_sleep_check_timer = 0.45
				_visual_root.visible = false
				if _anim_player:
					_anim_player.pause()
				if _hp_bar_bg:
					_hp_bar_bg.visible = false
					_hp_bar_fill.visible = false
			return
		elif _sleeping_far:
			_sleeping_far = false
			_visual_root.visible = true
			if _anim_player:
				_anim_player.play()
		var show_hp := is_hostile and dist_sq <= 45.0 * 45.0
		if _hp_bar_bg:
			_hp_bar_bg.visible = show_hp
			_hp_bar_fill.visible = show_hp

	_recoil_kick = lerpf(_recoil_kick, 0.0, delta * 12.0)

	if not is_on_floor():
		velocity.y -= 24.0 * delta
	else:
		velocity.y = 0.0

	if is_hostile:
		_process_hostile(delta)
	else:
		_process_friendly(delta)

	move_and_slide()

	var cam := get_viewport().get_camera_3d()
	if cam:
		if _hp_bar_bg and _hp_bar_bg.visible:
			_hp_bar_bg.look_at(cam.global_position, Vector3.UP)
			_hp_bar_fill.look_at(cam.global_position, Vector3.UP)
		if _marker:
			_marker.rotation.y += delta * 2.4
			_marker.position.y = 2.22 + sin(Time.get_ticks_msec() * 0.004) * 0.07

func _process_friendly(delta: float) -> void:
	_aim_blend = 0.0
	if is_quest_giver:
		velocity.x = 0.0
		velocity.z = 0.0
		var p := GameState.player_node
		if is_instance_valid(p) and global_position.distance_to(p.global_position) < 9.0:
			_face_position(p.global_position, delta * 5.0)
			if GameState.all_outposts_cleared:
				_play_anim("Clapping", 1.0)
			else:
				_play_anim("Idle", 1.0)
		else:
			_play_anim("Idle", 1.0)
		return

	var flat_dist := Vector2(global_position.x - _patrol_target.x, global_position.z - _patrol_target.z).length()
	if flat_dist < 1.2:
		velocity.x = 0.0
		velocity.z = 0.0
		_play_anim("Idle", 1.0)
		_wait_timer -= delta
		if _wait_timer <= 0.0:
			_pick_new_patrol_point()
	else:
		var dir := (_patrol_target - global_position)
		dir.y = 0.0
		dir = dir.normalized()
		velocity.x = dir.x * (move_speed * 0.72)
		velocity.z = dir.z * (move_speed * 0.72)
		_face_position(_patrol_target, delta * 6.0)
		_play_anim("Walk", 0.90)

func _process_hostile(delta: float) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	var p := GameState.player_node
	var dist_to_player := 9999.0
	if is_instance_valid(p) and not GameState.is_game_over:
		dist_to_player = global_position.distance_to(p.global_position)

	if dist_to_player <= detect_range:
		_alerted = true

	if _alerted and is_instance_valid(p) and not GameState.is_game_over and dist_to_player < detect_range * 1.6:
		_aim_blend = lerpf(_aim_blend, 1.0, delta * 8.0)
		_face_position(p.global_position, delta * 8.0)
		var has_los := _has_line_of_sight(p)
		if dist_to_player > attack_range * 0.65 or not has_los:
			var dir := (p.global_position - global_position)
			dir.y = 0.0
			if dir.length() > 0.1:
				dir = dir.normalized()
				velocity.x = dir.x * chase_speed
				velocity.z = dir.z * chase_speed
				_play_anim("RifleRun" if _anim_player and _anim_player.has_animation("mixamo/RifleRun") else "Run", 1.05)
		else:
			var right := global_transform.basis.x
			var strafe_dir := right * sin(Time.get_ticks_msec() * 0.002 + float(get_instance_id() % 10))
			velocity.x = strafe_dir.x * 2.1
			velocity.z = strafe_dir.z * 2.1
			_play_anim("StrafeLeft" if _anim_player and _anim_player.has_animation("mixamo/StrafeLeft") else "Walk", 0.85)

		if has_los and dist_to_player <= attack_range and _fire_cooldown <= 0.0:
			_fire_at_player(p)
			_fire_cooldown = randf_range(0.85, 1.35)
	else:
		_alerted = false
		_aim_blend = lerpf(_aim_blend, 0.28, delta * 6.0)
		var flat_dist := Vector2(global_position.x - _patrol_target.x, global_position.z - _patrol_target.z).length()
		if flat_dist < 1.2:
			velocity.x = 0.0
			velocity.z = 0.0
			_play_anim("RifleIdle" if _anim_player and _anim_player.has_animation("mixamo/RifleIdle") else "Idle", 1.0)
			_wait_timer -= delta
			if _wait_timer <= 0.0:
				_pick_new_patrol_point()
		else:
			var dir := (_patrol_target - global_position)
			dir.y = 0.0
			dir = dir.normalized()
			velocity.x = dir.x * move_speed
			velocity.z = dir.z * move_speed
			_face_position(_patrol_target, delta * 6.0)
			_play_anim("Walk", 1.0)

func _face_position(target_pos: Vector3, weight: float) -> void:
	var dir := target_pos - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		return
	var target_yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(weight, 0.0, 1.0))

func _has_line_of_sight(target: Node3D) -> bool:
	var space := get_world_3d().direct_space_state
	var from_p := global_position + Vector3(0, 1.45, 0)
	var to_p := target.global_position + Vector3(0, 1.3, 0)
	var q := PhysicsRayQueryParameters3D.create(from_p, to_p, 1 | 2)
	q.exclude = [get_rid()]
	var res := space.intersect_ray(q)
	if res.is_empty():
		return false
	return res["collider"] == target

func _fire_at_player(target: Node3D) -> void:
	_recoil_kick = 1.0
	if _anim_player and _anim_player.has_animation("mixamo/Fire"):
		_play_anim("Fire", 1.2, true)
	var muzzle := global_position + Vector3(0, 1.38, 0) + global_transform.basis.z * 0.65
	var aim_pt := target.global_position + Vector3(randf_range(-0.35, 0.35), randf_range(0.8, 1.5), randf_range(-0.35, 0.35))
	var dir := (aim_pt - muzzle).normalized()
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(muzzle, muzzle + dir * 45.0, 1 | 2)
	q.exclude = [get_rid()]
	var res := space.intersect_ray(q)
	var end_pt := muzzle + dir * 45.0
	if not res.is_empty():
		end_pt = res["position"]
		if res["collider"] == target:
			GameState.damage_player(9.0)
		elif get_parent():
			var fx := Node3D.new()
			fx.set_script(FX_SCRIPT)
			get_parent().add_child(fx)
			fx.spawn_impact(end_pt, res.get("normal", Vector3.UP), Color(1.0, 0.78, 0.35), 3)
	var tracer := Node3D.new()
	tracer.set_script(TRACER_SCRIPT)
	get_parent().add_child(tracer)
	tracer.setup(muzzle, end_pt, Color(1.0, 0.35, 0.25))
	AudioSynth.play_sfx("rifle", -14.0, 0.1)

func _pick_new_patrol_point() -> void:
	var ang := randf() * TAU
	var rad := randf_range(3.0, patrol_radius)
	_patrol_target = patrol_origin + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
	_wait_timer = randf_range(1.2, 3.0)

func take_damage(amount: float) -> void:
	if _dead:
		return
	if not is_hostile:
		_pick_new_patrol_point()
		return
	_alerted = true
	_recoil_kick = 0.75
	hp = maxf(0.0, hp - amount)
	if _hp_bar_fill:
		var ratio := hp / max_hp
		_hp_bar_fill.scale.x = maxf(0.01, ratio)
	if hp <= 0.0:
		_die()
	else:
		_play_anim("Hit", 1.15, true)
		GameState.emit_signal("hitmarker_triggered", false)
		AudioSynth.play_sfx("hitmarker", -6.0)

func _die() -> void:
	_dead = true
	_aim_blend = 0.0
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	GameState.active_enemies.erase(self)
	if _hp_bar_bg:
		_hp_bar_bg.visible = false
	if _hp_bar_fill:
		_hp_bar_fill.visible = false
	_play_anim("Death", 1.0, true)
	GameState.add_kill(100)

	if outpost_index >= 0 and outpost_index < GameState.outposts.size():
		GameState.outposts[outpost_index]["remaining"] = maxi(0, GameState.outposts[outpost_index]["remaining"] - 1)
		GameState.update_outpost_progress()

	if randf() < 0.55 and get_parent():
		var pk := Area3D.new()
		pk.set_script(PICKUP_SCRIPT)
		pk.pickup_type = "health" if randf() < 0.45 else "ammo"
		pk.position = global_position + Vector3(0, 0.1, 0)
		get_parent().add_child(pk)

func interact() -> String:
	if not is_quest_giver:
		return "Citizen: Raiders occupied the outskirts — stay sharp!"
	if not GameState.all_outposts_cleared:
		var rem := 0
		for op in GameState.outposts:
			rem += op["remaining"]
		GameState.heal_player(30.0)
		return "Commander Vance: %d raiders remain across the 3 outposts. Patched you up (+30 HP)!" % rem
	GameState.heal_player(100.0)
	GameState.refill_all_ammo()
	return "Commander Vance: Horizon District is liberated! Full health & ammo restored."
