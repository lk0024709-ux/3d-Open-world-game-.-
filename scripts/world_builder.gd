extends Node3D

@export var day_night_controller_path: NodePath

const NPC_SCRIPT := preload("res://scripts/npc_character.gd")
const PICKUP_SCRIPT := preload("res://scripts/pickup.gd")
const BARREL_SCRIPT := preload("res://scripts/explosive_barrel.gd")

const WORLD_HALF := 210.0
const GRID_N := 96
const LAKE_CENTER := Vector2(126.0, 34.0)
const LAKE_RADIUS := 30.0
const WATER_LEVEL := -0.45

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

		# Dramatic jagged granite peaks strictly on far perimeter (r > 134m)
		if radial_d > 134.0:
			var ridge_k := pow(clampf((radial_d - 134.0) / 68.0, 0.0, 1.0), 1.38)
			var mtn := _ridged_mountain(x, z) * 48.0
			base_h += mtn * ridge_k

		# Flatten Hilltop Raider Camp plateau cleanly at (-104, -98)
		var camp_d := Vector2(x + 104.0, z + 98.0).length()
		if camp_d < 24.0:
			var ck := smoothstep(13.0, 24.0, camp_d)
			base_h = lerpf(4.4, base_h, ck)

	# Flattened scenic trail & cabin bluff overlooking the lake
	var cabin_d := Vector2(x - 95.0, z - 22.0).length()
	if cabin_d < 13.0:
		base_h = lerpf(0.35, base_h, smoothstep(6.0, 13.0, cabin_d))

	# Smooth alpine lake basin on East side
	var lake_d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
	if lake_d < LAKE_RADIUS + 12.0:
		var basin := clampf(1.0 - lake_d / (LAKE_RADIUS + 5.0), 0.0, 1.0)
		base_h = lerpf(base_h, -3.6, smoothstep(0.0, 1.0, basin))

	# Authentic North-South Taj Mahal Sanctuary Plateau (facing South down Avenue_NS)
	if absf(x) < 56.0 and z < -82.0 and z > -162.0:
		var tx_k := smoothstep(42.0, 56.0, absf(x))
		var tz_s := smoothstep(-90.0, -82.0, z)
		var tz_n := smoothstep(-154.0, -162.0, z)
		var blend := clampf(maxf(tx_k, maxf(tz_s, tz_n)), 0.0, 1.0)
		base_h = lerpf(0.0, base_h, blend)

	# Yamuna River channel along the northern bank directly behind the Taj Mahal terrace
	if absf(x) < 82.0 and z < -154.0 and z > -196.0:
		var rx_k := 1.0 - smoothstep(52.0, 82.0, absf(x))
		var rz_k := smoothstep(-154.0, -162.0, z) * (1.0 - smoothstep(-184.0, -196.0, z))
		var river_k := rx_k * rz_k
		base_h = lerpf(base_h, -2.5, river_k)
	return base_h

func rebuild_world() -> void:
	for c in get_children():
		c.queue_free()
	GameState.building_footprints.clear()
	GameState.outposts.clear()
	GameState.active_enemies.clear()
	GameState.active_npcs.clear()
	GameState.active_pickups.clear()
	GameState.active_barrels.clear()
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
	_build_parked_vehicles_and_street_furniture()
	_build_streetlamps(dn)
	_build_3d_forest_and_boulders(tex)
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
	vec3 s_nrm = texture(snow_normal, uv_s).rgb;

	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);
	float rock_mix = smoothstep(0.16, 0.36, slope);
	// Snow appears ONLY on high distant mountain peaks above 22m, leaving ridges rocky & dark!
	float snow_mix = smoothstep(21.5, 29.0, v_world_pos.y) * (1.0 - smoothstep(0.36, 0.62, slope));
	float shore_mix = 1.0 - smoothstep(-0.35, 0.55, v_world_pos.y);

	// Soft dirt trail connecting Town East avenue to Lakeside Cabin Pier
	float trail_dist = abs(v_world_pos.z - 34.0) + smoothstep(98.0, 108.0, v_world_pos.x) * 6.0;
	float trail_k = (1.0 - smoothstep(1.2, 2.8, trail_dist)) * step(54.0, v_world_pos.x) * step(v_world_pos.x, 100.0);

	vec3 col = mix(g_col, r_col, rock_mix);
	col = mix(col, vec3(0.24, 0.20, 0.14), trail_k * 0.72);
	col = mix(col, r_col * 0.78, shore_mix * 0.80);
	col = mix(col, s_col, snow_mix);

	vec3 nrm = mix(g_nrm, r_nrm, max(rock_mix, shore_mix * 0.65));
	nrm = mix(nrm, s_nrm, snow_mix);

	ALBEDO = col;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 0.85;
	ROUGHNESS = mix(0.90, 0.96, rock_mix);
	SPECULAR = 0.14;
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
	# Reflective animated lagoon water with Fresnel sky, golden window/lantern streaks & waterfall foam reflection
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

	// Shimmering waterfall reflection ribbon on East side of lake (UV.x > 0.5)
	float wf_streak = exp(-pow((UV.y - 0.5) * 9.5, 2.0)) * smoothstep(0.45, 0.90, UV.x + nrm.x * 0.05);
	// Warm cabin window & pier lantern mirror reflection streak on West shore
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
	pm.subdivide_width = 18
	pm.subdivide_depth = 18
	pm.material = wmat
	water_mi.mesh = pm
	water_mi.position = Vector3(LAKE_CENTER.x, WATER_LEVEL, LAKE_CENTER.y)
	add_child(water_mi)

	# Lakeside Glowing Log Cabin overlooking the Pier & Waterfall (5wl29d.jpg / mkfum8.jpg homage!)
	_spawn_prop("res://assets/models/props/log_cabin.glb", Vector3(LAKE_CENTER.x - 31.0, 0.2, LAKE_CENTER.y - 12.0), -62.0, Vector3(1.1, 1.1, 1.1), true)
	var cabin_light := OmniLight3D.new()
	cabin_light.light_color = Color(1.0, 0.74, 0.36)
	cabin_light.light_energy = 2.4
	cabin_light.omni_range = 16.0
	cabin_light.position = Vector3(LAKE_CENTER.x - 27.5, 2.5, LAKE_CENTER.y - 10.0)
	add_child(cabin_light)

	# Red Cedar Canoe moored beside the Pier
	_spawn_prop("res://assets/models/props/wood_canoe.glb", Vector3(LAKE_CENTER.x - 16.5, WATER_LEVEL + 0.08, LAKE_CENTER.y + 3.2), 28.0, Vector3(1.05, 1.05, 1.05), false)

	# Weathered Plank & Rope Pier Dock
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
	bridge_col.name = "LagoonBridgeCollider"
	bridge_col.collision_layer = 1
	bridge_col.position = Vector3(LAKE_CENTER.x - 21.0, 0.28, LAKE_CENTER.y)
	var bcol_shape := CollisionShape3D.new()
	var bbs := BoxShape3D.new()
	bbs.size = Vector3(17.5, 0.26, 3.2)
	bcol_shape.shape = bbs
	bridge_col.add_child(bcol_shape)
	add_child(bridge_col)

	var plank_count := 24
	for i in range(plank_count):
		var t := float(i) / float(plank_count - 1)
		var px := lerpf(-29.5, -12.5, t)
		var sag := -sin(t * PI) * 0.12
		var tilt := sin(float(i) * 1.7) * 0.022
		var plank := MeshInstance3D.new()
		var pbm := BoxMesh.new()
		pbm.size = Vector3(0.58, 0.14, 3.1)
		pbm.material = plank_mat
		plank.mesh = pbm
		plank.position = Vector3(LAKE_CENTER.x + px, 0.34 + sag, LAKE_CENTER.y)
		plank.rotation.x = tilt
		add_child(plank)

	var post_xs := [-29.0, -24.8, -20.6, -16.4, -12.6]
	for p_i in range(post_xs.size()):
		var px: float = post_xs[p_i]
		for pz in [-1.45, 1.45]:
			_add_solid_box("BridgePost_%d_%d" % [p_i, int(pz * 10)], Vector3(LAKE_CENTER.x + px, 0.25, LAKE_CENTER.y + pz), Vector3(0.24, 2.3, 0.24), post_mat)
		if p_i < post_xs.size() - 1:
			var nx: float = post_xs[p_i + 1]
			var mid_x := (px + nx) * 0.5
			var seg_len := absf(nx - px)
			for pz in [-1.45, 1.45]:
				_add_flat_slab("RopeTop_%d_%d" % [p_i, int(pz * 10)], Vector3(LAKE_CENTER.x + mid_x, 1.18, LAKE_CENTER.y + pz), Vector3(seg_len, 0.07, 0.07), rope_mat)
				_add_flat_slab("RopeMid_%d_%d" % [p_i, int(pz * 10)], Vector3(LAKE_CENTER.x + mid_x, 0.78, LAKE_CENTER.y + pz), Vector3(seg_len, 0.05, 0.05), rope_mat)

	var lantern_mat := StandardMaterial3D.new()
	lantern_mat.albedo_color = Color(1.0, 0.86, 0.45)
	lantern_mat.emission_enabled = true
	lantern_mat.emission = Color(1.0, 0.78, 0.35)
	lantern_mat.emission_energy_multiplier = 2.8
	for pz in [-1.45, 1.45]:
		_add_flat_slab("DockLantern_%d" % int(pz * 10), Vector3(LAKE_CENTER.x - 12.6, 1.54, LAKE_CENTER.y + pz), Vector3(0.30, 0.34, 0.30), lantern_mat)
		var dl := OmniLight3D.new()
		dl.light_color = Color(1.0, 0.78, 0.40)
		dl.light_energy = 1.9
		dl.omni_range = 14.0
		dl.position = Vector3(LAKE_CENTER.x - 12.6, 1.75, LAKE_CENTER.y + pz)
		add_child(dl)
		if dn and dn.has_method("register_street_light"):
			dn.register_street_light(dl)

	# Sculpted Jagged Rocky Cliff Gorge surrounding Waterfall (replaces rectangular boxes!)
	_spawn_prop("res://assets/models/props/cliff_gorge.glb", Vector3(LAKE_CENTER.x + 28.0, 5.2, LAKE_CENTER.y - 7.8), 18.0, Vector3(1.15, 1.35, 1.10), true)
	_spawn_prop("res://assets/models/props/cliff_gorge.glb", Vector3(LAKE_CENTER.x + 28.0, 5.5, LAKE_CENTER.y + 7.8), -26.0, Vector3(1.10, 1.40, 1.15), true)
	_spawn_prop("res://assets/models/props/cliff_gorge.glb", Vector3(LAKE_CENTER.x + 32.5, 6.4, LAKE_CENTER.y), 92.0, Vector3(1.30, 1.45, 1.50), true)
	# Plunge-pool boulders
	_spawn_prop("res://assets/models/props/boulder_mossy.glb", Vector3(LAKE_CENTER.x + 22.0, WATER_LEVEL + 0.1, LAKE_CENTER.y - 3.6), 40.0, Vector3(1.8, 1.4, 1.7), false)
	_spawn_prop("res://assets/models/props/boulder_mossy.glb", Vector3(LAKE_CENTER.x + 20.5, WATER_LEVEL + 0.0, LAKE_CENTER.y + 2.8), -65.0, Vector3(1.5, 1.2, 1.6), false)

	var wf_shader := Shader.new()
	wf_shader.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	float edge_x = smoothstep(0.0, 0.16, UV.x) * (1.0 - smoothstep(0.84, 1.0, UV.x));
	float stream_split = 0.50 + 0.50 * sin(UV.x * 28.0 + sin(UV.y * 5.0 - TIME * 2.2) * 0.8);
	vec2 uv1 = UV * vec2(3.5, 6.0) - vec2(0.0, TIME * 1.75);
	vec2 uv2 = UV * vec2(6.0, 8.5) - vec2(0.0, TIME * 2.45);
	float n1 = texture(water_normal, uv1).r;
	float n2 = texture(water_normal, uv2).g;
	float foam = smoothstep(0.24, 0.80, n1 * 0.6 + n2 * 0.4);
	float splash = smoothstep(0.72, 1.0, UV.y);
	vec3 col = mix(vec3(0.48, 0.72, 0.86), vec3(0.96, 0.99, 1.0), clamp(foam * 0.85 + splash * 0.65, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.20;
	ALPHA = clamp(edge_x * (0.48 + stream_split * 0.45 + splash * 0.35), 0.0, 0.92);
}
"""
	var wf_mat := ShaderMaterial.new()
	wf_mat.shader = wf_shader
	wf_mat.set_shader_parameter("water_normal", tex["water_normal"])
	var wf := MeshInstance3D.new()
	wf.name = "Waterfall"
	var wqm := QuadMesh.new()
	wqm.size = Vector2(6.2, 14.5)
	wqm.material = wf_mat
	wf.mesh = wqm
	wf.position = Vector3(LAKE_CENTER.x + 25.5, 6.2, LAKE_CENTER.y)
	wf.rotation_degrees.y = -90.0
	add_child(wf)

	# Splash Mist Billboard at waterfall plunge pool
	var mist_shader := Shader.new()
	mist_shader.code = """
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float drift = 0.78 + 0.22 * sin(TIME * 1.4 + UV.x * 5.0);
	float alpha = clamp((1.0 - smoothstep(0.25, 0.98, d)) * 0.48 * drift, 0.0, 0.55);
	ALBEDO = vec3(0.88, 0.93, 0.97);
	ALPHA = alpha;
}
"""
	var mist_mat := ShaderMaterial.new()
	mist_mat.shader = mist_shader
	var mist := MeshInstance3D.new()
	var mqm := QuadMesh.new()
	mqm.size = Vector2(10.5, 5.2)
	mqm.material = mist_mat
	mist.mesh = mqm
	mist.position = Vector3(LAKE_CENTER.x + 22.8, 1.2, LAKE_CENTER.y)
	mist.rotation_degrees.y = -90.0
	add_child(mist)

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

	# Textured Granite Courtyard Plaza (fine cobble pavers, NO giant black grids)
	_add_flat_slab("CentralPlazaTrim", Vector3(0, 0.022, 0), Vector3(31, 0.04, 31), sidewalk_mat)
	_add_flat_slab("CentralPlaza", Vector3(0, 0.030, 0), Vector3(27, 0.05, 27), plaza_mat)

	# Sidewalk Concrete Aprons under Avenues
	_add_flat_slab("Sidewalk_NS", Vector3(0, 0.008, 0), Vector3(14.8, 0.02, 180.0), sidewalk_mat)
	_add_flat_slab("Sidewalk_EW", Vector3(0, 0.009, 0), Vector3(180.0, 0.02, 14.8), sidewalk_mat)

	# Textured Asphalt Avenues & Ring Roads
	_add_flat_slab("Avenue_NS", Vector3(0, 0.017, 0), Vector3(11.0, 0.03, 180.0), road_mat)
	_add_flat_slab("Avenue_EW", Vector3(0, 0.018, 0), Vector3(180.0, 0.03, 11.0), road_mat)
	_add_flat_slab("Ring_N", Vector3(0, 0.017, -54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab("Ring_S", Vector3(0, 0.017, 54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab("Ring_W", Vector3(-54.0, 0.017, 0), Vector3(9.0, 0.03, 156.0), road_mat)
	_add_flat_slab("Ring_E", Vector3(54.0, 0.017, 0), Vector3(9.0, 0.03, 156.0), road_mat)

	for offset in range(-80, 84, 10):
		if absf(float(offset)) > 17.0:
			_add_flat_slab("DashNS_%d" % offset, Vector3(0, 0.035, float(offset)), Vector3(0.24, 0.01, 4.0), stripe_mat)
			_add_flat_slab("DashEW_%d" % offset, Vector3(float(offset), 0.035, 0), Vector3(4.0, 0.01, 0.24), stripe_mat)

	# Pedestrian Crosswalk Stripes around Plaza
	for cw in range(-4, 5):
		_add_flat_slab("CWN_%d" % cw, Vector3(float(cw) * 1.15, 0.036, -16.5), Vector3(0.55, 0.01, 2.4), crosswalk_mat)
		_add_flat_slab("CWS_%d" % cw, Vector3(float(cw) * 1.15, 0.036, 16.5), Vector3(0.55, 0.01, 2.4), crosswalk_mat)
		_add_flat_slab("CWW_%d" % cw, Vector3(-16.5, 0.036, float(cw) * 1.15), Vector3(2.4, 0.01, 0.55), crosswalk_mat)
		_add_flat_slab("CWE_%d" % cw, Vector3(16.5, 0.036, float(cw) * 1.15), Vector3(2.4, 0.01, 0.55), crosswalk_mat)

	# Ornate 3-Tier Carved Granite Town Square Fountain (replaces cheap blue rectangle monolith!)
	_spawn_prop("res://assets/models/props/plaza_fountain.glb", Vector3(0, 0.04, 0), 0.0, Vector3(1.15, 1.15, 1.15), true)
	var fl := OmniLight3D.new()
	fl.light_color = Color(0.28, 0.78, 1.0)
	fl.light_energy = 1.4
	fl.omni_range = 10.0
	fl.position = Vector3(0, 1.6, 0)
	add_child(fl)

func _add_flat_slab(n: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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

func _spawn_prop(path: String, pos: Vector3, rot_deg_y: float, sc: Vector3, with_collision: bool) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if not ps:
		return null
	var inst := ps.instantiate() as Node3D
	inst.position = pos
	inst.rotation_degrees.y = rot_deg_y
	inst.scale = sc
	add_child(inst)
	if with_collision:
		_add_trimesh_colliders(inst)
	return inst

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
		var foot: Vector2 = spec["foot"]
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.position = spec["pos"] + Vector3(0.0, 7.0, 0.0)
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(foot.x, 14.0, foot.y)
		col.shape = bs
		sb.add_child(col)
		add_child(sb)
		GameState.building_footprints.append({
			"pos": spec["pos"],
			"size": foot,
		})

func _build_parked_vehicles_and_street_furniture() -> void:
	# Realistic Sculpted PBR Cars & Trucks parked cleanly along avenues & outposts
	var vehicle_specs := [
		{"p": "res://assets/models/props/car_sedan.glb", "pos": Vector3(4.2, 0.02, 26.0), "rot": 0.0},
		{"p": "res://assets/models/props/car_suv.glb", "pos": Vector3(-4.2, 0.02, -32.0), "rot": 180.0},
		{"p": "res://assets/models/props/truck_pickup.glb", "pos": Vector3(36.0, 0.02, -4.0), "rot": -90.0},
		{"p": "res://assets/models/props/car_sedan.glb", "pos": Vector3(-34.0, 0.02, 4.0), "rot": 90.0},
		{"p": "res://assets/models/props/car_suv.glb", "pos": Vector3(54.0, 0.02, 40.0), "rot": 180.0},
		{"p": "res://assets/models/props/truck_pickup.glb", "pos": Vector3(-54.0, 0.02, -42.0), "rot": 0.0},
		{"p": "res://assets/models/props/car_sedan.glb", "pos": Vector3(14.0, 0.02, 54.0), "rot": 90.0},
		{"p": "res://assets/models/props/car_suv.glb", "pos": Vector3(92.0, 0.02, 16.0), "rot": -30.0},
	]
	for vs in vehicle_specs:
		_spawn_prop(vs["p"], vs["pos"], vs["rot"], Vector3.ONE, true)

	# Park Benches & Road Barriers framing Central Plaza
	var benches := [
		{"pos": Vector3(-9.5, 0.05, 0.0), "rot": -90.0},
		{"pos": Vector3(9.5, 0.05, 0.0), "rot": 90.0},
		{"pos": Vector3(0.0, 0.05, -9.5), "rot": 180.0},
		{"pos": Vector3(0.0, 0.05, 9.5), "rot": 0.0},
	]
	for bn in benches:
		_spawn_prop("res://assets/models/props/bench_park.glb", bn["pos"], bn["rot"], Vector3.ONE, true)

	for bx in [-42.0, 42.0]:
		_spawn_prop("res://assets/models/props/concrete_barrier.glb", Vector3(bx, 0.02, -59.5), 0.0, Vector3.ONE, true)
		_spawn_prop("res://assets/models/props/concrete_barrier.glb", Vector3(bx, 0.02, 59.5), 0.0, Vector3.ONE, true)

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
	bulb_mat.emission_energy_multiplier = 2.6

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

func _build_3d_forest_and_boulders(_tex: Dictionary) -> void:
	# MultiMesh GPU instancing for 340 genuine 3D sculpted pine trees blanketing valleys & hills!
	var tall_meshes := _extract_all_meshes("res://assets/models/props/pine_tall.glb")
	var med_meshes := _extract_all_meshes("res://assets/models/props/pine_med.glb")
	var boulder_meshes := _extract_all_meshes("res://assets/models/props/boulder_mossy.glb")

	var tall_xf: Array[Transform3D] = []
	var med_xf: Array[Transform3D] = []
	var boulder_xf: Array[Transform3D] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = 42077
	var attempts := 0
	while (tall_xf.size() + med_xf.size()) < 340 and attempts < 2200:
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
		if rng.randf() < 0.55:
			tall_xf.append(xf)
		else:
			med_xf.append(xf)

	if not tall_xf.is_empty():
		for m_i in range(tall_meshes.size()):
			_add_static_multimesh("PineForestTall_%d" % m_i, tall_meshes[m_i], tall_xf)
	if not med_xf.is_empty():
		for m_i in range(med_meshes.size()):
			_add_static_multimesh("PineForestMed_%d" % m_i, med_meshes[m_i], med_xf)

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
		boulder_xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(bsc, bsc * 0.85, bsc)), Vector3(bx, by + 0.2 * bsc, bz)))

	if not boulder_xf.is_empty():
		for b_i in range(boulder_meshes.size()):
			_add_static_multimesh("NaturalBoulders_%d" % b_i, boulder_meshes[b_i], boulder_xf)

func _add_static_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D]) -> void:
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
	mmi.visibility_range_end = 185.0
	add_child(mmi)

func _build_instanced_foliage(tex: Dictionary) -> void:
	var tuft_mesh_grass := _build_crossed_tuft_mesh(0.95, 0.78, tex["grass_tuft"])
	var tuft_mesh_flower := _build_crossed_tuft_mesh(0.80, 0.96, tex["flower_tuft"])

	var rng := RandomNumberGenerator.new()
	rng.seed = 99123

	var grass_transforms: Array[Transform3D] = []
	var flower_transforms: Array[Transform3D] = []

	var attempts := 0
	while grass_transforms.size() < 1200 and attempts < 5200:
		attempts += 1
		var x := rng.randf_range(-165.0, 165.0)
		var z := rng.randf_range(-165.0, 165.0)
		if absf(x) < 12.0 or absf(z) < 12.0:
			continue
		if absf(absf(x) - 54.0) < 8.5 or absf(absf(z) - 54.0) < 8.5:
			continue
		if absf(x) < 46.0 and z < -86.0 and z > -162.0:
			continue
		var y := get_terrain_height(x, z)
		if y < WATER_LEVEL + 0.12 or y > 12.0:
			continue
		var sc := rng.randf_range(0.75, 1.45)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(x, y + 0.34 * sc, z))
		if rng.randf() < 0.22:
			flower_transforms.append(xf)
		else:
			grass_transforms.append(xf)

	_add_foliage_multimesh("InstancedGrass", tuft_mesh_grass, grass_transforms)
	_add_foliage_multimesh("InstancedWildflowers", tuft_mesh_flower, flower_transforms)

	var broadleaf_mesh := _build_crossed_tuft_mesh(0.96, 0.72, tex["broadleaf_tex"])
	var heliconia_mesh := _build_crossed_tuft_mesh(0.74, 1.05, tex["heliconia_tex"])
	var fern_xf: Array[Transform3D] = []
	var heli_xf: Array[Transform3D] = []
	for k in range(110):
		var ang := rng.randf() * TAU
		var rad := rng.randf_range(LAKE_RADIUS - 3.5, LAKE_RADIUS + 9.5)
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
	_add_foliage_multimesh("LagoonBroadleafFerns", broadleaf_mesh, fern_xf)
	_add_foliage_multimesh("LagoonHeliconias", heliconia_mesh, heli_xf)

	_build_butterflies(rng)

func _build_butterflies(rng: RandomNumberGenerator) -> void:
	var bf_shader := Shader.new()
	bf_shader.code = """
shader_type spatial;
render_mode cull_disabled, unshaded;

void vertex() {
	float phase = float(INSTANCE_ID) * 1.9;
	float flap = sin(TIME * 14.0 + phase) * 0.85;
	VERTEX.y += abs(VERTEX.x) * flap;
	VERTEX.y += sin(TIME * 2.4 + phase) * 0.25;
	VERTEX.x += sin(TIME * 1.1 + phase) * 0.35;
	VERTEX.z += cos(TIME * 0.9 + phase) * 0.35;
}

void fragment() {
	float wing_mask = smoothstep(0.02, 0.14, abs(UV.x - 0.5)) * (1.0 - smoothstep(0.32, 0.50, length(UV - vec2(0.5))));
	if (wing_mask < 0.22) discard;
	vec3 morpho = vec3(0.18, 0.62, 0.96);
	vec3 monarch = vec3(0.95, 0.65, 0.16);
	vec3 col = mix(morpho, monarch, step(0.5, fract(COLOR.r * 3.7)));
	ALBEDO = col * (0.65 + 0.35 * sin(UV.y * 12.0));
}
"""
	var bf_mat := ShaderMaterial.new()
	bf_mat.shader = bf_shader

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := 0.18
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(-s, 0, s * 0.7))
	st.set_uv(Vector2(1, 1)); st.add_vertex(Vector3(s, 0, s * 0.7))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(s, 0, -s * 0.7))
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(-s, 0, s * 0.7))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(s, 0, -s * 0.7))
	st.set_uv(Vector2(0, 0)); st.add_vertex(Vector3(-s, 0, -s * 0.7))
	var bf_mesh := st.commit()
	bf_mesh.surface_set_material(0, bf_mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = bf_mesh
	mm.instance_count = 32
	for i in range(32):
		var bx: float
		var bz: float
		if i < 20:
			var ang := rng.randf() * TAU
			var rad := rng.randf_range(8.0, LAKE_RADIUS - 2.0)
			bx = LAKE_CENTER.x - 10.0 + cos(ang) * rad * 0.7
			bz = LAKE_CENTER.y + sin(ang) * rad * 0.7
		else:
			bx = rng.randf_range(-42.0, 42.0)
			bz = rng.randf_range(-42.0, 42.0)
		var by := maxf(WATER_LEVEL + 1.0, get_terrain_height(bx, bz) + rng.randf_range(0.8, 2.5))
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(bx, by, bz)))
		mm.set_instance_color(i, Color(rng.randf(), 0.5, 0.5, 1.0))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Butterflies"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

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
	mmi.visibility_range_end = 56.0
	add_child(mmi)
	AutoGraphics.register_grass_multimesh(mmi)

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

		# Fortified Sniper Watchtower + Perimeter Sandbag Bunkers + Explosive Fuel Barrels!
		_spawn_prop("res://assets/models/props/watchtower.glb", c + Vector3(-5.5, 0, -5.5), 35.0, Vector3.ONE, true)
		for k in range(4):
			var ang := float(k) * (PI * 0.5) + 0.35
			var cp := c + Vector3(cos(ang) * 7.5, 0, sin(ang) * 7.5)
			cp.y = get_terrain_height(cp.x, cp.z)
			_spawn_prop("res://assets/models/props/sandbag_bunker.glb", cp, rad_to_deg(-ang) + 90.0, Vector3(1.15, 1.15, 1.15), true)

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

func _build_taj_mahal_complex(tex: Dictionary) -> void:
	var sand_mat := StandardMaterial3D.new()
	if ResourceLoader.exists("res://assets/models/landmarks/red_sandstone_albedo.png"):
		sand_mat.albedo_texture = load("res://assets/models/landmarks/red_sandstone_albedo.png")
	else:
		sand_mat.albedo_color = Color(0.58, 0.29, 0.22)
	if ResourceLoader.exists("res://assets/models/landmarks/red_sandstone_normal.png"):
		sand_mat.normal_enabled = true
		sand_mat.normal_texture = load("res://assets/models/landmarks/red_sandstone_normal.png")
		sand_mat.normal_scale = 0.72
	sand_mat.uv1_scale = Vector3(10, 10, 1)
	sand_mat.roughness = 0.86

	var marble_mat := StandardMaterial3D.new()
	marble_mat.albedo_color = Color(0.95, 0.93, 0.90)
	marble_mat.roughness = 0.34
	marble_mat.metallic = 0.0
	marble_mat.metallic_specular = 0.45

	var lawn_mat := StandardMaterial3D.new()
	lawn_mat.albedo_color = Color(0.16, 0.33, 0.12)
	lawn_mat.roughness = 0.92

	# 1. Agra Red Sandstone Riverfront Terrace & Charbagh Walkways (N-S axis aligned with Avenue_NS!)
	_add_solid_box("TajRiverfrontTerrace", Vector3(0.0, 0.18, -140.0), Vector3(76.0, 0.36, 36.0), sand_mat)
	# Approach steps connecting Charbagh garden up to terrace
	_add_solid_box("TajTerraceStep", Vector3(0.0, 0.08, -121.6), Vector3(16.0, 0.16, 2.2), marble_mat)

	# 2. The Taj Mahal Mausoleum (Sangmarmar White Makrana Marble, facing South +Z over Charbagh)
	_spawn_prop("res://assets/models/landmarks/taj_mahal.glb", Vector3(0.0, 0.36, -140.0), 0.0, Vector3.ONE, true)

	# 3. Flanking Symmetrical Red Sandstone Mosque (West) & Jawab (East) — authentic qarina symmetry
	_add_mughal_pavilion("TajMosqueWest", Vector3(-30.0, 0.36, -140.0), 90.0, sand_mat, marble_mat)
	_add_mughal_pavilion("TajJawabEast", Vector3(30.0, 0.36, -140.0), -90.0, sand_mat, marble_mat)

	# 4. Charbagh Four-Part Paradise Garden (z = -90 .. -122)
	_add_flat_slab("CharbaghAxisWalk", Vector3(0.0, 0.025, -106.0), Vector3(10.0, 0.05, 32.0), marble_mat)
	_add_flat_slab("CharbaghCrossWalk", Vector3(0.0, 0.022, -106.0), Vector3(56.0, 0.044, 5.2), sand_mat)
	for qx in [-16.0, 16.0]:
		for qz in [-97.8, -114.2]:
			_add_flat_slab("CharbaghLawn_%d_%d" % [int(qx), int(qz)], Vector3(qx, 0.015, qz), Vector3(22.0, 0.03, 12.2), lawn_mat)

	# 5. Shimmering Reflecting Pool & Yamuna River Water Shader
	var pool_shader := Shader.new()
	pool_shader.code = """
shader_type spatial;
render_mode blend_mix, cull_back;
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	vec3 n1 = texture(water_normal, UV * 5.0 + vec2(TIME * 0.018, TIME * 0.012)).rgb * 2.0 - 1.0;
	vec3 n2 = texture(water_normal, UV * 6.5 + vec2(-TIME * 0.015, TIME * 0.020)).rgb * 2.0 - 1.0;
	vec3 nrm = normalize(n1 + n2);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	vec3 deep = vec3(0.06, 0.22, 0.30);
	vec3 sky = vec3(0.62, 0.74, 0.86);
	ALBEDO = mix(deep, sky, clamp(0.32 + fresnel * 0.65, 0.0, 0.96));
	NORMAL_MAP = nrm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.28;
	ROUGHNESS = 0.04;
	METALLIC = 0.22;
	SPECULAR = 0.90;
	ALPHA = 0.92;
}
"""
	var pool_mat := ShaderMaterial.new()
	pool_mat.shader = pool_shader
	pool_mat.set_shader_parameter("water_normal", tex["water_normal"])

	# Marble curb & reflecting pool (North-South axis straight to Taj Mahal!)
	_add_flat_slab("TajPoolWater", Vector3(0.0, 0.065, -106.0), Vector3(4.2, 0.04, 28.0), pool_mat)
	for side_x in [-2.3, 2.3]:
		_add_solid_box("TajPoolCurb_%d" % int(side_x * 10), Vector3(side_x, 0.14, -106.0), Vector3(0.42, 0.28, 28.8), marble_mat)

	# Raised White Marble Central Lotus Tank (Al-Kawthar / Chabutra)
	_add_solid_box("TajAlKawthar", Vector3(0.0, 0.24, -106.0), Vector3(6.8, 0.36, 6.8), marble_mat)
	_add_flat_slab("TajAlKawtharWater", Vector3(0.0, 0.44, -106.0), Vector3(5.6, 0.04, 5.6), pool_mat)

	# Grand Red Sandstone Entrance Gateway Arch (Darwaza-i-Rauza) at South end z = -90 (connects from Avenue_NS!)
	for px in [-6.8, 6.8]:
		_add_solid_box("TajGatePier_%d" % int(px * 10), Vector3(px, 3.8, -90.0), Vector3(5.2, 7.6, 4.2), sand_mat)
	_add_solid_box("TajGateLintel", Vector3(0.0, 6.8, -90.0), Vector3(18.8, 2.2, 4.4), sand_mat)
	_add_solid_box("TajGateTrim", Vector3(0.0, 8.0, -90.0), Vector3(19.2, 0.42, 4.7), marble_mat)

	# Low perimeter red sandstone garden walls on East & West
	for wx in [-38.0, 38.0]:
		_add_solid_box("TajGardenWall_%d" % int(wx), Vector3(wx, 1.35, -106.0), Vector3(1.2, 2.7, 34.0), sand_mat)

	# Symmetrical slender cypress/pine rows flanking the Charbagh reflecting pool
	var cypress_meshes := _extract_all_meshes("res://assets/models/props/pine_tall.glb")
	if not cypress_meshes.is_empty():
		var cyp_xf: Array[Transform3D] = []
		for side_x in [-4.8, 4.8]:
			for cz in [-94.0, -99.5, -112.5, -118.0]:
				cyp_xf.append(Transform3D(Basis().scaled(Vector3(0.32, 0.82, 0.32)), Vector3(side_x, 0.0, cz)))
		for c_i in range(cypress_meshes.size()):
			_add_static_multimesh("TajCypressRow_%d" % c_i, cypress_meshes[c_i], cyp_xf)

	# 6. Yamuna River flowing behind the northern Taj Mahal terrace (z = -172)
	var yamuna := MeshInstance3D.new()
	yamuna.name = "YamunaRiver"
	var ypm := PlaneMesh.new()
	ypm.size = Vector2(150.0, 38.0)
	ypm.material = pool_mat
	yamuna.mesh = ypm
	yamuna.position = Vector3(0.0, WATER_LEVEL, -172.0)
	add_child(yamuna)

func _add_mughal_pavilion(pav_name: String, base_pos: Vector3, rot_deg_y: float, sand_mat: Material, marble_mat: Material) -> void:
	var root := Node3D.new()
	root.name = pav_name
	root.position = base_pos
	root.rotation_degrees.y = rot_deg_y
	add_child(root)

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(14.0, 6.2, 7.6)
	bm.material = sand_mat
	body.mesh = bm
	body.position = Vector3(0, 3.1, 0)
	root.add_child(body)

	var trim := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(14.4, 0.45, 8.0)
	tm.material = marble_mat
	trim.mesh = tm
	trim.position = Vector3(0, 6.3, 0)
	root.add_child(trim)

	# Iconic triple white marble onion domes (1 grand central + 2 flanking)
	var domes := [
		{"x": 0.0, "r": 2.45, "y": 7.6},
		{"x": -4.2, "r": 1.55, "y": 7.05},
		{"x": 4.2, "r": 1.55, "y": 7.05},
	]
	for d in domes:
		var dm := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = d["r"]
		sm.height = d["r"] * 2.15
		sm.radial_segments = 16
		sm.rings = 10
		sm.material = marble_mat
		dm.mesh = sm
		dm.position = Vector3(d["x"], d["y"], 0)
		root.add_child(dm)

