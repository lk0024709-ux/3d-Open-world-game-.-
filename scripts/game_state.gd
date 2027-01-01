extends Node

signal weapon_changed(slot_index: int)
signal ammo_changed()
signal health_changed(current: float, max_val: float)
signal stamina_changed(current: float, max_val: float)
signal score_changed(score: int, kills: int)
signal mission_updated()
signal notification_pushed(text: String, color: Color)
signal hitmarker_triggered(is_kill: bool)
signal game_over_triggered()
signal character_changed(model_path: String)

const CHARACTER_OPTIONS := [
	{"name": "Hero (Realistic)", "path": "res://assets/models/characters_men/Male_Hero_Realistic.glb"},
	{"name": "Casual Guy", "path": "res://assets/models/characters_men/Male_Casual.glb"},
	{"name": "Long Sleeve", "path": "res://assets/models/characters_men/Male_LongSleeve.glb"},
	{"name": "Office Shirt", "path": "res://assets/models/characters_men/Male_Shirt.glb"},
	{"name": "Agent Suit", "path": "res://assets/models/characters_men/Male_Suit.glb"},
	{"name": "Casual Girl", "path": "res://assets/models/characters_women/Female_Casual.glb"},
	{"name": "Alternative", "path": "res://assets/models/characters_women/Female_Alternative.glb"},
	{"name": "Summer Dress", "path": "res://assets/models/characters_women/Female_Dress.glb"},
	{"name": "Runner Tank", "path": "res://assets/models/characters_women/Female_TankTop.glb"},
]

var selected_character_index: int = 0
var mouse_sensitivity: float = 0.0022
var base_fov: float = 75.0
var day_night_speed: float = 0.0038
var time_of_day: float = 0.315 # crisp golden late-morning valley sun

var is_game_started: bool = false
var is_paused: bool = false
var is_game_over: bool = false
var is_third_person: bool = false

var touch_controls_enabled: bool = false
var touch_move_vec: Vector2 = Vector2.ZERO
var touch_sprint: bool = false
var touch_fire_held: bool = false
var touch_aim_held: bool = false
var touch_crouch: bool = false
var touch_look_delta: Vector2 = Vector2.ZERO
var touch_jump_queued: bool = false

func is_mobile_platform() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available()

var max_health: float = 100.0
var health: float = 100.0
var max_stamina: float = 100.0
var stamina: float = 100.0

var score: int = 0
var kills: int = 0
var pickups_collected: int = 0

var current_weapon_slot: int = 0
var weapons: Array[Dictionary] = []
var outposts: Array[Dictionary] = []
var all_outposts_cleared: bool = false

var player_node: Node3D = null
var active_enemies: Array[Node3D] = []
var active_npcs: Array[Node3D] = []
var active_pickups: Array[Node3D] = []
var active_barrels: Array[Node3D] = []
var building_footprints: Array[Dictionary] = []

func _ready() -> void:
	touch_controls_enabled = is_mobile_platform()
	reset_run()

func reset_run() -> void:
	health = max_health
	stamina = max_stamina
	score = 0
	kills = 0
	pickups_collected = 0
	is_game_over = false
	all_outposts_cleared = false
	current_weapon_slot = 0
	weapons = [
		{
			"id": "pistol",
			"name": "Tactical Pistol",
			"damage": 28.0,
			"fire_rate": 0.21,
			"range": 95.0,
			"spread": 0.007,
			"pellets": 1,
			"mag_size": 15,
			"mag": 15,
			"reserve": 75,
			"reserve_max": 120,
			"reload_time": 1.15,
			"auto": false,
			"ads_fov": 62.0,
			"recoil": 0.026,
			"unlocked": true,
			"fps_model": "res://assets/models/fps_guns/Pistol.glb",
			"fps_rot": Vector3(0, 90, 0),
			"fps_scale": 0.032,
			"fps_offset": Vector3(0.0, -0.016, -0.043),
			"arm_style": "pistol",
			"tps_model": "res://assets/models/guns_pack/Pistol_1.glb",
			"sound": "pistol",
		},
		{
			"id": "revolver",
			"name": "Heavy Revolver",
			"damage": 56.0,
			"fire_rate": 0.44,
			"range": 120.0,
			"spread": 0.005,
			"pellets": 1,
			"mag_size": 6,
			"mag": 6,
			"reserve": 36,
			"reserve_max": 60,
			"reload_time": 1.45,
			"auto": false,
			"ads_fov": 58.0,
			"recoil": 0.050,
			"unlocked": true,
			"fps_model": "res://assets/models/fps_guns/Revolver.glb",
			"fps_rot": Vector3(0, 0, 0),
			"fps_scale": 0.034,
			"fps_offset": Vector3(0.0, -0.004, -0.047),
			"arm_style": "pistol",
			"tps_model": "res://assets/models/guns_pack/Revolver_1.glb",
			"sound": "revolver",
		},
		{
			"id": "p90",
			"name": "P90 SMG",
			"damage": 18.0,
			"fire_rate": 0.085,
			"range": 85.0,
			"spread": 0.022,
			"pellets": 1,
			"mag_size": 45,
			"mag": 45,
			"reserve": 180,
			"reserve_max": 300,
			"reload_time": 1.4,
			"auto": true,
			"ads_fov": 60.0,
			"recoil": 0.016,
			"unlocked": false,
			"fps_model": "res://assets/models/fps_guns/P90.glb",
			"fps_rot": Vector3(0, 0, 0),
			"fps_scale": 0.040,
			"fps_offset": Vector3(0.0, 0.018, 0.056),
			"arm_style": "rifle",
			"tps_model": "res://assets/models/guns_pack/SubmachineGun_1.glb",
			"sound": "smg",
		},
		{
			"id": "rifle",
			"name": "Assault Rifle",
			"damage": 30.0,
			"fire_rate": 0.11,
			"range": 145.0,
			"spread": 0.012,
			"pellets": 1,
			"mag_size": 30,
			"mag": 30,
			"reserve": 120,
			"reserve_max": 240,
			"reload_time": 1.45,
			"auto": true,
			"ads_fov": 54.0,
			"recoil": 0.021,
			"unlocked": true,
			"fps_model": "res://assets/models/fps_guns/Rifle.glb",
			"fps_rot": Vector3(0, 0, 0),
			"fps_scale": 0.068,
			"fps_offset": Vector3(0.0, -0.002, -0.114),
			"arm_style": "rifle",
			"tps_model": "res://assets/models/guns_pack/AssaultRifle_1.glb",
			"sound": "rifle",
		},
		{
			"id": "shotgun",
			"name": "Combat Shotgun",
			"damage": 19.0,
			"fire_rate": 0.70,
			"range": 48.0,
			"spread": 0.065,
			"pellets": 7,
			"mag_size": 8,
			"mag": 8,
			"reserve": 32,
			"reserve_max": 64,
			"reload_time": 1.55,
			"auto": false,
			"ads_fov": 64.0,
			"recoil": 0.068,
			"unlocked": false,
			"fps_model": "res://assets/models/fps_guns/Shotgun.glb",
			"fps_rot": Vector3(0, 0, 0),
			"fps_scale": 0.070,
			"fps_offset": Vector3(0.0, -0.003, 0.103),
			"arm_style": "rifle",
			"tps_model": "res://assets/models/guns_pack/Shotgun_1.glb",
			"sound": "shotgun",
		},
		{
			"id": "sniper",
			"name": "Marksman Sniper",
			"damage": 115.0,
			"fire_rate": 0.90,
			"range": 300.0,
			"spread": 0.0012,
			"pellets": 1,
			"mag_size": 5,
			"mag": 5,
			"reserve": 20,
			"reserve_max": 45,
			"reload_time": 1.8,
			"auto": false,
			"ads_fov": 30.0,
			"recoil": 0.080,
			"unlocked": false,
			"fps_model": "res://assets/models/fps_guns/SniperRifle.glb",
			"fps_rot": Vector3(0, 0, 0),
			"fps_scale": 0.070,
			"fps_offset": Vector3(-0.001, 0.007, -0.150),
			"arm_style": "rifle",
			"tps_model": "res://assets/models/guns_pack/SniperRifle_1.glb",
			"sound": "sniper",
		},
	]
	emit_signal("health_changed", health, max_health)
	emit_signal("stamina_changed", stamina, max_stamina)
	emit_signal("score_changed", score, kills)
	emit_signal("weapon_changed", current_weapon_slot)
	emit_signal("ammo_changed")

func get_selected_character_path() -> String:
	return CHARACTER_OPTIONS[selected_character_index]["path"]

func select_character(idx: int) -> void:
	selected_character_index = clampi(idx, 0, CHARACTER_OPTIONS.size() - 1)
	emit_signal("character_changed", get_selected_character_path())

func get_current_weapon() -> Dictionary:
	return weapons[current_weapon_slot]

func select_weapon(slot_index: int) -> bool:
	if slot_index < 0 or slot_index >= weapons.size():
		return false
	if not weapons[slot_index]["unlocked"]:
		return false
	if current_weapon_slot == slot_index:
		return false
	current_weapon_slot = slot_index
	emit_signal("weapon_changed", current_weapon_slot)
	emit_signal("ammo_changed")
	return true

func cycle_weapon(dir: int) -> void:
	var n := weapons.size()
	for step in range(1, n + 1):
		var idx := posmod(current_weapon_slot + dir * step, n)
		if weapons[idx]["unlocked"]:
			select_weapon(idx)
			return

func unlock_or_refill_weapon(weapon_id: String, bonus_reserve: int = 30) -> String:
	for i in range(weapons.size()):
		if weapons[i]["id"] == weapon_id:
			var was_unlocked: bool = weapons[i]["unlocked"]
			weapons[i]["unlocked"] = true
			weapons[i]["reserve"] = mini(weapons[i]["reserve"] + bonus_reserve, weapons[i]["reserve_max"])
			if not was_unlocked:
				weapons[i]["mag"] = weapons[i]["mag_size"]
				select_weapon(i)
				return "Unlocked " + weapons[i]["name"] + "!"
			emit_signal("ammo_changed")
			return "+" + str(bonus_reserve) + " " + weapons[i]["name"] + " Ammo"
	return "Collected Supplies"

func refill_all_ammo() -> void:
	for w in weapons:
		if w["unlocked"]:
			w["reserve"] = mini(w["reserve"] + w["mag_size"] * 2, w["reserve_max"])
	emit_signal("ammo_changed")

func damage_player(amount: float) -> void:
	if is_game_over or not is_game_started:
		return
	health = maxf(0.0, health - amount)
	emit_signal("health_changed", health, max_health)
	AudioSynth.play_sfx("player_hurt", -4.0)
	if health <= 0.0:
		is_game_over = true
		emit_signal("game_over_triggered")

func heal_player(amount: float) -> void:
	health = minf(max_health, health + amount)
	emit_signal("health_changed", health, max_health)

func add_kill(points: int = 100) -> void:
	kills += 1
	score += points
	emit_signal("score_changed", score, kills)
	emit_signal("hitmarker_triggered", true)
	AudioSynth.play_sfx("kill", -4.0)

func push_notice(text: String, color: Color = Color(0.95, 0.95, 0.98)) -> void:
	emit_signal("notification_pushed", text, color)

func update_outpost_progress() -> void:
	var cleared_count := 0
	for op in outposts:
		if op["remaining"] <= 0 and not op["cleared"]:
			op["cleared"] = true
			score += 350
			emit_signal("score_changed", score, kills)
			AudioSynth.play_sfx("quest_complete", -2.0)
			push_notice("Outpost Secured: " + op["name"] + " (+350 pts)", Color(0.35, 0.95, 0.55))
		if op["cleared"]:
			cleared_count += 1
	if outposts.size() > 0 and cleared_count == outposts.size() and not all_outposts_cleared:
		all_outposts_cleared = true
		score += 1000
		emit_signal("score_changed", score, kills)
		push_notice("ALL OUTPOSTS SECURED! Horizon District liberated! (+1000 pts)", Color(1.0, 0.85, 0.25))
	emit_signal("mission_updated")

func get_nearest_active_objective(from_pos: Vector3) -> Dictionary:
	var best_dist := 1e9
	var best := {}
	for op in outposts:
		if not op["cleared"]:
			var d := from_pos.distance_to(op["center"])
			if d < best_dist:
				best_dist = d
				best = {"label": "%s (%d left)" % [op["name"], op["remaining"]], "pos": op["center"], "dist": d}
	if best.is_empty():
		for npc in active_npcs:
			if is_instance_valid(npc) and npc.get("is_quest_giver"):
				var d := from_pos.distance_to(npc.global_position)
				best = {"label": "Report to Commander Vance", "pos": npc.global_position, "dist": d}
				break
	return best

static func calibrate_realistic_materials(node: Node, _is_metal_prop: bool = false) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s_idx in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s_idx)
				if mat is StandardMaterial3D:
					var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					# Preserve Blender-baked PBR ORM/normal textures; only guard clipped albedo white
					var c := sm.albedo_color
					var max_ch := maxf(c.r, maxf(c.g, c.b))
					if max_ch > 0.88 and not sm.emission_enabled:
						c = c * (0.86 / max_ch)
						sm.albedo_color = c
					if sm.albedo_texture == null:
						sm.roughness = clampf(sm.roughness, 0.35 if _is_metal_prop else 0.78, 0.96)
						sm.metallic_specular = 0.45 if _is_metal_prop else 0.18
					mi.set_surface_override_material(s_idx, sm)
	for child in node.get_children():
		calibrate_realistic_materials(child, _is_metal_prop)

var _mixamo_lib: AnimationLibrary = null
const MIXAMO_LOOP_CLIPS := ["Idle", "IdleAim", "RifleIdle", "Walk", "WalkBack", "StrafeLeft", "StrafeRight", "Run", "Sprint", "RifleRun", "CrouchIdle", "CrouchWalk"]

func attach_mixamo_animations(anim_player: AnimationPlayer) -> bool:
	if not is_instance_valid(anim_player):
		return false
	if anim_player.has_animation_library("mixamo"):
		return true
	if _mixamo_lib == null:
		var path := "res://assets/animations/mixamo_humanoid.glb"
		if not ResourceLoader.exists(path):
			return false
		var ps := load(path) as PackedScene
		if not ps:
			return false
		var inst := ps.instantiate()
		var src_ap: AnimationPlayer = null
		var stack: Array[Node] = [inst]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is AnimationPlayer:
				src_ap = cur as AnimationPlayer
				break
			for c in cur.get_children():
				stack.append(c)
		if src_ap and src_ap.has_animation_library(""):
			_mixamo_lib = src_ap.get_animation_library("").duplicate(true) as AnimationLibrary
			for anim_name in _mixamo_lib.get_animation_list():
				var anim := _mixamo_lib.get_animation(anim_name)
				if anim:
					anim.loop_mode = Animation.LOOP_LINEAR if String(anim_name) in MIXAMO_LOOP_CLIPS else Animation.LOOP_NONE
		inst.free()
	if _mixamo_lib != null:
		anim_player.add_animation_library("mixamo", _mixamo_lib)
		return true
	return false

