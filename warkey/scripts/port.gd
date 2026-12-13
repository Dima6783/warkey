class_name Port
extends Node3D
## Строит видимую карту: соляной порт, море, горы соли, краны, небо и свет.

class Geo:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var u := PackedVector2Array()
	var c := PackedColorArray()
	var ix := PackedInt32Array()
	var lit := 0.0 ## больше нуля: свет комнаты записан прямо в цвет, лампы не нужны

	## Грань коробки lo..hi. shade: яркость четырёх углов, tile: растянуть текстуру на всю грань
	func face(d: Vector3, lo: Vector3, hi: Vector3, col: Color, shade := [1, 1, 1, 1], tile := 0.0) -> void:
		var q: Array
		if d.x > 0: q = [Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), hi]
		elif d.x < 0: q = [lo, Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, hi.y, lo.z)]
		elif d.z > 0: q = [Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), hi, Vector3(lo.x, hi.y, hi.z)]
		elif d.z < 0: q = [Vector3(hi.x, lo.y, lo.z), lo, Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z)]
		elif d.y > 0: q = [Vector3(lo.x, hi.y, hi.z), hi, Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z)]
		else: q = [lo, Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)]
		var b := v.size()
		if lit > 0.0:
			var k := lit * (1.0 if d.y > 0 else (.86 if d.y < 0 else (.92 if d.x != 0 else .8)))
			col = Color(col.r * k, col.g * k, col.b * k)
		for i in 4:
			var p: Vector3 = q[i]
			v.append(p)
			n.append(d)
			if tile > 0.0: u.append([Vector2(0, tile), Vector2(1, tile), Vector2(1, 0), Vector2(0, 0)][i])
			elif d.y != 0: u.append(Vector2(p.x, p.z) / 8.0)
			else: u.append(Vector2(p.z if d.x != 0 else p.x, -p.y) / 4.0)
			var s: float = shade[i]
			c.append(Color(col.r * s, col.g * s, col.b * s))
		for i in [0, 2, 1, 0, 3, 2]: ix.append(b + i)

	func box(p: Vector3, s: Vector3, col: Color) -> void:
		for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]: face(d, p - s / 2, p + s / 2, col)

	## Мебель занимает клетку почти целиком: укрытие выглядит так же, как работает
	func table(a: Vector3, turn: bool, v: float) -> void:
		var wood := Color("a8713f") if v < .5 else Color("c08a52")
		var put := func(x: float, y: float, z: float, w: float, h: float, d: float, col: Color): box(a + (Vector3(z, y, x) if turn else Vector3(x, y, z)), Vector3(d, h, w) if turn else Vector3(w, h, d), col)
		if v < .34: # диван
			var cloth := Color("2f7f86") if v < .17 else Color("b9563c")
			put.call(0.0, .22, .05, 1.9, .34, 1.75, cloth.darkened(.15))
			put.call(0.0, .56, -.74, 1.9, .5, .36, cloth)
			for s in [-1, 1]:
				put.call(s * .84, .42, .05, .22, .34, 1.75, cloth)
				put.call(s * .37, .44, .2, .7, .13, 1.3, cloth.lightened(.12))
			return
		put.call(0.0, .77, 0.0, 1.84, .06, 1.84, wood)
		put.call(0.0, .38, 0.0, 1.5, .72, 1.5, wood.darkened(.3))
		for x in [-.84, .84]:
			for z in [-.84, .84]: put.call(x, .37, z, .1, .74, .1, wood.darkened(.12))
		if v < .67: # стол с бумагами и ящиком
			put.call(.45, .81, .2, .42, .02, .56, Color("f3ecde"))
			put.call(-.5, .87, -.35, .5, .14, .36, Color("3a5a60"))
		else: # обеденный: тарелки и кружка
			for s in [-1, 1]: put.call(s * .5, .815, 0.0, .34, .03, .34, Color("f3ecde"))
			put.call(0.0, .87, .45, .12, .14, .12, Color("e0603f"))

	func shelf(a: Vector3, turn: bool, v: float) -> void:
		var wood := Color("8a5a34") if v < .5 else Color("d8cdb8")
		var put := func(x: float, y: float, z: float, w: float, h: float, d: float, col: Color): box(a + (Vector3(z, y, x) if turn else Vector3(x, y, z)), Vector3(d, h, w) if turn else Vector3(w, h, d), col)
		put.call(0.0, 1.0, 0.0, 1.92, 1.92, 1.84, wood)
		put.call(0.0, 1.97, 0.0, 1.98, .06, 1.96, wood.darkened(.25))
		put.call(0.0, .05, 0.0, 1.96, .1, 1.94, wood.darkened(.35))
		for s in [-1, 1]: # дверцы с двух сторон
			for q in [-1, 1]:
				put.call(q * .47, 1.02, s * .93, .86, 1.72, .05, wood.lightened(.1))
				put.call(q * .1, 1.05, s * .97, .05, .24, .05, Color("23454d"))

	func build(tex: Texture2D) -> MeshInstance3D:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_TEX_UV] = u
		a[Mesh.ARRAY_COLOR] = c
		a[Mesh.ARRAY_INDEX] = ix
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var mt := StandardMaterial3D.new()
		mt.vertex_color_use_as_albedo = true
		mt.vertex_color_is_srgb = true
		mt.roughness = .95
		if lit > 0.0: mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mt.albedo_texture = tex
		mt.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.surface_set_material(0, mt)
		var o := MeshInstance3D.new()
		o.mesh = m
		return o

static var _tex := {} # текстуры считаются один раз

static func tex(key: String, n: int, f: Callable) -> ImageTexture:
	if _tex.has(key): return _tex[key]
	var im := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n: im.set_pixel(x, y, f.call(x, y))
	im.generate_mipmaps()
	_tex[key] = ImageTexture.create_from_image(im)
	return _tex[key]

## Освещение: небо сверху, горизонт, низ, рассеянный свет и сила, солнце, сила и направление, дымка
const LIGHT := [
	["2f8fb4", "f0e4cc", "cfe3e2", "c4d8dc", .5, "ffe6bd", .8, Vector3(-40, -70, -36), "cfe0dc"],
	["4a5f94", "f7a877", "d99a84", "b7b3d0", .5, "ffb07a", .85, Vector3(-60, -42, -30), "e3b49c"],
	["8fa3ab", "cdd5d4", "b8c4c4", "cfd8da", .72, "eef2f0", .35, Vector3(-20, -80, -25), "c3cdcc"],
	["0d1c38", "2c4564", "203650", "7f9cc9", .55, "a9c4f2", .42, Vector3(-35, -65, 30), "22364f"],
]
var sun := DirectionalLight3D.new()

func _init(g: Grid) -> void:
	_sky(LIGHT[g.map.theme])
	_map(g)
	_around()

func _sky(a: Array) -> void:
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(a[0])
	sm.sky_horizon_color = Color(a[1])
	sm.sky_curve = .12
	sm.ground_horizon_color = Color(a[2])
	sm.ground_bottom_color = Color("b9a88e")
	var sky := Sky.new()
	sky.sky_material = sm
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(a[3])
	e.ambient_light_energy = a[4]
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_white = 3.5
	# без этого при масштабе 1.0 движок складывает свет с тенями иначе, и картинка белеет
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.001
	e.fog_enabled = true
	e.fog_light_color = Color(a[8])
	e.fog_density = .0016
	e.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = e
	add_child(we)
	sun.basis = Basis.looking_at(a[7])
	sun.light_color = Color(a[5])
	sun.light_energy = a[6]
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 75.0
	sun.shadow_bias = .06
	sun.shadow_normal_bias = 1.5
	add_child(sun)

func _map(g: Grid) -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = .035
	noise.fractal_octaves = 4
	var t_wall := tex("wall", 256, func(x: int, y: int) -> Color:
		# шум сшивается по краям
		var a := noise.get_noise_2d(x, y)
		var b := noise.get_noise_2d(x - 256, y)
		var v := .93 + lerpf(a, b, smoothstep(192, 256, x)) * .13 + randf() * .02
		return Color(v, v * .985, v * .96))
	var t_floor := tex("floor", 256, func(x: int, y: int) -> Color:
		var row := y >> 5
		var xx := (x + (row % 2) * 32) % 256
		if xx % 64 < 2 or y % 32 < 2: return Color(.7, .66, .6)
		var v := .84 + Grid.hash2(xx >> 6, row) * .1 + noise.get_noise_2d(x * 2, y * 2) * .07
		return Color(v, v * .97, v * .91))
	var t_wood := tex("wood", 128, func(x: int, y: int) -> Color:
		var rim := x < 12 or x > 115 or y < 12 or y > 115
		var base := Color("a8763f") if rim or absi(x - y) < 9 else Color("c99a62")
		if not rim and y % 26 < 2: base = Color("5b3b1d")
		if not rim and (x < 14 or x > 113 or y < 14 or y > 113): base = Color("5b3b1d")
		return base.darkened(clampf(.06 + noise.get_noise_2d(x * .6, y * 5) * .22, 0, 1)))
	var wall := Geo.new()
	var flo := Geo.new()
	var crt := Geo.new()
	var dec := Geo.new()
	var glow := Geo.new()
	var room := [Geo.new(), Geo.new(), Geo.new()] # стены, пол и мебель внутри домов
	for x in room: x.lit = [1.0, .93, .88, .62][g.map.theme]
	glow.lit = 1.0
	var white := Color("f3ecde")
	var dark := Color("23454d")
	var coral := Color("e0603f")
	var teal := Color("2b8c93")
	for r in Grid.D:
		for c in Grid.W:
			var k := Grid.id(c, r)
			var h := g.h[k]
			var lo := Vector3(c * 2, 0, r * 2)
			var hi := lo + Vector3(2, 0, 2)
			var indoor := g.lid[k] < Grid.NO
			if not indoor and (h == 0.0 or g.crate.has(k)):
				var ao := func(a: int, b: int) -> float:
					var n := 0.0
					for o in [[0, 0], [-1, 0], [0, -1], [-1, -1]]:
						var q := g.at(a + o[0], b + o[1]) if g.over(a + o[0], b + o[1]) == Grid.NO else 4.0
						n += 1.0 if q > 3 else (.6 if q > 0 else 0.0)
					return 1.0 - n * .11
				flo.face(Vector3.UP, lo, hi, Color("dcd2c0"), [ao.call(c, r + 1), ao.call(c + 1, r + 1), ao.call(c + 1, r), ao.call(c, r)])
				if h > 0.0 and _cargo(c, r, roundi(h / 1.1)): continue
				for i in roundi(h / 1.1):
					var a := lo + Vector3(.04, i * 1.1, .04)
					var b := Vector3(hi.x - .04, i * 1.1 + 1.08, hi.z - .04)
					for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.UP]:
						crt.face(d, a, b, Color.WHITE, [.65, .65, 1, 1] if i == 0 and d != Vector3.UP else [1, 1, 1, 1], 1.0)
				continue
			var z := Grid.hash2(c >> 2, (r >> 2) + 9)
			var col: Color
			if c > 26 and r < 24: col = Color("f0a68c") if z < .5 else Color("f7e3cf")
			elif c < 15 and r < 24: col = Color("8cc7c6") if z < .5 else Color("eef0e6")
			else: col = Color("f2cf8c") if z < .35 else (Color("f7efe0") if z < .7 else Color("e9b9a2"))
			if indoor:
				h = g.roof[k]
				_house(g, c, r, wall, room, dec, glow, col)
			else: wall.face(Vector3.UP, lo, Vector3(hi.x, h, hi.z), white)
			for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
				var nc := c + int(d.x)
				var nr := r + int(d.z)
				var out := nc < 0 or nr < 0 or nc >= Grid.W or nr >= Grid.D
				var nh := -2.0 if out else (0.0 if g.crate.has(Grid.id(nc, nr)) else g.at(nc, nr))
				var lid := g.over(nc, nr)
				if lid < Grid.NO:
					nh = g.roof[Grid.id(nc, nr)]
					if not indoor: _side(g, wall, room[0], c, r, d, 0.0, h, col)
				if nh >= h: continue
				if indoor or lid < Grid.NO: pass
				elif nh <= 0.0:
					wall.face(d, Vector3(lo.x, nh, lo.z), Vector3(hi.x, 1, hi.z), dark.lerp(col, .45), [.62, .62, 1, 1])
					wall.face(d, Vector3(lo.x, 1, lo.z), Vector3(hi.x, h, hi.z), col)
				else: wall.face(d, Vector3(lo.x, nh, lo.z), Vector3(hi.x, h, hi.z), col)
				var m: Vector3 = lo + Vector3(1, 0, 1) + d * 1.02
				var side := Vector3(absf(d.z), 0, absf(d.x))
				var deep := Vector3(absf(d.x), 0, absf(d.z))
				var put := func(off: float, y: float, w: float, th: float, tall: float, cc: Color, away := 0.0): dec.box(m + side * off + Vector3(0, y, 0) + d * away, side * w + deep * th + Vector3(0, tall, 0), cc)
				put.call(0.0, h + .08, 2.2, .36, .28, white)
				if nh != 0.0 or h < 3.0 or indoor: continue
				var v := Grid.hash2(c * 3 + d.x, r * 5 + d.z)
				var sh := coral if fmod(v * 100.0, 1.0) < .5 else teal
				var turn := Basis.looking_at(-d)
				if props.size():
					if v < .22: _prop("window", Transform3D(turn.scaled_local(Vector3.ONE * 1.4), m + Vector3(0, 2.45, 0)))
					elif v < .38: put.call(.6, h / 2, .14, .2, h, Color("b9c4c0"))
					elif v < .44: _prop("lamp", Transform3D(turn, m + Vector3(0, 3.3, 0)))
				elif v < .2: # окно
					put.call(0.0, 3.2, 1.0, .1, 1.3, dark)
					put.call(-.72, 3.2, .44, .16, 1.4, sh)
					put.call(.72, 3.2, .44, .16, 1.4, sh)
					put.call(0.0, 2.48, 1.3, .26, .1, white)
				elif v < .36: put.call(.6, h / 2, .14, .2, h, Color("b9c4c0")) # труба
				elif v < .42: # фонарь
					put.call(0.0, 3.6, .2, .3, .36, Color("ffe6a0"))
					put.call(0.0, 3.84, .36, .46, .08, dark)
	_mark(g, dec, 1, "A", Color("d9482a"))
	_mark(g, dec, 2, "B", Color("137a84"))
	for x in [[wall, t_wall], [flo, t_floor], [crt, t_wood], [dec, null], [room[0], t_wall], [room[1], t_floor], [room[2], null]]:
		if x[0].v.size(): add_child(x[0].build(x[1]))
	if glow.v.size():
		var lamp := glow.build(null)
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lamp)
	_yard()
	_place()

## Модели предметов из models/props.glb. Если файла нет, карта строится из простых коробок
var props := Models.kit("props")
var _put := {}

func _prop(k: String, t: Transform3D, col := Color.WHITE) -> void:
	if not _put.has(k): _put[k] = []
	_put[k].append([t, col])

# ---------- дома, в которые можно войти ----------
const INSIDE := Color("ddd0b8")
const PANEL := Color("9c8467")

func _house(g: Grid, c: int, r: int, wall: Geo, room: Array, dec: Geo, glow: Geo, col: Color) -> void:
	var k := Grid.id(c, r)
	var t := g.map.cells[k]
	var lo := Vector3(c * 2, 0, r * 2)
	var mid := lo + Vector3(1, 0, 1)
	var l := g.lid[k]
	var top := g.roof[k]
	var v := Grid.hash2(c * 7 + 1, r * 3 + 8)
	room[1].face(Vector3.UP, lo, lo + Vector3(2, 0, 2), Color("c49a6c"))
	wall.face(Vector3.UP, lo, lo + Vector3(2, top, 2), Color("f3ecde"))
	room[0].face(Vector3.DOWN, Vector3(lo.x, l, lo.z), lo + Vector3(2, top, 2), Color("efe6d6"))
	var side_x := g.at(c - 1, r) > 4.0 or g.at(c + 1, r) > 4.0 # стена слева или справа: мебель встаёт вдоль неё
	if t == 8: room[0].face(Vector3.UP, lo, lo + Vector3(2, 1.1, 2), Color("f3ecde"))
	elif t == 9: room[2].table(mid, side_x, v)
	elif t == 10: room[2].shelf(mid, side_x, v)
	elif t == 6 and (c + r * 2) % 5 == 0: # светильник
		dec.box(mid + Vector3(0, l - .05, 0), Vector3(.8, .1, .34), Color("23454d"))
		glow.box(mid + Vector3(0, l - .12, 0), Vector3(.7, .05, .26), Color("fff0c4"))
	for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var nc := c + int(d.x)
		var nr := r + int(d.z)
		var next := g.over(nc, nr)
		var out := next == Grid.NO and g.at(nc, nr) < 4.0 # соседняя клетка: улица
		# перемычка и подоконник
		_side(g, wall, room[0], c, r, d, l, top, col)
		if t == 8: _side(g, wall, room[0], c, r, d, 0.0, 1.1, col)
		if not out or t < 7 or t > 8: continue
		var m: Vector3 = mid + d * 1.0
		var s := Vector3(absf(d.z), 0, absf(d.x))
		var deep := Vector3(absf(d.x), 0, absf(d.z))
		var trim := Color("e0603f") if v < .5 else Color("2b8c93")
		for q in [-1, 1]:
			if t == 7: dec.box(m + s * q * .94 + Vector3(0, 1.2, 0), s * .14 + deep * .2 + Vector3(0, 2.4, 0), trim)
			else: dec.box(m + s * q * 1.2 + d * .04 + Vector3(0, 1.75, 0), s * .42 + deep * .08 + Vector3(0, 1.4, 0), trim)
		if t == 7:
			dec.box(m + Vector3(0, 2.46, 0), s * 2.1 + deep * .24 + Vector3(0, .14, 0), Color("f3ecde"))
			for i in 4: dec.box(m + s * (i * .55 - .825) + d * .45 + Vector3(0, 2.85, 0), s * .55 + deep * .9 + Vector3(0, .07, 0), Color("f3ecde") if i % 2 else trim)
		else: dec.box(m + Vector3(0, 1.08, 0), s * 2.1 + deep * .3 + Vector3(0, .08, 0), Color("f3ecde"))

## Боковая грань от y0 до y1 без тех частей, которые закрывает сосед
func _side(g: Grid, wall: Geo, inner: Geo, c: int, r: int, d: Vector3, y0: float, y1: float, col: Color) -> void:
	var nc := c + int(d.x)
	var nr := r + int(d.z)
	var lid := g.over(nc, nr)
	var h := 0.0 if g.crate.has(Grid.id(nc, nr)) or g.map.cells[Grid.id(nc, nr)] in [9, 10] else g.at(nc, nr)
	var parts := [[maxf(y0, h), minf(y1, lid), lid < Grid.NO]]
	if lid < Grid.NO: parts.append([maxf(y0, g.roof[Grid.id(nc, nr)]), y1, false])
	for p in parts:
		var a: float = p[0]
		if p[1] - a < .01: continue
		var cuts := [a, 1.0, p[1]] if a < .99 and p[1] > 1.01 else [a, p[1]]
		for i in cuts.size() - 1:
			var low: bool = cuts[i + 1] <= 1.01
			var tone := (PANEL if low else INSIDE) if p[2] else (Color("23454d").lerp(col, .45) if low else col)
			(inner if p[2] else wall).face(d, Vector3(c * 2, cuts[i], r * 2), Vector3(c * 2 + 2, cuts[i + 1], r * 2 + 2), tone, [.62, .62, 1, 1] if low and not p[2] else ([.8, .8, 1, 1] if cuts[i] < .01 else [1, 1, 1, 1]))

## Груз на клетке высотой в n ящиков. Занимает её целиком: укрытие выглядит так же, как работает
func _cargo(c: int, r: int, n: int) -> bool:
	if props.is_empty(): return false
	var at := Vector3(c * 2 + 1, 0, r * 2 + 1)
	var v := Grid.hash2(c * 7 + 3, r * 11 + 5)
	var turn := Basis(Vector3.UP, PI / 2 * floorf(v * 97.0))
	var y := 0
	while y < n:
		if n - y >= 2 and v < .5:
			_prop("box", Transform3D(turn.scaled_local(Vector3(1.97, 2.17, 1.97)), at + Vector3(0, y * 1.1, 0)), [Color("3fa3aa"), Color("e2704f"), Color("e8b552")][int(v * 600.0) % 3])
			y += 2
			continue
		if v > .78: _prop("chest", Transform3D(turn.scaled_local(Vector3(1.96, 1.08, 1.96)), at + Vector3(0, y * 1.1, 0)))
		else:
			for q in 4: _prop("crate", Transform3D(Basis(Vector3.UP, PI / 2 * ((q * 3 + c + r) % 4)).scaled_local(Vector3(.98, 1.08, .98)), at + Vector3(q % 2 - .5, y * 1.1, (q >> 1) - .5)))
		y += 1
	return true

## Склад контейнеров и бочки вокруг карты: туда не попасть
func _yard() -> void:
	if props.is_empty(): return
	var w := Grid.W * 2.0
	var d := Grid.D * 2.0
	for side in 4:
		var long := w if side < 2 else d
		for i in int(long / 7.0):
			var v := Grid.hash2(i * 5 + side, side * 13 + 2)
			var along := i * 7.0 + 4.0
			var off := 7.0 + v * 3.0
			var at: Vector3 = [Vector3(along, -.2, -off), Vector3(along, -.2, d + off), Vector3(-off, -.2, along), Vector3(w + off, -.2, along)][side]
			var b := Basis(Vector3.UP, 0.0 if side < 2 else PI / 2)
			if v < .2:
				for q in 5: _prop("barrel", Transform3D(Basis.from_scale(Vector3.ONE * 1.1), at + Vector3(q % 3 * .95, 0, (q / 3) * .95)))
				continue
			for q in 1 + int(v * 3.4): _prop("container" if (i + q + side) % 2 else "container2", Transform3D(b.scaled_local(Vector3(6.1, 2.6, 2.5)), at + Vector3(0, q * 2.6, 0) + b.x * (Grid.hash2(i, q + side) - .5) * .6))

## Одинаковые предметы рисуются за один вызов
func _place() -> void:
	for k in _put:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = props[k].body
		mm.instance_count = _put[k].size()
		for i in _put[k].size():
			mm.set_instance_transform(i, _put[k][i][0])
			mm.set_instance_color(i, _put[k][i][1])
		var o := MultiMeshInstance3D.new()
		o.multimesh = mm
		o.material_override = Models._skin("")
		# тень нужна только от укрытий: остальное далеко или висит на стене
		if not k in ["crate", "box", "chest"]: o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(o)

func _mark(g: Grid, geo: Geo, n: int, letter: String, col: Color) -> void:
	if g.sites[n - 1].is_empty(): return
	var mid := Vector3.ZERO
	for k in g.sites[n - 1]: mid += g.center(k)
	for k in g.site.size():
		if g.site[k] != n: continue
		var v := Grid.vec(k)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q: Vector2i = v + d
			if q.x >= 0 and q.y >= 0 and q.x < Grid.W and q.y < Grid.D and g.site[Grid.id(q.x, q.y)] == n: continue
			var c := g.center(k) + Vector3(d.x, .012, d.y) * Vector3(.85, 1, .85)
			var e := Vector3(.15 if d.x else .7, 0, .15 if d.y else .7)
			geo.face(Vector3.UP, c - e, c + e, col)
	var l := Label3D.new()
	l.text = letter
	l.font_size = 400
	l.outline_size = 0
	l.pixel_size = .012
	l.modulate = col
	l.shaded = true
	l.rotation.x = -PI / 2
	l.position = mid / g.sites[n - 1].size() + Vector3(0, .022, 0)
	add_child(l)

func _around() -> void:
	var b := Models.box()
	# окружение отодвигается вместе с краями карты
	var mid := Vector2(Grid.W, Grid.D)
	var far := Vector2(maxf(1, Grid.W / 44.0), maxf(1, Grid.D / 36.0))
	var put := func(x: float, z: float) -> Vector2: return mid + (Vector2(x, z) - Vector2(44, 36)) * far
	Models.part(self, b, Models.mat("2f93a0", .3), Vector3(mid.x, -2.5, mid.y), Vector3(900, 1, 900))
	Models.part(self, b, Models.mat("d8cfbd", .95), Vector3(mid.x, -1.2, mid.y), Vector3(mid.x * 2 + 32, 2, mid.y * 2 + 32))
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.25
	cone.height = 1.0
	cone.radial_segments = 10
	cone.rings = 1
	for a in [[-22,10,17],[-30,44,22],[112,20,20],[118,52,15],[30,-30,18],[66,-34,24],[20,104,20],[70,108,17]]:
		var c: Vector2 = put.call(a[0], a[1])
		Models.part(self, cone, Models.mat("fbf8f1", .95), Vector3(c.x, a[2] / 2.0 - 3, c.y), Vector3(a[2], a[2], a[2]))
	for a in [[48, -14, .4], [100, -6, 2.0], [-12, 78, 4.0]]:
		var g := Node3D.new()
		var red := Models.mat("e0603f")
		for x in [-3, 3]:
			for z in [-3, 3]: Models.part(g, b, red, Vector3(x, 11, z), Vector3(.7, 22, .7))
		Models.part(g, b, Models.mat("f6f2e9"), Vector3(0, 22, 0), Vector3(8, 2, 8))
		Models.part(g, b, red, Vector3(0, 25, -9), Vector3(1.2, 1.4, 32))
		Models.part(g, b, Models.mat("23454d"), Vector3(0, 24.5, 3), Vector3(2.5, 3, 3))
		Models.part(g, b, Models.mat("23454d"), Vector3(0, 18, -22), Vector3(.15, 14, .15))
		var c: Vector2 = put.call(a[0], a[1])
		g.position = Vector3(c.x, -1, c.y)
		g.rotation.y = a[2]
		add_child(g)
