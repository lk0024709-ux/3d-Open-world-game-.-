extends Area3D

@export var pickup_type: String = "weapon" # "weapon", "health", "ammo"
@export var weapon_id: String = "shotgun"
@export var model_path: String = "res://assets/models/guns_pack/Shotgun_1.glb"
@export var label_text: String = "Combat Shotgun"
@export var respawn_time: float = 0.0 # > 0 for respawning supplies

var _visual_pivot: Node3D
var _ring_mesh: MeshInstance3D
var _active: bool = true
var _respawn_timer: float = 0.0
var _spin_t: float = 0.0

func _ready() -> void:
	collision_layer = 16 # Layer 5: Pickup
	collision_mask = 2   # Layer 2: Player
	monitoring = true
	monitorable = false

	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.35
	col.shape = sphere
	col.position = Vector3(0, 0.8, 0)
	add_child(col)

	_visual_pivot = Node3D.new()
	_visual_pivot.position = Vector3(0, 0.95, 0)
	add_child(_visual_pivot)

	var accent := Color(0.25, 0.85, 1.0)
	if pickup_type == "health":
		accent = Color(0.25, 0.95, 0.45)
	elif pickup_type == "ammo":
		accent = Color(1.0, 0.78, 0.2)

	if pickup_type == "weapon" and model_path != "" and ResourceLoader.exists(model_path):
		var ps := load(model_path) as PackedScene
		if ps:
			var model := ps.instantiate()
			model.scale = Vector3(0.26, 0.26, 0.26)
			_visual_pivot.add_child(model)
	elif pickup_type == "health":
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.55, 0.38, 0.38)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.92, 0.95, 0.95)
		bm.material = mat
		box.mesh = bm
		_visual_pivot.add_child(box)

		var cross_h := MeshInstance3D.new()
		var chm := BoxMesh.new()
		chm.size = Vector3(0.28, 0.09, 0.41)
		var cmat := StandardMaterial3D.new()
		cmat.albedo_color = Color(0.18, 0.85, 0.35)
		cmat.emission_enabled = true
		cmat.emission = Color(0.18, 0.85, 0.35)
		chm.material = cmat
		cross_h.mesh = chm
		_visual_pivot.add_child(cross_h)

		var cross_v := MeshInstance3D.new()
		var cvm := BoxMesh.new()
		cvm.size = Vector3(0.09, 0.28, 0.41)
		cvm.material = cmat
		cross_v.mesh = cvm
		_visual_pivot.add_child(cross_v)
	else:
		# Ammo crate
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.58, 0.36, 0.36)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.24, 0.34, 0.22)
		bm.material = mat
		box.mesh = bm
		_visual_pivot.add_child(box)

	# Glowing base ring
	_ring_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.75
	cyl.bottom_radius = 0.82
	cyl.height = 0.05
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(accent.r, accent.g, accent.b, 0.45)
	rmat.emission_enabled = true
	rmat.emission = accent
	rmat.emission_energy_multiplier = 1.8
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material = rmat
	_ring_mesh.mesh = cyl
	_ring_mesh.position = Vector3(0, 0.04, 0)
	add_child(_ring_mesh)

	body_entered.connect(_on_body_entered)
	GameState.active_pickups.append(self)

func _exit_tree() -> void:
	GameState.active_pickups.erase(self)

func _process(delta: float) -> void:
	if not _active:
		if respawn_time > 0.0:
			_respawn_timer -= delta
			if _respawn_timer <= 0.0:
				_set_active(true)
		return
	_spin_t += delta
	if _visual_pivot:
		_visual_pivot.rotation.y += delta * 1.8
		_visual_pivot.position.y = 0.92 + sin(_spin_t * 2.6) * 0.14

func _set_active(state: bool) -> void:
	_active = state
	_visual_pivot.visible = state
	_ring_mesh.visible = state
	monitoring = state

func _on_body_entered(body: Node3D) -> void:
	if not _active or not body.is_in_group("player"):
		return
	if pickup_type == "health":
		if GameState.health >= GameState.max_health:
			return
		GameState.heal_player(45.0)
		GameState.push_notice("Picked up Medkit (+45 HP)", Color(0.35, 0.95, 0.55))
	elif pickup_type == "ammo":
		GameState.refill_all_ammo()
		GameState.push_notice("Picked up Ammo Crate (All Weapons Refilled)", Color(1.0, 0.84, 0.3))
	else:
		var msg := GameState.unlock_or_refill_weapon(weapon_id, 45)
		GameState.pickups_collected += 1
		GameState.score += 75
		GameState.emit_signal("score_changed", GameState.score, GameState.kills)
		GameState.push_notice(msg, Color(0.35, 0.88, 1.0))

	AudioSynth.play_sfx("pickup", -5.0)
	if respawn_time > 0.0:
		_respawn_timer = respawn_time
		_set_active(false)
	else:
		queue_free()
