class_name TextureGen
extends RefCounted

static var _cache: Dictionary = {}

static func get_textures() -> Dictionary:
	if not _cache.is_empty():
		return _cache

	_cache["grass_albedo"] = _make_noise_tex(256, 101, 0.06, 4, Color(0.14, 0.24, 0.10), Color(0.24, 0.36, 0.15))
	_cache["grass_normal"] = _make_noise_normal(256, 101, 0.06, 4, 2.2)

	_cache["rock_albedo"] = _make_noise_tex(256, 202, 0.045, 5, Color(0.20, 0.19, 0.18), Color(0.42, 0.40, 0.38))
	_cache["rock_normal"] = _make_noise_normal(256, 202, 0.045, 5, 4.2)

	_cache["snow_albedo"] = _make_noise_tex(256, 303, 0.035, 3, Color(0.46, 0.51, 0.58), Color(0.64, 0.69, 0.75))
	_cache["snow_normal"] = _make_noise_normal(256, 303, 0.035, 3, 1.8)

	_cache["asphalt_albedo"] = _make_noise_tex(256, 404, 0.24, 3, Color(0.10, 0.11, 0.12), Color(0.18, 0.19, 0.21))
	_cache["asphalt_normal"] = _make_noise_normal(256, 404, 0.24, 3, 2.6)

	_cache["stone_albedo"] = _make_stone_paver_albedo(256)
	_cache["stone_normal"] = _make_stone_paver_normal(256)

	_cache["bark_albedo"] = _make_bark_albedo(128)
	_cache["bark_normal"] = _make_noise_normal(128, 505, 0.16, 4, 3.2)

	_cache["wall_normal"] = _make_noise_normal(128, 606, 0.14, 4, 1.8)
	_cache["water_normal"] = _make_noise_normal(256, 707, 0.045, 4, 2.5)

	_cache["foliage_pine"] = _make_pine_branch_tex(128)
	_cache["grass_tuft"] = _make_grass_tuft_tex(128)
	_cache["flower_tuft"] = _make_flower_tuft_tex(128)
	_cache["plank_albedo"] = _make_plank_albedo(256)
	_cache["plank_normal"] = _make_plank_normal(256)
	_cache["broadleaf_tex"] = _make_broadleaf_tex(128)
	_cache["heliconia_tex"] = _make_heliconia_tex(128)

	return _cache

static func _make_noise(seed_val: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = octaves
	return n

static func _make_noise_tex(sz: int, seed_val: int, freq: float, octaves: int, col_a: Color, col_b: Color) -> ImageTexture:
	var n := _make_noise(seed_val, freq, octaves)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			# Tileable 4D-projected noise approximation via seamless wrap blend
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var nx := cos(u * TAU) * float(sz) * 0.25
			var ny := sin(u * TAU) * float(sz) * 0.25
			var nz := cos(v * TAU) * float(sz) * 0.25
			var val := n.get_noise_3d(nx, ny, nz + sin(v * TAU) * float(sz) * 0.15)
			var t := clampf(val * 0.5 + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, col_a.lerp(col_b, t))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_noise_normal(sz: int, seed_val: int, freq: float, octaves: int, strength: float) -> ImageTexture:
	var n := _make_noise(seed_val, freq, octaves)
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	for y in range(sz):
		for x in range(sz):
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var nx := cos(u * TAU) * float(sz) * 0.25
			var ny := sin(u * TAU) * float(sz) * 0.25
			var nz := cos(v * TAU) * float(sz) * 0.25
			var val := clampf(n.get_noise_3d(nx, ny, nz + sin(v * TAU) * float(sz) * 0.15) * 0.5 + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(val, val, val))
	img.bump_map_to_normal_map(strength)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_stone_paver_albedo(sz: int) -> ImageTexture:
	var n := _make_noise(808, 0.08, 3)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var tile := sz / 4
	for y in range(sz):
		for x in range(sz):
			var row := y / tile
			var ox := (x + (row % 2) * (tile / 2)) % sz
			var gx := ox % tile
			var gy := y % tile
			var is_mortar := gx < 3 or gy < 3
			var tile_id := (ox / tile) * 7 + row * 13
			var tone := 0.24 + float(tile_id % 5) * 0.018
			var grit := (n.get_noise_2d(float(x), float(y)) * 0.5 + 0.5) * 0.06
			if is_mortar:
				img.set_pixel(x, y, Color(0.14, 0.15, 0.16))
			else:
				img.set_pixel(x, y, Color(tone + grit, tone + 0.01 + grit, tone + 0.025 + grit))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_stone_paver_normal(sz: int) -> ImageTexture:
	var n := _make_noise(808, 0.12, 3)
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	var tile := sz / 4
	for y in range(sz):
		for x in range(sz):
			var row := y / tile
			var ox := (x + (row % 2) * (tile / 2)) % sz
			var gx := ox % tile
			var gy := y % tile
			var h := 0.72 + n.get_noise_2d(float(x), float(y)) * 0.18
			if gx < 3 or gy < 3:
				h = 0.20
			img.set_pixel(x, y, Color(h, h, h))
	img.bump_map_to_normal_map(3.0)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_bark_albedo(sz: int) -> ImageTexture:
	var n := _make_noise(909, 0.14, 4)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			var v := n.get_noise_2d(float(x) * 2.4, float(y) * 0.35) * 0.5 + 0.5
			var c := Color(0.16, 0.11, 0.07).lerp(Color(0.28, 0.19, 0.12), v)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_pine_branch_tex(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 31415
	# Central woody stem + radiating pine needles (bottom = wide, top = pointed tip)
	for y in range(sz):
		var v := float(y) / float(sz - 1) # 0 top -> 1 bottom
		var half_w := int((0.12 + 0.42 * v) * float(sz) * 0.5)
		var cx := sz / 2
		for dx in range(-half_w, half_w + 1):
			var px := cx + dx
			if px < 0 or px >= sz:
				continue
			var dist_k := absf(float(dx)) / maxf(1.0, float(half_w))
			# Feathered needle gaps near edges
			var needle_wave := sin(float(y) * 0.9 + absf(float(dx)) * 0.55)
			if dist_k > 0.72 and needle_wave < 0.05:
				continue
			if dist_k > 0.45 and rng.randf() < 0.18:
				continue
			var shade := clampf(1.0 - dist_k * 0.35 + (1.0 - v) * 0.18, 0.55, 1.15)
			var col := Color(0.10 * shade, 0.27 * shade, 0.11 * shade, 1.0)
			if absf(float(dx)) <= 2.0 and v > 0.35:
				col = Color(0.20, 0.14, 0.08, 1.0)
			img.set_pixel(px, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_grass_tuft_tex(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var blades := [
		{"x0": 0.22, "tip": 0.10, "h": 0.72, "w": 5.0},
		{"x0": 0.38, "tip": 0.30, "h": 0.92, "w": 6.0},
		{"x0": 0.50, "tip": 0.52, "h": 0.98, "w": 6.5},
		{"x0": 0.64, "tip": 0.74, "h": 0.88, "w": 6.0},
		{"x0": 0.80, "tip": 0.92, "h": 0.70, "w": 5.0},
	]
	for b in blades:
		var steps := sz
		for i in range(steps):
			var t := float(i) / float(steps - 1) # 0 bottom -> 1 tip
			if t > float(b["h"]):
				continue
			var u := t / float(b["h"])
			var cx := lerpf(float(b["x0"]), float(b["tip"]), u * u) * float(sz)
			var py := sz - 1 - int(t * float(sz - 1))
			var hw := maxf(1.0, float(b["w"]) * (1.0 - u * 0.88))
			var col := Color(0.14, 0.26, 0.10).lerp(Color(0.28, 0.42, 0.16), u)
			for dx in range(int(-hw), int(hw) + 1):
				var px := int(cx) + dx
				if px >= 0 and px < sz and py >= 0 and py < sz:
					img.set_pixel(px, py, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_flower_tuft_tex(sz: int) -> ImageTexture:
	var img := _make_grass_tuft_tex(sz).get_image()
	# Add subtle lupine/wildflower blooms near blade tips (purple/violet & white)
	var blooms := [
		{"x": 0.31, "y": 0.22, "c": Color(0.56, 0.34, 0.78, 1.0)},
		{"x": 0.52, "y": 0.14, "c": Color(0.68, 0.40, 0.82, 1.0)},
		{"x": 0.73, "y": 0.26, "c": Color(0.86, 0.84, 0.74, 1.0)},
	]
	for bl in blooms:
		var bx := int(float(bl["x"]) * float(sz))
		var by := int(float(bl["y"]) * float(sz))
		for dy in range(-8, 9):
			for dx in range(-5, 6):
				if dx * dx + dy * dy <= 34:
					var px := bx + dx
					var py := by + dy
					if px >= 0 and px < sz and py >= 0 and py < sz:
						img.set_pixel(px, py, bl["c"])
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_plank_albedo(sz: int) -> ImageTexture:
	var n := _make_noise(1212, 0.08, 4)
	var moss_n := _make_noise(1313, 0.05, 3)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var plank_h := sz / 4
	for y in range(sz):
		var row := y / plank_h
		var gy := y % plank_h
		for x in range(sz):
			var grain := n.get_noise_2d(float(x) * 0.35, float(y) * 2.2) * 0.5 + 0.5
			var base := Color(0.24, 0.16, 0.10).lerp(Color(0.38, 0.27, 0.18), grain)
			if row % 2 == 1:
				base = base.darkened(0.08)
			var m := moss_n.get_noise_2d(float(x), float(y))
			if m > 0.26 and (x < 34 or x > sz - 34):
				base = base.lerp(Color(0.16, 0.28, 0.10), clampf((m - 0.26) * 2.6, 0.0, 0.75))
			if gy < 3 or gy > plank_h - 3:
				base = base.darkened(0.55)
			img.set_pixel(x, y, base)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_plank_normal(sz: int) -> ImageTexture:
	var n := _make_noise(1212, 0.10, 4)
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	var plank_h := sz / 4
	for y in range(sz):
		var gy := y % plank_h
		for x in range(sz):
			var v := 0.65 + n.get_noise_2d(float(x) * 0.4, float(y) * 2.2) * 0.22
			if gy < 3 or gy > plank_h - 3:
				v = 0.18
			img.set_pixel(x, y, Color(v, v, v))
	img.bump_map_to_normal_map(3.2)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_broadleaf_tex(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(sz):
		var v := float(y) / float(sz - 1) # 0 top -> 1 bottom
		var width_curve := sin(v * PI) * 0.46
		var cx := float(sz) * 0.5
		for x in range(sz):
			var dx := absf(float(x) - cx) / float(sz)
			if dx > width_curve:
				continue
			# Subtle split-leaf fenestrations like monstera/palm leaves
			var vein := absf(sin((v * 7.0 + dx * 4.5) * PI))
			if dx > width_curve * 0.58 and vein < 0.22:
				continue
			var shade := 0.72 + 0.34 * (1.0 - dx / maxf(0.05, width_curve)) * (1.0 - v * 0.25)
			var col := Color(0.11 * shade, 0.31 * shade, 0.10 * shade, 1.0)
			if dx < 0.025:
				col = Color(0.22, 0.38, 0.14, 1.0)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_heliconia_tex(sz: int) -> ImageTexture:
	var img := _make_grass_tuft_tex(sz).get_image()
	# Tall tropical red-orange lobster-claw heliconia flower spikes
	for i in range(6):
		var by := int(float(sz) * (0.14 + float(i) * 0.095))
		var dir := -1 if (i % 2 == 0) else 1
		var bx := int(float(sz) * 0.5) + dir * 7
		for dy in range(-6, 7):
			for dx in range(-10, 11):
				if dx * dx * 0.5 + dy * dy <= 28:
					var px := bx + dx
					var py := by + dy
					if px >= 0 and px < sz and py >= 0 and py < sz:
						var tip_k := clampf(float(abs(dx)) / 10.0, 0.0, 1.0)
						var c := Color(0.82, 0.22, 0.10).lerp(Color(0.95, 0.62, 0.16), tip_k)
						img.set_pixel(px, py, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
