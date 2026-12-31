extends Control

const RADAR_RADIUS := 78.0
const WORLD_RANGE := 95.0

func _ready() -> void:
	custom_minimum_size = Vector2(RADAR_RADIUS * 2.0 + 16.0, RADAR_RADIUS * 2.0 + 16.0)

func _process(_delta: float) -> void:
	if GameState.is_game_started:
		queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	# Dark translucent circular background
	draw_circle(center, RADAR_RADIUS + 3.0, Color(0.06, 0.09, 0.14, 0.84))
	draw_arc(center, RADAR_RADIUS + 3.0, 0.0, TAU, 48, Color(0.35, 0.65, 0.95, 0.65), 2.0)
	draw_arc(center, RADAR_RADIUS * 0.5, 0.0, TAU, 36, Color(0.4, 0.5, 0.65, 0.22), 1.0)

	var p := GameState.player_node
	if not is_instance_valid(p):
		return

	var p_pos := p.global_position
	var yaw := p.rotation.y
	var scale_f := RADAR_RADIUS / WORLD_RANGE

	# Building footprints
	for fp in GameState.building_footprints:
		var rel := Vector2(fp["pos"].x - p_pos.x, fp["pos"].z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() <= RADAR_RADIUS - 4.0:
			var bsize := Vector2(fp["size"].x, fp["size"].y) * scale_f
			var rect := Rect2(center + rel - bsize * 0.5, bsize)
			draw_rect(rect, Color(0.42, 0.48, 0.58, 0.55))

	# Outpost rings
	for op in GameState.outposts:
		if op["cleared"]:
			continue
		var rel := Vector2(op["center"].x - p_pos.x, op["center"].z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() > RADAR_RADIUS - 6.0:
			rel = rel.normalized() * (RADAR_RADIUS - 6.0)
		draw_arc(center + rel, 6.0, 0.0, TAU, 16, Color(1.0, 0.72, 0.18, 0.9), 2.0)

	# Pickups
	for pk in GameState.active_pickups:
		if not is_instance_valid(pk):
			continue
		var rel := Vector2(pk.global_position.x - p_pos.x, pk.global_position.z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() <= RADAR_RADIUS - 4.0:
			draw_circle(center + rel, 2.8, Color(0.28, 0.92, 0.95, 0.9))

	# Friendly NPCs
	for npc in GameState.active_npcs:
		if not is_instance_valid(npc):
			continue
		var rel := Vector2(npc.global_position.x - p_pos.x, npc.global_position.z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() <= RADAR_RADIUS - 4.0:
			draw_circle(center + rel, 2.6, Color(0.35, 0.88, 0.48, 0.85))

	# Hostile Enemies
	for en in GameState.active_enemies:
		if not is_instance_valid(en):
			continue
		var rel := Vector2(en.global_position.x - p_pos.x, en.global_position.z - p_pos.z).rotated(yaw) * scale_f
		var clamped := rel
		if clamped.length() > RADAR_RADIUS - 5.0:
			clamped = clamped.normalized() * (RADAR_RADIUS - 5.0)
		draw_circle(center + clamped, 3.4, Color(1.0, 0.25, 0.25, 0.95))

	# North indicator
	var north_dir := Vector2(0.0, -1.0).rotated(yaw) * (RADAR_RADIUS - 8.0)
	draw_circle(center + north_dir, 4.0, Color(0.95, 0.82, 0.28, 0.95))

	# Player directional triangle in center
	var tri := PackedVector2Array([
		center + Vector2(0, -7),
		center + Vector2(-5, 5),
		center + Vector2(5, 5),
	])
	draw_colored_polygon(tri, Color(1.0, 1.0, 1.0, 0.98))
