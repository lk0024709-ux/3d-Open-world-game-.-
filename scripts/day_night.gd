extends Node

@export var sun_light: DirectionalLight3D
@export var world_env: WorldEnvironment

var _street_lights: Array[OmniLight3D] = []

func _ready() -> void:
	AutoGraphics.register_scene_nodes(sun_light, world_env)

func register_street_light(light: OmniLight3D) -> void:
	_street_lights.append(light)

func clear_street_lights() -> void:
	_street_lights.clear()

func _process(delta: float) -> void:
	if not GameState.is_paused and GameState.is_game_started:
		GameState.time_of_day = fmod(GameState.time_of_day + GameState.day_night_speed * delta, 1.0)
	_apply_lighting(GameState.time_of_day)

func _apply_lighting(t: float) -> void:
	# t: 0.0 = midnight, 0.25 = sunrise, 0.5 = noon, 0.75 = sunset
	var angle_rad := (t - 0.25) * TAU
	var elevation := sin(angle_rad) # +1 at noon, -1 at midnight

	if sun_light:
		sun_light.rotation.x = -angle_rad
		sun_light.rotation.y = deg_to_rad(-32.0)

		var day_factor := clampf((elevation + 0.12) / 0.45, 0.0, 1.0)
		var sunset_band := clampf(1.0 - absf(elevation) * 4.2, 0.0, 1.0)

		var noon_col := Color(1.0, 0.96, 0.90)
		var sunset_col := Color(1.0, 0.56, 0.28)
		var night_col := Color(0.32, 0.45, 0.72)

		var col := night_col.lerp(noon_col, day_factor).lerp(sunset_col, sunset_band * 0.75)
		sun_light.light_color = col
		if elevation > -0.05:
			sun_light.light_energy = lerpf(0.15, 1.35, clampf(elevation / 0.6, 0.0, 1.0))
			sun_light.shadow_enabled = AutoGraphics.shadows_allowed()
		else:
			# Moonlit night directional fill
			sun_light.rotation.x = angle_rad - PI * 0.25
			sun_light.light_energy = 0.22
			sun_light.shadow_enabled = false

	if world_env and world_env.environment:
		var env := world_env.environment
		var day_k := clampf((elevation + 0.1) / 0.5, 0.0, 1.0)
		var sunset_k := clampf(1.0 - absf(elevation) * 4.0, 0.0, 1.0)

		env.ambient_light_energy = lerpf(0.28, 0.62, day_k)
		env.ambient_light_color = Color(0.22, 0.28, 0.45).lerp(Color(0.86, 0.91, 0.98), day_k)

		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			var sky_top := Color(0.03, 0.05, 0.12).lerp(Color(0.22, 0.52, 0.88), day_k)
			var sky_hor := Color(0.07, 0.10, 0.20).lerp(Color(0.66, 0.82, 0.96), day_k).lerp(Color(0.95, 0.52, 0.30), sunset_k * 0.7)
			sky_mat.sky_top_color = sky_top
			sky_mat.sky_horizon_color = sky_hor
			sky_mat.ground_horizon_color = sky_hor.darkened(0.25)
			sky_mat.ground_bottom_color = Color(0.05, 0.06, 0.08).lerp(Color(0.24, 0.26, 0.22), day_k)

		env.fog_light_color = Color(0.08, 0.11, 0.18).lerp(Color(0.68, 0.79, 0.90), day_k).lerp(Color(0.85, 0.55, 0.38), sunset_k * 0.45)

	var lamp_on := elevation < 0.15
	for l in _street_lights:
		if is_instance_valid(l):
			l.visible = lamp_on
