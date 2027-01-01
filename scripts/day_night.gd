extends Node

@export var sun_light: DirectionalLight3D
@export var world_env: WorldEnvironment

var _street_lights: Array[OmniLight3D] = []

func _ready() -> void:
	AutoGraphics.register_scene_nodes(sun_light, world_env)
	_apply_lighting(GameState.time_of_day)

func register_street_light(light: OmniLight3D) -> void:
	if not _street_lights.has(light):
		_street_lights.append(light)

func unregister_street_light(light: OmniLight3D) -> void:
	_street_lights.erase(light)

func clear_street_lights() -> void:
	_street_lights.clear()

func _process(delta: float) -> void:
	if not GameState.is_paused and GameState.is_game_started:
		GameState.time_of_day = fmod(GameState.time_of_day + GameState.day_night_speed * delta, 1.0)
	_apply_lighting(GameState.time_of_day)

func _apply_lighting(t: float) -> void:
	var angle_rad := (t - 0.25) * TAU
	var elevation := sin(angle_rad)

	var sun_dir := Vector3(-0.48, maxf(0.18, elevation), -0.62).normalized()
	if sun_light:
		if elevation > -0.05:
			sun_light.look_at_from_position(sun_dir * 45.0, Vector3.ZERO, Vector3.UP)
		else:
			sun_light.look_at_from_position(Vector3(0.4, 0.55, 0.6).normalized() * 45.0, Vector3.ZERO, Vector3.UP)

		var day_factor := clampf((elevation + 0.14) / 0.48, 0.0, 1.0)
		var sunset_band := clampf(1.0 - absf(elevation - 0.08) * 3.6, 0.0, 1.0)

		var noon_col := Color(1.0, 0.96, 0.89)
		var sunset_col := Color(1.0, 0.60, 0.30)
		var night_col := Color(0.36, 0.48, 0.78)

		sun_light.light_color = night_col.lerp(noon_col, day_factor).lerp(sunset_col, sunset_band * 0.72)
		if elevation > -0.05:
			sun_light.light_energy = lerpf(0.28, 0.92, clampf(elevation / 0.58, 0.0, 1.0))
			sun_light.shadow_enabled = AutoGraphics.shadows_allowed()
		else:
			sun_light.light_energy = 0.26
			sun_light.shadow_enabled = false

	if world_env and world_env.environment:
		var env := world_env.environment
		var day_k := clampf((elevation + 0.12) / 0.5, 0.0, 1.0)
		var sunset_k := clampf(1.0 - absf(elevation - 0.08) * 3.6, 0.0, 1.0)

		env.ambient_light_energy = lerpf(0.22, 0.36, day_k)
		env.ambient_light_color = Color(0.24, 0.30, 0.48).lerp(Color(0.84, 0.90, 0.98), day_k)

		if env.sky and env.sky.sky_material is ShaderMaterial:
			var smat := env.sky.sky_material as ShaderMaterial
			var sky_top := Color(0.03, 0.05, 0.12).lerp(Color(0.14, 0.34, 0.66), day_k)
			var sky_hor := Color(0.07, 0.10, 0.18).lerp(Color(0.56, 0.70, 0.82), day_k).lerp(Color(0.92, 0.54, 0.30), sunset_k * 0.65)
			var ground_col := Color(0.04, 0.05, 0.07).lerp(Color(0.15, 0.18, 0.14), day_k)
			smat.set_shader_parameter("sky_top_color", sky_top)
			smat.set_shader_parameter("sky_horizon_color", sky_hor)
			smat.set_shader_parameter("ground_color", ground_col)
			smat.set_shader_parameter("sun_dir", sun_dir)
			smat.set_shader_parameter("sunset_k", sunset_k)
			smat.set_shader_parameter("day_k", day_k)

		env.fog_light_color = Color(0.07, 0.09, 0.15).lerp(Color(0.60, 0.70, 0.80), day_k).lerp(Color(0.84, 0.55, 0.36), sunset_k * 0.45)

	var lamp_on := elevation < 0.38
	for l in _street_lights:
		if is_instance_valid(l):
			l.visible = lamp_on
