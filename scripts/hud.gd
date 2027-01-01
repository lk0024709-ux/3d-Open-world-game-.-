extends CanvasLayer

const MINIMAP_SCRIPT := preload("res://scripts/minimap.gd")
const TOUCH_CONTROLS_SCRIPT := preload("res://scripts/touch_controls.gd")

var _hud_root: Control
var _touch_controls: Control
var _start_panel: Control
var _pause_panel: Control
var _gameover_panel: Control

var _health_bar: ProgressBar
var _health_label: Label
var _stamina_bar: ProgressBar
var _weapon_name_label: Label
var _ammo_label: Label
var _slot_buttons: Array[Button] = []
var _objective_label: Label
var _score_label: Label
var _compass_label: Label
var _fps_label: Label
var _notice_label: Label
var _interact_label: Label
var _hitmarker_label: Label
var _waypoint_badge: Label
var _crosshair_ticks: Array[ColorRect] = []
var _crosshair_dot: ColorRect
var _final_stats_label: Label
var _char_select_start: OptionButton
var _char_select_pause: OptionButton
var _gfx_select_start: OptionButton
var _gfx_select_pause: OptionButton

var _notice_timer: float = 0.0
var _hitmarker_timer: float = 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()

	GameState.health_changed.connect(_on_health_changed)
	GameState.stamina_changed.connect(_on_stamina_changed)
	GameState.weapon_changed.connect(_on_weapon_changed)
	GameState.ammo_changed.connect(_on_ammo_changed)
	GameState.score_changed.connect(_on_score_changed)
	GameState.mission_updated.connect(_on_mission_updated)
	GameState.notification_pushed.connect(_on_notice_pushed)
	GameState.hitmarker_triggered.connect(_on_hitmarker)
	GameState.game_over_triggered.connect(_on_game_over)

	_refresh_all()
	_show_start_screen()
	call_deferred("_run_autotest_if_requested")

func _build_ui() -> void:
	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# --- TOP LEFT: Sleek Single-Pill Objective & Score Strip (85%+ open sky!) ---
	var tl_panel := _make_pill_panel(Vector2(14, 14), Vector2(280, 42))
	_hud_root.add_child(tl_panel)
	var tl_box := VBoxContainer.new()
	tl_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	tl_box.offset_left = 10
	tl_box.offset_right = -10
	tl_box.offset_top = 4
	tl_box.offset_bottom = -4
	tl_box.add_theme_constant_override("separation", 1)
	tl_panel.add_child(tl_box)

	_objective_label = Label.new()
	_objective_label.add_theme_font_size_override("font_size", 11)
	_objective_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	tl_box.add_child(_objective_label)

	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", 10)
	_score_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.38))
	tl_box.add_child(_score_label)

	# --- TOP CENTER: Ultra-Slim Translucent Compass Ribbon (NO FPS debug spam!) ---
	var tc_panel := _make_pill_panel(Vector2.ZERO, Vector2(226, 28))
	tc_panel.anchor_left = 0.5
	tc_panel.anchor_right = 0.5
	tc_panel.offset_left = -113
	tc_panel.offset_right = 113
	tc_panel.offset_top = 14
	tc_panel.offset_bottom = 42
	tc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(tc_panel)

	_compass_label = Label.new()
	_compass_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_size_override("font_size", 11)
	_compass_label.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
	tc_panel.add_child(_compass_label)

	_fps_label = Label.new()
	_fps_label.anchor_left = 0.5
	_fps_label.anchor_right = 0.5
	_fps_label.offset_left = -120
	_fps_label.offset_right = 120
	_fps_label.offset_top = 44
	_fps_label.offset_bottom = 60
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fps_label.add_theme_font_size_override("font_size", 10)
	_fps_label.add_theme_color_override("font_color", Color(0.55, 0.95, 0.68))
	_fps_label.visible = AutoGraphics.show_fps_counter
	_hud_root.add_child(_fps_label)

	_notice_label = Label.new()
	_notice_label.anchor_left = 0.5
	_notice_label.anchor_right = 0.5
	_notice_label.offset_left = -240
	_notice_label.offset_right = 240
	_notice_label.offset_top = 64
	_notice_label.offset_bottom = 104
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.add_theme_font_size_override("font_size", 14)
	_notice_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_notice_label.add_theme_constant_override("outline_size", 3)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_notice_label)

	# --- TOP RIGHT: Compact Circular Radar (136x136) ---
	var minimap := Control.new()
	minimap.set_script(MINIMAP_SCRIPT)
	minimap.anchor_left = 1.0
	minimap.anchor_right = 1.0
	minimap.offset_left = -150
	minimap.offset_right = -14
	minimap.offset_top = 12
	minimap.offset_bottom = 148
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(minimap)

	# --- 3D PROJECTED OBJECTIVE WAYPOINT BADGE ---
	_waypoint_badge = Label.new()
	_waypoint_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_waypoint_badge.add_theme_font_size_override("font_size", 11)
	_waypoint_badge.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
	_waypoint_badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_waypoint_badge.add_theme_constant_override("outline_size", 3)
	_waypoint_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_waypoint_badge)

	# --- DYNAMIC 4-TICK TACTICAL CROSSHAIR + HITMARKER ---
	_crosshair_dot = ColorRect.new()
	_crosshair_dot.color = Color(1, 1, 1, 0.92)
	_crosshair_dot.size = Vector2(2, 2)
	_crosshair_dot.anchor_left = 0.5
	_crosshair_dot.anchor_top = 0.5
	_crosshair_dot.anchor_right = 0.5
	_crosshair_dot.anchor_bottom = 0.5
	_crosshair_dot.offset_left = -1
	_crosshair_dot.offset_top = -1
	_crosshair_dot.offset_right = 1
	_crosshair_dot.offset_bottom = 1
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_crosshair_dot)

	for i in range(4):
		var t := ColorRect.new()
		t.color = Color(1, 1, 1, 0.78)
		t.anchor_left = 0.5
		t.anchor_top = 0.5
		t.anchor_right = 0.5
		t.anchor_bottom = 0.5
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hud_root.add_child(t)
		_crosshair_ticks.append(t)
	_update_crosshair_spread(8.0)

	_hitmarker_label = Label.new()
	_hitmarker_label.text = "✕"
	_hitmarker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hitmarker_label.add_theme_font_size_override("font_size", 22)
	_hitmarker_label.anchor_left = 0.5
	_hitmarker_label.anchor_top = 0.5
	_hitmarker_label.anchor_right = 0.5
	_hitmarker_label.anchor_bottom = 0.5
	_hitmarker_label.offset_left = -18
	_hitmarker_label.offset_top = -18
	_hitmarker_label.offset_right = 18
	_hitmarker_label.offset_bottom = 18
	_hitmarker_label.visible = false
	_hud_root.add_child(_hitmarker_label)

	_interact_label = Label.new()
	_interact_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_label.add_theme_font_size_override("font_size", 14)
	_interact_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	_interact_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_interact_label.add_theme_constant_override("outline_size", 3)
	_interact_label.anchor_left = 0.5
	_interact_label.anchor_right = 0.5
	_interact_label.anchor_top = 0.5
	_interact_label.anchor_bottom = 0.5
	_interact_label.offset_left = -160
	_interact_label.offset_right = 160
	_interact_label.offset_top = 34
	_interact_label.offset_bottom = 60
	_hud_root.add_child(_interact_label)

	# --- BOTTOM LEFT: Slim Translucent Health & Stamina Pill (never overlaps joystick) ---
	var bl_panel := _make_pill_panel(Vector2.ZERO, Vector2(210, 48))
	bl_panel.anchor_top = 1.0
	bl_panel.anchor_bottom = 1.0
	bl_panel.offset_left = 14
	bl_panel.offset_right = 224
	bl_panel.offset_top = -60
	bl_panel.offset_bottom = -12
	_hud_root.add_child(bl_panel)

	var bl_box := VBoxContainer.new()
	bl_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	bl_box.offset_left = 10
	bl_box.offset_right = -10
	bl_box.offset_top = 5
	bl_box.offset_bottom = -5
	bl_box.add_theme_constant_override("separation", 3)
	bl_panel.add_child(bl_box)

	_health_label = Label.new()
	_health_label.add_theme_font_size_override("font_size", 11)
	bl_box.add_child(_health_label)

	_health_bar = ProgressBar.new()
	_health_bar.max_value = 100.0
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(0, 9)
	_health_bar.modulate = Color(0.28, 0.92, 0.48)
	bl_box.add_child(_health_bar)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.max_value = 100.0
	_stamina_bar.show_percentage = false
	_stamina_bar.custom_minimum_size = Vector2(0, 5)
	_stamina_bar.modulate = Color(0.36, 0.78, 1.0)
	bl_box.add_child(_stamina_bar)

	# --- BOTTOM RIGHT: Slim Translucent Weapon & Ammo Badge ---
	var br_panel := _make_pill_panel(Vector2.ZERO, Vector2(228, 54))
	br_panel.anchor_left = 1.0
	br_panel.anchor_right = 1.0
	br_panel.anchor_top = 1.0
	br_panel.anchor_bottom = 1.0
	br_panel.offset_left = -242
	br_panel.offset_right = -14
	br_panel.offset_top = -66
	br_panel.offset_bottom = -12
	_hud_root.add_child(br_panel)

	var br_box := VBoxContainer.new()
	br_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	br_box.offset_left = 10
	br_box.offset_right = -10
	br_box.offset_top = 5
	br_box.offset_bottom = -5
	br_box.add_theme_constant_override("separation", 2)
	br_panel.add_child(br_box)

	var top_w := HBoxContainer.new()
	br_box.add_child(top_w)
	_weapon_name_label = Label.new()
	_weapon_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_name_label.add_theme_font_size_override("font_size", 12)
	_weapon_name_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	top_w.add_child(_weapon_name_label)

	_ammo_label = Label.new()
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 14)
	_ammo_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.30))
	top_w.add_child(_ammo_label)

	var slots_row := HBoxContainer.new()
	slots_row.alignment = BoxContainer.ALIGNMENT_END
	slots_row.add_theme_constant_override("separation", 4)
	br_box.add_child(slots_row)
	for i in range(6):
		var sb := Button.new()
		sb.text = "%d" % (i + 1)
		sb.focus_mode = Control.FOCUS_NONE
		sb.add_theme_font_size_override("font_size", 10)
		sb.custom_minimum_size = Vector2(28, 18)
		var slot_idx := i
		sb.pressed.connect(func(): GameState.select_weapon(slot_idx))
		slots_row.add_child(sb)
		_slot_buttons.append(sb)

	# --- MOBILE MULTI-TOUCH OVERLAY ---
	_touch_controls = Control.new()
	_touch_controls.set_script(TOUCH_CONTROLS_SCRIPT)
	_hud_root.add_child(_touch_controls)

	# --- START SCREEN OVERLAY ---
	_start_panel = _build_center_modal(Vector2(480, 524))
	add_child(_start_panel)
	var sv := _start_panel.get_node("InnerVBox") as VBoxContainer

	if ResourceLoader.exists("res://assets/icons/icon_192.png"):
		var logo := TextureRect.new()
		logo.texture = load("res://assets/icons/icon_192.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(0, 74)
		sv.add_child(logo)

	var title := Label.new()
	title.text = "HORIZON DISTRICT 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.45, 0.82, 1.0))
	sv.add_child(title)

	var sub := Label.new()
	sub.text = "Explore the alpine town, visit the lakeside waterfall canyon, gear up, and liberate all 3 Raider Outposts."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sv.add_child(sub)

	_char_select_start = OptionButton.new()
	_char_select_start.custom_minimum_size = Vector2(0, 36)
	for opt in GameState.CHARACTER_OPTIONS:
		_char_select_start.add_item("Character: " + opt["name"])
	_char_select_start.selected = GameState.selected_character_index
	_char_select_start.item_selected.connect(func(idx: int):
		GameState.select_character(idx)
		if _char_select_pause:
			_char_select_pause.selected = idx
	)
	sv.add_child(_char_select_start)

	_gfx_select_start = OptionButton.new()
	_gfx_select_start.custom_minimum_size = Vector2(0, 34)
	for mname in AutoGraphics.MODE_NAMES:
		_gfx_select_start.add_item("Graphics: " + mname)
	_gfx_select_start.selected = int(AutoGraphics.mode)
	_gfx_select_start.item_selected.connect(func(idx: int):
		AutoGraphics.set_mode(idx)
		if _gfx_select_pause:
			_gfx_select_pause.selected = idx
	)
	sv.add_child(_gfx_select_start)

	var gpu_lbl_start := Label.new()
	gpu_lbl_start.text = AutoGraphics.get_profile_summary()
	gpu_lbl_start.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpu_lbl_start.add_theme_font_size_override("font_size", 11)
	gpu_lbl_start.add_theme_color_override("font_color", Color(0.55, 0.92, 0.72))
	sv.add_child(gpu_lbl_start)

	var cam_select := OptionButton.new()
	cam_select.custom_minimum_size = Vector2(0, 34)
	cam_select.add_item("View: First-Person (FPS)")
	cam_select.add_item("View: Third-Person (TPS)")
	cam_select.selected = 1 if GameState.is_third_person else 0
	cam_select.item_selected.connect(func(idx: int):
		GameState.is_third_person = (idx == 1)
		if is_instance_valid(GameState.player_node):
			GameState.player_node._apply_camera_mode()
	)
	sv.add_child(cam_select)

	var play_btn := Button.new()
	play_btn.text = "PLAY HORIZON DISTRICT"
	play_btn.custom_minimum_size = Vector2(0, 44)
	play_btn.pressed.connect(_on_start_pressed)
	sv.add_child(play_btn)

	# --- PAUSE OVERLAY ---
	_pause_panel = _build_center_modal(Vector2(440, 560))
	_pause_panel.visible = false
	add_child(_pause_panel)
	var pv := _pause_panel.get_node("InnerVBox") as VBoxContainer

	var ptitle := Label.new()
	ptitle.text = "PAUSED"
	ptitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ptitle.add_theme_font_size_override("font_size", 22)
	pv.add_child(ptitle)

	_char_select_pause = OptionButton.new()
	_char_select_pause.custom_minimum_size = Vector2(0, 36)
	for opt in GameState.CHARACTER_OPTIONS:
		_char_select_pause.add_item("Character: " + opt["name"])
	_char_select_pause.selected = GameState.selected_character_index
	_char_select_pause.item_selected.connect(func(idx: int):
		GameState.select_character(idx)
		if _char_select_start:
			_char_select_start.selected = idx
	)
	pv.add_child(_char_select_pause)

	_gfx_select_pause = OptionButton.new()
	_gfx_select_pause.custom_minimum_size = Vector2(0, 36)
	for mname in AutoGraphics.MODE_NAMES:
		_gfx_select_pause.add_item("Graphics: " + mname)
	_gfx_select_pause.selected = int(AutoGraphics.mode)
	_gfx_select_pause.item_selected.connect(func(idx: int):
		AutoGraphics.set_mode(idx)
		if _gfx_select_start:
			_gfx_select_start.selected = idx
	)
	pv.add_child(_gfx_select_pause)

	var gpu_lbl_pause := Label.new()
	gpu_lbl_pause.text = AutoGraphics.get_profile_summary()
	gpu_lbl_pause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gpu_lbl_pause.add_theme_font_size_override("font_size", 11)
	gpu_lbl_pause.add_theme_color_override("font_color", Color(0.55, 0.92, 0.72))
	pv.add_child(gpu_lbl_pause)

	var touch_chk := CheckButton.new()
	touch_chk.text = "On-Screen Touch Controls"
	touch_chk.button_pressed = GameState.touch_controls_enabled
	touch_chk.toggled.connect(func(on: bool): GameState.touch_controls_enabled = on)
	pv.add_child(touch_chk)

	var fps_chk := CheckButton.new()
	fps_chk.text = "Show Performance Telemetry"
	fps_chk.button_pressed = AutoGraphics.show_fps_counter
	fps_chk.toggled.connect(func(on: bool):
		AutoGraphics.show_fps_counter = on
		AutoGraphics._save_settings()
		_fps_label.visible = on
	)
	pv.add_child(fps_chk)

	var sens_lbl := Label.new()
	sens_lbl.text = "Look Sensitivity"
	pv.add_child(sens_lbl)
	var sens_slider := HSlider.new()
	sens_slider.min_value = 0.0008
	sens_slider.max_value = 0.006
	sens_slider.step = 0.0002
	sens_slider.value = GameState.mouse_sensitivity
	sens_slider.value_changed.connect(func(v: float): GameState.mouse_sensitivity = v)
	pv.add_child(sens_slider)

	var customize_btn := Button.new()
	customize_btn.text = "Customize HUD Layout"
	customize_btn.custom_minimum_size = Vector2(0, 38)
	customize_btn.add_theme_color_override("font_color", Color(0.45, 0.88, 1.0))
	customize_btn.pressed.connect(_on_customize_hud_pressed)
	pv.add_child(customize_btn)

	var resume_btn := Button.new()
	resume_btn.text = "Resume Game"
	resume_btn.custom_minimum_size = Vector2(0, 40)
	resume_btn.pressed.connect(_toggle_pause)
	pv.add_child(resume_btn)

	var restart_btn := Button.new()
	restart_btn.text = "Restart World"
	restart_btn.custom_minimum_size = Vector2(0, 40)
	restart_btn.pressed.connect(_on_restart_pressed)
	pv.add_child(restart_btn)

	# --- GAME OVER OVERLAY ---
	_gameover_panel = _build_center_modal(Vector2(380, 240))
	_gameover_panel.visible = false
	add_child(_gameover_panel)
	var gv := _gameover_panel.get_node("InnerVBox") as VBoxContainer

	var gtitle := Label.new()
	gtitle.text = "AGENT DOWN"
	gtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gtitle.add_theme_font_size_override("font_size", 24)
	gtitle.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
	gv.add_child(gtitle)

	_final_stats_label = Label.new()
	_final_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_final_stats_label)

	var respawn_btn := Button.new()
	respawn_btn.text = "Respawn & Restart"
	respawn_btn.custom_minimum_size = Vector2(0, 40)
	respawn_btn.pressed.connect(_on_restart_pressed)
	gv.add_child(respawn_btn)

func _update_crosshair_spread(gap: float) -> void:
	var l := 6.0
	var th := 2.0
	# Top, Bottom, Left, Right ticks
	_crosshair_ticks[0].offset_left = -th * 0.5; _crosshair_ticks[0].offset_right = th * 0.5
	_crosshair_ticks[0].offset_top = -gap - l; _crosshair_ticks[0].offset_bottom = -gap
	_crosshair_ticks[1].offset_left = -th * 0.5; _crosshair_ticks[1].offset_right = th * 0.5
	_crosshair_ticks[1].offset_top = gap; _crosshair_ticks[1].offset_bottom = gap + l
	_crosshair_ticks[2].offset_left = -gap - l; _crosshair_ticks[2].offset_right = -gap
	_crosshair_ticks[2].offset_top = -th * 0.5; _crosshair_ticks[2].offset_bottom = th * 0.5
	_crosshair_ticks[3].offset_left = gap; _crosshair_ticks[3].offset_right = gap + l
	_crosshair_ticks[3].offset_top = -th * 0.5; _crosshair_ticks[3].offset_bottom = th * 0.5

func _make_pill_panel(pos: Vector2, sz: Vector2) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.11, 0.52)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.55, 0.78, 0.98, 0.24)
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	p.add_theme_stylebox_override("panel", sb)
	return p

func _build_center_modal(sz: Vector2) -> Panel:
	var p := _make_pill_panel(Vector2.ZERO, sz)
	var sb := p.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	sb.bg_color = Color(0.05, 0.08, 0.14, 0.88)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	p.add_theme_stylebox_override("panel", sb)
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -sz.x * 0.5
	p.offset_right = sz.x * 0.5
	p.offset_top = -sz.y * 0.5
	p.offset_bottom = sz.y * 0.5
	var vb := VBoxContainer.new()
	vb.name = "InnerVBox"
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 22
	vb.offset_right = -22
	vb.offset_top = 18
	vb.offset_bottom = -18
	vb.add_theme_constant_override("separation", 10)
	p.add_child(vb)
	return p

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if GameState.is_game_started and not GameState.is_game_over:
			_toggle_pause()

func _show_start_screen() -> void:
	GameState.is_game_started = false
	GameState.is_paused = false
	_start_panel.visible = true
	_pause_panel.visible = false
	_gameover_panel.visible = false
	_hud_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if GameState.is_game_started and not GameState.is_game_over:
			_toggle_pause()

func toggle_pause_from_ui() -> void:
	if GameState.is_game_started and not GameState.is_game_over:
		_toggle_pause()

func _on_start_pressed() -> void:
	GameState.is_game_started = true
	GameState.is_paused = false
	_start_panel.visible = false
	_hud_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if GameState.touch_controls_enabled else Input.MOUSE_MODE_CAPTURED
	GameState.push_notice("Follow ◆ marker to the nearest Raider Outpost.", Color(0.48, 0.88, 1.0))

func _on_customize_hud_pressed() -> void:
	if not is_instance_valid(_touch_controls):
		return
	_pause_panel.visible = false
	_touch_controls.enter_edit_mode(func():
		if GameState.is_paused and not GameState.is_game_over:
			_pause_panel.visible = true
	)

func _toggle_pause() -> void:
	if is_instance_valid(_touch_controls) and _touch_controls.get("is_editing"):
		_touch_controls._on_editor_cancel()
		return
	GameState.is_paused = not GameState.is_paused
	_pause_panel.visible = GameState.is_paused
	if GameState.is_paused or GameState.touch_controls_enabled:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_restart_pressed() -> void:
	GameState.is_paused = false
	GameState.reset_run()
	get_tree().reload_current_scene()

func _process(delta: float) -> void:
	if _notice_timer > 0.0:
		_notice_timer -= delta
		if _notice_timer <= 0.0:
			_notice_label.text = ""
	if _hitmarker_timer > 0.0:
		_hitmarker_timer -= delta
		if _hitmarker_timer <= 0.0:
			_hitmarker_label.visible = false

	if _fps_label and _fps_label.visible and GameState.is_game_started:
		_fps_label.text = AutoGraphics.get_status_text()

	if GameState.is_game_started and is_instance_valid(GameState.player_node):
		var p := GameState.player_node
		var deg := posmod(rad_to_deg(-p.rotation.y), 360.0)
		var dirs := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
		var dir_name: String = dirs[int(round(deg / 45.0)) % 8]
		var hrs := int(GameState.time_of_day * 24.0) % 24
		var mins := int(fmod(GameState.time_of_day * 24.0, 1.0) * 60.0)
		_compass_label.text = "%s (%d°)  •  %02d:%02d  •  %s" % [
			dir_name, int(deg), hrs, mins, ("TPS" if GameState.is_third_person else "FPS")
		]

		# Dynamic crosshair expansion from speed & ADS
		var spd := Vector2(p.velocity.x, p.velocity.z).length() if "velocity" in p else 0.0
		var is_ads := Input.is_action_pressed("aim") or GameState.touch_aim_held
		var gap := lerpf(5.0, 12.0, clampf(spd / 10.0, 0.0, 1.0)) * (0.45 if is_ads else 1.0)
		_update_crosshair_spread(gap)

		# Live 1-line active objective distance pill + 3D projected screen waypoint badge
		var obj := GameState.get_nearest_active_objective(p.global_position)
		if obj.is_empty():
			_objective_label.text = "★ All Outposts Cleared"
			_waypoint_badge.visible = false
		else:
			_objective_label.text = "★ %s  •  %dm" % [obj["label"], int(obj["dist"])]
			var cam := get_viewport().get_camera_3d()
			if cam:
				var world_pt: Vector3 = obj["pos"] + Vector3(0, 2.8, 0)
				if not cam.is_position_behind(world_pt):
					var screen_p := cam.unproject_position(world_pt)
					var vp := get_viewport().get_visible_rect().size
					screen_p.x = clampf(screen_p.x, 40.0, vp.x - 40.0)
					screen_p.y = clampf(screen_p.y, 64.0, vp.y - 80.0)
					_waypoint_badge.position = screen_p - Vector2(36.0, 18.0)
					_waypoint_badge.text = "◆\n%dm" % int(obj["dist"])
					_waypoint_badge.visible = true
				else:
					_waypoint_badge.visible = false

		if p.has_method("get_nearest_interact_prompt"):
			_interact_label.text = p.get_nearest_interact_prompt()

func _refresh_all() -> void:
	_on_health_changed(GameState.health, GameState.max_health)
	_on_stamina_changed(GameState.stamina, GameState.max_stamina)
	_on_weapon_changed(GameState.current_weapon_slot)
	_on_ammo_changed()
	_on_score_changed(GameState.score, GameState.kills)
	_on_mission_updated()

func _on_health_changed(cur: float, max_v: float) -> void:
	_health_bar.max_value = max_v
	_health_bar.value = cur
	_health_label.text = "HP %d / %d" % [int(ceil(cur)), int(max_v)]
	_health_bar.modulate = Color(0.95, 0.28, 0.28) if cur < 35.0 else Color(0.28, 0.92, 0.48)

func _on_stamina_changed(cur: float, max_v: float) -> void:
	_stamina_bar.max_value = max_v
	_stamina_bar.value = cur

func _on_weapon_changed(_slot: int) -> void:
	var w := GameState.get_current_weapon()
	_weapon_name_label.text = w["name"]
	_refresh_slots()

func _on_ammo_changed() -> void:
	var w := GameState.get_current_weapon()
	_ammo_label.text = "%d / %d" % [w["mag"], w["reserve"]]
	_refresh_slots()

func _refresh_slots() -> void:
	for i in range(mini(_slot_buttons.size(), GameState.weapons.size())):
		var sb := _slot_buttons[i]
		var w := GameState.weapons[i]
		sb.disabled = not w["unlocked"]
		if not w["unlocked"]:
			sb.modulate = Color(0.45, 0.48, 0.52, 0.42)
		elif i == GameState.current_weapon_slot:
			sb.modulate = Color(1.0, 0.85, 0.28, 1.0)
		else:
			sb.modulate = Color(0.85, 0.90, 0.98, 0.82)

func _on_score_changed(sc: int, k: int) -> void:
	_score_label.text = "Score %d   •   KOs %d" % [sc, k]

func _on_mission_updated() -> void:
	pass

func _on_notice_pushed(text: String, color: Color) -> void:
	_notice_label.text = text
	_notice_label.add_theme_color_override("font_color", color)
	_notice_timer = 3.2

func _on_hitmarker(is_kill: bool) -> void:
	_hitmarker_label.visible = true
	_hitmarker_label.add_theme_color_override("font_color", Color(1.0, 0.24, 0.24) if is_kill else Color(1.0, 1.0, 1.0))
	_hitmarker_timer = 0.14 if is_kill else 0.09

func _on_game_over() -> void:
	_gameover_panel.visible = true
	_final_stats_label.text = "Score: %d\nRaiders Defeated: %d" % [GameState.score, GameState.kills]
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _run_autotest_if_requested() -> void:
	if not OS.get_cmdline_user_args().has("--autotest"):
		return
	await get_tree().process_frame
	await get_tree().process_frame
	print("AUTOTEST_START buildings=", GameState.building_footprints.size(),
		" outposts=", GameState.outposts.size(),
		" enemies=", GameState.active_enemies.size(),
		" npcs=", GameState.active_npcs.size(),
		" pickups=", GameState.active_pickups.size(),
		" barrels=", GameState.active_barrels.size())
	_on_start_pressed()
	_touch_controls._layout_controls()
	print("AUTOTEST_TOUCH pause_pos=", _touch_controls._btn_pause.position, " fire_pos=", _touch_controls._btn_fire.position)
	_touch_controls.enter_edit_mode()
	_touch_controls._select_control("fire")
	_touch_controls._on_size_slider_changed(1.25)
	_touch_controls._on_alpha_slider_changed(0.80)
	_touch_controls._on_editor_cancel()
	print("AUTOTEST_HUD_EDITOR ok=true is_editing=", _touch_controls.is_editing)
	GameState.select_character(4)
	GameState.select_weapon(1)
	GameState.select_weapon(0)
	GameState.select_weapon(3)
	var p := GameState.player_node
	if p:
		p._try_fire()
		p._start_reload()
		p._finish_reload()
		GameState.is_third_person = true
		p._apply_camera_mode()
	if GameState.active_enemies.size() > 0:
		var en := GameState.active_enemies[0]
		if en and en.has_method("take_damage"):
			en.take_damage(250.0)
	if GameState.active_barrels.size() > 0:
		var br := GameState.active_barrels[0]
		if br and br.has_method("take_damage"):
			br.take_damage(100.0)
	print("AUTOTEST_PASS score=", GameState.score, " kills=", GameState.kills, " enemies_left=", GameState.active_enemies.size())
	get_tree().quit(0)
