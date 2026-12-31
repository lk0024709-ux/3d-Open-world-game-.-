extends Node3D

@export var day_night_controller_path: NodePath

const NPC_SCRIPT := preload("res://scripts/npc_character.gd")
const PICKUP_SCRIPT := preload("res://scripts/pickup.gd")

const WORLD_HALF := 210.0
const GRID_N := 64

func _ready() -> void:
	rebuild_world()

func get_terrain_height(x: float, z: float) -> float:
	# Flat central district & suburbs
	var max_abs := maxf(absf(x), absf(z))
	if max_abs <= 88.0:
		return 0.0

	# Smooth plateau for Hilltop Camp at (-104, -98)
	var camp_d := Vector2(x + 104.0, z + 98.0).length()
	var hill := sin(x * 0.032) * cos(z * 0.029) * 3.8 + sin((x + z) * 0.018) * 2.5
	var radial_rise := clampf((max_abs - 88.0) / 70.0, 0.0, 1.0)
	var edge_wall := pow(clampf((max_abs - 155.0) / 55.0, 0.0, 1.0), 1.6) * 18.0
	var h := (hill + 3.2) * radial_rise + edge_wall

	if camp_d < 24.0:
		var k := clampf((camp_d - 14.0) / 10.0, 0.0, 1.0)
		h = lerpf(4.6, h, k)
	return h

func rebuild_world() -> void:
	for c in get_children():
		c.queue_free()
	GameState.building_footprints.clear()
	GameState.outposts.clear()
	GameState.active_enemies.clear()
	GameState.active_npcs.clear()
	GameState.active_pickups.clear()

	var dn: Node = null
	if day_night_controller_path != NodePath():
		dn = get_node_or_null(day_night_controller_path)
	if dn and dn.has_method("clear_street_lights"):
		dn.clear_street_lights()

	_build_terrain()
	_build_roads_and_plaza()
	_build_town_buildings()
	_build_streetlamps(dn)
	_build_nature_props()
	_build_outposts_and_enemies()
	_build_friendly_npcs()
	_build_world_pickups()

func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step := (WORLD_HALF * 2.0) / float(GRID_N)
	var verts: Array[Vector3] = []
	verts.resize((GRID_N + 1) * (GRID_N + 1))

	for iz in range(GRID_N + 1):
		for ix in range(GRID_N + 1):
			var wx := -WORLD_HALF + float(ix) * step
			var wz := -WORLD_HALF + float(iz) * step
			var wy := get_terrain_height(wx, wz)
			verts[iz * (GRID_N + 1) + ix] = Vector3(wx, wy, wz)

	for iz in range(GRID_N):
		for ix in range(GRID_N):
			var i0 := iz * (GRID_N + 1) + ix
			var i1 := i0 + 1
			var i2 := i0 + (GRID_N + 1)
			var i3 := i2 + 1
			_add_tri(st, verts[i0], verts[i1], verts[i2])
			_add_tri(st, verts[i1], verts[i3], verts[i2])

	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mesh.surface_set_material(0, mat)

	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = mesh
	mi.create_trimesh_collision()
	add_child(mi)

func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var avg_y := (a.y + b.y + c.y) / 3.0
	var cx := (a.x + b.x + c.x) / 3.0
	var cz := (a.z + b.z + c.z) / 3.0
	var max_d := maxf(maxf(absf(a.x), absf(a.z)), maxf(absf(c.x), absf(c.z)))
	var shade := 0.90 + 0.12 * sin(cx * 0.19) * cos(cz * 0.23) + 0.05 * sin((cx - cz) * 0.45)
	var col := Color(0.16 * shade, 0.26 * shade, 0.13 * shade) # Realistic muted olive grass
	if avg_y > 8.5:
		col = Color(0.27 * shade, 0.26 * shade, 0.25 * shade) # Realistic slate rock ridge
	elif avg_y > 2.2:
		col = Color(0.20 * shade, 0.25 * shade, 0.13 * shade) # Dry hillside meadow
	elif max_d < 85.0:
		col = Color(0.17 * shade, 0.28 * shade, 0.14 * shade) # Urban park grass
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)

func _build_roads_and_plaza() -> void:
	var road_mat := StandardMaterial3D.new()
	road_mat.albedo_color = Color(0.13, 0.14, 0.16)
	road_mat.roughness = 0.94
	road_mat.metallic_specular = 0.10

	var plaza_mat := StandardMaterial3D.new()
	plaza_mat.albedo_color = Color(0.33, 0.35, 0.38)
	plaza_mat.roughness = 0.92
	plaza_mat.metallic_specular = 0.12

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.22, 0.24, 0.27)
	trim_mat.roughness = 0.90
	trim_mat.metallic_specular = 0.12

	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.86, 0.72, 0.22)
	stripe_mat.roughness = 0.80
	stripe_mat.metallic_specular = 0.15

	# Central Plaza with stone border & inner courtyard ring
	_add_flat_slab("CentralPlazaTrim", Vector3(0, 0.020, 0), Vector3(30, 0.04, 30), trim_mat)
	_add_flat_slab("CentralPlaza", Vector3(0, 0.026, 0), Vector3(26, 0.05, 26), plaza_mat)
	_add_flat_slab("CentralPlazaInner", Vector3(0, 0.032, 0), Vector3(11, 0.055, 11), trim_mat)

	# Main N-S and E-W Avenues (180m long)
	_add_flat_slab("Avenue_NS", Vector3(0, 0.015, 0), Vector3(11.0, 0.03, 180.0), road_mat)
	_add_flat_slab("Avenue_EW", Vector3(0, 0.016, 0), Vector3(180.0, 0.03, 11.0), road_mat)

	# Ring roads at +/- 54m
	_add_flat_slab("Ring_N", Vector3(0, 0.015, -54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab("Ring_S", Vector3(0, 0.015, 54.0), Vector3(156.0, 0.03, 9.0), road_mat)
	_add_flat_slab("Ring_W", Vector3(-54.0, 0.015, 0), Vector3(9.0, 0.03, 156.0), road_mat)
	_add_flat_slab("Ring_E", Vector3(54.0, 0.015, 0), Vector3(9.0, 0.03, 156.0), road_mat)

	# Dashed road centerlines
	for offset in range(-80, 84, 10):
		if absf(float(offset)) > 16.0:
			_add_flat_slab("DashNS_%d" % offset, Vector3(0, 0.033, float(offset)), Vector3(0.28, 0.01, 4.2), stripe_mat)
			_add_flat_slab("DashEW_%d" % offset, Vector3(float(offset), 0.033, 0), Vector3(4.2, 0.01, 0.28), stripe_mat)

	# Central Monument Obelisk in Plaza
	var mon_mat := StandardMaterial3D.new()
	mon_mat.albedo_color = Color(0.75, 0.77, 0.80)
	_add_solid_box("PlazaBase", Vector3(0, 0.4, 0), Vector3(4.2, 0.8, 4.2), mon_mat)
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.22, 0.56, 0.88)
	pillar_mat.metallic = 0.3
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
	# Uses ALL 9 Quaternius buildings cleanly arranged in city blocks
	var specs := [
		# Downtown NW quadrant
		{"path": "res://assets/models/buildings/Building1_Large.glb", "pos": Vector3(-28, 0, -28), "rot": 0.0, "scale": 2.4, "foot": Vector2(19, 8)},
		{"path": "res://assets/models/buildings/Building2_Large.glb", "pos": Vector3(-28, 0, -74), "rot": 180.0, "scale": 2.4, "foot": Vector2(14, 7)},
		{"path": "res://assets/models/buildings/Building3_Small.glb", "pos": Vector3(-74, 0, -28), "rot": 90.0, "scale": 2.4, "foot": Vector2(11, 8)},
		# Downtown NE quadrant
		{"path": "res://assets/models/buildings/Building3_Big.glb", "pos": Vector3(28, 0, -28), "rot": 0.0, "scale": 2.4, "foot": Vector2(12, 11)},
		{"path": "res://assets/models/buildings/Building4.glb", "pos": Vector3(28, 0, -74), "rot": 180.0, "scale": 2.4, "foot": Vector2(12, 10)},
		{"path": "res://assets/models/buildings/Building1_Small.glb", "pos": Vector3(74, 0, -28), "rot": -90.0, "scale": 2.4, "foot": Vector2(9, 7)},
		# Commercial SE quadrant
		{"path": "res://assets/models/buildings/Building2_Small.glb", "pos": Vector3(28, 0, 28), "rot": 180.0, "scale": 2.4, "foot": Vector2(9, 7)},
		{"path": "res://assets/models/buildings/Building1_Large.glb", "pos": Vector3(74, 0, 28), "rot": -90.0, "scale": 2.4, "foot": Vector2(8, 19)},
		{"path": "res://assets/models/buildings/Building4.glb", "pos": Vector3(28, 0, 74), "rot": 0.0, "scale": 2.4, "foot": Vector2(12, 10)},
		# Residential Suburbs SW & S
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
		_add_trimesh_colliders(inst)
		GameState.building_footprints.append({
			"pos": spec["pos"],
			"size": spec["foot"],
		})

func _add_trimesh_colliders(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).create_trimesh_collision()
		# Ensure generated StaticBody3D is on World layer 1
		for c in node.get_children():
			if c is StaticBody3D:
				c.collision_layer = 1
	for c in node.get_children():
		_add_trimesh_colliders(c)

func _build_streetlamps(dn: Node) -> void:
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.14, 0.15, 0.18)
	pole_mat.metallic = 0.65
	pole_mat.roughness = 0.45

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.90, 0.65)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.85, 0.50)
	bulb_mat.emission_energy_multiplier = 1.8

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
		light.light_color = Color(1.0, 0.84, 0.55)
		light.light_energy = 2.0
		light.omni_range = 16.0
		light.position = Vector3(0, 4.5, 0)
		light.visible = false
		root.add_child(light)
		if dn and dn.has_method("register_street_light"):
			dn.register_street_light(light)

func _build_nature_props() -> void:
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.20, 0.14, 0.09)
	trunk_mat.roughness = 0.96
	trunk_mat.metallic_specular = 0.08
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.11, 0.24, 0.11)
	leaf_mat.roughness = 0.90
	leaf_mat.metallic_specular = 0.10
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.30, 0.31, 0.30)
	rock_mat.roughness = 0.92
	rock_mat.metallic_specular = 0.12

	var rng := RandomNumberGenerator.new()
	rng.seed = 42077
	var placed := 0
	var attempts := 0
	while placed < 75 and attempts < 400:
		attempts += 1
		var rx := rng.randf_range(-165.0, 165.0)
		var rz := rng.randf_range(-165.0, 165.0)
		# Keep off central roads & plaza
		if absf(rx) < 14.0 or absf(rz) < 14.0:
			continue
		if absf(absf(rx) - 54.0) < 11.0 or absf(absf(rz) - 54.0) < 11.0:
			continue
		if absf(rx) < 82.0 and absf(rz) < 82.0 and rng.randf() < 0.65:
			continue
		var ry := get_terrain_height(rx, rz)
		if rng.randf() < 0.78:
			_spawn_tree(Vector3(rx, ry, rz), rng.randf_range(0.85, 1.45), trunk_mat, leaf_mat)
		else:
			_spawn_rock(Vector3(rx, ry, rz), rng.randf_range(0.9, 2.2), rock_mat)
		placed += 1

func _spawn_tree(pos: Vector3, s: float, trunk_mat: Material, leaf_mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.position = pos
	add_child(sb)

	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.35 * s
	cs.height = 3.2 * s
	col.shape = cs
	col.position = Vector3(0, 1.6 * s, 0)
	sb.add_child(col)

	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.18 * s
	tm.bottom_radius = 0.28 * s
	tm.height = 2.4 * s
	tm.material = trunk_mat
	trunk.mesh = tm
	trunk.position = Vector3(0, 1.2 * s, 0)
	sb.add_child(trunk)

	for tier in range(2):
		var crown := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = (1.5 - tier * 0.35) * s
		cm.height = 2.2 * s
		cm.radial_segments = 7
		cm.material = leaf_mat
		crown.mesh = cm
		crown.position = Vector3(0, (2.6 + tier * 1.15) * s, 0)
		sb.add_child(crown)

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
	sm.radial_segments = 6
	sm.rings = 3
	sm.material = rock_mat
	mi.mesh = sm
	mi.position = Vector3(0, 0.45 * s, 0)
	sb.add_child(mi)

func _build_outposts_and_enemies() -> void:
	var crate_mat := StandardMaterial3D.new()
	crate_mat.albedo_color = Color(0.46, 0.33, 0.19)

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

		# Tactical cover crates around outpost
		for k in range(4):
			var ang := float(k) * (PI * 0.5) + 0.4
			var cp := c + Vector3(cos(ang) * 6.5, 0, sin(ang) * 6.5)
			cp.y = get_terrain_height(cp.x, cp.z) + 0.65
			_add_solid_box("OutpostCrate_%d_%d" % [idx, k], cp, Vector3(2.2, 1.3, 1.3), crate_mat)

		# Spawn raiders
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
	# Commander Quest Giver in Central Plaza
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
	# Unlockable weapons from Ultimate Gun Pack + Supplies around the open world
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
