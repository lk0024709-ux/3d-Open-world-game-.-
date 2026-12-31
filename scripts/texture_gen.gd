class_name TextureGen
extends RefCounted

static var _cache: Dictionary = {}

static func get_textures() -> Dictionary:
	if not _cache.is_empty():
		return _cache

	# High-resolution 512px seamless landscape & architectural textures
	_cache["grass_albedo"] = _make_noise_tex(512, 101, 0.055, 5, Color(0.11, 0.21, 0.08), Color(0.22, 0.34, 0.13))
	_cache["grass_normal"] = _make_noise_normal(512, 101, 0.055, 5, 2.4)

	_cache["rock_albedo"] = _make_noise_tex(512, 202, 0.042, 5, Color(0.19, 0.18, 0.17), Color(0.41, 0.39, 0.37))
	_cache["rock_normal"] = _make_noise_normal(512, 202, 0.042, 5, 4.4)

	_cache["snow_albedo"] = _make_noise_tex(256, 303, 0.040, 4, Color(0.56, 0.62, 0.68), Color(0.76, 0.80, 0.85))
	_cache["snow_normal"] = _make_noise_normal(256, 303, 0.040, 4, 1.6)

	_cache["asphalt_albedo"] = _make_noise_tex(512, 404, 0.28, 4, Color(0.08, 0.09, 0.10), Color(0.15, 0.16, 0.18))
	_cache["asphalt_normal"] = _make_noise_normal(512, 404, 0.28, 4, 2.8)

	# Fine natural herringbone / granite courtyard pavers (not giant square black boxes!)
	_cache["stone_albedo"] = _make_stone_paver_albedo(512)
	_cache["stone_normal"] = _make_stone_paver_normal(512)

	_cache["sidewalk_albedo"] = _make_sidewalk_albedo(256)
	_cache["sidewalk_normal"] = _make_sidewalk_normal(256)

	_cache["bark_albedo"] = _make_bark_albedo(256)
	_cache["bark_normal"] = _make_noise_normal(256, 505, 0.16, 4, 3.4)

	_cache["wall_normal"] = _make_noise_normal(256, 606, 0.14, 4, 1.6)
	_cache["water_normal"] = _make_noise_normal(512, 707, 0.055, 5, 2.8)

	_cache["foliage_pine"] = _make_pine_branch_tex(128)
	_cache["grass_tuft"] = _make_grass_tuft_tex(128)
	_cache["flower_tuft"] = _make_flower_tuft_tex(128)
	_cache["plank_albedo"] = _make_plank_albedo(512)
	_cache["plank_normal"] = _make_plank_normal(512)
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
	# Fine 8x16 staggered natural cobble/granite bricks with soft hairline seams
	var n := _make_noise(808, 0.09, 4)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var w_tile := sz / 8
	var h_tile := sz / 16
	for y in range(sz):
		var row := y / h_tile
		var gy := y % h_tile
		for x in range(sz):
			var ox := (x + (row % 2) * (w_tile / 2)) % sz
			var col_i := ox / w_tile
			var gx := ox % w_tile
			var is_mortar := gx < 2 or gy < 2
			var tile_id := col_i * 11 + row * 17
			var tone := 0.29 + float(tile_id % 7) * 0.015
			var warm_shift := float((tile_id * 3) % 5) * 0.006
			var grit := (n.get_noise_2d(float(x) * 0.8, float(y) * 0.8) * 0.5 + 0.5) * 0.07
			if is_mortar:
				img.set_pixel(x, y, Color(0.22 + grit * 0.4, 0.22 + grit * 0.4, 0.23 + grit * 0.4))
			else:
				img.set_pixel(x, y, Color(tone + warm_shift + grit, tone + 0.005 + grit, tone + 0.018 - warm_shift * 0.5 + grit))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_stone_paver_normal(sz: int) -> ImageTexture:
	var n := _make_noise(808, 0.14, 3)
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	var w_tile := sz / 8
	var h_tile := sz / 16
	for y in range(sz):
		var row := y / h_tile
		var gy := y % h_tile
		for x in range(sz):
			var ox := (x + (row % 2) * (w_tile / 2)) % sz
			var gx := ox % w_tile
			var h := 0.70 + n.get_noise_2d(float(x), float(y)) * 0.16
			if gx < 2 or gy < 2:
				h = 0.28
			img.set_pixel(x, y, Color(h, h, h))
	img.bump_map_to_normal_map(2.2)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_sidewalk_albedo(sz: int) -> ImageTexture:
	var n := _make_noise(841, 0.12, 4)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var step := sz / 4
	for y in range(sz):
		var gy := y % step
		for x in range(sz):
			var gx := x % step
			var seam := gx < 2 or gy < 2
			var g := 0.36 + (n.get_noise_2d(float(x), float(y)) * 0.5 + 0.5) * 0.09
			if seam:
				g *= 0.72
			img.set_pixel(x, y, Color(g, g * 0.99, g * 0.96))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_sidewalk_normal(sz: int) -> ImageTexture:
	var n := _make_noise(841, 0.14, 3)
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	var step := sz / 4
	for y in range(sz):
		var gy := y % step
		for x in range(sz):
			var gx := x % step
			var h := 0.72 + n.get_noise_2d(float(x), float(y)) * 0.14
			if gx < 2 or gy < 2:
				h = 0.25
			img.set_pixel(x, y, Color(h, h, h))
	img.bump_map_to_normal_map(2.4)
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
	for y in range(sz):
		var v := float(y) / float(sz - 1)
		var half_w := int((0.12 + 0.42 * v) * float(sz) * 0.5)
		var cx := sz / 2
		for dx in range(-half_w, half_w + 1):
			var px := cx + dx
			if px < 0 or px >= sz:
				continue
			var dist_k := absf(float(dx)) / maxf(1.0, float(half_w))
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
		for i in range(sz):
			var t := float(i) / float(sz - 1)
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
	# Tall tapered lupine spikes (matches alpine reference photos)
	var blooms := [
		{"x": 0.30, "y": 0.18, "c": Color(0.54, 0.32, 0.78, 1.0)},
		{"x": 0.52, "y": 0.10, "c": Color(0.70, 0.38, 0.82, 1.0)},
		{"x": 0.74, "y": 0.22, "c": Color(0.84, 0.62, 0.88, 1.0)},
	]
	for bl in blooms:
		var bx := int(float(bl["x"]) * float(sz))
		var by := int(float(bl["y"]) * float(sz))
		for dy in range(-10, 14):
			var w := maxi(1, int(5.0 * clampf(float(dy + 10) / 22.0, 0.2, 1.0)))
			for dx in range(-w, w + 1):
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
	var plank_h := sz / 6
	for y in range(sz):
		var row := y / plank_h
		var gy := y % plank_h
		for x in range(sz):
			var grain := n.get_noise_2d(float(x) * 0.35, float(y) * 2.2) * 0.5 + 0.5
			var base := Color(0.24, 0.16, 0.10).lerp(Color(0.38, 0.27, 0.18), grain)
			if row % 2 == 1:
				base = base.darkened(0.08)
			var m := moss_n.get_noise_2d(float(x), float(y))
			if m > 0.24 and (x < 48 or x > sz - 48):
				base = base.lerp(Color(0.16, 0.28, 0.10), clampf((m - 0.24) * 2.5, 0.0, 0.75))
			if gy < 3 or gy > plank_h - 3:
				base = base.darkened(0.55)
			img.set_pixel(x, y, base)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_plank_normal(sz: int) -> ImageTexture:
	var n := _make_noise(1212, 0.10, 4)
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	var plank_h := sz / 6
	for y in range(sz):
		var gy := y % plank_h
		for x in range(sz):
			var v := 0.65 + n.get_noise_2d(float(x) * 0.4, float(y) * 2.2) * 0.22
			if gy < 3 or gy > plank_h - 3:
				v = 0.18
			img.set_pixel(x, y, Color(v, v, v))
	img.bump_map_to_normal_map(3.0)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_broadleaf_tex(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var angles := [-0.90, -0.56, -0.22, 0.05, 0.30, 0.62, 0.94]
	var lengths := [0.58, 0.72, 0.84, 0.90, 0.82, 0.70, 0.56]
	for f_idx in range(angles.size()):
		var ang: float = angles[f_idx]
		var flen: float = lengths[f_idx] * float(sz)
		var dir := Vector2(sin(ang), -cos(ang))
		var perp := Vector2(cos(ang), sin(ang))
		var origin := Vector2(float(sz) * 0.5, float(sz) - 2.0)
		var steps := int(flen)
		for s_i in range(steps):
			var t := float(s_i) / maxf(1.0, flen)
			var pos := origin + dir * float(s_i)
			var px := int(pos.x)
			var py := int(pos.y)
			if px >= 0 and px < sz and py >= 0 and py < sz:
				img.set_pixel(px, py, Color(0.14, 0.28, 0.10, 1.0))
			if s_i % 6 == 0 and t > 0.14:
				var pw := (1.0 - t * 0.62) * (0.65 + 0.35 * sin(t * PI)) * 8.0
				var col := Color(0.11 + t * 0.09, 0.28 + t * 0.20, 0.09 + t * 0.05, 1.0)
				for side_i in range(2):
					var side: float = -1.0 if side_i == 0 else 1.0
					for k in range(1, int(pw) + 1):
						var lp: Vector2 = pos + perp * (side * float(k)) - dir * (float(k) * 0.25)
						for dy in range(-1, 2):
							var lpx := int(lp.x)
							var lpy := int(lp.y) + dy
							if lpx >= 0 and lpx < sz and lpy >= 0 and lpy < sz:
								img.set_pixel(lpx, lpy, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _make_heliconia_tex(sz: int) -> ImageTexture:
	var img := _make_grass_tuft_tex(sz).get_image()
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
