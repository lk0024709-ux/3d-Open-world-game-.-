extends Node

signal graphics_tier_changed(tier: int, label: String)

enum QualityMode { AUTO, PERFORMANCE, BALANCED, HIGH, ULTRA }
enum Tier { LOW = 0, MEDIUM = 1, HIGH = 2, ULTRA = 3 }

const TIER_NAMES := ["PERF", "BALANCED", "HIGH", "ULTRA"]
const MODE_NAMES := ["Auto (Best FPS)", "Performance", "Balanced", "High", "Ultra"]

var mode: QualityMode = QualityMode.AUTO
var current_tier: int = Tier.HIGH
var current_fps: int = 60
var show_fps_counter: bool = false

var _sample_time: float = 0.0
var _sample_frames: int = 0
var _stable_high_time: float = 0.0
var _cooldown: float = 0.0

var _sun_light: DirectionalLight3D = null
var _world_env: WorldEnvironment = null
var _grass_multimeshes: Array[MultiMeshInstance3D] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.max_fps = 90
	if OS.has_feature("android") or OS.has_feature("mobile"):
		current_tier = Tier.LOW
	else:
		current_tier = Tier.HIGH
	call_deferred("_apply_tier", current_tier)

func register_scene_nodes(sun: DirectionalLight3D, env: WorldEnvironment) -> void:
	_sun_light = sun
	_world_env = env
	_apply_tier(current_tier)

func register_grass_multimesh(mm: MultiMeshInstance3D) -> void:
	_grass_multimeshes.append(mm)
	_apply_tier(current_tier)

func clear_grass_multimeshes() -> void:
	_grass_multimeshes.clear()

func shadows_allowed() -> bool:
	return current_tier >= Tier.MEDIUM

func set_mode(new_mode: int) -> void:
	mode = clampi(new_mode, 0, QualityMode.ULTRA) as QualityMode
	match mode:
		QualityMode.PERFORMANCE:
			_set_tier(Tier.LOW)
		QualityMode.BALANCED:
			_set_tier(Tier.MEDIUM)
		QualityMode.HIGH:
			_set_tier(Tier.HIGH)
		QualityMode.ULTRA:
			_set_tier(Tier.ULTRA)
		QualityMode.AUTO:
			_cooldown = 1.0
			_stable_high_time = 0.0

func _process(delta: float) -> void:
	current_fps = int(Engine.get_frames_per_second())
	if mode != QualityMode.AUTO or not GameState.is_game_started or GameState.is_paused:
		return

	_cooldown = maxf(0.0, _cooldown - delta)
	_sample_time += delta
	_sample_frames += 1

	if _sample_time < 1.5:
		return

	var avg_fps := float(_sample_frames) / maxf(_sample_time, 0.001)
	_sample_time = 0.0
	_sample_frames = 0

	if avg_fps < 52.0 and current_tier > Tier.LOW:
		_stable_high_time = 0.0
		_cooldown = 5.0
		_set_tier(current_tier - 1)
	elif avg_fps >= 82.0 and _cooldown <= 0.0 and current_tier < Tier.ULTRA:
		_stable_high_time += 1.5
		if _stable_high_time >= 4.5:
			_stable_high_time = 0.0
			_cooldown = 3.0
			_set_tier(current_tier + 1)
	else:
		_stable_high_time = 0.0

func _set_tier(tier: int) -> void:
	var clamped := clampi(tier, Tier.LOW, Tier.ULTRA)
	if clamped == current_tier and _sun_light != null:
		return
	current_tier = clamped
	_apply_tier(current_tier)
	emit_signal("graphics_tier_changed", current_tier, TIER_NAMES[current_tier])

func _apply_tier(tier: int) -> void:
	var vp := get_viewport()
	if not vp:
		return

	var scales := [0.72, 0.82, 0.90, 1.0]
	var far_planes := [210.0, 260.0, 330.0, 420.0]
	var shadow_dists := [0.0, 42.0, 68.0, 105.0]

	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scales[tier]
	vp.msaa_3d = Viewport.MSAA_2X if tier >= Tier.HIGH and not OS.has_feature("android") else Viewport.MSAA_DISABLED

	if is_instance_valid(_sun_light):
		_sun_light.shadow_enabled = tier >= Tier.MEDIUM
		_sun_light.directional_shadow_max_distance = maxf(shadow_dists[tier], 32.0)
		_sun_light.directional_shadow_mode = (
			DirectionalLight3D.SHADOW_ORTHOGONAL if tier <= Tier.HIGH
			else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		)

	if is_instance_valid(_world_env) and _world_env.environment:
		_world_env.environment.fog_enabled = true
		_world_env.environment.glow_enabled = tier >= Tier.ULTRA

	var cam := vp.get_camera_3d()
	if is_instance_valid(cam):
		cam.far = far_planes[tier]

	var grass_ratios := [0.25, 0.45, 0.72, 1.0]
	for gm in _grass_multimeshes:
		if is_instance_valid(gm) and gm.multimesh:
			gm.multimesh.visible_instance_count = int(float(gm.multimesh.instance_count) * grass_ratios[tier])

func get_status_text() -> String:
	var pct := int(round([72, 82, 90, 100][current_tier]))
	var prefix := "AUTO:" if mode == QualityMode.AUTO else "GFX:"
	return "%d FPS | %s %s (%d%%)" % [current_fps, prefix, TIER_NAMES[current_tier], pct]
