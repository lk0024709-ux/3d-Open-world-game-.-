extends Control

const RADAR_RADIUS := 62.0
const WORLD_RANGE := 95.0

var _redraw_accum: float = 0.0

func _ready() -> void:
	custom_minimum_size = Vector2(RADAR_RADIUS * 2.0 + 12.0, RADAR_RADIUS * 2.0 + 12.0)

func _process(delta: float) -> void:
	if not GameState.is_game_started:
		return
	_redraw_accum += delta
	if _redraw_accum >= 0.066:
		_redraw_accum = 0.0
		queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	# Dark frosted tactical radar disc with clean hairline rim
	draw_circle(center, RADAR_RADIUS + 2.0, Color(0.04, 0.07, 0.11, 0.72))
	draw_arc(center, RADAR_RADIUS + 2.0, 0.0, TAU, 48, Color(0.50, 0.76, 0.98, 0.48), 1.6)
	draw_arc(center, RADAR_RADIUS * 0.5, 0.0, TAU, 36, Color(0.45, 0.60, 0.78, 0.18), 1.0)

	var p := GameState.player_node
	if not is_instance_valid(p):
		return

	var p_pos := p.global_position
	var yaw := p.rotation.y
	var scale_f := RADAR_RADIUS / WORLD_RANGE

	# Subtle avenue lines projected onto radar for instant spatial clarity
	for axis_dir in [Vector2(1, 0), Vector2(0, 1)]:
		var p1: Vector2 = (axis_dir * -WORLD_RANGE - Vector2(p_pos.x, p_pos.z) * (Vector2.ONE - axis_dir)).rotated(yaw) * scale_f
		var p2: Vector2 = (axis_dir * WORLD_RANGE - Vector2(p_pos.x, p_pos.z) * (Vector2.ONE - axis_dir)).rotated(yaw) * scale_f
		if p1.length() < RADAR_RADIUS * 1.4 or p2.length() < RADAR_RADIUS * 1.4:
			draw_line(center + p1.limit_length(RADAR_RADIUS - 3.0), center + p2.limit_length(RADAR_RADIUS - 3.0), Color(0.28, 0.34, 0.44, 0.42), 3.0)

	# Building silhouettes
	for fp in GameState.building_footprints:
		var rel := Vector2(fp["pos"].x - p_pos.x, fp["pos"].z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() <= RADAR_RADIUS - 4.0:
			var bsize := Vector2(fp["size"].x, fp["size"].y) * scale_f
			draw_rect(Rect2(center + rel - bsize * 0.5, bsize), Color(0.50, 0.56, 0.66, 0.46))

	# Outpost beacons
	for op in GameState.outposts:
		if op["cleared"]:
			continue
		var rel := Vector2(op["center"].x - p_pos.x, op["center"].z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() > RADAR_RADIUS - 5.0:
			rel = rel.normalized() * (RADAR_RADIUS - 5.0)
		draw_arc(center + rel, 5.5, 0.0, TAU, 16, Color(1.0, 0.72, 0.22, 0.92), 1.8)

	# Pickups
	for pk in GameState.active_pickups:
		if not is_instance_valid(pk):
			continue
		var rel := Vector2(pk.global_position.x - p_pos.x, pk.global_position.z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() <= RADAR_RADIUS - 4.0:
			draw_circle(center + rel, 2.4, Color(0.32, 0.90, 0.95, 0.85))

	# Friendly NPCs
	for npc in GameState.active_npcs:
		if not is_instance_valid(npc):
			continue
		var rel := Vector2(npc.global_position.x - p_pos.x, npc.global_position.z - p_pos.z).rotated(yaw) * scale_f
		if rel.length() <= RADAR_RADIUS - 4.0:
			draw_circle(center + rel, 2.3, Color(0.35, 0.88, 0.48, 0.85))

	# Hostile Raiders
	for en in GameState.active_enemies:
		if not is_instance_valid(en):
			continue
		var rel := Vector2(en.global_position.x - p_pos.x, en.global_position.z - p_pos.z).rotated(yaw) * scale_f
		var clamped := rel
		if clamped.length() > RADAR_RADIUS - 4.0:
			clamped = clamped.normalized() * (RADAR_RADIUS - 4.0)
		draw_circle(center + clamped, 3.0, Color(1.0, 0.26, 0.26, 0.95))

	# North indicator pip
	var north_dir := Vector2(0.0, -1.0).rotated(yaw) * (RADAR_RADIUS - 6.0)
	draw_circle(center + north_dir, 3.2, Color(0.98, 0.84, 0.30, 0.95))

	# Player directional chevron
	var tri := PackedVector2Array([
		center + Vector2(0, -6),
		center + Vector2(-4.2, 4.5),
		center + Vector2(0, 2.0),
		center + Vector2(4.2, 4.5),
	])
	draw_colored_polygon(tri, Color(0.98, 0.99, 1.0, 0.96))
