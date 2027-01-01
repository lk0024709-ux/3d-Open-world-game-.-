extends Node3D

@export var day_night_controller_path: NodePath

const NPC_SCRIPT := preload("res://scripts/npc_character.gd")
const PICKUP_SCRIPT := preload("res://scripts/pickup.gd")
const BARREL_SCRIPT := preload("res://scripts/explosive_barrel.gd")

const WORLD_HALF := 210.0
const CHUNK_SIZE := 60.0
const CHUNK_MIN := -3
const CHUNK_MAX := 3
const CHUNK_GRID_N := 14

const LOAD_DIST := 118.0
const UNLOAD_DIST := 152.0
const DETAIL_DIST := 78.0
const LAKE_LOAD_DIST := 155.0
const LAKE_UNLOAD_DIST := 185.0

const LAKE_CENTER := Vector2(126.0, 34.0)
const LAKE_RADIUS := 30.0
const WATER_LEVEL := -0.45

# Shared resources cached once for all streamed chunks
var _tex: Dictionary = {}
var _dn: Node = null
var _terrain_mat: ShaderMaterial = null
var _lamp_pole_mat: StandardMaterial3D = null
var _lamp_bulb_mat: StandardMaterial3D = null
var _tall_meshes: Array[Mesh] = []
var _med_meshes: Array[Mesh] = []
var _boulder_meshes: Array[Mesh] = []
var _tuft_mesh_grass: Mesh = null
var _tuft_mesh_flower: Mesh = null

# Chunk data buckets (tiny Transform3D / dict arrays, zero GLB RAM until loaded!)
var _chunk_buildings: Dictionary = {}
var _chunk_props: Dictionary = {}
var _chunk_lamps: Dictionary = {}
var _chunk_trees_tall: Dictionary = {}
var _chunk_trees_med: Dictionary = {}
var _chunk_boulders: Dictionary = {}
var _chunk_grass: Dictionary = {}
var _chunk_flowers: Dictionary = {}

# Live chunk state
var _loaded_chunks: Dictionary = {} # Vector2i -> { "root": Node3D, "grass": Array[MultiMeshInstance3D], "lights": Array[OmniLight3D] }
var _lake_root: Node3D = null
var _lake_lights: Array[OmniLight3D] = []
var _lake_foliage: Array[MultiMeshInstance3D] = []
var _stream_accum: float = 0.0
var _world_ready: bool = false

func _ready() -> void:
	rebuild_world()

func _hash2(ix: int, iz: int) -> float:
	var n := sin(float(ix) * 127.1 + float(iz) * 311.7) * 43758.5453123
	return n - floor(n)

func _vnoise(x: float, z: float) -> float:
	var ix := int(floor(x))
	var iz := int(floor(z))
	var fx := x - float(ix)
	var fz := z - float(iz)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fz = fz * fz * (3.0 - 2.0 * fz)
	var a := _hash2(ix, iz)
	var b := _hash2(ix + 1, iz)
	var c := _hash2(ix, iz + 1)
	var d := _hash2(ix + 1, iz + 1)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)

func _ridged_mountain(x: float, z: float) -> float:
	var p := Vector2(x * 0.015, z * 0.015)
	var v1 := 1.0 - absf(_vnoise(p.x, p.y) * 2.0 - 1.0)
	var v2 := 1.0 - absf(_vnoise(p.x * 2.3 + 4.1, p.y * 2.3 - 2.7) * 2.0 - 1.0)
	var v3 := 1.0 - absf(_vnoise(p.x * 4.8 - 1.9, p.y * 4.8 + 5.3) * 2.0 - 1.0)
	return v1 * v1 * 0.58 + v2 * v2 * 0.28 + v3 * 0.14

func get_terrain_height(x: float, z: float) -> float:
	var max_abs := maxf(absf(x), absf(z))
	var radial_d := Vector2(x, z).length()
	var base_h := 0.0

	if max_abs > 92.0:
		var roll := (_vnoise(x * 0.025 + 7.0, z * 0.025 + 3.0) - 0.35) * 8.0
		var hill_k := clampf((max_abs - 92.0) / 42.0, 0.0, 1.0)
		base_h = maxf(0.0, roll) * hill_k

		if radial_d > 134.0:
			var ridge_k := pow(clampf((radial_d - 134.0) / 68.0, 0.0, 1.0), 1.38)
			var mtn := _ridged_mountain(x, z) * 48.0
			base_h += mtn * ridge_k

		var camp_d := Vector2(x + 104.0, z + 98.0).length()
		if camp_d < 24.0:
			var ck := smoothstep(13.0, 24.0, camp_d)
			base_h = lerpf(4.4, base_h, ck)

	var cabin_d := Vector2(x - 95.0, z - 22.0).length()
	if cabin_d < 13.0:
		base_h = lerpf(0.35, base_h, smoothstep(6.0, 13.0, cabin_d))

	var lake_d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
	if lake_d < LAKE_RADIUS + 12.0:
		var basin := clampf(1.0 - lake_d / (LAKE_RADIUS + 5.0), 0.0, 1.0)
		base_h = lerpf(base_h, -3.6, smoothstep(0.0, 1.0, basin))

	if absf(x) < 56.0 and z < -82.0 and z > -162.0:
		var tx_k := smoothstep(42.0, 56.0, absf(x))
		var tz_s := smoothstep(-90.0, -82.0, z)
		var tz_n := smoothstep(-154.0, -162.0, z)
		var blend := clampf(maxf(tx_k, maxf(tz_s, tz_n)), 0.0, 1.0)
		base_h = lerpf(0.0, base_h, blend)

	if absf(x) < 82.0 and z < -154.0 and z > -196.0:
		var rx_k := 1.0 - smoothstep(52.0, 82.0, absf(x))
		var rz_k := smoothstep(-154.0, -162.0, z) * (1.0 - smoothstep(-184.0, -196.0, z))
		var river_k := rx_k * rz_k
		base_h = lerpf(base_h, -2.5, river_k)
	return base_h

func _pos_to_chunk(x: float, z: float) -> Vector2i:
	var cx := clampi(int(floor((x + WORLD_HALF) / CHUNK_SIZE)) + CHUNK_MIN, CHUNK_MIN, CHUNK_MAX)
	var cz := clampi(int(floor((z + WORLD_HALF) / CHUNK_SIZE)) + CHUNK_MIN, CHUNK_MIN, CHUNK_MAX)
	return Vector2i(cx, cz)

func _chunk_center(ck: Vector2i) -> Vector2:
	return Vector2(float(ck.x) * CHUNK_SIZE, float(ck.y) * CHUNK_SIZE)

func _append_bucket(dict: Dictionary, ck: Vector2i, item: Variant) -> void:
	if not dict.has(ck):
		dict[ck] = []
	(dict[ck] as Array).append(item)

func _init_shared_resources() -> void:
	_tex = TextureGen.get_textures()
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv_g = v_world_pos.xz * 0.22;
	vec2 uv_macro = v_world_pos.xz * 0.028;
	vec2 uv_r = v_world_pos.xz * 0.14 + vec2(v_world_pos.y * 0.10, 0.0);
	vec2 uv_s = v_world_pos.xz * 0.15;

	vec3 g_col = texture(grass_albedo, uv_g).rgb;
	vec3 g_macro = texture(grass_albedo, uv_macro).rgb;
	g_col = mix(g_col * 0.88, g_col * (0.78 + g_macro.g * 1.15), 0.65);

	vec3 r_col = texture(rock_albedo, uv_r).rgb;
	vec3 s_col = texture(snow_albedo, uv_s).rgb;

	vec3 g_nrm = texture(grass_normal, uv_g).rgb;
	vec3 r_nrm = texture(rock_normal, uv_r).rgb;

	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);
	float rock_mix = smoothstep(0.16, 0.36, slope);
	float snow_mix = smoothstep(21.5, 29.0, v_world_pos.y) * (1.0 - smoothstep(0.36, 0.62, slope));
	float shore_mix = 1.0 - smoothstep(-0.35, 0.55, v_world_pos.y);

	float trail_dist = abs(v_world_pos.z - 34.0) + smoothstep(98.0, 108.0, v_world_pos.x) * 6.0;
	float trail_k = (1.0 - smoothstep(1.2, 2.8, trail_dist)) * step(54.0, v_world_pos.x) * step(v_world_pos.x, 100.0);

	vec3 col = mix(g_col, r_col, rock_mix);
	col = mix(col, vec3(0.24, 0.20, 0.14), trail_k * 0.72);
	col = mix(col, r_col * 0.78, shore_mix * 0.80);
	col = mix(col, s_col, snow_mix);

	ALBEDO = col;
	NORMAL_MAP = mix(g_nrm, r_nrm, max(rock_mix, shore_mix * 0.65));
	NORMAL_MAP_DEPTH = 0.82;
	ROUGHNESS = mix(0.90, 0.96, rock_mix);
	SPECULAR = 0.14;
}
"""
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = shader
	_terrain_mat.set_shader_parameter("grass_albedo", _tex["grass_albedo"])
	_terrain_mat.set_shader_parameter("grass_normal", _tex["grass_normal"])
	_terrain_mat.set_shader_parameter("rock_albedo", _tex["rock_albedo"])
	_terrain_mat.set_shader_parameter("rock_normal", _tex["rock_normal"])
	_terrain_mat.set_shader_parameter("snow_albedo", _tex["snow_albedo"])

	_lamp_pole_mat = StandardMaterial3D.new()
	_lamp_pole_mat.albedo_color = Color(0.14, 0.15, 0.18)
	_lamp_pole_mat.metallic = 0.65
	_lamp_pole_mat.roughness = 0.42

	_lamp_bulb_mat = StandardMaterial3D.new()
	_lamp_bulb_mat.albedo_color = Color(1.0, 0.90, 0.65)
	_lamp_bulb_mat.emission_enabled = true
	_lamp_bulb_mat.emission = Color(1.0, 0.82, 0.45)
	_lamp_bulb_mat.emission_energy_multiplier = 2.4

	_tall_meshes = _extract_all_meshes("res://assets/models/props/pine_tall.glb")
	_med_meshes = _extract_all_meshes("res://assets/models/props/pine_med.glb")
	_boulder_meshes = _extract_all_meshes("res://assets/models/props/boulder_mossy.glb")
	_tuft_mesh_grass = _build_crossed_tuft_mesh(0.95, 0.78, _tex["grass_tuft"])
	_tuft_mesh_flower = _build_crossed_tuft_mesh(0.80, 0.96, _tex["flower_tuft"])

func rebuild_world() -> void:
	_world_ready = false
	for c in get_children():
		c.queue_free()
	_loaded_chunks.clear()
	_lake_root = null
	_lake_lights.clear()
	_lake_foliage.clear()
	_chunk_buildings.clear()
	_chunk_props.clear()
	_chunk_lamps.clear()
	_chunk_trees_tall.clear()
	_chunk_trees_med.clear()
	_chunk_boulders.clear()
	_chunk_grass.clear()
	_chunk_flowers.clear()

	GameState.building_footprints.clear()
	GameState.outposts.clear()
	GameState.active_enemies.clear()
	GameState.active_npcs.clear()
	GameState.active_pickups.clear()
	GameState.active_barrels.clear()
	AutoGraphics.clear_grass_multimeshes()

	_dn = null
	if day_night_controller_path != NodePath():
		_dn = get_node_or_null(day_night_controller_path)
	if _dn and _dn.has_method("clear_street_lights"):
		_dn.clear_street_lights()

	_init_shared_resources()
	_prepare_chunk_buckets()
	_build_roads_and_plaza(_tex)

	# Synchronously build only the central 3x3 chunks around spawn for instant low-RAM startup!
	for cz in range(-1, 2):
		for cx in range(-1, 2):
			_load_chunk(Vector2i(cx, cz), Vector2(0.0, 14.0))

	_build_outposts_and_enemies()
	_build_friendly_npcs()
	_build_world_pickups()
	AutoGraphics.active_chunk_count = _loaded_chunks.size()
	_world_ready = true

func _prepare_chunk_buckets() -> void:
	# 1. Town Buildings (all footprints stored globally for radar; GLB meshes streamed per chunk!)
	var building_specs := [
		{"path": "res://assets/models/buildings/Building1_Large.glb", "pos": Vector3(-28, 0, -28), "rot": 0.0, "scale": 2.4, "foot": Vector2(19, 8)},
		{"path": "res://assets/models/buildings/Building2_Large.glb", "pos": Vector3(-28, 0, -74), "rot": 180.0, "scale": 2.4, "foot": Vector2(14, 7)},
		{"path": "res://assets/models/buildings/Building3_Small.glb", "pos": Vector3(-74, 0, -28), "rot": 90.0, "scale": 2.4, "foot": Vector2(11, 8)},
		{"path": "res://assets/models/buildings/Building3_Big.glb", "pos": Vector3(28, 0, -28), "rot": 0.0, "scale": 2.4, "foot": Vector2(12, 11)},
		{"path": "res://assets/models/buildings/Building4.glb", "pos": Vector3(28, 0, -74), "rot": 180.0, "scale": 2.4, "foot": Vector2(12, 10)},
		{"path": "res://assets/models/buildings/Building1_Small.glb", "pos": Vector3(74, 0, -28), "rot": -90.0, "scale": 2.4, "foot": Vector2(9, 7)},
		{"path": "res://assets/models/buildings/Building2_Small.glb", "pos": Vector3(28, 0, 28), "rot": 180.0, "scale": 2.4, "foot": Vector2(9, 7)},
		{"path": "res://assets/models/buildings/Building1_Large.glb", "pos": Vector3(74, 0, 28), "rot": -90.0, "scale": 2.4, "foot": Vector2(8, 19)},
		{"path": "res://assets/models/buildings/Building4.glb", "pos": Vector3(28, 0, 74), "rot": 0.0, "scale": 2.4, "foot": Vector2(12, 10)},
		{"path": "res://assets/models/buildings/House1.glb", "pos": Vector3(-26, 0, 26), "rot": 180.0, "scale": 2.5, "foot": Vector2(10, 7)},
		{"path": "res://assets/models/buildings/House2.glb", "pos": Vector3(-26, 0, 74), "rot": 0.0, "scale": 2.5, "foot": Vector2(9, 8)},
		{"path": "res://assets/models/buildings/House1.glb", "pos": Vector3(-74, 0, 28), "rot": 90.0, "scale": 2.5, "foot": Vector2(7, 10)},
		{"path": "res://assets/models/buildings/House2.glb", "pos": Vector3(74, 0, 74), "rot": -90.0, "scale": 2.5, "foot": Vector2(8, 9)},
	]
	for spec in building_specs:
		var p: Vector3 = spec["pos"]
		_append_bucket(_chunk_buildings, _pos_to_chunk(p.x, p.z), spec)
		GameState.building_footprints.append({"pos": p, "size": spec["foot"]})

	# 2. Vehicles, Benches, and Road Barriers
	var prop_specs := [
		{"p": "res://assets/models/props/car_sedan.glb", "pos": Vector3(4.2, 0.02, 26.0), "rot": 0.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/car_suv.glb", "pos": Vector3(-4.2, 0.02, -32.0), "rot": 180.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/truck_pickup.glb", "pos": Vector3(36.0, 0.02, -4.0), "rot": -90.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/car_sedan.glb", "pos": Vector3(-34.0, 0.02, 4.0), "rot": 90.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/car_suv.glb", "pos": Vector3(54.0, 0.02, 40.0), "rot": 180.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/truck_pickup.glb", "pos": Vector3(-54.0, 0.02, -42.0), "rot": 0.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/car_sedan.glb", "pos": Vector3(14.0, 0.02, 54.0), "rot": 90.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/car_suv.glb", "pos": Vector3(92.0, 0.02, 16.0), "rot": -30.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/bench_park.glb", "pos": Vector3(-9.5, 0.05, 0.0), "rot": -90.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/bench_park.glb", "pos": Vector3(9.5, 0.05, 0.0), "rot": 90.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/bench_park.glb", "pos": Vector3(0.0, 0.05, -9.5), "rot": 180.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/bench_park.glb", "pos": Vector3(0.0, 0.05, 9.5), "rot": 0.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/concrete_barrier.glb", "pos": Vector3(-42.0, 0.02, -59.5), "rot": 0.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/concrete_barrier.glb", "pos": Vector3(42.0, 0.02, -59.5), "rot": 0.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/concrete_barrier.glb", "pos": Vector3(-42.0, 0.02, 59.5), "rot": 0.0, "sc": Vector3.ONE, "col": true},
		{"p": "res://assets/models/props/concrete_barrier.glb", "pos": Vector3(42.0, 0.02, 59.5), "rot": 0.0, "sc": Vector3.ONE, "col": true},
	]
	for ps in prop_specs:
		var pp: Vector3 = ps["pos"]
		_append_bucket(_chunk_props, _pos_to_chunk(pp.x, pp.z), ps)

	# 3. Streetlamps
	var lamp_positions := [
		Vector3(7.5, 0, 18), Vector3(-7.5, 0, -18),
		Vector3(18, 0, 7.5), Vector3(-18, 0, -7.5),
		Vector3(7.5, 0, 44), Vector3(-7.5, 0, -44),
		Vector3(44, 0, 7.5), Vector3(-44, 0, -7.5),
	]
	for lp in lamp_positions:
		_append_bucket(_chunk_lamps, _pos_to_chunk(lp.x, lp.z), lp)

	# 4. Deterministic 340 Pine Trees & 65 Boulders bucketed per chunk
	var rng := RandomNumberGenerator.new()
	rng.seed = 42077
	var total_trees := 0
	var attempts := 0
	while total_trees < 340 and attempts < 2200:
		attempts += 1
		var rx := rng.randf_range(-190.0, 190.0)
		var rz := rng.randf_range(-190.0, 190.0)
		if absf(rx) < 15.0 or absf(rz) < 15.0:
			continue
		if absf(absf(rx) - 54.0) < 12.0 or absf(absf(rz) - 54.0) < 12.0:
			continue
		if Vector2(rx - LAKE_CENTER.x, rz - LAKE_CENTER.y).length() < LAKE_RADIUS + 4.5:
			continue
		if absf(rx) < 84.0 and absf(rz) < 84.0 and rng.randf() < 0.72:
			continue
		if absf(rx) < 52.0 and rz < -84.0 and rz > -192.0:
			continue
		if Vector2(rx + 104.0, rz + 98.0).length() < 20.0:
			continue
		if Vector2(rx - 95.0, rz - 22.0).length() < 11.0:
			continue
		var ry := get_terrain_height(rx, rz)
		if ry > 22.5 or ry < WATER_LEVEL + 0.25:
			continue
		var sc := rng.randf_range(0.85, 1.55)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(rx, ry - 0.15, rz))
		var ck := _pos_to_chunk(rx, rz)
		if rng.randf() < 0.55:
			_append_bucket(_chunk_trees_tall, ck, xf)
		else:
			_append_bucket(_chunk_trees_med, ck, xf)
		total_trees += 1

	for _b in range(65):
		var bx := rng.randf_range(-175.0, 175.0)
		var bz := rng.randf_range(-175.0, 175.0)
		if absf(bx) < 16.0 or absf(bz) < 16.0:
			continue
		if absf(absf(bx) - 54.0) < 11.0 or absf(absf(bz) - 54.0) < 11.0:
			continue
		if absf(bx) < 78.0 and absf(bz) < 78.0:
			continue
		if absf(bx) < 54.0 and bz < -84.0 and bz > -192.0:
			continue
		var by := get_terrain_height(bx, bz)
		if by < WATER_LEVEL + 0.1:
			continue
		var bsc := rng.randf_range(0.9, 2.6)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(bsc, bsc * 0.85, bsc)), Vector3(bx, by + 0.2 * bsc, bz))
		_append_bucket(_chunk_boulders, _pos_to_chunk(bx, bz), xf)

	# 5. Deterministic 1200 Grass Tufts & Wildflowers bucketed per chunk
	var grng := RandomNumberGenerator.new()
	grng.seed = 99123
	var total_grass := 0
	var g_attempts := 0
	while total_grass < 1200 and g_attempts < 5200:
		g_attempts += 1
		var x := grng.randf_range(-165.0, 165.0)
		var z := grng.randf_range(-165.0, 165.0)
		if absf(x) < 12.0 or absf(z) < 12.0:
			continue
		if absf(absf(x) - 54.0) < 8.5 or absf(absf(z) - 54.0) < 8.5:
			continue
		if absf(x) < 46.0 and z < -86.0 and z > -162.0:
			continue
		var y := get_terrain_height(x, z)
		if y < WATER_LEVEL + 0.12 or y > 12.0:
			continue
		var sc := grng.randf_range(0.75, 1.45)
		var xf := Transform3D(Basis(Vector3.UP, grng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(x, y + 0.34 * sc, z))
		var ck := _pos_to_chunk(x, z)
		if grng.randf() < 0.22:
			_append_bucket(_chunk_flowers, ck, xf)
		else:
			_append_bucket(_chunk_grass, ck, xf)
		total_grass += 1

func _process(delta: float) -> void:
	if not _world_ready or GameState.is_paused:
		return
	_stream_accum += delta
	if _stream_accum < 0.16:
		return
	_stream_accum = 0.0

	var p := GameState.player_node
	if not is_instance_valid(p):
		return
	var p2 := Vector2(p.global_position.x, p.global_position.z)

	var load_d := AutoGraphics.chunk_load_dist
	var unload_d := AutoGraphics.chunk_unload_dist
	var detail_d := AutoGraphics.grass_detail_dist

	# 1. Unload at most ONE distant chunk per tick (> unload_d) to free RAM/VRAM smoothly
	var furthest_ck := Vector2i(99, 99)
	var furthest_d := -1.0
	for k in _loaded_chunks.keys():
		var ck: Vector2i = k
		var d := p2.distance_to(_chunk_center(ck))
		if d > unload_d and d > furthest_d:
			furthest_d = d
			furthest_ck = ck
		else:
			var entry: Dictionary = _loaded_chunks[ck]
			var show_grass := d <= detail_d
			var gm_list: Array = entry["grass"]
			for gm in gm_list:
				if is_instance_valid(gm) and (gm as MultiMeshInstance3D).visible != show_grass:
					(gm as MultiMeshInstance3D).visible = show_grass
	if furthest_d > unload_d:
		_unload_chunk(furthest_ck)

	# 2. Load at most ONE closest missing chunk per tick (<= load_d) — zero frame hitch!
	var best_ck := Vector2i(99, 99)
	var best_d := load_d + 1.0
	for cz in range(CHUNK_MIN, CHUNK_MAX + 1):
		for cx in range(CHUNK_MIN, CHUNK_MAX + 1):
			var ck := Vector2i(cx, cz)
			if _loaded_chunks.has(ck):
				continue
			var d := p2.distance_to(_chunk_center(ck))
			if d <= load_d and d < best_d:
				best_d = d
				best_ck = ck
	if best_d <= load_d:
		_load_chunk(best_ck, p2)

	# 3. Stream Alpine Lake + Waterfall + Cabin Oasis Landmark cleanly as one unit
	var lake_d := p2.distance_to(LAKE_CENTER)
	var lake_load_d := maxf(LAKE_LOAD_DIST, load_d + 18.0)
	var lake_unload_d := maxf(LAKE_UNLOAD_DIST, unload_d + 22.0)
	if lake_d <= lake_load_d and not is_instance_valid(_lake_root):
		_build_lake_and_dock(_tex, _dn)
	elif lake_d > lake_unload_d and is_instance_valid(_lake_root):
		_unload_lake()

	AutoGraphics.active_chunk_count = _loaded_chunks.size()

func _load_chunk(ck: Vector2i, player_xz: Vector2) -> void:
	if _loaded_chunks.has(ck):
		return
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [ck.x, ck.y]
	add_child(root)

	var grass_list: Array[MultiMeshInstance3D] = []
	var light_list: Array[OmniLight3D] = []

	# Terrain mesh + local small trimesh collider (392 tris!)
	_build_chunk_terrain(root, ck)

	# Buildings (GLB + fast primitive BoxShape3D collider)
	if _chunk_buildings.has(ck):
		var b_list: Array = _chunk_buildings[ck]
		for spec in b_list:
			var path: String = spec["path"]
			if not ResourceLoader.exists(path):
				continue
			var ps := load(path) as PackedScene
			if not ps:
				continue
			var inst := ps.instantiate() as Node3D
			inst.position = spec["pos"]
			inst.rotation_degrees.y = spec["rot"]
			var s: float = spec["scale"]
			inst.scale = Vector3(s, s, s)
			root.add_child(inst)
			GameState.calibrate_realistic_materials(inst, false)
			var foot: Vector2 = spec["foot"]
			var sb := StaticBody3D.new()
			sb.collision_layer = 1
			sb.position = spec["pos"] + Vector3(0.0, 7.0, 0.0)
			var col := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(foot.x, 14.0, foot.y)
			col.shape = bs
			sb.add_child(col)
			root.add_child(sb)

	# Vehicles, Benches, Barriers
	if _chunk_props.has(ck):
		var p_list: Array = _chunk_props[ck]
		for ps in p_list:
			_spawn_prop_in(root, ps["p"], ps["pos"], ps["rot"], ps["sc"], ps["col"])

	# Streetlamps
	if _chunk_lamps.has(ck):
		var l_list: Array = _chunk_lamps[ck]
		for lp in l_list:
			var lroot := Node3D.new()
			lroot.position = lp
			root.add_child(lroot)
			var pole := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 0.08
			pm.bottom_radius = 0.12
			pm.height = 4.6
			pm.material = _lamp_pole_mat
			pole.mesh = pm
			pole.position = Vector3(0, 2.3, 0)
			lroot.add_child(pole)
			var bulb := MeshInstance3D.new()
			var bm := SphereMesh.new()
			bm.radius = 0.24
			bm.material = _lamp_bulb_mat
			bulb.mesh = bm
			bulb.position = Vector3(0, 4.7, 0)
			bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			lroot.add_child(bulb)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.82, 0.50)
			light.light_energy = 2.0
			light.omni_range = 16.0
			light.position = Vector3(0, 4.5, 0)
			light.visible = false
			lroot.add_child(light)
			light_list.append(light)
			if _dn and _dn.has_method("register_street_light"):
				_dn.register_street_light(light)

	# Trees & Boulders (per-chunk MultiMesh, zero shadows, 155m culling)
	if _chunk_trees_tall.has(ck):
		var txf: Array = _chunk_trees_tall[ck]
		for m_i in range(_tall_meshes.size()):
			_add_static_multimesh_in(root, "PineTall_%d" % m_i, _tall_meshes[m_i], txf, 165.0)
	if _chunk_trees_med.has(ck):
		var mxf: Array = _chunk_trees_med[ck]
		for m_i in range(_med_meshes.size()):
			_add_static_multimesh_in(root, "PineMed_%d" % m_i, _med_meshes[m_i], mxf, 165.0)
	if _chunk_boulders.has(ck):
		var bxf: Array = _chunk_boulders[ck]
		for b_i in range(_boulder_meshes.size()):
			_add_static_multimesh_in(root, "Boulder_%d" % b_i, _boulder_meshes[b_i], bxf, 160.0)

	# Grass & Wildflowers (detail culled past GPU tier grass_detail_dist)
	var show_grass := player_xz.distance_to(_chunk_center(ck)) <= AutoGraphics.grass_detail_dist
	if _chunk_grass.has(ck):
		var gm := _add_foliage_multimesh_in(root, "Grass", _tuft_mesh_grass, _chunk_grass[ck])
		if gm:
			gm.visible = show_grass
			grass_list.append(gm)
	if _chunk_flowers.has(ck):
		var fm := _add_foliage_multimesh_in(root, "Flowers", _tuft_mesh_flower, _chunk_flowers[ck])
		if fm:
			fm.visible = show_grass
			grass_list.append(fm)

	_loaded_chunks[ck] = {"root": root, "grass": grass_list, "lights": light_list}

func _unload_chunk(ck: Vector2i) -> void:
	if not _loaded_chunks.has(ck):
		return
	var entry: Dictionary = _loaded_chunks[ck]
	var lights: Array = entry["lights"]
	if _dn and _dn.has_method("unregister_street_light"):
		for l in lights:
			if is_instance_valid(l):
				_dn.unregister_street_light(l)
	var grasses: Array = entry["grass"]
	for gm in grasses:
		if is_instance_valid(gm):
			AutoGraphics.unregister_grass_multimesh(gm)
	var r: Node3D = entry["root"]
	if is_instance_valid(r):
		r.queue_free()
	_loaded_chunks.erase(ck)

func _build_chunk_terrain(parent_node: Node3D, ck: Vector2i) -> void:
	var x0 := (float(ck.x) - 0.5) * CHUNK_SIZE
	var z0 := (float(ck.y) - 0.5) * CHUNK_SIZE
	var step := CHUNK_SIZE / float(CHUNK_GRID_N)
	var eps := 0.8

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var norms: Array[Vector3] = []
	verts.resize((CHUNK_GRID_N + 1) * (CHUNK_GRID_N + 1))
	norms.resize((CHUNK_GRID_N + 1) * (CHUNK_GRID_N + 1))
	for iz in range(CHUNK_GRID_N + 1):
		for ix in range(CHUNK_GRID_N + 1):
			var wx := x0 + float(ix) * step
			var wz := z0 + float(iz) * step
			var idx := iz * (CHUNK_GRID_N + 1) + ix
			verts[idx] = Vector3(wx, get_terrain_height(wx, wz), wz)
			var hx := get_terrain_height(wx + eps, wz) - get_terrain_height(wx - eps, wz)
			var hz := get_terrain_height(wx, wz + eps) - get_terrain_height(wx, wz - eps)
			norms[idx] = Vector3(-hx, 2.0 * eps, -hz).normalized()

	for iz in range(CHUNK_GRID_N):
		for ix in range(CHUNK_GRID_N):
			var i0 := iz * (CHUNK_GRID_N + 1) + ix
			var i1 := i0 + 1
			var i2 := i0 + (CHUNK_GRID_N + 1)
			var i3 := i2 + 1
			_add_terrain_tri(st, verts[i0], norms[i0], verts[i1], norms[i1], verts[i2], norms[i2])
			_add_terrain_tri(st, verts[i1], norms[i1], verts[i3], norms[i3], verts[i2], norms[i2])

	st.generate_tangents()
	var mesh := st.commit()
	mesh.surface_set_material(0, _terrain_mat)

	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.create_trimesh_collision()
	parent_node.add_child(mi)

func _add_terrain_tri(st: SurfaceTool, a: Vector3, na: Vector3, b: Vector3, nb: Vector3, c: Vector3, nc: Vector3) -> void:
	st.set_normal(na); st.set_uv(Vector2(a.x * 0.12, a.z * 0.12)); st.add_vertex(a)
	st.set_normal(nb); st.set_uv(Vector2(b.x * 0.12, b.z * 0.12)); st.add_vertex(b)
	st.set_normal(nc); st.set_uv(Vector2(c.x * 0.12, c.z * 0.12)); st.add_vertex(c)

func _build_lake_and_dock(tex: Dictionary, dn: Node) -> void:
	if is_instance_valid(_lake_root):
		return
	_lake_root = Node3D.new()
	_lake_root.name = "AlpineLakeOasis"
	add_child(_lake_root)
	_lake_lights.clear()
	_lake_foliage.clear()

	var water_shader := Shader.new()
	water_shader.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 uv1 = UV * 6.5 + vec2(TIME * 0.024, TIME * 0.017);
	vec2 uv2 = UV * 8.4 + vec2(-TIME * 0.019, TIME * 0.028);
	vec3 n1 = texture(water_normal, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(water_normal, uv2).rgb * 2.0 - 1.0;
	vec3 nrm = normalize(n1 + n2);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec3 deep_col = vec3(0.025, 0.15, 0.20);
	vec3 sky_refl = vec3(0.45, 0.62, 0.78);
	float edge = smoothstep(0.36, 0.49, length(UV - vec2(0.5)));
	float wf_streak = exp(-pow((UV.y - 0.5) * 9.5, 2.0)) * smoothstep(0.45, 0.90, UV.x + nrm.x * 0.05);
	float glow_streak = exp(-pow((UV.y - 0.36) * 8.0, 2.0)) * (1.0 - smoothstep(0.10, 0.42, UV.x)) * (0.65 + 0.35 * sin(nrm.y * 12.0 + TIME * 2.0));
	vec3 col = mix(deep_col, sky_refl, clamp(fresnel * 0.85 + 0.14, 0.0, 0.92));
	col = mix(col, vec3(0.84, 0.91, 0.96), wf_streak * 0.55);
	col += vec3(0.95, 0.64, 0.26) * glow_streak * 0.45;
	col = mix(col, vec3(0.75, 0.84, 0.88), edge * 0.40);
	ALBEDO = col;
	NORMAL_MAP = nrm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.70;
	ROUGHNESS = 0.06;
	METALLIC = 0.26;
	SPECULAR = 0.82;
	ALPHA = mix(0.90, 0.66, edge);
}
"""
	var wmat := ShaderMaterial.new()
	wmat.shader = water_shader
	wmat.set_shader_parameter("water_normal", tex["water_normal"])

	var water_mi := MeshInstance3D.new()
	water_mi.name = "AlpineLake"
	var pm := PlaneMesh.new()
	pm.size = Vector2(LAKE_RADIUS * 2.15, LAKE_RADIUS * 2.15)
	pm.subdivide_width = 12
	pm.subdivide_depth = 12
	pm.material = wmat
	water_mi.mesh = pm
	water_mi.position = Vector3(LAKE_CENTER.x, WATER_LEVEL, LAKE_CENTER.y)
	_lake_root.add_child(water_mi)

	_spawn_prop_in(_lake_root, "res://assets/models/props/log_cabin.glb", Vector3(LAKE_CENTER.x - 31.0, 0.2, LAKE_CENTER.y - 12.0), -62.0, Vector3(1.1, 1.1, 1.1), true)
	var cabin_light := OmniLight3D.new()
	cabin_light.light_color = Color(1.0, 0.74, 0.36)
	cabin_light.light_energy = 2.4
	cabin_light.omni_range = 16.0
	cabin_light.position = Vector3(LAKE_CENTER.x - 27.5, 2.5, LAKE_CENTER.y - 10.0)
	_lake_root.add_child(cabin_light)

	_spawn_prop_in(_lake_root, "res://assets/models/props/wood_canoe.glb", Vector3(LAKE_CENTER.x - 16.5, WATER_LEVEL + 0.08, LAKE_CENTER.y + 3.2), 28.0, Vector3(1.05, 1.05, 1.05), false)

	var plank_mat := StandardMaterial3D.new()
	plank_mat.albedo_texture = tex["plank_albedo"]
	plank_mat.normal_enabled = true
	plank_mat.normal_texture = tex["plank_normal"]
	plank_mat.normal_scale = 0.85
	plank_mat.roughness = 0.88

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_texture = tex["bark_albedo"]
	post_mat.normal_enabled = true
	post_mat.normal_texture = tex["bark_normal"]
	post_mat.albedo_color = Color(0.62, 0.52, 0.42)
	post_mat.roughness = 0.88

	var rope_mat := StandardMaterial3D.new()
	rope_mat.albedo_color = Color(0.55, 0.45, 0.31)
	rope_mat.roughness = 0.95

	var bridge_col := StaticBody3D.new()
	bridge_col.collision_layer = 1
	bridge_col.position = Vector3(LAKE_CENTER.x - 21.0, 0.28, LAKE_CENTER.y)
	var bcol_shape := CollisionShape3D.new()
	var bbs := BoxShape3D.new()
	bbs.size = Vector3(17.5, 0.26, 3.2)
	bcol_shape.shape = bbs
	bridge_col.add_child(bcol_shape)
	_lake_root.add_child(bridge_col)

	var plank_count := 24
	for i in range(plank_count):
		var t := float(i) / float(plank_count - 1)
		var px := lerpf(-29.5, -12.5, t)
		var sag := -sin(t * PI) * 0.12
		var plank := MeshInstance3D.new()
		var pbm := BoxMesh.new()
		pbm.size = Vector3(0.58, 0.14, 3.1)
		pbm.material = plank_mat
		plank.mesh = pbm
		plank.position = Vector3(LAKE_CENTER.x + px, 0.34 + sag, LAKE_CENTER.y)
		plank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lake_root.add_child(plank)

	var post_xs := [-29.0, -24.8, -20.6, -16.4, -12.6]
	for p_i in range(post_xs.size()):
		var px: float = post_xs[p_i]
		for pz in [-1.45, 1.45]:
			_add_solid_box_in(_lake_root, "BridgePost_%d_%d" % [p_i, int(pz * 10)], Vector3(LAKE_CENTER.x + px, 0.25, LAKE_CENTER.y + pz), Vector3(0.24, 2.3, 0.24), post_mat)
		if p_i < post_xs.size() - 1:
			var nx: float = post_xs[p_i + 1]
			var mid_x := (px + nx) * 0.5
			var seg_len := absf(nx - px)
			for pz in [-1.45, 1.45]:
				_add_flat_slab_in(_lake_root, "RopeTop_%d_%d" % [p_i, int(pz * 10)], Vector3(LAKE_CENTER.x + mid_x, 1.18, LAKE_CENTER.y + pz), Vector3(seg_len, 0.07, 0.07), rope_mat)
				_add_flat_slab_in(_lake_root, "RopeMid_%d_%d" % [p_i, int(pz * 10)], Vector3(LAKE_CENTER.x + mid_x, 0.78, LAKE_CENTER.y + pz), Vector3(seg_len, 0.05, 0.05), rope_mat)

	var lantern_mat := StandardMaterial3D.new()
	lantern_mat.albedo_color = Color(1.0, 0.86, 0.45)
	lantern_mat.emission_enabled = true
	lantern_mat.emission = Color(1.0, 0.78, 0.35)
	lantern_mat.emission_energy_multiplier = 2.6
	for pz in [-1.45, 1.45]:
		_add_flat_slab_in(_lake_root, "DockLantern_%d" % int(pz * 10), Vector3(LAKE_CENTER.x - 12.6, 1.54, LAKE_CENTER.y + pz), Vector3(0.30, 0.34, 0.30), lantern_mat)
		var dl := OmniLight3D.new()
		dl.light_color = Color(1.0, 0.78, 0.40)
		dl.light_energy = 1.9
		dl.omni_range = 14.0
		dl.position = Vector3(LAKE_CENTER.x - 12.6, 1.75, LAKE_CENTER.y + pz)
		_lake_root.add_child(dl)
		_lake_lights.append(dl)
		if dn and dn.has_method("register_street_light"):
			dn.register_street_light(dl)

	_spawn_prop_in(_lake_root, "res://assets/models/props/cliff_gorge.glb", Vector3(LAKE_CENTER.x + 28.0, 5.2, LAKE_CENTER.y - 7.8), 18.0, Vector3(1.15, 1.35, 1.10), true)
	_spawn_prop_in(_lake_root, "res://assets/models/props/cliff_gorge.glb", Vector3(LAKE_CENTER.x + 28.0, 5.5, LAKE_CENTER.y + 7.8), -26.0, Vector3(1.10, 1.40, 1.15), true)
	_spawn_prop_in(_lake_root, "res://assets/models/props/cliff_gorge.glb", Vector3(LAKE_CENTER.x + 32.5, 6.4, LAKE_CENTER.y), 92.0, Vector3(1.30, 1.45, 1.50), true)
	_spawn_prop_in(_lake_root, "res://assets/models/props/boulder_mossy.glb", Vector3(LAKE_CENTER.x + 22.0, WATER_LEVEL + 0.1, LAKE_CENTER.y - 3.6), 40.0, Vector3(1.8, 1.4, 1.7), false)
	_spawn_prop_in(_lake_root, "res://assets/models/props/boulder_mossy.glb", Vector3(LAKE_CENTER.x + 20.5, WATER_LEVEL + 0.0, LAKE_CENTER.y + 2.8), -65.0, Vector3(1.5, 1.2, 1.6), false)

	var wf_shader := Shader.new()
	wf_shader.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	float edge_x = smoothstep(0.0, 0.16, UV.x) * (1.0 - smoothstep(0.84, 1.0, UV.x));
	float stream_split = 0.50 + 0.50 * sin(UV.x * 28.0 + sin(UV.y * 5.0 - TIME * 2.2) * 0.8);
	vec2 uv1 = UV * vec2(3.5, 6.0) - vec2(0.0, TIME * 1.75);
	float n1 = texture(water_normal, uv1).r;
	float foam = smoothstep(0.24, 0.80, n1);
	float splash = smoothstep(0.72, 1.0, UV.y);
	ALBEDO = mix(vec3(0.48, 0.72, 0.86), vec3(0.96, 0.99, 1.0), clamp(foam * 0.85 + splash * 0.65, 0.0, 1.0));
	ROUGHNESS = 0.20;
	ALPHA = clamp(edge_x * (0.48 + stream_split * 0.45 + splash * 0.35), 0.0, 0.92);
}
"""
	var wf_mat := ShaderMaterial.new()
	wf_mat.shader = wf_shader
	wf_mat.set_shader_parameter("water_normal", tex["water_normal"])
	var wf := MeshInstance3D.new()
	var wqm := QuadMesh.new()
	wqm.size = Vector2(6.2, 14.5)
	wqm.material = wf_mat
	wf.mesh = wqm
	wf.position = Vector3(LAKE_CENTER.x + 25.5, 6.2, LAKE_CENTER.y)
	wf.rotation_degrees.y = -90.0
	_lake_root.add_child(wf)

	var rng := RandomNumberGenerator.new()
	rng.seed = 77331
	var broadleaf_mesh := _build_crossed_tuft_mesh(0.96, 0.72, tex["broadleaf_tex"])
	var heliconia_mesh := _build_crossed_tuft_mesh(0.74, 1.05, tex["heliconia_tex"])
	var fern_xf: Array = []
	var heli_xf: Array = []
	for k in range(90):
		var ang := rng.randf() * TAU
		var rad := rng.randf_range(LAKE_RADIUS - 3.5, LAKE_RADIUS + 9.0)
		var lx := LAKE_CENTER.x + cos(ang) * rad
		var lz := LAKE_CENTER.y + sin(ang) * rad
		var ly := get_terrain_height(lx, lz)
		if ly < WATER_LEVEL + 0.05:
			continue
		var sc := rng.randf_range(0.78, 1.25)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(lx, ly + 0.28 * sc, lz))
		if k % 4 == 0:
			heli_xf.append(xf)
		else:
			fern_xf.append(xf)
	var fm := _add_foliage_multimesh_in(_lake_root, "LagoonFerns", broadleaf_mesh, fern_xf)
	var hm := _add_foliage_multimesh_in(_lake_root, "LagoonHeliconias", heliconia_mesh, heli_xf)
	if fm:
		_lake_foliage.append(fm)
	if hm:
		_lake_foliage.append(hm)

func _unload_lake() -> void:
	if _dn and _dn.has_method("unregister_street_light"):
		for l in _lake_lights:
			if is_instance_valid(l):
				_dn.unregister_street_light(l)
	for gm in _lake_foliage:
		if is_instance_valid(gm):
			AutoGraphics.unregister_grass_multimesh(gm)
	_lake_lights.clear()
	_lake_foliage.clear()
	if is_instance_valid(_lake_root):
		_lake_root.queue_free()
	_lake_root = null

func _build_roads_and_plaza(tex: Dictionary) -> void:
	var road_mat := StandardMaterial3D.new()
	road_mat.albedo_texture = tex["asphalt_albedo"]
	road_mat.normal_enabled = true
	road_mat.normal_texture = tex["asphalt_normal"]
	road_mat.normal_scale = 0.72
	road_mat.uv1_scale = Vector3(22, 22, 1)
	road_mat.roughness = 0.92
	road_mat.metallic_specular = 0.14

	var plaza_mat := StandardMaterial3D.new()
	plaza_mat.albedo_texture = tex["stone_albedo"]
	plaza_mat.normal_enabled = true
	plaza_mat.normal_texture = tex["stone_normal"]
	plaza_mat.normal_scale = 0.75
	plaza_mat.uv1_scale = Vector3(12, 12, 1)
	plaza_mat.roughness = 0.88
	plaza_mat.metallic_specular = 0.15

	var sidewalk_mat := StandardMaterial3D.new()
	sidewalk_mat.albedo_texture = tex["sidewalk_albedo"]
	sidewalk_mat.normal_enabled = true
	sidewalk_mat.normal_texture = tex["sidewalk_normal"]
	sidewalk_mat.normal_scale = 0.65
	sidewalk_mat.uv1_scale = Vector3(24, 24, 1)
	sidewalk_mat.roughness = 0.90

	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.84, 0.70, 0.24)
	stripe_mat.roughness = 0.84

	var crosswalk_mat := StandardMaterial3D.new()
	crosswalk_mat.albedo_color = Color(0.76, 0.78, 0.80)
	crosswalk_mat.roughness = 0.85

	_add_flat_slab_in(self, "CentralPlazaTrim", Vector3(0, 0.022, 0), Vector3(31, 0.04, 31), sidewalk_mat)
	_add_flat_slab_in(self, "CentralPlaza", Vector3(0, 0.030, 0), Vector3(27, 0.05, 27), plaza_mat)
	_add_flat_slab_in(self, "Sidewalk_NS", Vector3(0, 0.008, 0), Vector3(14.8, 0.02, 180.0), sidewalk_mat)
	_add_flat_slab_in(self, "Sidewalk_EW", Vector3(0, 0.009, 0), Vector3(180.0, 0.02, 14.8), sidewalk_mat)
	_add_flat_slab_in(self, "Avenue_NS", Vector3(0, 0.017, 0), Vector3(11.0, 0.03, 180.0), road_mat)
	_add_flat_slab_in(self, "Avenue_EW", Vector3(0, 0.018, 0), Vector3(180.0, 0.03, 11.0), road_mat)
	_add_flat_slab_in(self, "Ring_N", Vector3(0, 0.017, -54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab_in(self, "Ring_S", Vector3(0, 0.017, 54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab_in(self, "Ring_W", Vector3(-54.0, 0.017, 0), Vector3(9.0, 0.03, 156.0), road_mat)
	_add_flat_slab_in(self, "Ring_E", Vector3(54.0, 0.017, 0), Vector3(9.0, 0.03, 156.0), road_mat)

	for offset in range(-80, 84, 10):
		if absf(float(offset)) > 17.0:
			_add_flat_slab_in(self, "DashNS_%d" % offset, Vector3(0, 0.035, float(offset)), Vector3(0.24, 0.01, 4.0), stripe_mat)
			_add_flat_slab_in(self, "DashEW_%d" % offset, Vector3(float(offset), 0.035, 0), Vector3(4.0, 0.01, 0.24), stripe_mat)

	for cw in range(-4, 5):
		_add_flat_slab_in(self, "CWN_%d" % cw, Vector3(float(cw) * 1.15, 0.036, -16.5), Vector3(0.55, 0.01, 2.4), crosswalk_mat)
		_add_flat_slab_in(self, "CWS_%d" % cw, Vector3(float(cw) * 1.15, 0.036, 16.5), Vector3(0.55, 0.01, 2.4), crosswalk_mat)
		_add_flat_slab_in(self, "CWW_%d" % cw, Vector3(-16.5, 0.036, float(cw) * 1.15), Vector3(2.4, 0.01, 0.55), crosswalk_mat)
		_add_flat_slab_in(self, "CWE_%d" % cw, Vector3(16.5, 0.036, float(cw) * 1.15), Vector3(2.4, 0.01, 0.55), crosswalk_mat)

	_spawn_prop_in(self, "res://assets/models/props/plaza_fountain.glb", Vector3(0, 0.04, 0), 0.0, Vector3(1.15, 1.15, 1.15), true)
	var fl := OmniLight3D.new()
	fl.light_color = Color(0.28, 0.78, 1.0)
	fl.light_energy = 1.4
	fl.omni_range = 10.0
	fl.position = Vector3(0, 1.6, 0)
	add_child(fl)

func _add_flat_slab_in(parent_node: Node3D, n: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mi)

func _add_solid_box_in(parent_node: Node3D, n: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.name = n
	sb.collision_layer = 1
	sb.position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	col.shape = bs
	sb.add_child(col)
	parent_node.add_child(sb)

func _spawn_prop_in(parent_node: Node3D, path: String, pos: Vector3, rot_deg_y: float, sc: Vector3, with_collision: bool) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if not ps:
		return null
	var inst := ps.instantiate() as Node3D
	inst.position = pos
	inst.rotation_degrees.y = rot_deg_y
	inst.scale = sc
	parent_node.add_child(inst)
	if with_collision:
		_add_trimesh_colliders(inst)
	return inst

func _add_trimesh_colliders(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).create_trimesh_collision()
		for c in node.get_children():
			if c is StaticBody3D:
				c.collision_layer = 1
	for c in node.get_children():
		_add_trimesh_colliders(c)

func _extract_all_meshes(path: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	if not ResourceLoader.exists(path):
		return out
	var ps := load(path) as PackedScene
	if not ps:
		return out
	var inst := ps.instantiate()
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh:
			out.append((cur as MeshInstance3D).mesh)
		for c in cur.get_children():
			stack.append(c)
	inst.free()
	return out

func _add_static_multimesh_in(parent_node: Node3D, node_name: String, mesh: Mesh, transforms: Array, vis_end: float) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis_end
	parent_node.add_child(mmi)

func _build_crossed_tuft_mesh(w: float, h: float, albedo_tex: Texture2D) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ang in [0.0, PI * 0.5]:
		var right := Vector3(cos(ang), 0, sin(ang)) * (w * 0.5)
		var top := Vector3(0, h * 0.5, 0)
		var bot := Vector3(0, -h * 0.5, 0)
		var a := -right + bot
		var b := right + bot
		var c := right + top
		var d := -right + top
		st.set_uv(Vector2(0, 1)); st.add_vertex(a)
		st.set_uv(Vector2(1, 1)); st.add_vertex(b)
		st.set_uv(Vector2(1, 0)); st.add_vertex(c)
		st.set_uv(Vector2(0, 1)); st.add_vertex(a)
		st.set_uv(Vector2(1, 0)); st.add_vertex(c)
		st.set_uv(Vector2(0, 0)); st.add_vertex(d)
	st.generate_normals()
	var m := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = albedo_tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.45
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.85
	mat.metallic_specular = 0.12
	m.surface_set_material(0, mat)
	return m

func _add_foliage_multimesh_in(parent_node: Node3D, node_name: String, mesh: Mesh, transforms: Array) -> MultiMeshInstance3D:
	if transforms.is_empty() or mesh == null:
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 56.0
	parent_node.add_child(mmi)
	AutoGraphics.register_grass_multimesh(mmi)
	return mmi

func _build_outposts_and_enemies() -> void:
	var outpost_defs := [
		{"name": "Industrial Yard", "center": Vector3(84, 0, -78), "count": 4},
		{"name": "Old Suburbs", "center": Vector3(-84, 0, 78), "count": 4},
		{"name": "Hilltop Camp", "center": Vector3(-104, get_terrain_height(-104, -98), -98), "count": 5},
	]
	var raider_models := [
		"res://assets/models/characters_men/Male_Suit.glb",
		"res://assets/models/characters_men/Male_Casual.glb",
		"res://assets/models/characters_women/Female_Alternative.glb",
		"res://assets/models/characters_women/Female_TankTop.glb",
	]
	var barrel_ps := load("res://assets/models/props/fuel_barrel.glb") as PackedScene

	for idx in range(outpost_defs.size()):
		var od: Dictionary = outpost_defs[idx]
		var c: Vector3 = od["center"]
		var count: int = od["count"]
		GameState.outposts.append({
			"name": od["name"],
			"center": c,
			"total": count,
			"remaining": count,
			"cleared": false,
		})

		_spawn_prop_in(self, "res://assets/models/props/watchtower.glb", c + Vector3(-5.5, 0, -5.5), 35.0, Vector3.ONE, true)
		for k in range(4):
			var ang := float(k) * (PI * 0.5) + 0.35
			var cp := c + Vector3(cos(ang) * 7.5, 0, sin(ang) * 7.5)
			cp.y = get_terrain_height(cp.x, cp.z)
			_spawn_prop_in(self, "res://assets/models/props/sandbag_bunker.glb", cp, rad_to_deg(-ang) + 90.0, Vector3(1.15, 1.15, 1.15), true)

			if barrel_ps and k < 2:
				var bp := c + Vector3(cos(ang + 0.55) * 5.2, 0, sin(ang + 0.55) * 5.2)
				bp.y = get_terrain_height(bp.x, bp.z)
				var br := StaticBody3D.new()
				br.set_script(BARREL_SCRIPT)
				br.position = bp
				var bvis := barrel_ps.instantiate()
				br.add_child(bvis)
				var col := CollisionShape3D.new()
				var cyl := CylinderShape3D.new()
				cyl.radius = 0.42
				cyl.height = 1.18
				col.shape = cyl
				col.position = Vector3(0, 0.59, 0)
				br.add_child(col)
				add_child(br)

		for r in range(count):
			var ang := float(r) / float(count) * TAU
			var rp := c + Vector3(cos(ang) * 5.0, 0, sin(ang) * 5.0)
			rp.y = get_terrain_height(rp.x, rp.z) + 0.2
			var enemy := CharacterBody3D.new()
			enemy.set_script(NPC_SCRIPT)
			enemy.is_hostile = true
			enemy.outpost_index = idx
			enemy.model_path = raider_models[(idx + r) % raider_models.size()]
			enemy.display_name = "Raider"
			enemy.patrol_origin = c
			enemy.patrol_radius = 12.0
			enemy.position = rp
			add_child(enemy)

	GameState.emit_signal("mission_updated")

func _build_friendly_npcs() -> void:
	var cmdr := CharacterBody3D.new()
	cmdr.set_script(NPC_SCRIPT)
	cmdr.is_hostile = false
	cmdr.is_quest_giver = true
	cmdr.model_path = "res://assets/models/characters_men/Male_Suit.glb"
	cmdr.display_name = "Commander Vance"
	cmdr.position = Vector3(5.5, 0.05, -7.5)
	add_child(cmdr)

	var citizen_specs := [
		{"model": "res://assets/models/characters_women/Female_Casual.glb", "pos": Vector3(-11, 0.05, 8)},
		{"model": "res://assets/models/characters_men/Male_Shirt.glb", "pos": Vector3(12, 0.05, 11)},
		{"model": "res://assets/models/characters_women/Female_Dress.glb", "pos": Vector3(-14, 0.05, -16)},
		{"model": "res://assets/models/characters_men/Male_LongSleeve.glb", "pos": Vector3(16, 0.05, -14)},
		{"model": "res://assets/models/characters_women/Female_TankTop.glb", "pos": Vector3(-36, 0.05, 10)},
		{"model": "res://assets/models/characters_men/Male_Casual.glb", "pos": Vector3(38, 0.05, 8)},
	]
	for cs in citizen_specs:
		var npc := CharacterBody3D.new()
		npc.set_script(NPC_SCRIPT)
		npc.is_hostile = false
		npc.model_path = cs["model"]
		npc.patrol_origin = cs["pos"]
		npc.patrol_radius = 14.0
		npc.position = cs["pos"]
		add_child(npc)

func _build_world_pickups() -> void:
	var drops := [
		{"type": "weapon", "id": "revolver", "model": "res://assets/models/guns_pack/Revolver_1.glb", "pos": Vector3(-10, 0, -10)},
		{"type": "weapon", "id": "p90", "model": "res://assets/models/guns_pack/SubmachineGun_1.glb", "pos": Vector3(46, 0, -48)},
		{"type": "weapon", "id": "shotgun", "model": "res://assets/models/guns_pack/Shotgun_1.glb", "pos": Vector3(-48, 0, 48)},
		{"type": "weapon", "id": "sniper", "model": "res://assets/models/guns_pack/SniperRifle_1.glb", "pos": Vector3(84, 0, -68)},
		{"type": "weapon", "id": "rifle", "model": "res://assets/models/guns_pack/AssaultRifle_1.glb", "pos": Vector3(-84, 0, 68)},
		{"type": "weapon", "id": "p90", "model": "res://assets/models/guns_pack/SubmachineGun_1.glb", "pos": Vector3(-104, 0, -90)},
		{"type": "health", "id": "", "model": "", "pos": Vector3(-8, 0, 12), "respawn": 22.0},
		{"type": "ammo", "id": "", "model": "", "pos": Vector3(9, 0, 12), "respawn": 20.0},
		{"type": "health", "id": "", "model": "", "pos": Vector3(54, 0, 0), "respawn": 25.0},
		{"type": "ammo", "id": "", "model": "", "pos": Vector3(-54, 0, 0), "respawn": 25.0},
	]
	for d in drops:
		var pk := Area3D.new()
		pk.set_script(PICKUP_SCRIPT)
		pk.pickup_type = d["type"]
		pk.weapon_id = d["id"]
		pk.model_path = d["model"]
		pk.respawn_time = d.get("respawn", 0.0)
		var p: Vector3 = d["pos"]
		p.y = get_terrain_height(p.x, p.z) + 0.05
		pk.position = p
		add_child(pk)
