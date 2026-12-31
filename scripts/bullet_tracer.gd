extends Node3D

var _lifetime: float = 0.09
var _elapsed: float = 0.0
var _mesh_inst: MeshInstance3D

func setup(start_pos: Vector3, end_pos: Vector3, color: Color = Color(1.0, 0.85, 0.35)) -> void:
	var dist := start_pos.distance_to(end_pos)
	if dist < 0.05:
		queue_free()
		return
	var mid := (start_pos + end_pos) * 0.5
	global_position = mid
	look_at(end_pos, Vector3.UP if absf((end_pos - start_pos).normalized().y) < 0.95 else Vector3.RIGHT)

	_mesh_inst = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.025, 0.025, dist)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box.material = mat
	_mesh_inst.mesh = box
	add_child(_mesh_inst)

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= _lifetime:
		queue_free()
		return
	if _mesh_inst and _mesh_inst.mesh is BoxMesh:
		var mat := (_mesh_inst.mesh as BoxMesh).material as StandardMaterial3D
		if mat:
			mat.albedo_color.a = clampf(1.0 - (_elapsed / _lifetime), 0.0, 1.0)
