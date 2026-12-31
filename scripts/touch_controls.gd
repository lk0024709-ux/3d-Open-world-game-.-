extends Control

const JOY_RADIUS := 56.0
const KNOB_RADIUS := 22.0

var _move_touch_id: int = -1
var _look_touch_id: int = -1
var _joy_center := Vector2(106.0, 500.0)
var _joy_default_center := Vector2(106.0, 500.0)
var _joy_knob_pos := Vector2(106.0, 500.0)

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
	visibility_changed.connect(_layout_controls)
	call_deferred("_layout_controls")

func _build_buttons() -> void:
	_btn_fire = _make_round_btn("⌖", Color(0.86, 0.20, 0.22, 0.80), 74, 26)
	_btn_fire.button_down.connect(func():
		GameState.touch_fire_held = true
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_fire()
	)
	_btn_fire.button_up.connect(func(): GameState.touch_fire_held = false)
	add_child(_btn_fire)

	_btn_aim = _make_round_btn("ADS", Color(0.16, 0.42, 0.78, 0.70), 52, 12)
	_btn_aim.toggle_mode = true
	_btn_aim.toggled.connect(func(on: bool): GameState.touch_aim_held = on)
	add_child(_btn_aim)

	_btn_jump = _make_round_btn("▲", Color(0.18, 0.56, 0.40, 0.70), 52, 18)
	_btn_jump.pressed.connect(func(): GameState.touch_jump_queued = true)
	add_child(_btn_jump)

	_btn_reload = _make_round_btn("↻", Color(0.68, 0.48, 0.16, 0.70), 44, 18)
	_btn_reload.pressed.connect(func():
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_reload()
	)
	add_child(_btn_reload)

	_btn_crouch = _make_round_btn("▼", Color(0.24, 0.30, 0.40, 0.70), 44, 16)
	_btn_crouch.toggle_mode = true
	_btn_crouch.toggled.connect(func(on: bool): GameState.touch_crouch = on)
	add_child(_btn_crouch)

	_btn_next_gun = _make_round_btn("SWAP", Color(0.20, 0.26, 0.36, 0.72), 46, 10)
	_btn_next_gun.pressed.connect(func(): GameState.cycle_weapon(1))
	add_child(_btn_next_gun)

	# Sleek top-right pills placed neatly beside the circular radar (zero sky clutter)
	_btn_cam = _make_pill_btn("TPS" if GameState.is_third_person else "FPS", Vector2(54, 30))
	_btn_cam.pressed.connect(func():
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_toggle_camera()
			_btn_cam.text = "TPS" if GameState.is_third_person else "FPS"
	)
	add_child(_btn_cam)

	_btn_pause = _make_pill_btn("||", Vector2(36, 30))
	_btn_pause.pressed.connect(func():
		var hud := get_parent().get_parent()
		if hud and hud.has_method("toggle_pause_from_ui"):
			hud.toggle_pause_from_ui()
	)
	add_child(_btn_pause)

	_btn_interact = _make_pill_btn("TALK [E]", Vector2(128, 36))
	_btn_interact.visible = false
	_btn_interact.pressed.connect(func():
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_interact()
	)
	add_child(_btn_interact)

func _make_round_btn(txt: String, col: Color, sz: int, fsz: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(sz, sz)
	b.size = Vector2(sz, sz)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", fsz)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(1, 1, 1, 0.36)
	sb.corner_radius_top_left = sz / 2
	sb.corner_radius_top_right = sz / 2
	sb.corner_radius_bottom_left = sz / 2
	sb.corner_radius_bottom_right = sz / 2
	b.add_theme_stylebox_override("normal", sb)
	var sb_p := sb.duplicate() as StyleBoxFlat
	sb_p.bg_color = col.lightened(0.24)
	b.add_theme_stylebox_override("pressed", sb_p)
	b.add_theme_stylebox_override("hover", sb)
	return b

func _make_pill_btn(txt: String, sz: Vector2) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = sz
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.14, 0.68)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.50, 0.76, 0.98, 0.38)
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	return b

func _place_abs(ctrl: Control, x: float, y: float, sz: Vector2) -> void:
	ctrl.anchor_left = 0.0
	ctrl.anchor_right = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_bottom = 0.0
	ctrl.position = Vector2(x, y)
	ctrl.size = sz

func _layout_controls() -> void:
	var vp := get_viewport_rect().size
	var w := vp.x
	var h := vp.y
	if w < 100.0 or h < 100.0:
		w = 1280.0
		h = 720.0

	# Joystick lifted comfortably above the compact bottom-left health pill
	_joy_default_center = Vector2(96.0, h - 160.0)
	if _move_touch_id == -1:
		_joy_center = _joy_default_center
		_joy_knob_pos = _joy_center

	# Ergonomic right-thumb action arc clearly above the slim bottom-right weapon pill
	_place_abs(_btn_fire, w - 94.0, h - 156.0, Vector2(74, 74))
	_place_abs(_btn_aim, w - 158.0, h - 142.0, Vector2(52, 52))
	_place_abs(_btn_jump, w - 84.0, h - 220.0, Vector2(52, 52))
	_place_abs(_btn_reload, w - 148.0, h - 204.0, Vector2(44, 44))
	_place_abs(_btn_crouch, w - 212.0, h - 138.0, Vector2(44, 44))
	_place_abs(_btn_next_gun, w - 212.0, h - 196.0, Vector2(46, 46))

	# Clean utility pills tucked neatly next to top-right circular radar
	_place_abs(_btn_pause, w - 200.0, 14.0, Vector2(36, 30))
	_place_abs(_btn_cam, w - 260.0, 14.0, Vector2(54, 30))

	_place_abs(_btn_interact, w * 0.5 - 64.0, h * 0.5 + 52.0, Vector2(128, 36))
	queue_redraw()

func _process(_delta: float) -> void:
	var should_show := GameState.touch_controls_enabled and GameState.is_game_started and not GameState.is_paused and not GameState.is_game_over
	if visible != should_show:
		visible = should_show
		if visible:
			_layout_controls()
	if not visible:
		if _move_touch_id != -1 or _look_touch_id != -1 or GameState.touch_fire_held:
			_reset_touch_state()
		return
	_btn_cam.text = "TPS" if GameState.is_third_person else "FPS"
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

	var w := size.x if size.x >= 100.0 else get_viewport_rect().size.x
	var h := size.y if size.y >= 100.0 else get_viewport_rect().size.y

	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		if ev.pressed:
			if _is_point_on_any_button(ev.position):
				return
			if ev.position.x < w * 0.42 and ev.position.y > h * 0.25 and ev.position.y < h - 62.0 and _move_touch_id == -1:
				_move_touch_id = ev.index
				_joy_center = ev.position
				_joy_knob_pos = ev.position
				_update_joystick(ev.position)
				queue_redraw()
			elif ev.position.x >= w * 0.40 and _look_touch_id == -1:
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
	draw_circle(_joy_center, JOY_RADIUS, Color(0.05, 0.08, 0.13, 0.34))
	draw_arc(_joy_center, JOY_RADIUS, 0.0, TAU, 36, Color(0.60, 0.84, 1.0, 0.45), 1.6)
	draw_circle(_joy_knob_pos, KNOB_RADIUS, Color(0.85, 0.94, 1.0, 0.72) if _move_touch_id != -1 else Color(0.75, 0.84, 0.94, 0.42))
