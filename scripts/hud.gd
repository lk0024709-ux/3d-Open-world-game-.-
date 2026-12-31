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
var _mission_label: Label
var _score_label: Label
var _compass_label: Label
var _fps_label: Label
var _notice_label: Label
var _interact_label: Label
var _hitmarker_label: Label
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

	# --- TOP LEFT: Compact Missions & Score ---
	var tl_panel := _make_panel(Vector2(12, 12), Vector2(212, 124))
	_hud_root.add_child(tl_panel)
	var tl_box := VBoxContainer.new()
	tl_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	tl_box.offset_left = 10
	tl_box.offset_right = -10
	tl_box.offset_top = 6
	tl_box.offset_bottom = -6
	tl_panel.add_child(tl_box)

	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", 13)
	_score_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
	tl_box.add_child(_score_label)

	_mission_label = Label.new()
	_mission_label.add_theme_font_size_override("font_size", 11)
	_mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl_box.add_child(_mission_label)

	# --- TOP CENTER: Slim Compass + FPS Pill + Notices ---
	var tc_panel := _make_panel(Vector2.ZERO, Vector2(290, 42))
	tc_panel.anchor_left = 0.5
	tc_panel.anchor_right = 0.5
	tc_panel.offset_left = -145
	tc_panel.offset_right = 145
	tc_panel.offset_top = 12
	tc_panel.offset_bottom = 54
	tc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(tc_panel)

	var tc_box := VBoxContainer.new()
	tc_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	tc_box.offset_left = 8
	tc_box.offset_right = -8
	tc_box.offset_top = 3
	tc_box.offset_bottom = -3
	tc_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc_panel.add_child(tc_box)

	_compass_label = Label.new()
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_size_override("font_size", 12)
	_compass_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	tc_box.add_child(_compass_label)

	_fps_label = Label.new()
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fps_label.add_theme_font_size_override("font_size", 10)
	_fps_label.add_theme_color_override("font_color", Color(0.45, 0.95, 0.65))
	tc_box.add_child(_fps_label)

	_notice_label = Label.new()
	_notice_label.anchor_left = 0.5
	_notice_label.anchor_right = 0.5
	_notice_label.offset_left = -240
	_notice_label.offset_right = 240
	_notice_label.offset_top = 68
	_notice_label.offset_bottom = 112
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.add_theme_font_size_override("font_size", 15)
	_notice_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_notice_label.add_theme_constant_override("outline_size", 3)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_notice_label)

	# --- TOP RIGHT: Circular Minimap ---
	var minimap := Control.new()
	minimap.set_script(MINIMAP_SCRIPT)
	minimap.anchor_left = 1.0
	minimap.anchor_right = 1.0
	minimap.offset_left = -188
	minimap.offset_right = -16
	minimap.offset_top = 14
	minimap.offset_bottom = 186
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(minimap)

	# --- CENTER: Crosshair, Hitmarker, Interact ---
	_crosshair_dot = ColorRect.new()
	_crosshair_dot.color = Color(1, 1, 1, 0.9)
	_crosshair_dot.size = Vector2(4, 4)
	_crosshair_dot.anchor_left = 0.5
	_crosshair_dot.anchor_top = 0.5
	_crosshair_dot.anchor_right = 0.5
	_crosshair_dot.anchor_bottom = 0.5
	_crosshair_dot.offset_left = -2
	_crosshair_dot.offset_top = -2
	_crosshair_dot.offset_right = 2
	_crosshair_dot.offset_bottom = 2
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_crosshair_dot)

	_hitmarker_label = Label.new()
	_hitmarker_label.text = "✕"
	_hitmarker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hitmarker_label.add_theme_font_size_override("font_size", 24)
	_hitmarker_label.anchor_left = 0.5
	_hitmarker_label.anchor_top = 0.5
	_hitmarker_label.anchor_right = 0.5
	_hitmarker_label.anchor_bottom = 0.5
	_hitmarker_label.offset_left = -20
	_hitmarker_label.offset_top = -20
	_hitmarker_label.offset_right = 20
	_hitmarker_label.offset_bottom = 20
	_hitmarker_label.visible = false
	_hud_root.add_child(_hitmarker_label)

	_interact_label = Label.new()
	_interact_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_label.add_theme_font_size_override("font_size", 16)
	_interact_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	_interact_label.anchor_left = 0.5
	_interact_label.anchor_right = 0.5
	_interact_label.anchor_top = 0.5
	_interact_label.anchor_bottom = 0.5
	_interact_label.offset_left = -180
	_interact_label.offset_right = 180
	_interact_label.offset_top = 34
	_interact_label.offset_bottom = 64
	_hud_root.add_child(_interact_label)

	# --- BOTTOM LEFT: Health & Stamina ---
	var bl_panel := _make_panel(Vector2(0, 0), Vector2(270, 86))
	bl_panel.anchor_top = 1.0
	bl_panel.anchor_bottom = 1.0
	bl_panel.offset_left = 16
	bl_panel.offset_right = 286
	bl_panel.offset_top = -102
	bl_panel.offset_bottom = -16
	_hud_root.add_child(bl_panel)

	var bl_box := VBoxContainer.new()
	bl_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	bl_box.offset_left = 12
	bl_box.offset_right = -12
	bl_box.offset_top = 10
	bl_box.offset_bottom = -10
	bl_panel.add_child(bl_box)

	_health_label = Label.new()
	_health_label.add_theme_font_size_override("font_size", 14)
	bl_box.add_child(_health_label)

	_health_bar = ProgressBar.new()
	_health_bar.max_value = 100.0
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(0, 16)
	_health_bar.modulate = Color(0.25, 0.92, 0.45)
	bl_box.add_child(_health_bar)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.max_value = 100.0
	_stamina_bar.show_percentage = false
	_stamina_bar.custom_minimum_size = Vector2(0, 10)
	_stamina_bar.modulate = Color(0.32, 0.78, 1.0)
	bl_box.add_child(_stamina_bar)

	# --- BOTTOM RIGHT: Weapon & Slots ---
	var br_panel := _make_panel(Vector2(0, 0), Vector2(320, 102))
	br_panel.anchor_left = 1.0
	br_panel.anchor_right = 1.0
	br_panel.anchor_top = 1.0
	br_panel.anchor_bottom = 1.0
	br_panel.offset_left = -336
	br_panel.offset_right = -16
	br_panel.offset_top = -118
	br_panel.offset_bottom = -16
	_hud_root.add_child(br_panel)

	var br_box := VBoxContainer.new()
	br_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	br_box.offset_left = 12
	br_box.offset_right = -12
	br_box.offset_top = 10
	br_box.offset_bottom = -10
	br_panel.add_child(br_box)

	_weapon_name_label = Label.new()
	_weapon_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_name_label.add_theme_font_size_override("font_size", 16)
	_weapon_name_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	br_box.add_child(_weapon_name_label)

	_ammo_label = Label.new()
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 22)
	_ammo_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	br_box.add_child(_ammo_label)

	var slots_row := HBoxContainer.new()
	slots_row.alignment = BoxContainer.ALIGNMENT_END
	br_box.add_child(slots_row)
	for i in range(6):
		var sb := Button.new()
		sb.text = "[%d]" % (i + 1)
		sb.focus_mode = Control.FOCUS_NONE
		sb.add_theme_font_size_override("font_size", 12)
		sb.custom_minimum_size = Vector2(40, 26)
		var slot_idx := i
		sb.pressed.connect(func(): GameState.select_weapon(slot_idx))
		slots_row.add_child(sb)
		_slot_buttons.append(sb)

	# --- MOBILE MULTI-TOUCH OVERLAY ---
	_touch_controls = Control.new()
	_touch_controls.set_script(TOUCH_CONTROLS_SCRIPT)
	_hud_root.add_child(_touch_controls)

	# --- START SCREEN OVERLAY ---
	_start_panel = _build_center_modal(Vector2(500, 490))
	add_child(_start_panel)
	var sv := _start_panel.get_node("InnerVBox") as VBoxContainer

	var title := Label.new()
	title.text = "HORIZON DISTRICT 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.42, 0.80, 1.0))
	sv.add_child(title)

	var sub := Label.new()
	sub.text = "Explore the open world, collect weapons, talk to Commander Vance, and liberate all 3 Raider Outposts."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 13)
	sv.add_child(sub)

	var char_lbl := Label.new()
	char_lbl.text = "Character Avatar (3rd-Person View):"
	char_lbl.add_theme_font_size_override("font_size", 13)
	sv.add_child(char_lbl)

	_char_select_start = OptionButton.new()
	_char_select_start.custom_minimum_size = Vector2(0, 38)
	for opt in GameState.CHARACTER_OPTIONS:
		_char_select_start.add_item(opt["name"])
	_char_select_start.selected = GameState.selected_character_index
	_char_select_start.item_selected.connect(func(idx: int):
		GameState.select_character(idx)
		if _char_select_pause:
			_char_select_pause.selected = idx
	)
	sv.add_child(_char_select_start)

	var gfx_lbl := Label.new()
	gfx_lbl.text = "Graphics Optimization:"
	gfx_lbl.add_theme_font_size_override("font_size", 13)
	sv.add_child(gfx_lbl)

	_gfx_select_start = OptionButton.new()
	_gfx_select_start.custom_minimum_size = Vector2(0, 36)
	for mname in AutoGraphics.MODE_NAMES:
		_gfx_select_start.add_item(mname)
	_gfx_select_start.selected = int(AutoGraphics.mode)
	_gfx_select_start.item_selected.connect(func(idx: int):
		AutoGraphics.set_mode(idx)
		if _gfx_select_pause:
			_gfx_select_pause.selected = idx
	)
	sv.add_child(_gfx_select_start)

	var cam_select := OptionButton.new()
	cam_select.custom_minimum_size = Vector2(0, 36)
	cam_select.add_item("Camera: First-Person (FPS)")
	cam_select.add_item("Camera: Third-Person (TPS)")
	cam_select.selected = 1 if GameState.is_third_person else 0
	cam_select.item_selected.connect(func(idx: int):
		GameState.is_third_person = (idx == 1)
		if is_instance_valid(GameState.player_node):
			GameState.player_node._apply_camera_mode()
	)
	sv.add_child(cam_select)

	var ctrls := Label.new()
	ctrls.text = "Mobile: Left Thumbstick Move | Drag Right Look | Tap Action Buttons\nDesktop: WASD + Shift + Space + Mouse + [1-6] + [V] + [E]"
	ctrls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrls.add_theme_font_size_override("font_size", 12)
	ctrls.add_theme_color_override("font_color", Color(0.75, 0.82, 0.90))
	sv.add_child(ctrls)

	var play_btn := Button.new()
	play_btn.text = "DEPLOY INTO HORIZON DISTRICT"
	play_btn.custom_minimum_size = Vector2(0, 46)
	play_btn.pressed.connect(_on_start_pressed)
	sv.add_child(play_btn)

	# --- PAUSE OVERLAY ---
	_pause_panel = _build_center_modal(Vector2(450, 465))
	_pause_panel.visible = false
	add_child(_pause_panel)
	var pv := _pause_panel.get_node("InnerVBox") as VBoxContainer

	var ptitle := Label.new()
	ptitle.text = "PAUSED"
	ptitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ptitle.add_theme_font_size_override("font_size", 22)
	pv.add_child(ptitle)

	var pchar_lbl := Label.new()
	pchar_lbl.text = "Character Avatar:"
	pv.add_child(pchar_lbl)

	_char_select_pause = OptionButton.new()
	_char_select_pause.custom_minimum_size = Vector2(0, 36)
	for opt in GameState.CHARACTER_OPTIONS:
		_char_select_pause.add_item(opt["name"])
	_char_select_pause.selected = GameState.selected_character_index
	_char_select_pause.item_selected.connect(func(idx: int):
		GameState.select_character(idx)
		if _char_select_start:
			_char_select_start.selected = idx
	)
	pv.add_child(_char_select_pause)

	var pgfx_lbl := Label.new()
	pgfx_lbl.text = "Graphics Quality:"
	pv.add_child(pgfx_lbl)

	_gfx_select_pause = OptionButton.new()
	_gfx_select_pause.custom_minimum_size = Vector2(0, 36)
	for mname in AutoGraphics.MODE_NAMES:
		_gfx_select_pause.add_item(mname)
	_gfx_select_pause.selected = int(AutoGraphics.mode)
	_gfx_select_pause.item_selected.connect(func(idx: int):
		AutoGraphics.set_mode(idx)
		if _gfx_select_start:
			_gfx_select_start.selected = idx
	)
	pv.add_child(_gfx_select_pause)

	var touch_chk := CheckButton.new()
	touch_chk.text = "On-Screen Touch Controls"
	touch_chk.button_pressed = GameState.touch_controls_enabled
	touch_chk.toggled.connect(func(on: bool):
		GameState.touch_controls_enabled = on
	)
	pv.add_child(touch_chk)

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

	var resume_btn := Button.new()
	resume_btn.text = "Resume Game"
	resume_btn.custom_minimum_size = Vector2(0, 42)
	resume_btn.pressed.connect(_toggle_pause)
	pv.add_child(resume_btn)

	var restart_btn := Button.new()
	restart_btn.text = "Restart World"
	restart_btn.custom_minimum_size = Vector2(0, 42)
	restart_btn.pressed.connect(_on_restart_pressed)
	pv.add_child(restart_btn)

	# --- GAME OVER OVERLAY ---
	_gameover_panel = _build_center_modal(Vector2(400, 260))
	_gameover_panel.visible = false
	add_child(_gameover_panel)
	var gv := _gameover_panel.get_node("InnerVBox") as VBoxContainer

	var gtitle := Label.new()
	gtitle.text = "AGENT DOWN"
	gtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gtitle.add_theme_font_size_override("font_size", 26)
	gtitle.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
	gv.add_child(gtitle)

	_final_stats_label = Label.new()
	_final_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_final_stats_label)

	var respawn_btn := Button.new()
	respawn_btn.text = "Respawn & Restart Run"
	respawn_btn.custom_minimum_size = Vector2(0, 42)
	respawn_btn.pressed.connect(_on_restart_pressed)
	gv.add_child(respawn_btn)

func _make_panel(pos: Vector2, sz: Vector2) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.13, 0.44)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.45, 0.72, 0.95, 0.28)
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	p.add_theme_stylebox_override("panel", sb)
	return p

func _build_center_modal(sz: Vector2) -> Panel:
	var p := _make_panel(Vector2.ZERO, sz)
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
	vb.offset_top = 20
	vb.offset_bottom = -20
	vb.add_theme_constant_override("separation", 12)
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
	GameState.push_notice("Explore Horizon District! Tap/Press VIEW [V] for 3rd-person.", Color(0.45, 0.88, 1.0))

func _toggle_pause() -> void:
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

	if _fps_label and GameState.is_game_started:
		_fps_label.text = AutoGraphics.get_status_text()

	if GameState.is_game_started and is_instance_valid(GameState.player_node):
		var p := GameState.player_node
		var deg := posmod(rad_to_deg(-p.rotation.y), 360.0)
		var dirs := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
		var dir_name: String = dirs[int(round(deg / 45.0)) % 8]
		var hrs := int(GameState.time_of_day * 24.0) % 24
		var mins := int(fmod(GameState.time_of_day * 24.0, 1.0) * 60.0)
		_compass_label.text = "Facing: %s (%d°)  |  %02d:%02d  |  %s" % [
			dir_name, int(deg), hrs, mins, ("3rd Person" if GameState.is_third_person else "1st Person")
		]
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
	_health_label.text = "HP: %d / %d" % [int(ceil(cur)), int(max_v)]
	_health_bar.modulate = Color(0.95, 0.25, 0.25) if cur < 35.0 else Color(0.25, 0.92, 0.45)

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
			sb.modulate = Color(0.45, 0.48, 0.52, 0.45)
		elif i == GameState.current_weapon_slot:
			sb.modulate = Color(1.0, 0.85, 0.25, 1.0)
		else:
			sb.modulate = Color(0.85, 0.90, 0.98, 0.85)

func _on_score_changed(sc: int, k: int) -> void:
	_score_label.text = "Score: %d   |   Eliminations: %d" % [sc, k]

func _on_mission_updated() -> void:
	var lines: PackedStringArray = ["ACTIVE OBJECTIVES:"]
	for op in GameState.outposts:
		if op["cleared"]:
			lines.append("✓ %s [SECURED]" % op["name"])
		else:
			lines.append("• %s (%d/%d left)" % [op["name"], op["remaining"], op["total"]])
	lines.append("• Talk to Commander Vance [E]")
	_mission_label.text = "\n".join(lines)

func _on_notice_pushed(text: String, color: Color) -> void:
	_notice_label.text = text
	_notice_label.add_theme_color_override("font_color", color)
	_notice_timer = 3.6

func _on_hitmarker(is_kill: bool) -> void:
	_hitmarker_label.visible = true
	_hitmarker_label.add_theme_color_override("font_color", Color(1.0, 0.22, 0.22) if is_kill else Color(1.0, 1.0, 1.0))
	_hitmarker_timer = 0.14 if is_kill else 0.09

func _on_game_over() -> void:
	_gameover_panel.visible = true
	_final_stats_label.text = "Final Score: %d\nRaiders Defeated: %d" % [GameState.score, GameState.kills]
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
		" pickups=", GameState.active_pickups.size())
	_on_start_pressed()
	_touch_controls._layout_controls()
	print("AUTOTEST_TOUCH pause_pos=", _touch_controls._btn_pause.position, " fire_pos=", _touch_controls._btn_fire.position)
	GameState.select_character(4)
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
	print("AUTOTEST_PASS score=", GameState.score, " kills=", GameState.kills, " enemies_left=", GameState.active_enemies.size())
	get_tree().quit(0)
