extends Node3D

var _elapsed: float = 0.0
var _duration: float = 0.28
var _is_explosion: bool = false
var _shards: Array[Dictionary] = []

func spawn_impact(pos: Vector3, normal: Vector3, color: Color = Color(1.0, 0.78, 0.32), count: int = 6) -> void:
	global_position = pos + normal * 0.04
	_is_explosion = false
	_duration = 0.26
	for i in range(count):
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.05, 0.05)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = color
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.6
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.material = mat
		m.mesh = bm
		add_child(m)
		var dir := (normal + Vector3(randf_range(-0.9, 0.9), randf_range(0.1, 1.1), randf_range(-0.9, 0.9))).normalized()
		_shards.append({"node": m, "mat": mat, "vel": dir * randf_range(3.2, 7.5)})

func spawn_explosion(pos: Vector3) -> void:
	global_position = pos
	_is_explosion = true
	_duration = 0.65

	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 1.1
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(1.0, 0.55, 0.16, 0.95)
	cmat.emission_enabled = true
	cmat.emission = Color(1.0, 0.45, 0.10)
	cmat.emission_energy_multiplier = 3.8
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.material = cmat
	core.mesh = sm
	add_child(core)
	_shards.append({"node": core, "mat": cmat, "vel": Vector3.UP * 1.2, "is_core": true})

	for i in range(18):
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.14, 0.14, 0.14)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var c := Color(1.0, 0.62, 0.18) if i % 2 == 0 else Color(0.24, 0.22, 0.20)
		mat.albedo_color = c
		if i % 2 == 0:
			mat.emission_enabled = true
			mat.emission = c
			mat.emission_energy_multiplier = 2.8
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.material = mat
		m.mesh = bm
		add_child(m)
		var dir := Vector3(randf_range(-1.0, 1.0), randf_range(0.2, 1.4), randf_range(-1.0, 1.0)).normalized()
		_shards.append({"node": m, "mat": mat, "vel": dir * randf_range(6.0, 14.5)})

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= _duration:
		queue_free()
		return
	var k := _elapsed / _duration
	for s in _shards:
		var node: MeshInstance3D = s["node"]
		var mat: StandardMaterial3D = s["mat"]
		var vel: Vector3 = s["vel"]
		if s.get("is_core", false):
			var sc := 1.0 + k * 5.2
			node.scale = Vector3(sc, sc, sc)
			mat.albedo_color.a = clampf(1.0 - k * 1.2, 0.0, 1.0)
		else:
			node.position += vel * delta
			s["vel"] = vel + Vector3(0, -14.0 * delta, 0)
			node.rotation += Vector3(6.0, 4.5, 5.0) * delta
			mat.albedo_color.a = clampf(1.0 - k, 0.0, 1.0)
