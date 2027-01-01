extends Control

const JOY_BASE_RADIUS := 56.0
const KNOB_BASE_RADIUS := 22.0
const LAYOUT_CFG_PATH := "user://hud_layout.cfg"

const CONTROL_LABELS := {
	"joy": "Joystick",
	"fire": "Fire",
	"aim": "ADS",
	"jump": "Jump",
	"reload": "Reload",
	"crouch": "Crouch",
	"swap": "Swap",
	"cam": "FPS/TPS",
	"pause": "Pause",
	"interact": "Talk [E]",
}

const CONTROL_ORDER := ["joy", "fire", "aim", "jump", "reload", "crouch", "swap", "cam", "pause", "interact"]

var _move_touch_id: int = -1
var _look_touch_id: int = -1
var _joy_center := Vector2(96.0, 560.0)
var _joy_default_center := Vector2(96.0, 560.0)
var _joy_knob_pos := Vector2(96.0, 560.0)
var _joy_radius: float = JOY_BASE_RADIUS
var _knob_radius: float = KNOB_BASE_RADIUS
var _joy_alpha: float = 1.0

var _btn_fire: Button
var _btn_aim: Button
var _btn_jump: Button
var _btn_reload: Button
var _btn_crouch: Button
var _btn_cam: Button
var _btn_pause: Button
var _btn_next_gun: Button
var _btn_interact: Button

var _buttons_by_id: Dictionary = {}
var _base_sizes: Dictionary = {}
var _custom_layout: Dictionary = {} # id -> { "nx": float, "ny": float, "scale": float, "alpha": float }
var _backup_layout: Dictionary = {}

# Edit mode state
var is_editing: bool = false
var _selected_id: String = "fire"
var _dragging_id: String = ""
var _drag_pointer_id: int = -1
var _drag_offset: Vector2 = Vector2.ZERO
var _mouse_dragging: bool = false
var _on_edit_closed: Callable = Callable()

var _editor_bar: PanelContainer
var _ed_title: Label
var _ed_size_lbl: Label
var _ed_size_slider: HSlider
var _ed_alpha_lbl: Label
var _ed_alpha_slider: HSlider
var _ed_syncing: bool = false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_buttons()
	_build_editor_bar()
	_load_layout()
	resized.connect(_layout_controls)
	visibility_changed.connect(_layout_controls)
	call_deferred("_layout_controls")

func _build_buttons() -> void:
	_btn_fire = _make_round_btn("⌖", Color(0.86, 0.20, 0.22, 0.84), 74, 26)
	_btn_fire.button_down.connect(func():
		if is_editing:
			return
		GameState.touch_fire_held = true
		if is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_fire()
	)
	_btn_fire.button_up.connect(func(): GameState.touch_fire_held = false)
	add_child(_btn_fire)

	_btn_aim = _make_round_btn("ADS", Color(0.16, 0.42, 0.78, 0.74), 52, 12)
	_btn_aim.toggle_mode = true
	_btn_aim.toggled.connect(func(on: bool):
		if not is_editing:
			GameState.touch_aim_held = on
	)
	add_child(_btn_aim)

	_btn_jump = _make_round_btn("▲", Color(0.18, 0.56, 0.40, 0.74), 52, 18)
	_btn_jump.pressed.connect(func():
		if not is_editing:
			GameState.touch_jump_queued = true
	)
	add_child(_btn_jump)

	_btn_reload = _make_round_btn("↻", Color(0.68, 0.48, 0.16, 0.74), 44, 18)
	_btn_reload.pressed.connect(func():
		if not is_editing and is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_reload()
	)
	add_child(_btn_reload)

	_btn_crouch = _make_round_btn("▼", Color(0.24, 0.30, 0.40, 0.74), 44, 16)
	_btn_crouch.toggle_mode = true
	_btn_crouch.toggled.connect(func(on: bool):
		if not is_editing:
			GameState.touch_crouch = on
	)
	add_child(_btn_crouch)

	_btn_next_gun = _make_round_btn("SWAP", Color(0.20, 0.26, 0.36, 0.76), 46, 10)
	_btn_next_gun.pressed.connect(func():
		if not is_editing:
			GameState.cycle_weapon(1)
	)
	add_child(_btn_next_gun)

	_btn_cam = _make_pill_btn("TPS" if GameState.is_third_person else "FPS", Vector2(54, 30))
	_btn_cam.pressed.connect(func():
		if not is_editing and is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_toggle_camera()
			_btn_cam.text = "TPS" if GameState.is_third_person else "FPS"
	)
	add_child(_btn_cam)

	_btn_pause = _make_pill_btn("||", Vector2(36, 30))
	_btn_pause.pressed.connect(func():
		if is_editing:
			return
		var hud := get_parent().get_parent()
		if hud and hud.has_method("toggle_pause_from_ui"):
			hud.toggle_pause_from_ui()
	)
	add_child(_btn_pause)

	_btn_interact = _make_pill_btn("TALK [E]", Vector2(128, 36))
	_btn_interact.visible = false
	_btn_interact.pressed.connect(func():
		if not is_editing and is_instance_valid(GameState.player_node):
			GameState.player_node.trigger_interact()
	)
	add_child(_btn_interact)

	_buttons_by_id = {
		"fire": _btn_fire,
		"aim": _btn_aim,
		"jump": _btn_jump,
		"reload": _btn_reload,
		"crouch": _btn_crouch,
		"swap": _btn_next_gun,
		"cam": _btn_cam,
		"pause": _btn_pause,
		"interact": _btn_interact,
	}
	_base_sizes = {
		"fire": Vector2(74, 74),
		"aim": Vector2(52, 52),
		"jump": Vector2(52, 52),
		"reload": Vector2(44, 44),
		"crouch": Vector2(44, 44),
		"swap": Vector2(46, 46),
		"cam": Vector2(54, 30),
		"pause": Vector2(36, 30),
		"interact": Vector2(128, 36),
	}

func _build_editor_bar() -> void:
	_editor_bar = PanelContainer.new()
	_editor_bar.visible = false
	_editor_bar.anchor_left = 0.5
	_editor_bar.anchor_right = 0.5
	_editor_bar.offset_left = -280
	_editor_bar.offset_right = 280
	_editor_bar.offset_top = 12
	_editor_bar.offset_bottom = 112
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.14, 0.94)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.38, 0.80, 1.0, 0.72)
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_editor_bar.add_theme_stylebox_override("panel", sb)
	add_child(_editor_bar)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_editor_bar.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vb.add_child(top)

	_ed_title = Label.new()
	_ed_title.text = "HUD Editor — Tap & drag any button"
	_ed_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ed_title.add_theme_font_size_override("font_size", 13)
	_ed_title.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	top.add_child(_ed_title)

	var btn_reset := Button.new()
	btn_reset.text = "Reset"
	btn_reset.focus_mode = Control.FOCUS_NONE
	btn_reset.custom_minimum_size = Vector2(64, 28)
	btn_reset.pressed.connect(_on_editor_reset)
	top.add_child(btn_reset)

	var btn_cancel := Button.new()
	btn_cancel.text = "Cancel"
	btn_cancel.focus_mode = Control.FOCUS_NONE
	btn_cancel.custom_minimum_size = Vector2(68, 28)
	btn_cancel.pressed.connect(_on_editor_cancel)
	top.add_child(btn_cancel)

	var btn_save := Button.new()
	btn_save.text = "Save"
	btn_save.focus_mode = Control.FOCUS_NONE
	btn_save.custom_minimum_size = Vector2(68, 28)
	btn_save.add_theme_color_override("font_color", Color(0.45, 1.0, 0.62))
	btn_save.pressed.connect(_on_editor_save)
	top.add_child(btn_save)

	var sliders := HBoxContainer.new()
	sliders.add_theme_constant_override("separation", 14)
	vb.add_child(sliders)

	_ed_size_lbl = Label.new()
	_ed_size_lbl.text = "Size 100%"
	_ed_size_lbl.custom_minimum_size = Vector2(74, 0)
	_ed_size_lbl.add_theme_font_size_override("font_size", 11)
	sliders.add_child(_ed_size_lbl)

	_ed_size_slider = HSlider.new()
	_ed_size_slider.min_value = 0.60
	_ed_size_slider.max_value = 1.60
	_ed_size_slider.step = 0.05
	_ed_size_slider.value = 1.0
	_ed_size_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ed_size_slider.value_changed.connect(_on_size_slider_changed)
	sliders.add_child(_ed_size_slider)

	_ed_alpha_lbl = Label.new()
	_ed_alpha_lbl.text = "Opacity 100%"
	_ed_alpha_lbl.custom_minimum_size = Vector2(88, 0)
	_ed_alpha_lbl.add_theme_font_size_override("font_size", 11)
	sliders.add_child(_ed_alpha_lbl)

	_ed_alpha_slider = HSlider.new()
	_ed_alpha_slider.min_value = 0.25
	_ed_alpha_slider.max_value = 1.00
	_ed_alpha_slider.step = 0.05
	_ed_alpha_slider.value = 1.0
	_ed_alpha_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ed_alpha_slider.value_changed.connect(_on_alpha_slider_changed)
	sliders.add_child(_ed_alpha_slider)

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

func _get_viewport_dims() -> Vector2:
	var vp := get_viewport_rect().size
	if vp.x < 100.0 or vp.y < 100.0:
		return Vector2(1280.0, 720.0)
	return vp

func _get_default_positions(w: float, h: float) -> Dictionary:
	return {
		"joy": Vector2(96.0, h - 160.0),
		"fire": Vector2(w - 94.0, h - 156.0),
		"aim": Vector2(w - 158.0, h - 142.0),
		"jump": Vector2(w - 84.0, h - 220.0),
		"reload": Vector2(w - 148.0, h - 204.0),
		"crouch": Vector2(w - 212.0, h - 138.0),
		"swap": Vector2(w - 212.0, h - 196.0),
		"pause": Vector2(w - 200.0, 14.0),
		"cam": Vector2(w - 260.0, 14.0),
		"interact": Vector2(w * 0.5 - 64.0, h * 0.5 + 52.0),
	}

func _get_entry(id: String) -> Dictionary:
	if _custom_layout.has(id):
		return _custom_layout[id]
	return {"nx": -1.0, "ny": -1.0, "scale": 1.0, "alpha": 1.0}

func _ensure_entry(id: String) -> Dictionary:
	if not _custom_layout.has(id):
		var vp := _get_viewport_dims()
		var defs := _get_default_positions(vp.x, vp.y)
		var p: Vector2 = defs.get(id, vp * 0.5)
		_custom_layout[id] = {
			"nx": p.x / maxf(vp.x, 1.0),
			"ny": p.y / maxf(vp.y, 1.0),
			"scale": 1.0,
			"alpha": 1.0,
		}
	return _custom_layout[id]

func _place_abs(ctrl: Control, x: float, y: float, sz: Vector2, sc: float, alpha: float) -> void:
	ctrl.anchor_left = 0.0
	ctrl.anchor_right = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_bottom = 0.0
	ctrl.scale = Vector2(sc, sc)
	ctrl.size = sz
	ctrl.custom_minimum_size = sz
	ctrl.position = Vector2(x, y)
	ctrl.modulate = Color(1, 1, 1, clampf(alpha, 0.25, 1.0))

func _layout_controls() -> void:
	var vp := _get_viewport_dims()
	var w := vp.x
	var h := vp.y
	var defs := _get_default_positions(w, h)

	var joy_cfg := _get_entry("joy")
	var joy_sc: float = clampf(float(joy_cfg.get("scale", 1.0)), 0.60, 1.60)
	_joy_radius = JOY_BASE_RADIUS * joy_sc
	_knob_radius = KNOB_BASE_RADIUS * joy_sc
	_joy_alpha = clampf(float(joy_cfg.get("alpha", 1.0)), 0.25, 1.0)
	if float(joy_cfg.get("nx", -1.0)) >= 0.0 and float(joy_cfg.get("ny", -1.0)) >= 0.0:
		_joy_default_center = Vector2(
			clampf(float(joy_cfg["nx"]) * w, _joy_radius + 6.0, w - _joy_radius - 6.0),
			clampf(float(joy_cfg["ny"]) * h, _joy_radius + 6.0, h - _joy_radius - 6.0)
		)
	else:
		_joy_default_center = defs["joy"]
	if _move_touch_id == -1:
		_joy_center = _joy_default_center
		_joy_knob_pos = _joy_center

	for id in _buttons_by_id.keys():
		var ctrl: Button = _buttons_by_id[id]
		if not is_instance_valid(ctrl):
			continue
		var cfg := _get_entry(id)
		var sc: float = clampf(float(cfg.get("scale", 1.0)), 0.60, 1.60)
		var alpha: float = clampf(float(cfg.get("alpha", 1.0)), 0.25, 1.0)
		var base_sz: Vector2 = _base_sizes[id]
		var scaled_sz := base_sz * sc
		var pos: Vector2 = defs[id]
		if float(cfg.get("nx", -1.0)) >= 0.0 and float(cfg.get("ny", -1.0)) >= 0.0:
			pos = Vector2(float(cfg["nx"]) * w, float(cfg["ny"]) * h)
		pos.x = clampf(pos.x, 4.0, maxf(4.0, w - scaled_sz.x - 4.0))
		pos.y = clampf(pos.y, 4.0, maxf(4.0, h - scaled_sz.y - 4.0))
		_place_abs(ctrl, pos.x, pos.y, base_sz, sc, alpha)

	queue_redraw()

func enter_edit_mode(on_closed: Callable = Callable()) -> void:
	is_editing = true
	_on_edit_closed = on_closed
	_backup_layout = _custom_layout.duplicate(true)
	_reset_touch_state()
	visible = true
	_editor_bar.visible = true
	_btn_interact.visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	for id in _buttons_by_id.keys():
		var b: Button = _buttons_by_id[id]
		if is_instance_valid(b):
			b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_control(_selected_id if _selected_id in CONTROL_ORDER else "fire")
	_layout_controls()

func _exit_edit_mode() -> void:
	is_editing = false
	_dragging_id = ""
	_drag_pointer_id = -1
	_mouse_dragging = false
	_editor_bar.visible = false
	_btn_interact.visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for id in _buttons_by_id.keys():
		var b: Button = _buttons_by_id[id]
		if is_instance_valid(b):
			b.mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()
	if _on_edit_closed.is_valid():
		var cb := _on_edit_closed
		_on_edit_closed = Callable()
		cb.call()

func _select_control(id: String) -> void:
	_selected_id = id
	var cfg := _ensure_entry(id)
	_ed_syncing = true
	var sc := float(cfg.get("scale", 1.0))
	var al := float(cfg.get("alpha", 1.0))
	_ed_title.text = "Selected: %s  (drag to move)" % CONTROL_LABELS.get(id, id)
	_ed_size_slider.value = sc
	_ed_size_lbl.text = "Size %d%%" % int(round(sc * 100.0))
	_ed_alpha_slider.value = al
	_ed_alpha_lbl.text = "Opacity %d%%" % int(round(al * 100.0))
	_ed_syncing = false
	queue_redraw()

func _on_size_slider_changed(val: float) -> void:
	if _ed_syncing or not is_editing:
		return
	var cfg := _ensure_entry(_selected_id)
	cfg["scale"] = val
	_ed_size_lbl.text = "Size %d%%" % int(round(val * 100.0))
	_layout_controls()

func _on_alpha_slider_changed(val: float) -> void:
	if _ed_syncing or not is_editing:
		return
	var cfg := _ensure_entry(_selected_id)
	cfg["alpha"] = val
	_ed_alpha_lbl.text = "Opacity %d%%" % int(round(val * 100.0))
	_layout_controls()

func _on_editor_reset() -> void:
	_custom_layout.clear()
	_layout_controls()
	_select_control(_selected_id)

func _on_editor_cancel() -> void:
	_custom_layout = _backup_layout.duplicate(true)
	_layout_controls()
	_exit_edit_mode()

func _on_editor_save() -> void:
	_save_layout()
	_exit_edit_mode()
	GameState.push_notice("Custom HUD layout saved!", Color(0.45, 0.96, 0.62))

func _save_layout() -> void:
	var cf := ConfigFile.new()
	for id in _custom_layout.keys():
		var cfg: Dictionary = _custom_layout[id]
		cf.set_value(id, "nx", float(cfg.get("nx", -1.0)))
		cf.set_value(id, "ny", float(cfg.get("ny", -1.0)))
		cf.set_value(id, "scale", float(cfg.get("scale", 1.0)))
		cf.set_value(id, "alpha", float(cfg.get("alpha", 1.0)))
	cf.save(LAYOUT_CFG_PATH)

func _load_layout() -> void:
	_custom_layout.clear()
	var cf := ConfigFile.new()
	if cf.load(LAYOUT_CFG_PATH) != OK:
		return
	for id in cf.get_sections():
		if not (id in CONTROL_ORDER):
			continue
		_custom_layout[id] = {
			"nx": float(cf.get_value(id, "nx", -1.0)),
			"ny": float(cf.get_value(id, "ny", -1.0)),
			"scale": clampf(float(cf.get_value(id, "scale", 1.0)), 0.60, 1.60),
			"alpha": clampf(float(cf.get_value(id, "alpha", 1.0)), 0.25, 1.00),
		}

func _process(_delta: float) -> void:
	if is_editing:
		visible = true
		return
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

func _hit_test_control(pt: Vector2) -> String:
	for i in range(CONTROL_ORDER.size() - 1, -1, -1):
		var id: String = CONTROL_ORDER[i]
		if id == "joy":
			if pt.distance_to(_joy_default_center) <= _joy_radius + 12.0:
				return "joy"
		else:
			var b: Button = _buttons_by_id.get(id)
			if is_instance_valid(b) and b.visible:
				var rect := Rect2(b.position, b.size * b.scale)
				if rect.grow(6.0).has_point(pt):
					return id
	return ""

func _apply_drag(id: String, target_pt: Vector2) -> void:
	var vp := _get_viewport_dims()
	var cfg := _ensure_entry(id)
	if id == "joy":
		var cx := clampf(target_pt.x, _joy_radius + 6.0, vp.x - _joy_radius - 6.0)
		var cy := clampf(target_pt.y, _joy_radius + 6.0, vp.y - _joy_radius - 6.0)
		cfg["nx"] = cx / maxf(vp.x, 1.0)
		cfg["ny"] = cy / maxf(vp.y, 1.0)
	else:
		var b: Button = _buttons_by_id.get(id)
		var scaled_sz := b.size * b.scale
		var px := clampf(target_pt.x, 4.0, maxf(4.0, vp.x - scaled_sz.x - 4.0))
		var py := clampf(target_pt.y, 4.0, maxf(4.0, vp.y - scaled_sz.y - 4.0))
		cfg["nx"] = px / maxf(vp.x, 1.0)
		cfg["ny"] = py / maxf(vp.y, 1.0)
	_layout_controls()

func _gui_input(event: InputEvent) -> void:
	if not is_editing:
		return
	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		if ev.pressed:
			var hit := _hit_test_control(ev.position)
			if hit != "":
				_drag_pointer_id = ev.index
				_dragging_id = hit
				_select_control(hit)
				if hit == "joy":
					_drag_offset = _joy_default_center - ev.position
				else:
					var b: Button = _buttons_by_id[hit]
					_drag_offset = b.position - ev.position
				accept_event()
		elif ev.index == _drag_pointer_id:
			_drag_pointer_id = -1
			_dragging_id = ""
			accept_event()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _drag_pointer_id and _dragging_id != "":
			_apply_drag(_dragging_id, drag.position + _drag_offset)
			accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			var hit := _hit_test_control(mb.position)
			if hit != "":
				_mouse_dragging = true
				_dragging_id = hit
				_select_control(hit)
				if hit == "joy":
					_drag_offset = _joy_default_center - mb.position
				else:
					var b: Button = _buttons_by_id[hit]
					_drag_offset = b.position - mb.position
				accept_event()
		else:
			_mouse_dragging = false
			_dragging_id = ""
			accept_event()
	elif event is InputEventMouseMotion and _mouse_dragging and _dragging_id != "":
		var mm := event as InputEventMouseMotion
		_apply_drag(_dragging_id, mm.position + _drag_offset)
		accept_event()

func _input(event: InputEvent) -> void:
	if not visible or is_editing:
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
	for b in _buttons_by_id.values():
		if b and b.visible and Rect2(b.position, b.size * b.scale).has_point(pt):
			return true
	return false

func _update_joystick(pos: Vector2) -> void:
	var offset := pos - _joy_center
	var dist := offset.length()
	if dist > _joy_radius:
		offset = offset.normalized() * _joy_radius
	_joy_knob_pos = _joy_center + offset
	var norm := offset / maxf(_joy_radius, 1.0)
	GameState.touch_move_vec = norm
	GameState.touch_sprint = dist >= _joy_radius * 0.82

func _draw() -> void:
	if not visible:
		return
	draw_circle(_joy_center, _joy_radius, Color(0.05, 0.08, 0.13, 0.34 * _joy_alpha))
	draw_arc(_joy_center, _joy_radius, 0.0, TAU, 36, Color(0.60, 0.84, 1.0, 0.45 * _joy_alpha), 1.6)
	var knob_a := (0.72 if _move_touch_id != -1 else 0.42) * _joy_alpha
	draw_circle(_joy_knob_pos, _knob_radius, Color(0.85, 0.94, 1.0, knob_a))

	if is_editing:
		# Soft full-screen dim + highlight outlines on every customizable control
		draw_rect(Rect2(Vector2.ZERO, _get_viewport_dims()), Color(0.0, 0.02, 0.05, 0.32), true)
		var joy_sel := _selected_id == "joy"
		var joy_col := Color(0.32, 0.96, 1.0, 0.95) if joy_sel else Color(1.0, 1.0, 1.0, 0.45)
		draw_arc(_joy_default_center, _joy_radius + 4.0, 0.0, TAU, 40, joy_col, 2.5 if joy_sel else 1.4)
		for id in _buttons_by_id.keys():
			var b: Button = _buttons_by_id[id]
			if not is_instance_valid(b):
				continue
			var sel: bool = (String(id) == _selected_id)
			var r := Rect2(b.position, b.size * b.scale).grow(3.0)
			var col := Color(0.32, 0.96, 1.0, 0.95) if sel else Color(1.0, 1.0, 1.0, 0.42)
			draw_rect(r, col, false, 2.5 if sel else 1.2)
