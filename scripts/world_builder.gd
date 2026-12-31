extends Node3D

@export var day_night_controller_path: NodePath

const NPC_SCRIPT := preload("res://scripts/npc_character.gd")
const PICKUP_SCRIPT := preload("res://scripts/pickup.gd")

const WORLD_HALF := 210.0
const GRID_N := 72
const LAKE_CENTER := Vector2(126.0, 34.0)
const LAKE_RADIUS := 28.0
const WATER_LEVEL := -0.45

func _ready() -> void:
	rebuild_world()

func get_terrain_height(x: float, z: float) -> float:
	var max_abs := maxf(absf(x), absf(z))
	var base_h := 0.0
	if max_abs > 88.0:
		var camp_d := Vector2(x + 104.0, z + 98.0).length()
		var hill := sin(x * 0.032) * cos(z * 0.029) * 4.2 + sin((x + z) * 0.018) * 2.8
		var radial_rise := clampf((max_abs - 88.0) / 68.0, 0.0, 1.0)
		var edge_wall := pow(clampf((max_abs - 148.0) / 56.0, 0.0, 1.0), 1.65) * 24.0
		base_h = (hill + 3.4) * radial_rise + edge_wall
		if camp_d < 24.0:
			var k := clampf((camp_d - 14.0) / 10.0, 0.0, 1.0)
			base_h = lerpf(4.6, base_h, k)

	# Smooth scenic alpine lake basin on East side
	var lake_d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
	if lake_d < LAKE_RADIUS + 10.0:
		var basin := clampf(1.0 - lake_d / (LAKE_RADIUS + 4.0), 0.0, 1.0)
		base_h = lerpf(base_h, -3.4, smoothstep(0.0, 1.0, basin))
	return base_h

func rebuild_world() -> void:
	for c in get_children():
		c.queue_free()
	GameState.building_footprints.clear()
	GameState.outposts.clear()
	GameState.active_enemies.clear()
	GameState.active_npcs.clear()
	GameState.active_pickups.clear()
	AutoGraphics.clear_grass_multimeshes()

	var dn: Node = null
	if day_night_controller_path != NodePath():
		dn = get_node_or_null(day_night_controller_path)
	if dn and dn.has_method("clear_street_lights"):
		dn.clear_street_lights()

	var tex := TextureGen.get_textures()
	_build_terrain(tex)
	_build_lake_and_dock(tex, dn)
	_build_roads_and_plaza(tex)
	_build_town_buildings()
	_build_streetlamps(dn)
	_build_nature_props(tex)
	_build_instanced_foliage(tex)
	_build_outposts_and_enemies()
	_build_friendly_npcs()
	_build_world_pickups()

func _build_terrain(tex: Dictionary) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step := (WORLD_HALF * 2.0) / float(GRID_N)
	var verts: Array[Vector3] = []
	verts.resize((GRID_N + 1) * (GRID_N + 1))

	for iz in range(GRID_N + 1):
		for ix in range(GRID_N + 1):
			var wx := -WORLD_HALF + float(ix) * step
			var wz := -WORLD_HALF + float(iz) * step
			verts[iz * (GRID_N + 1) + ix] = Vector3(wx, get_terrain_height(wx, wz), wz)

	for iz in range(GRID_N):
		for ix in range(GRID_N):
			var i0 := iz * (GRID_N + 1) + ix
			var i1 := i0 + 1
			var i2 := i0 + (GRID_N + 1)
			var i3 := i2 + 1
			_add_terrain_tri(st, verts[i0], verts[i1], verts[i2])
			_add_terrain_tri(st, verts[i1], verts[i3], verts[i2])

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D snow_normal : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv_g = v_world_pos.xz * 0.14;
	vec2 uv_r = v_world_pos.xz * 0.09 + vec2(v_world_pos.y * 0.08, 0.0);
	vec2 uv_s = v_world_pos.xz * 0.11;

	vec3 g_col = texture(grass_albedo, uv_g).rgb;
	vec3 r_col = texture(rock_albedo, uv_r).rgb;
	vec3 s_col = texture(snow_albedo, uv_s).rgb;

	vec3 g_nrm = texture(grass_normal, uv_g).rgb;
	vec3 r_nrm = texture(rock_normal, uv_r).rgb;
	vec3 s_nrm = texture(snow_normal, uv_s).rgb;

	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);
	float rock_mix = smoothstep(0.16, 0.42, slope);
	float snow_mix = smoothstep(9.5, 15.0, v_world_pos.y) * (1.0 - smoothstep(0.38, 0.68, slope));
	float shore_mix = 1.0 - smoothstep(-0.35, 0.45, v_world_pos.y);

	vec3 col = mix(g_col, r_col, rock_mix);
	col = mix(col, r_col * 0.85, shore_mix * 0.75);
	col = mix(col, s_col, snow_mix);

	vec3 nrm = mix(g_nrm, r_nrm, max(rock_mix, shore_mix * 0.6));
	nrm = mix(nrm, s_nrm, snow_mix);

	ALBEDO = col;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 0.85;
	ROUGHNESS = mix(0.88, 0.94, rock_mix);
	SPECULAR = 0.18;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = shader
	smat.set_shader_parameter("grass_albedo", tex["grass_albedo"])
	smat.set_shader_parameter("grass_normal", tex["grass_normal"])
	smat.set_shader_parameter("rock_albedo", tex["rock_albedo"])
	smat.set_shader_parameter("rock_normal", tex["rock_normal"])
	smat.set_shader_parameter("snow_albedo", tex["snow_albedo"])
	smat.set_shader_parameter("snow_normal", tex["snow_normal"])
	mesh.surface_set_material(0, smat)

	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = mesh
	mi.create_trimesh_collision()
	add_child(mi)

func _add_terrain_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for v in [a, b, c]:
		st.set_uv(Vector2(v.x * 0.12, v.z * 0.12))
		st.add_vertex(v)

func _build_lake_and_dock(tex: Dictionary, dn: Node) -> void:
	# Animated normal-mapped water plane with Fresnel sky reflection & shoreline foam
	var water_shader := Shader.new()
	water_shader.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;

void fragment() {
	vec2 uv1 = UV * 5.5 + vec2(TIME * 0.025, TIME * 0.018);
	vec2 uv2 = UV * 7.2 + vec2(-TIME * 0.020, TIME * 0.030);
	vec3 n1 = texture(water_normal, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(water_normal, uv2).rgb * 2.0 - 1.0;
	vec3 nrm = normalize(n1 + n2);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.8);
	vec3 deep_col = vec3(0.03, 0.16, 0.21);
	vec3 sky_refl = vec3(0.42, 0.58, 0.72);
	float edge = smoothstep(0.36, 0.49, length(UV - vec2(0.5)));

	vec3 col = mix(deep_col, sky_refl, clamp(fresnel * 0.85 + 0.12, 0.0, 0.92));
	col = mix(col, vec3(0.75, 0.82, 0.86), edge * 0.45);

	ALBEDO = col;
	NORMAL_MAP = nrm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.65;
	ROUGHNESS = 0.08;
	METALLIC = 0.22;
	SPECULAR = 0.75;
	ALPHA = mix(0.88, 0.68, edge);
}
"""
	var wmat := ShaderMaterial.new()
	wmat.shader = water_shader
	wmat.set_shader_parameter("water_normal", tex["water_normal"])

	var water_mi := MeshInstance3D.new()
	water_mi.name = "AlpineLake"
	var pm := PlaneMesh.new()
	pm.size = Vector2(LAKE_RADIUS * 2.15, LAKE_RADIUS * 2.15)
	pm.subdivide_width = 16
	pm.subdivide_depth = 16
	pm.material = wmat
	water_mi.mesh = pm
	water_mi.position = Vector3(LAKE_CENTER.x, WATER_LEVEL, LAKE_CENTER.y)
	add_child(water_mi)

	# Wooden Dock & Glowing Lanterns on the western shore of the lake
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_texture = tex["bark_albedo"]
	wood_mat.normal_enabled = true
	wood_mat.normal_texture = tex["bark_normal"]
	wood_mat.albedo_color = Color(0.58, 0.46, 0.34)
	wood_mat.roughness = 0.86

	_add_solid_box("LakeDockDeck", Vector3(LAKE_CENTER.x - 24.0, 0.25, LAKE_CENTER.y), Vector3(11.0, 0.24, 3.2), wood_mat)
	for px in [-28.5, -24.0, -19.5]:
		for pz in [-1.3, 1.3]:
			_add_solid_box("DockPost_%d_%d" % [int(px), int(pz * 10)], Vector3(LAKE_CENTER.x + px, -0.5, LAKE_CENTER.y + pz), Vector3(0.28, 2.2, 0.28), wood_mat)

	# Two glowing dock lanterns (bloom + reflection!)
	var lantern_mat := StandardMaterial3D.new()
	lantern_mat.albedo_color = Color(1.0, 0.85, 0.45)
	lantern_mat.emission_enabled = true
	lantern_mat.emission = Color(1.0, 0.78, 0.35)
	lantern_mat.emission_energy_multiplier = 2.4
	for pz in [-1.3, 1.3]:
		_add_flat_slab("DockLantern_%d" % int(pz * 10), Vector3(LAKE_CENTER.x - 19.5, 0.78, LAKE_CENTER.y + pz), Vector3(0.32, 0.38, 0.32), lantern_mat)
		var dl := OmniLight3D.new()
		dl.light_color = Color(1.0, 0.78, 0.40)
		dl.light_energy = 1.6
		dl.omni_range = 12.0
		dl.position = Vector3(LAKE_CENTER.x - 19.5, 1.0, LAKE_CENTER.y + pz)
		add_child(dl)
		if dn and dn.has_method("register_street_light"):
			dn.register_street_light(dl)

	# Rocky cliff & animated waterfall on far east edge of the lake
	var cliff_mat := StandardMaterial3D.new()
	cliff_mat.albedo_texture = tex["rock_albedo"]
	cliff_mat.normal_enabled = true
	cliff_mat.normal_texture = tex["rock_normal"]
	cliff_mat.uv1_scale = Vector3(3, 3, 3)
	cliff_mat.roughness = 0.92
	_add_solid_box("WaterfallCliffL", Vector3(LAKE_CENTER.x + 28.0, 6.0, LAKE_CENTER.y - 6.5), Vector3(10.0, 16.0, 9.0), cliff_mat)
	_add_solid_box("WaterfallCliffR", Vector3(LAKE_CENTER.x + 28.0, 6.0, LAKE_CENTER.y + 6.5), Vector3(10.0, 16.0, 9.0), cliff_mat)
	_add_solid_box("WaterfallCliffBack", Vector3(LAKE_CENTER.x + 31.5, 6.0, LAKE_CENTER.y), Vector3(6.0, 16.0, 16.0), cliff_mat)

	var wf_shader := Shader.new()
	wf_shader.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled;
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 uv = UV * vec2(2.0, 4.0) - vec2(0.0, TIME * 1.4);
	float streak = texture(water_normal, uv).r;
	float foam = smoothstep(0.32, 0.78, streak) * 0.55 + 0.45;
	ALBEDO = mix(vec3(0.45, 0.68, 0.80), vec3(0.92, 0.96, 1.0), foam);
	ROUGHNESS = 0.25;
	ALPHA = 0.82;
}
"""
	var wf_mat := ShaderMaterial.new()
	wf_mat.shader = wf_shader
	wf_mat.set_shader_parameter("water_normal", tex["water_normal"])
	var wf := MeshInstance3D.new()
	wf.name = "Waterfall"
	var wqm := QuadMesh.new()
	wqm.size = Vector2(5.2, 13.5)
	wqm.material = wf_mat
	wf.mesh = wqm
	wf.position = Vector3(LAKE_CENTER.x + 25.5, 6.0, LAKE_CENTER.y)
	wf.rotation_degrees.y = -90.0
	add_child(wf)

func _build_roads_and_plaza(tex: Dictionary) -> void:
	var road_mat := StandardMaterial3D.new()
	road_mat.albedo_texture = tex["asphalt_albedo"]
	road_mat.normal_enabled = true
	road_mat.normal_texture = tex["asphalt_normal"]
	road_mat.normal_scale = 0.75
	road_mat.uv1_scale = Vector3(18, 18, 1)
	road_mat.roughness = 0.92
	road_mat.metallic_specular = 0.14

	var plaza_mat := StandardMaterial3D.new()
	plaza_mat.albedo_texture = tex["stone_albedo"]
	plaza_mat.normal_enabled = true
	plaza_mat.normal_texture = tex["stone_normal"]
	plaza_mat.normal_scale = 0.85
	plaza_mat.uv1_scale = Vector3(8, 8, 1)
	plaza_mat.roughness = 0.88
	plaza_mat.metallic_specular = 0.16

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_texture = tex["stone_albedo"]
	trim_mat.albedo_color = Color(0.75, 0.76, 0.78)
	trim_mat.normal_enabled = true
	trim_mat.normal_texture = tex["stone_normal"]
	trim_mat.uv1_scale = Vector3(4, 4, 1)
	trim_mat.roughness = 0.90

	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.82, 0.68, 0.22)
	stripe_mat.roughness = 0.82
	stripe_mat.metallic_specular = 0.12

	# Textured Stone Plaza
	_add_flat_slab("CentralPlazaTrim", Vector3(0, 0.020, 0), Vector3(30, 0.04, 30), trim_mat)
	_add_flat_slab("CentralPlaza", Vector3(0, 0.026, 0), Vector3(26, 0.05, 26), plaza_mat)
	_add_flat_slab("CentralPlazaInner", Vector3(0, 0.032, 0), Vector3(11, 0.055, 11), trim_mat)

	# Textured Asphalt Avenues & Ring Roads
	_add_flat_slab("Avenue_NS", Vector3(0, 0.015, 0), Vector3(11.0, 0.03, 180.0), road_mat)
	_add_flat_slab("Avenue_EW", Vector3(0, 0.016, 0), Vector3(180.0, 0.03, 11.0), road_mat)
	_add_flat_slab("Ring_N", Vector3(0, 0.015, -54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab("Ring_S", Vector3(0, 0.015, 54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab("Ring_W", Vector3(-54.0, 0.015, 0), Vector3(9.0, 0.03, 156.0), road_mat)
	_add_flat_slab("Ring_E", Vector3(54.0, 0.015, 0), Vector3(9.0, 0.03, 156.0), road_mat)

	for offset in range(-80, 84, 10):
		if absf(float(offset)) > 16.0:
			_add_flat_slab("DashNS_%d" % offset, Vector3(0, 0.033, float(offset)), Vector3(0.28, 0.01, 4.2), stripe_mat)
			_add_flat_slab("DashEW_%d" % offset, Vector3(float(offset), 0.033, 0), Vector3(4.2, 0.01, 0.28), stripe_mat)

	# Central Monument Obelisk
	_add_solid_box("PlazaBase", Vector3(0, 0.4, 0), Vector3(4.2, 0.8, 4.2), trim_mat)
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.18, 0.36, 0.56)
	pillar_mat.metallic = 0.42
	pillar_mat.roughness = 0.35
	_add_solid_box("PlazaPillar", Vector3(0, 2.4, 0), Vector3(1.2, 3.6, 1.2), pillar_mat)

func _add_flat_slab(n: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)

func _add_solid_box(n: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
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
	add_child(sb)

func _build_town_buildings() -> void:
	var specs := [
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

	var win_mat := StandardMaterial3D.new()
	win_mat.albedo_color = Color(1.0, 0.86, 0.52)
	win_mat.emission_enabled = true
	win_mat.emission = Color(1.0, 0.76, 0.36)
	win_mat.emission_energy_multiplier = 2.0

	for spec in specs:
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
		add_child(inst)
		GameState.calibrate_realistic_materials(inst, false)
		_add_trimesh_colliders(inst)
		GameState.building_footprints.append({
			"pos": spec["pos"],
			"size": spec["foot"],
		})

		# Warm emissive porch lantern on each residential house
		if path.contains("House"):
			var lamp := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.45, 0.45, 0.45)
			bm.material = win_mat
			lamp.mesh = bm
			lamp.position = spec["pos"] + Vector3(0, 3.1, 0) + Vector3(0, 0, 3.9).rotated(Vector3.UP, deg_to_rad(spec["rot"]))
			add_child(lamp)

func _add_trimesh_colliders(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).create_trimesh_collision()
		for c in node.get_children():
			if c is StaticBody3D:
				c.collision_layer = 1
	for c in node.get_children():
		_add_trimesh_colliders(c)

func _build_streetlamps(dn: Node) -> void:
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.14, 0.15, 0.18)
	pole_mat.metallic = 0.65
	pole_mat.roughness = 0.42

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.90, 0.65)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.82, 0.45)
	bulb_mat.emission_energy_multiplier = 2.4

	var lamp_positions := [
		Vector3(7.5, 0, 18), Vector3(-7.5, 0, -18),
		Vector3(18, 0, 7.5), Vector3(-18, 0, -7.5),
		Vector3(7.5, 0, 44), Vector3(-7.5, 0, -44),
		Vector3(44, 0, 7.5), Vector3(-44, 0, -7.5),
	]
	for p in lamp_positions:
		var root := Node3D.new()
		root.position = p
		add_child(root)

		var pole := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.08
		pm.bottom_radius = 0.12
		pm.height = 4.6
		pm.material = pole_mat
		pole.mesh = pm
		pole.position = Vector3(0, 2.3, 0)
		root.add_child(pole)

		var bulb := MeshInstance3D.new()
		var bm := SphereMesh.new()
		bm.radius = 0.24
		bm.material = bulb_mat
		bulb.mesh = bm
		bulb.position = Vector3(0, 4.7, 0)
		root.add_child(bulb)

		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.82, 0.50)
		light.light_energy = 2.0
		light.omni_range = 16.0
		light.position = Vector3(0, 4.5, 0)
		light.visible = false
		root.add_child(light)
		if dn and dn.has_method("register_street_light"):
			dn.register_street_light(light)

func _build_nature_props(tex: Dictionary) -> void:
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_texture = tex["bark_albedo"]
	trunk_mat.normal_enabled = true
	trunk_mat.normal_texture = tex["bark_normal"]
	trunk_mat.roughness = 0.94

	# Alpha-cutout pine foliage material (3/10 reference style)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_texture = tex["foliage_pine"]
	leaf_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	leaf_mat.alpha_scissor_threshold = 0.45
	leaf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf_mat.roughness = 0.86
	leaf_mat.metallic_specular = 0.12

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_texture = tex["rock_albedo"]
	rock_mat.normal_enabled = true
	rock_mat.normal_texture = tex["rock_normal"]
	rock_mat.roughness = 0.92
	rock_mat.metallic_specular = 0.14

	var rng := RandomNumberGenerator.new()
	rng.seed = 42077
	var placed := 0
	var attempts := 0
	while placed < 95 and attempts < 500:
		attempts += 1
		var rx := rng.randf_range(-168.0, 168.0)
		var rz := rng.randf_range(-168.0, 168.0)
		if absf(rx) < 14.0 or absf(rz) < 14.0:
			continue
		if absf(absf(rx) - 54.0) < 11.0 or absf(absf(rz) - 54.0) < 11.0:
			continue
		if Vector2(rx - LAKE_CENTER.x, rz - LAKE_CENTER.y).length() < LAKE_RADIUS + 2.0:
			continue
		if absf(rx) < 82.0 and absf(rz) < 82.0 and rng.randf() < 0.65:
			continue
		var ry := get_terrain_height(rx, rz)
		if rng.randf() < 0.78:
			_spawn_tree(Vector3(rx, ry, rz), rng.randf_range(0.9, 1.65), trunk_mat, leaf_mat)
		else:
			_spawn_rock(Vector3(rx, ry, rz), rng.randf_range(0.9, 2.3), rock_mat)
		placed += 1

func _spawn_tree(pos: Vector3, s: float, trunk_mat: Material, leaf_mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.position = pos
	add_child(sb)

	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.35 * s
	cs.height = 3.8 * s
	col.shape = cs
	col.position = Vector3(0, 1.9 * s, 0)
	sb.add_child(col)

	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.14 * s
	tm.bottom_radius = 0.28 * s
	tm.height = 3.6 * s
	tm.material = trunk_mat
	trunk.mesh = tm
	trunk.position = Vector3(0, 1.8 * s, 0)
	sb.add_child(trunk)

	# 3 tiers of crossed alpha-cutout pine bough cards
	for tier in range(3):
		var tier_w := (2.8 - float(tier) * 0.62) * s
		var tier_h := (2.2 - float(tier) * 0.25) * s
		var tier_y := (2.3 + float(tier) * 1.15) * s
		for ang_deg in [0.0, 60.0, 120.0]:
			var card := MeshInstance3D.new()
			var qm := QuadMesh.new()
			qm.size = Vector2(tier_w, tier_h)
			qm.material = leaf_mat
			card.mesh = qm
			card.position = Vector3(0, tier_y, 0)
			card.rotation_degrees.y = ang_deg
			sb.add_child(card)

func _spawn_rock(pos: Vector3, s: float, rock_mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.position = pos
	add_child(sb)

	var col := CollisionShape3D.new()
	var ss := SphereShape3D.new()
	ss.radius = 0.85 * s
	col.shape = ss
	col.position = Vector3(0, 0.55 * s, 0)
	sb.add_child(col)

	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.9 * s
	sm.height = 1.25 * s
	sm.radial_segments = 7
	sm.rings = 4
	sm.material = rock_mat
	mi.mesh = sm
	mi.position = Vector3(0, 0.45 * s, 0)
	sb.add_child(mi)

func _build_instanced_foliage(tex: Dictionary) -> void:
	# Crossed 2-quad tuft mesh for 3D fullness from every angle
	var tuft_mesh_grass := _build_crossed_tuft_mesh(0.85, 0.72, tex["grass_tuft"])
	var tuft_mesh_flower := _build_crossed_tuft_mesh(0.72, 0.88, tex["flower_tuft"])

	var rng := RandomNumberGenerator.new()
	rng.seed = 99123

	var grass_transforms: Array[Transform3D] = []
	var flower_transforms: Array[Transform3D] = []

	var attempts := 0
	while grass_transforms.size() < 1500 and attempts < 6000:
		attempts += 1
		var x := rng.randf_range(-160.0, 160.0)
		var z := rng.randf_range(-160.0, 160.0)
		if absf(x) < 11.0 or absf(z) < 11.0:
			continue
		if absf(absf(x) - 54.0) < 7.0 or absf(absf(z) - 54.0) < 7.0:
			continue
		var y := get_terrain_height(x, z)
		if y < WATER_LEVEL + 0.12 or y > 8.5:
			continue
		var sc := rng.randf_range(0.75, 1.35)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(x, y + 0.32 * sc, z))
		if rng.randf() < 0.18:
			flower_transforms.append(xf)
		else:
			grass_transforms.append(xf)

	_add_foliage_multimesh("InstancedGrass", tuft_mesh_grass, grass_transforms)
	_add_foliage_multimesh("InstancedWildflowers", tuft_mesh_flower, flower_transforms)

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

func _add_foliage_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D]) -> void:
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
	add_child(mmi)
	AutoGraphics.register_grass_multimesh(mmi)

func _build_outposts_and_enemies() -> void:
	var crate_mat := StandardMaterial3D.new()
	crate_mat.albedo_color = Color(0.36, 0.25, 0.14)
	crate_mat.roughness = 0.88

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

		for k in range(4):
			var ang := float(k) * (PI * 0.5) + 0.4
			var cp := c + Vector3(cos(ang) * 6.5, 0, sin(ang) * 6.5)
			cp.y = get_terrain_height(cp.x, cp.z) + 0.65
			_add_solid_box("OutpostCrate_%d_%d" % [idx, k], cp, Vector3(2.2, 1.3, 1.3), crate_mat)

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
	cmdr.position = Vector3(4.5, 0.05, -7.5)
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
		{"type": "weapon", "id": "rifle", "model": "res://assets/models/guns_pack/Bullpup_1.glb", "pos": Vector3(-84, 0, 68)},
		{"type": "weapon", "id": "p90", "model": "res://assets/models/guns_pack/AssaultRifle2_1.glb", "pos": Vector3(-104, 0, -90)},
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
