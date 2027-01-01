extends Node

signal graphics_tier_changed(tier: int, label: String)

enum QualityMode { AUTO, PERFORMANCE, BALANCED, HIGH, ULTRA }
enum Tier { LOW = 0, MEDIUM = 1, HIGH = 2, ULTRA = 3 }

const CFG_PATH := "user://graphics.cfg"
const TIER_NAMES := ["PERF", "BALANCED", "HIGH", "ULTRA"]
const MODE_NAMES := ["Auto (GPU Optimize)", "Performance", "Balanced", "High", "Ultra"]

const TIER_SCALES := [0.68, 0.80, 0.90, 1.00]
const TIER_FAR_PLANES := [175.0, 225.0, 285.0, 360.0]
const TIER_SHADOW_DISTS := [0.0, 40.0, 62.0, 95.0]
const TIER_GRASS_RATIOS := [0.25, 0.48, 0.72, 1.00]
const TIER_CHUNK_LOAD := [95.0, 112.0, 122.0, 136.0]
const TIER_CHUNK_UNLOAD := [128.0, 146.0, 158.0, 172.0]
const TIER_DETAIL_DIST := [52.0, 68.0, 82.0, 95.0]

var mode: QualityMode = QualityMode.AUTO
var current_tier: int = Tier.LOW
var recommended_tier: int = Tier.LOW
var current_fps: int = 60
var show_fps_counter: bool = false

var gpu_name: String = "Unknown GPU"
var gpu_vendor: String = ""
var ram_gb: float = 0.0
var cpu_cores: int = 4

var chunk_load_dist: float = 112.0
var chunk_unload_dist: float = 146.0
var grass_detail_dist: float = 68.0
var active_chunk_count: int = 0

var _sample_time: float = 0.0
var _sample_frames: int = 0
var _stable_high_time: float = 0.0
var _cooldown: float = 0.0

var _sun_light: DirectionalLight3D = null
var _world_env: WorldEnvironment = null
var _grass_multimeshes: Array[MultiMeshInstance3D] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_detect_hardware()
	_load_settings()

	match mode:
		QualityMode.PERFORMANCE:
			current_tier = Tier.LOW
		QualityMode.BALANCED:
			current_tier = Tier.MEDIUM
		QualityMode.HIGH:
			current_tier = Tier.HIGH
		QualityMode.ULTRA:
			current_tier = Tier.ULTRA
		_:
			current_tier = recommended_tier

	_sync_streaming_distances(current_tier)
	call_deferred("_apply_tier", current_tier)

func _detect_hardware() -> void:
	var raw_name := RenderingServer.get_video_adapter_name().strip_edges()
	var raw_vendor := RenderingServer.get_video_adapter_vendor().strip_edges()
	gpu_name = raw_name if raw_name != "" else "Generic Mobile GPU"
	gpu_vendor = raw_vendor
	cpu_cores = maxi(1, OS.get_processor_count())

	var mem_info := OS.get_memory_info()
	var phys_bytes := float(mem_info.get("physical", 0))
	ram_gb = phys_bytes / (1024.0 * 1024.0 * 1024.0) if phys_bytes > 0.0 else 0.0

	if OS.has_feature("android") or OS.has_feature("mobile"):
		recommended_tier = classify_android_gpu(gpu_name, gpu_vendor, ram_gb, cpu_cores)
	else:
		# Desktop / headless editor
		if raw_name == "" or gpu_name.to_lower().contains("llvmpipe") or gpu_name.to_lower().contains("swiftshader"):
			recommended_tier = Tier.MEDIUM
		else:
			recommended_tier = Tier.HIGH

	print("AUTO_GFX detected gpu='%s' vendor='%s' ram=%.1fGB cores=%d -> tier=%s" % [
		gpu_name, gpu_vendor, ram_gb, cpu_cores, TIER_NAMES[recommended_tier]
	])

static func _extract_first_number(text: String) -> int:
	var digits := ""
	var started := false
	for i in range(text.length()):
		var ch := text[i]
		if ch >= "0" and ch <= "9":
			digits += ch
			started = true
		elif started:
			break
	return int(digits) if digits != "" else 0

static func classify_android_gpu(name_raw: String, vendor_raw: String, mem_gb: float, cores: int) -> int:
	var g := name_raw.to_lower()
	var v := vendor_raw.to_lower()
	var tier := Tier.LOW

	# 1. Qualcomm Adreno
	if g.contains("adreno") or v.contains("qualcomm"):
		var pos := g.find("adreno")
		var num := _extract_first_number(g.substr(pos) if pos >= 0 else g)
		if num >= 730:
			tier = Tier.ULTRA
		elif num >= 642:
			tier = Tier.HIGH
		elif num >= 615:
			tier = Tier.MEDIUM
		else:
			tier = Tier.LOW

	# 2. ARM Immortalis / Mali
	elif g.contains("immortalis"):
		tier = Tier.ULTRA
	elif g.contains("mali") or v.contains("arm"):
		if g.contains("mali-t") or g.contains("mali-400") or g.contains("mali-450") or g.contains("g31"):
			tier = Tier.LOW
		else:
			var g_pos := g.find("-g")
			if g_pos < 0:
				g_pos = g.find(" g")
			var g_num := _extract_first_number(g.substr(g_pos) if g_pos >= 0 else g)
			if g_num >= 710 or g_num == 78 or g_num == 77 or g_num == 76 or g_num >= 615:
				tier = Tier.HIGH
			elif g_num >= 68 or g_num == 57 or g_num == 72 or g_num == 71 or g_num >= 610:
				tier = Tier.MEDIUM
			else:
				tier = Tier.LOW

	# 3. Samsung Xclipse (AMD RDNA mobile)
	elif g.contains("xclipse") or v.contains("samsung"):
		var x_num := _extract_first_number(g)
		if x_num >= 900:
			tier = Tier.ULTRA
		elif x_num >= 500:
			tier = Tier.HIGH
		else:
			tier = Tier.MEDIUM

	# 4. Imagination PowerVR / IMG
	elif g.contains("powervr") or g.contains("rogue") or v.contains("imagination"):
		if g.contains("cxt") or g.contains("dxt") or g.contains("gm9") or g.contains("gt7"):
			tier = Tier.MEDIUM
		else:
			tier = Tier.LOW

	# 5. Huawei Maleoon
	elif g.contains("maleoon"):
		tier = Tier.HIGH

	# 6. Unknown / Generic mobile GPU fallback using RAM + CPU cores
	else:
		if mem_gb >= 7.5 and cores >= 8:
			tier = Tier.MEDIUM
		else:
			tier = Tier.LOW

	# RAM safety guardrails to prevent OOM / heavy frame drops on budget Android phones
	if mem_gb > 0.1:
		if mem_gb < 3.6:
			tier = Tier.LOW
		elif mem_gb < 5.5 and tier > Tier.MEDIUM:
			tier = Tier.MEDIUM
		elif mem_gb < 7.2 and tier > Tier.HIGH:
			tier = Tier.HIGH

	return clampi(tier, Tier.LOW, Tier.ULTRA)

func _sync_streaming_distances(tier: int) -> void:
	chunk_load_dist = TIER_CHUNK_LOAD[tier]
	chunk_unload_dist = TIER_CHUNK_UNLOAD[tier]
	grass_detail_dist = TIER_DETAIL_DIST[tier]

func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("graphics", "mode", int(mode))
	cf.set_value("graphics", "show_fps", show_fps_counter)
	cf.save(CFG_PATH)

func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		return
	mode = clampi(int(cf.get_value("graphics", "mode", int(QualityMode.AUTO))), 0, QualityMode.ULTRA) as QualityMode
	show_fps_counter = bool(cf.get_value("graphics", "show_fps", false))

func register_scene_nodes(sun: DirectionalLight3D, env: WorldEnvironment) -> void:
	_sun_light = sun
	_world_env = env
	_apply_tier(current_tier)

func register_grass_multimesh(mm: MultiMeshInstance3D) -> void:
	if not _grass_multimeshes.has(mm):
		_grass_multimeshes.append(mm)
	if is_instance_valid(mm) and mm.multimesh:
		mm.multimesh.visible_instance_count = int(float(mm.multimesh.instance_count) * TIER_GRASS_RATIOS[current_tier])

func unregister_grass_multimesh(mm: MultiMeshInstance3D) -> void:
	_grass_multimeshes.erase(mm)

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
			_cooldown = 4.0
			_stable_high_time = 0.0
			_set_tier(recommended_tier)
	_save_settings()

func _process(delta: float) -> void:
	current_fps = int(Engine.get_frames_per_second())
	if mode != QualityMode.AUTO or not GameState.is_game_started or GameState.is_paused:
		return

	_cooldown = maxf(0.0, _cooldown - delta)
	_sample_time += delta
	_sample_frames += 1

	# Longer 2.0s window smooths out transient spikes and eliminates FPS yo-yo!
	if _sample_time < 2.0:
		return

	var avg_fps := float(_sample_frames) / maxf(_sample_time, 0.001)
	_sample_time = 0.0
	_sample_frames = 0

	var target_fps := 60.0 if current_tier <= Tier.MEDIUM else 90.0
	var down_thresh := target_fps * 0.78
	var up_thresh := target_fps * 0.96
	# Allow Auto mode to nudge down freely or up at most +1 tier above GPU-detected recommendation
	var max_auto_tier := mini(Tier.ULTRA, recommended_tier + 1)

	if avg_fps < down_thresh and current_tier > Tier.LOW and _cooldown <= 0.0:
		_stable_high_time = 0.0
		_cooldown = 10.0
		_set_tier(current_tier - 1)
	elif avg_fps >= up_thresh and _cooldown <= 0.0 and current_tier < max_auto_tier:
		_stable_high_time += 2.0
		if _stable_high_time >= 12.0:
			_stable_high_time = 0.0
			_cooldown = 18.0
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
	_sync_streaming_distances(tier)
	var vp := get_viewport()
	if not vp:
		return

	# Match FPS cap to GPU tier + device refresh rate so mid/low phones stay rock-steady without heating
	var screen_hz := DisplayServer.screen_get_refresh_rate()
	if tier <= Tier.MEDIUM:
		Engine.max_fps = 60
	elif screen_hz > 1.0 and screen_hz < 75.0:
		Engine.max_fps = 60
	else:
		Engine.max_fps = 90

	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = TIER_SCALES[tier]
	vp.msaa_3d = Viewport.MSAA_2X if tier >= Tier.HIGH and not OS.has_feature("android") else Viewport.MSAA_DISABLED

	if is_instance_valid(_sun_light):
		_sun_light.shadow_enabled = tier >= Tier.MEDIUM
		_sun_light.directional_shadow_max_distance = maxf(TIER_SHADOW_DISTS[tier], 32.0)
		_sun_light.directional_shadow_mode = (
			DirectionalLight3D.SHADOW_ORTHOGONAL if tier <= Tier.HIGH
			else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		)

	if is_instance_valid(_world_env) and _world_env.environment:
		_world_env.environment.fog_enabled = true
		_world_env.environment.glow_enabled = tier >= Tier.ULTRA and not OS.has_feature("android")

	var cam := vp.get_camera_3d()
	if is_instance_valid(cam):
		cam.far = TIER_FAR_PLANES[tier]

	var ratio: float = TIER_GRASS_RATIOS[tier]
	var alive: Array[MultiMeshInstance3D] = []
	for gm in _grass_multimeshes:
		if is_instance_valid(gm) and gm.multimesh:
			gm.multimesh.visible_instance_count = int(float(gm.multimesh.instance_count) * ratio)
			alive.append(gm)
	_grass_multimeshes = alive

func get_short_gpu_name() -> String:
	var s := gpu_name.replace("(TM)", "").replace("(R)", "").strip_edges()
	if s.length() > 22:
		s = s.substr(0, 22).strip_edges()
	return s

func get_profile_summary() -> String:
	var ram_txt := ("%.0f GB" % round(ram_gb)) if ram_gb >= 1.0 else "Auto RAM"
	return "GPU: %s • %s → %s" % [get_short_gpu_name(), ram_txt, TIER_NAMES[recommended_tier]]

func get_status_text() -> String:
	var pct := int(round(TIER_SCALES[current_tier] * 100.0))
	var prefix := "AUTO:" if mode == QualityMode.AUTO else "GFX:"
	return "%d FPS | %s %s (%d%%) | %d ch | %s" % [current_fps, prefix, TIER_NAMES[current_tier], pct, active_chunk_count, get_short_gpu_name()]
