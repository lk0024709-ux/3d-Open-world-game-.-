extends StaticBody3D

const FX_SCRIPT := preload("res://scripts/impact_fx.gd")

var _exploded: bool = false
var _hp: float = 35.0

func _ready() -> void:
	collision_layer = 1 | 4 # World + Shootable Enemy/Target ray mask
	add_to_group("explosive_barrel")
	GameState.active_barrels.append(self)

func _exit_tree() -> void:
	GameState.active_barrels.erase(self)

func take_damage(amount: float) -> void:
	if _exploded:
		return
	_hp -= amount
	if _hp <= 0.0:
		_detonate()

func _detonate() -> void:
	_exploded = true
	var center := global_position + Vector3(0, 0.5, 0)
	if get_parent():
		var fx := Node3D.new()
		fx.set_script(FX_SCRIPT)
		get_parent().add_child(fx)
		fx.spawn_explosion(center)

	AudioSynth.play_sfx("shotgun", 2.0, 0.15)
	GameState.push_notice("FUEL BARREL DETONATED!", Color(1.0, 0.55, 0.18))

	# Damage all raiders & barrels within blast radius 9.5m
	for en in GameState.active_enemies.duplicate():
		if is_instance_valid(en):
			var d: float = en.global_position.distance_to(center)
			if d < 9.5 and en.has_method("take_damage"):
				en.take_damage((1.0 - d / 9.5) * 140.0 + 35.0)
	for b in GameState.active_barrels.duplicate():
		if is_instance_valid(b) and b != self and b.global_position.distance_to(center) < 7.5:
			b.call_deferred("take_damage", 100.0)
	if is_instance_valid(GameState.player_node):
		var pd := GameState.player_node.global_position.distance_to(center)
		if pd < 6.5:
			GameState.damage_player((1.0 - pd / 6.5) * 28.0)

	queue_free()
