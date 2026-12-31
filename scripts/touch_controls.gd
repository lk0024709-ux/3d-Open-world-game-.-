extends Control

const JOY_RADIUS := 68.0
const KNOB_RADIUS := 28.0

var _move_touch_id: int = -1
var _look_touch_id: int = -1
var _joy_center := Vector2(145.0, 560.0)
var _joy_default_center := Vector2(145.0, 560.0)
var _joy_knob_pos := Vector2(145.0, 560.0)

var _btn_fire: Button
var _btn_aim: Button
var _btn_jump: Button
var _btn_reload: Button
var _btn_crouch: Button
var _btn_cam: Button
var _btn_pause: Button
var _btn_next_gun: Button
var _btn_interact: Button

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_buttons()
	resized.connect(_layout_controls)
	_layout_controls()

func _build_buttons() -> void:
	_btn_fire = _make_round_btn("FIRE", Color(0.88, 0.22, 0.22, 0.78), 88)
	_btn_fire.button_down.connect(func():
		GameState.touch_fire_held = true
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_fire()
	)
	_btn_fire.button_up.connect(func(): GameState.touch_fire_held = false)
	add_child(_btn_fire)

	_btn_aim = _make_round_btn("AIM", Color(0.20, 0.48, 0.85, 0.72), 62)
	_btn_aim.toggle_mode = true
	_btn_aim.toggled.connect(func(on: bool): GameState.touch_aim_held = on)
	add_child(_btn_aim)

	_btn_jump = _make_round_btn("JUMP", Color(0.22, 0.65, 0.44, 0.72), 62)
	_btn_jump.pressed.connect(func(): GameState.touch_jump_queued = true)
	add_child(_btn_jump)

	_btn_reload = _make_round_btn("RLD", Color(0.75, 0.54, 0.18, 0.72), 54)
	_btn_reload.pressed.connect(func():
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_reload()
	)
	add_child(_btn_reload)

	_btn_crouch = _make_round_btn("CRCH", Color(0.32, 0.38, 0.48, 0.72), 54)
	_btn_crouch.toggle_mode = true
	_btn_crouch.toggled.connect(func(on: bool): GameState.touch_crouch = on)
	add_child(_btn_crouch)

	_btn_next_gun = _make_round_btn("GUN ↻", Color(0.28, 0.34, 0.44, 0.75), 58)
	_btn_next_gun.pressed.connect(func(): GameState.cycle_weapon(1))
	add_child(_btn_next_gun)

	_btn_cam = _make_pill_btn("VIEW [1P/3P]", Vector2(118, 36))
	_btn_cam.pressed.connect(func():
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_toggle_camera()
	)
	add_child(_btn_cam)

	_btn_pause = _make_pill_btn("PAUSE ||", Vector2(96, 36))
	_btn_pause.pressed.connect(func():
		var hud := get_parent().get_parent()
		if hud and hud.has_method("toggle_pause_from_ui"):
			hud.toggle_pause_from_ui()
	)
	add_child(_btn_pause)

	_btn_interact = _make_pill_btn("TALK [E]", Vector2(140, 44))
	_btn_interact.visible = false
	_btn_interact.pressed.connect(func():
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_interact()
	)
	add_child(_btn_interact)

func _make_round_btn(txt: String, col: Color, sz: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(sz, sz)
	b.size = Vector2(sz, sz)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(1, 1, 1, 0.45)
	sb.corner_radius_top_left = sz / 2
	sb.corner_radius_top_right = sz / 2
	sb.corner_radius_bottom_left = sz / 2
	sb.corner_radius_bottom_right = sz / 2
	b.add_theme_stylebox_override("normal", sb)
	var sb_p := sb.duplicate() as StyleBoxFlat
	sb_p.bg_color = col.lightened(0.22)
	b.add_theme_stylebox_override("pressed", sb_p)
	b.add_theme_stylebox_override("hover", sb)
	return b

func _make_pill_btn(txt: String, sz: Vector2) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = sz
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.14, 0.22, 0.78)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.45, 0.70, 0.95, 0.55)
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_bottom_right = 10
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	return b

func _layout_controls() -> void:
	var w := size.x
	var h := size.y
	if w < 100.0 or h < 100.0:
		return

	_joy_default_center = Vector2(132.0, h - 182.0)
	if _move_touch_id == -1:
		_joy_center = _joy_default_center
		_joy_knob_pos = _joy_center

	_btn_fire.position = Vector2(w - 118.0, h - 224.0)
	_btn_aim.position = Vector2(w - 196.0, h - 208.0)
	_btn_jump.position = Vector2(w - 108.0, h - 300.0)
	_btn_reload.position = Vector2(w - 182.0, h - 278.0)
	_btn_crouch.position = Vector2(w - 252.0, h - 204.0)
	_btn_next_gun.position = Vector2(w - 252.0, h - 274.0)

	_btn_pause.position = Vector2(314.0, 16.0)
	_btn_cam.position = Vector2(314.0, 58.0)
	_btn_interact.position = Vector2(w * 0.5 - 70.0, h * 0.5 + 72.0)
	queue_redraw()

func _process(_delta: float) -> void:
	visible = GameState.touch_controls_enabled and GameState.is_game_started and not GameState.is_paused and not GameState.is_game_over
	if not visible:
		if _move_touch_id != -1 or _look_touch_id != -1 or GameState.touch_fire_held:
			_reset_touch_state()
		return
	if is_instance_valid(GameState.player_node) and GameState.player_node.has_method("get_nearest_interact_prompt"):
		var prompt: String = GameState.player_node.get_nearest_interact_prompt()
		_btn_interact.visible = prompt != ""

func _reset_touch_state() -> void:
	_move_touch_id = -1
	_look_touch_id = -1
	_joy_center = _joy_default_center
	_joy_knob_pos = _joy_center
	GameState.touch_move_vec = Vector2.ZERO
	GameState.touch_sprint = false
	GameState.touch_fire_held = false
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not visible:
		return

	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		if ev.pressed:
			# Ignore touches directly over any visible button
			if _is_point_on_any_button(ev.position):
				return
			if ev.position.x < size.x * 0.44 and ev.position.y > size.y * 0.30 and _move_touch_id == -1:
				_move_touch_id = ev.index
				_joy_center = ev.position
				_joy_knob_pos = ev.position
				_update_joystick(ev.position)
				queue_redraw()
			elif ev.position.x >= size.x * 0.42 and _look_touch_id == -1:
				_look_touch_id = ev.index
		else:
			if ev.index == _move_touch_id:
				_move_touch_id = -1
				_joy_center = _joy_default_center
				_joy_knob_pos = _joy_center
				GameState.touch_move_vec = Vector2.ZERO
				GameState.touch_sprint = false
				queue_redraw()
			elif ev.index == _look_touch_id:
				_look_touch_id = -1

	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _move_touch_id:
			_update_joystick(drag.position)
			queue_redraw()
		elif drag.index == _look_touch_id:
			GameState.touch_look_delta += drag.relative

func _is_point_on_any_button(pt: Vector2) -> bool:
	for b in [_btn_fire, _btn_aim, _btn_jump, _btn_reload, _btn_crouch, _btn_cam, _btn_pause, _btn_next_gun, _btn_interact]:
		if b and b.visible and b.get_global_rect().has_point(pt):
			return true
	return false

func _update_joystick(pos: Vector2) -> void:
	var offset := pos - _joy_center
	var dist := offset.length()
	if dist > JOY_RADIUS:
		offset = offset.normalized() * JOY_RADIUS
	_joy_knob_pos = _joy_center + offset
	var norm := offset / JOY_RADIUS
	GameState.touch_move_vec = norm
	GameState.touch_sprint = dist >= JOY_RADIUS * 0.82

func _draw() -> void:
	if not visible:
		return
	# Virtual Thumbstick ring + knob
	draw_circle(_joy_center, JOY_RADIUS, Color(0.08, 0.12, 0.18, 0.42))
	draw_arc(_joy_center, JOY_RADIUS, 0.0, TAU, 36, Color(0.45, 0.78, 1.0, 0.65), 2.5)
	draw_circle(_joy_knob_pos, KNOB_RADIUS, Color(0.75, 0.90, 1.0, 0.75) if _move_touch_id != -1 else Color(0.65, 0.78, 0.92, 0.50))
