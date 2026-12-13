class_name Models
## Оружие и бойцы, собранные из простых форм.

static var _box := BoxMesh.new()
static var _cyl: CylinderMesh
static var _ball: SphereMesh
static var _mats := {}

static func box() -> Mesh: return _box

static func cyl() -> Mesh:
	if not _cyl:
		_cyl = CylinderMesh.new()
		_cyl.radial_segments = 12
		_cyl.rings = 1
		_cyl.height = 1.0
	return _cyl

static func ball() -> Mesh:
	if not _ball:
		_ball = SphereMesh.new()
		_ball.radial_segments = 16
		_ball.rings = 8
	return _ball

static func mat(c: String, rough := .7, metal := 0.0) -> StandardMaterial3D:
	var k := "%s %s %s" % [c, rough, metal]
	if not _mats.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(c)
		m.roughness = rough
		m.metallic = metal
		_mats[k] = m
	return _mats[k]

static func part(g: Node3D, mesh: Mesh, m: Material, p: Vector3, s: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var o := MeshInstance3D.new()
	o.mesh = mesh
	o.material_override = m
	o.transform = Transform3D(Basis.from_euler(rot) * Basis.from_scale(s), p)
	g.add_child(o)
	return o

static var _solid := {}

## Собирает детали в одну модель с цветом в вершинах: телефон рисует её за один раз
static func solid(key: String, build: Callable) -> MeshInstance3D:
	if not _solid.has(key):
		var tmp := Node3D.new()
		build.call(tmp)
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var c := PackedColorArray()
		var ix := PackedInt32Array()
		for o in tmp.get_children():
			var a: Array = o.mesh.surface_get_arrays(0)
			var turn: Basis = o.transform.basis.inverse().transposed()
			var from := v.size()
			for i in a[Mesh.ARRAY_VERTEX].size():
				v.append(o.transform * a[Mesh.ARRAY_VERTEX][i])
				n.append((turn * a[Mesh.ARRAY_NORMAL][i]).normalized())
				c.append(o.material_override.albedo_color)
			for i in a[Mesh.ARRAY_INDEX]: ix.append(from + i)
		tmp.free()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_INDEX] = ix
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		if not _mats.has("solid"):
			var t := StandardMaterial3D.new()
			t.vertex_color_use_as_albedo = true
			t.vertex_color_is_srgb = true
			t.roughness = .72
			_mats["solid"] = t
		m.surface_set_material(0, _mats["solid"])
		_solid[key] = m
	var o := MeshInstance3D.new()
	o.mesh = _solid[key]
	return o

## Цилиндр между двумя точками
static func limb(g: Node3D, m: Material, a: Vector3, b: Vector3, w: float) -> void:
	var o := part(g, cyl(), m, Vector3.ZERO, Vector3.ONE)
	var d := b - a
	o.transform = Transform3D(Basis(Quaternion(Vector3.UP, d.normalized())) * Basis.from_scale(Vector3(w, d.length(), w)), (a + b) * .5)

static var _tips := {} # где кончается ствол
static var _kits := {}

## Набор моделей из models/<file>.glb: имя -> {часть: Mesh или точка}. Нет файла: пустой набор
static func kit(file: String) -> Dictionary:
	if not _kits.has(file):
		var set := {}
		if not _scenes.has(file) and ResourceLoader.exists("res://models/%s.glb" % file): _scenes[file] = load("res://models/%s.glb" % file)
		if _scenes.has(file):
			var all: Node = _scenes[file].instantiate()
			for o in all.find_children("*", "Node3D", true, false):
				var n := str(o.name).rsplit("_", true, 1)
				if n.size() < 2: continue
				if not set.has(n[0]): set[n[0]] = {}
				set[n[0]][n[1]] = o.mesh if o is MeshInstance3D else o.position
			all.free()
		_kits[file] = set
	return _kits[file]

static func _show(m: Mesh) -> MeshInstance3D:
	var o := MeshInstance3D.new()
	o.mesh = m
	o.material_override = _skin("")
	return o

## Оружие. Модель берётся из models/guns.glb, а если её там нет, собирается из фигур в _gun.
## Метки: mag съёмный магазин, muzzle дуло, fore место левой руки, sight высота прицела
static func gun(k: String) -> Node3D:
	k = Data.look(k)
	var g := Node3D.new()
	var set: Dictionary = kit("guns").get(k, {})
	if set.has("body"):
		g.add_child(_show(set.body))
		var m := Node3D.new()
		if set.has("mag"): m.add_child(_show(set.mag))
		elif k in ["chizh", "filin"]: m.add_child(solid("mag " + k, func(t: Node3D): _gun(t, k, true)))
		g.add_child(m)
		g.set_meta("mag", m)
		g.set_meta("muzzle", set.tip)
		g.set_meta("sight", set.sight.y + .012)
		if set.has("fore"): g.set_meta("fore", set.fore)
		return g
	g.add_child(solid("gun " + k, func(t: Node3D): _tips[k] = _gun(t, k, false)))
	var mag := Node3D.new()
	if k in ["chizh", "filin", "osa", "vyp", "kryazh", "tsaplya"]: mag.add_child(solid("mag " + k, func(t: Node3D): _gun(t, k, true)))
	g.add_child(mag)
	g.set_meta("mag", mag)
	g.set_meta("muzzle", Vector3(0, .03, _tips[k]))
	return g

## Рука для вида от первого лица: i = 0 правая, 1 левая. null, если для этого вида бойцов её нет
static func fp_arm(side: int, n: int, i: int) -> Node3D:
	if style >= LOOKS.size(): return null
	var set: Array = LOOKS[style][side]
	var look: Array = set[n % set.size()]
	var key := "%s%d" % [look[1] if look[1] else look[0], i]
	return _show(kit("arms")[key].body) if kit("arms").has(key) else null

## Ставит руку: кисть в точке palm, локоть в сторону elbow
static func pose_fp(o: Node3D, palm: Vector3, elbow: Vector3) -> void:
	_bone(o, palm + (elbow - palm).normalized() * ARM, palm, Vector3.RIGHT)

## Детали оружия: магазин отдельно, остальное отдельно. Возвращает конец ствола
static func _gun(to: Node3D, k: String, only_mag: bool) -> float:
	var g := Node3D.new()
	var mag := Node3D.new()
	var tint: String = {"kryazh": "b5552f", "vyp": "2b8c93", "osa": "e5b04a", "tsaplya": "6d8a5b", "bobr": "8c5a30", "filin": "c9c5ba", "chizh": "3f4c50"}.get(k, "555555")
	var M := mat("2b3438", .42, .3)
	var P := mat("4c5a5d", .6, .1)
	var A := mat(tint, .65)
	var b := func(m: Material, x: float, y: float, z: float, sx: float, sy: float, sz: float, rx := 0.0): part(g, box(), m, Vector3(x, y, z), Vector3(sx, sy, sz), Vector3(rx, 0, 0))
	var c := func(m: Material, y: float, z: float, r: float, l: float): part(g, cyl(), m, Vector3(0, y, z), Vector3(r, l, r), Vector3(PI / 2, 0, 0))
	var tip := 0.0
	var mg := func(m: Material, x: float, y: float, z: float, sx: float, sy: float, sz: float, rx := 0.0): part(mag, box(), m, Vector3(x, y, z), Vector3(sx, sy, sz), Vector3(rx, 0, 0))
	match k:
		"chizh", "filin":
			var f := 1.2 if k == "filin" else 1.0
			b.call(M, 0, .03, -.1 * f, .035 * f, .04 * f, .23 * f)
			b.call(A, 0, 0, -.08 * f, .032 * f, .03, .18 * f)
			b.call(A, 0, -.06, .005, .032, .12, .05, .25)
			b.call(P, 0, -.03, -.06, .01, .035, .05)
			c.call(M, .03, -.22 * f, .018, .04)
			b.call(P, 0, .056 * f, 0, .012, .012, .015)
			b.call(P, 0, .056 * f, -.2 * f, .008, .012, .012)
			mg.call(P, 0, -.115, .018, .028, .03, .046, .25)
			tip = -.26 * f
		"nozh":
			b.call(A, 0, 0, .02, .026, .032, .12)
			b.call(P, 0, 0, -.045, .06, .02, .015)
			b.call(mat("e8edec", .25, .4), 0, .004, -.15, .008, .034, .2)
			tip = -.2
		"he", "smoke":
			var he := k == "he"
			part(g, ball() if he else cyl(), mat("4f6b43" if he else "8fa5aa"), Vector3(0, 0, -.03), Vector3(.075, .095 if he else .13, .075))
			b.call(M, 0, .065, -.03, .03, .03, .03)
			b.call(P, .025, .045, -.03, .008, .07, .02)
		_:
			var L: float = {"osa": .24, "bobr": .5, "vyp": .4, "kryazh": .42, "tsaplya": .66}[k]
			b.call(M, 0, .02, -.12, .05, .075, .34)
			b.call(P, 0, .066, -.12, .026, .016, .32)
			b.call(A, 0, .015, -.29 - L * .22, .052, .058, L * .5)
			c.call(M, .03, -.3 - L * .5, .02, L)
			c.call(P, .03, -.3 - L, .034, .07)
			b.call(A, 0, -.07, .02, .036, .12, .05, .35)
			b.call(P, 0, -.035, -.06, .012, .03, .07)
			if k == "osa":
				mg.call(M, 0, -.11, -.14, .032, .2, .045)
				b.call(P, 0, .01, .14, .02, .02, .2)
				b.call(P, 0, -.02, .24, .03, .1, .02)
			else:
				b.call(A, 0, -.01, .16, .04, .07, .24)
				b.call(M, 0, -.02, .285, .044, .12, .025)
			if k == "vyp":
				mg.call(P, 0, -.1, -.17, .032, .15, .06, .12)
				mg.call(P, 0, -.17, -.185, .031, .06, .058, .2)
				b.call(M, 0, .1, -.1, .034, .05, .08)
				b.call(mat("e0603f"), 0, .112, -.1, .02, .02, .084)
				b.call(M, 0, .08, -.5, .01, .05, .01)
			if k == "kryazh":
				mg.call(M, 0, -.1, -.17, .032, .15, .06, .28)
				mg.call(M, 0, -.17, -.21, .031, .06, .058, .5)
				b.call(M, 0, .09, -.06, .024, .02, .03)
				b.call(M, 0, .08, -.5, .01, .05, .01)
			if k == "bobr":
				c.call(P, -.012, -.28 - L * .4, .026, L * .8)
				b.call(A, 0, -.012, -.46, .06, .05, .14)
			if k == "tsaplya":
				mg.call(M, 0, -.06, -.15, .034, .07, .08)
				c.call(M, .115, -.12, .045, .3)
				c.call(P, .115, -.28, .062, .07)
				c.call(P, .115, .03, .055, .05)
				b.call(P, 0, .085, -.04, .02, .03, .02)
				b.call(P, 0, .085, -.2, .02, .03, .02)
			tip = -.34 - L
	for o in (mag if only_mag else g).get_children(): o.reparent(to, false)
	g.free()
	mag.free()
	return tip

static func uniform(side: int) -> StandardMaterial3D:
	return mat("a8543a" if side else "2f6f7d", .9)

const THIGH := .42
const SHIN := .42
const ARM := .31

## Боец: части ног и рук, торс, голова и кисть с оружием лежат в метаданных.
## Части ног и рук начинаются в верхнем суставе и смотрят вниз, суставы круглые, поэтому щелей нет.
static func body(side: int) -> Node3D:
	var g := Node3D.new()
	var def := side == 0
	var U := uniform(side)
	var V := mat("e9ebe2" if def else "4a3a35", .85)
	var K := mat("d9a37c", .8)
	var B := mat("25333a", .9)
	var F := mat("154651" if def else "d9a441", .8)
	var id := str(side)
	var legs := []
	for i in 2:
		var thigh := solid("thigh" + id, func(t: Node3D):
			part(t, ball(), U, Vector3.ZERO, Vector3(.19, .19, .2))
			part(t, cone(), U, Vector3(0, -THIGH / 2, 0), Vector3(.18, THIGH, .19))
			part(t, box(), B, Vector3(0, -.14, 0), Vector3(.175, .03, .185)))
		var shin := solid("shin" + id, func(t: Node3D):
			part(t, ball(), U, Vector3.ZERO, Vector3(.15, .15, .155))
			part(t, cone(), U, Vector3(0, -SHIN / 2, .004), Vector3(.148, SHIN, .155))
			part(t, ball(), V, Vector3(0, 0, -.045), Vector3(.13, .15, .1))
			part(t, cyl(), B, Vector3(0, -SHIN + .06, 0), Vector3(.13, .13, .14)))
		var foot := solid("foot" + id, func(t: Node3D):
			part(t, ball(), B, Vector3.ZERO, Vector3(.12, .12, .13))
			part(t, box(), B, Vector3(0, -.035, -.045), Vector3(.115, .07, .22))
			part(t, ball(), B, Vector3(0, -.03, -.15), Vector3(.115, .08, .1))
			part(t, box(), V, Vector3(0, -.07, -.055), Vector3(.12, .02, .26)))
		for o in [thigh, shin, foot]: g.add_child(o)
		legs.append([thigh, shin, foot])
	var up := Node3D.new()
	up.position.y = .86
	g.add_child(up)
	up.add_child(solid("torso" + id, func(t: Node3D):
		part(t, ball(), U, Vector3(0, .01, 0), Vector3(.36, .25, .26))
		part(t, cyl(), U, Vector3(0, .3, 0), Vector3(.36, .46, .25))
		part(t, ball(), U, Vector3(0, .5, 0), Vector3(.4, .16, .25))
		part(t, box(), V, Vector3(0, .33, 0), Vector3(.38, .36, .29))
		part(t, box(), B, Vector3(0, .06, 0), Vector3(.37, .06, .26))
		for x in [-.11, 0.0, .11]: part(t, box(), B, Vector3(x, .22, -.155), Vector3(.09, .13, .05))
		part(t, box(), F, Vector3(0, .36, .19), Vector3(.28, .34, .12))
		part(t, cyl(), K, Vector3(0, .6, 0), Vector3(.11, .14, .11))))
	var hd := Node3D.new()
	hd.position.y = .76
	up.add_child(hd)
	hd.add_child(solid("head" + id, func(t: Node3D):
		part(t, ball(), K, Vector3.ZERO, Vector3(.23, .28, .25))
		if def:
			part(t, ball(), V, Vector3(0, .055, .015), Vector3(.29, .25, .31))
			part(t, box(), mat("123038", .25), Vector3(0, .01, -.11), Vector3(.2, .06, .05))
			part(t, box(), F, Vector3(0, .07, 0), Vector3(.295, .03, .32))
		else:
			part(t, ball(), F, Vector3(0, .07, .015), Vector3(.27, .2, .29))
			part(t, box(), B, Vector3(0, -.06, -.085), Vector3(.18, .1, .1))
			part(t, box(), F, Vector3(0, .04, -.15), Vector3(.2, .02, .12))))
	# правая и левая рука: плечо, предплечье, кисть. Локоть считает pose_arm
	var arms := []
	for i in 2:
		var top := solid("arm" + id, func(t: Node3D):
			part(t, ball(), U, Vector3.ZERO, Vector3(.15, .15, .15))
			part(t, cone(), U, Vector3(0, -ARM / 2, 0), Vector3(.135, ARM, .135)))
		var low := solid("fore" + id, func(t: Node3D):
			part(t, ball(), U, Vector3.ZERO, Vector3(.112, .112, .112))
			part(t, cone(), U, Vector3(0, -ARM / 2, 0), Vector3(.11, ARM, .11)))
		var palm := solid("palm", func(t: Node3D): part(t, ball(), B, Vector3.ZERO, Vector3(.1, .1, .11)))
		for o in [top, low, palm]: up.add_child(o)
		arms.append([top, low, palm])
	g.set_meta("arms", arms)
	var hand := Node3D.new()
	hand.position = Vector3(.08, .42, -.3)
	up.add_child(hand)
	g.set_meta("legs", legs)
	g.set_meta("up", up)
	g.set_meta("head", hd)
	g.set_meta("hand", hand)
	g.set_meta("gun", "")
	g.set_meta("ph", 0.0)
	return g

## Внешний вид бойцов: 0 объёмные модели, 1 кубические, 2 простые из фигур
static var style := 0
const RIG := ["pelvis", "torso", "head", "arm0", "fore0", "hand0", "arm1", "fore1", "hand1", "thigh0", "shin0", "foot0", "thigh1", "shin1", "foot1"]
## Чем одеты команды: [атака, защита]. Вторая строка: облики для кубической модели
const LOOKS := [
	[[["swat", ""]], [["adventurer", ""], ["hooded", ""]]],
	[[["cube", "j"], ["cube", "h"]], [["cube", "k"], ["cube", "d"]]]]
static var _scenes := {}

## Боец для команды side (0 защита, 1 атака), n: номер в команде
static func fighter(side: int, n: int) -> Node3D:
	if style >= LOOKS.size(): return body(side)
	var set: Array = LOOKS[style][side]
	var look: Array = set[n % set.size()]
	# без файла модели (например, в чужой сборке) боец будет простым
	if not _scenes.has(look[0]) and not ResourceLoader.exists("res://models/%s.glb" % look[0]): return body(side)
	return skinned(look[0], look[1])

## Модель из models/*.glb со скелетом RIG. Суставы двигает та же анимация, что и у простого бойца
static func skinned(file: String, skin := "") -> Node3D:
	if not _scenes.has(file): _scenes[file] = load("res://models/%s.glb" % file)
	var g := Node3D.new()
	var model: Node3D = _scenes[file].instantiate()
	g.add_child(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var mesh: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
	mesh.material_override = _skin(skin)
	# бойца видно, даже если его исходная поза за краем экрана
	mesh.custom_aabb = AABB(Vector3(-1.2, -.3, -1.2), Vector3(2.4, 2.6, 2.4))
	var up := Node3D.new()
	up.position.y = .86
	g.add_child(up)
	var hd := Node3D.new()
	hd.position.y = .76
	up.add_child(hd)
	var legs := []
	var arms := []
	for i in 2:
		legs.append([Node3D.new(), Node3D.new(), Node3D.new()])
		arms.append([Node3D.new(), Node3D.new(), Node3D.new()])
		for o in legs[i]: g.add_child(o)
		for o in arms[i]: up.add_child(o)
	var hand := Node3D.new()
	hand.position = Vector3(.08, .42, -.3)
	up.add_child(hand)
	g.set_meta("legs", legs)
	g.set_meta("arms", arms)
	g.set_meta("up", up)
	g.set_meta("head", hd)
	g.set_meta("hand", hand)
	g.set_meta("gun", "")
	g.set_meta("ph", 0.0)
	g.set_meta("sh", .3 if file == "cube" else .18)
	g.set_meta("skel", sk)
	g.set_meta("bones", RIG.map(func(b): return sk.find_bone(b)))
	return g

static func _skin(skin: String) -> StandardMaterial3D:
	var k := "skin " + skin
	if not _mats.has(k):
		var m := StandardMaterial3D.new()
		m.roughness = .8
		if skin == "":
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
		else:
			var im: Image = load("res://models/skins/%s.png" % skin).get_image()
			if im.is_compressed(): im.decompress()
			im.generate_mipmaps()
			m.albedo_texture = ImageTexture.create_from_image(im)
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		_mats[k] = m
	return _mats[k]

## Переносит позу частей тела на скелет. Вызывать после того, как поза готова
static func sync(g: Node3D) -> void:
	if not g.has_meta("skel"): return
	var sk: Skeleton3D = g.get_meta("skel")
	var b: Array = g.get_meta("bones")
	var up: Node3D = g.get_meta("up")
	var turn: float = g.get_meta("turn", 0.0)
	# таз поворачивается с ногами и лишь немного наклоняется с торсом
	sk.set_bone_pose(b[0], Transform3D(Basis(Vector3.UP, -turn) * Basis.from_euler(up.rotation * .35), up.position))
	sk.set_bone_pose(b[1], up.transform)
	sk.set_bone_pose(b[2], up.transform * g.get_meta("head").transform)
	var arms: Array = g.get_meta("arms")
	var legs: Array = g.get_meta("legs")
	for i in 2:
		var a: Array = arms[i]
		sk.set_bone_pose(b[3 + i * 3], up.transform * a[0].transform)
		sk.set_bone_pose(b[4 + i * 3], up.transform * a[1].transform)
		sk.set_bone_pose(b[5 + i * 3], up.transform * Transform3D(a[1].basis, a[2].position))
		for j in 3: sk.set_bone_pose(b[9 + i * 3 + j], legs[i][j].transform)

static var _cone: CylinderMesh

## Чуть сужается книзу: для ног и рук
static func cone() -> Mesh:
	if not _cone:
		_cone = CylinderMesh.new()
		_cone.radial_segments = 12
		_cone.rings = 1
		_cone.height = 1.0
		_cone.bottom_radius = .39
	return _cone

## Ставит часть тела в сустав a, вторым концом к b. right: куда смотрит её правый бок
static func _bone(o: Node3D, a: Vector3, b: Vector3, right: Vector3) -> void:
	var y := (a - b).normalized()
	var z := right.cross(y)
	if z.length_squared() < 1e-4: z = Vector3.BACK
	z = z.normalized()
	o.transform = Transform3D(Basis(y.cross(z), y, z), a)

## Сустав между a и b при длинах la и lb, согнутый в сторону pole. Возвращает [сустав, конец]
static func _bend(a: Vector3, b: Vector3, la: float, lb: float, pole: Vector3) -> Array:
	var d := b - a
	var l := clampf(d.length(), .05, la + lb - .004)
	var dir := d.normalized()
	var out := pole - dir * pole.dot(dir)
	if out.length_squared() < 1e-4: out = Vector3.FORWARD
	var k := (la * la - lb * lb + l * l) / (2.0 * l)
	return [a + dir * k + out.normalized() * sqrt(maxf(0.0, la * la - k * k)), a + dir * l]

## Сгибает руку так, чтобы кисть оказалась в точке to
static func pose_arm(arm: Array, sh: Vector3, to: Vector3) -> void:
	var j := _bend(sh, to, ARM, ARM, Vector3(signf(sh.x) * .6, -1, .1))
	_bone(arm[0], sh, j[0], Vector3.RIGHT)
	_bone(arm[1], j[0], j[1], Vector3.RIGHT)
	arm[2].position = j[1]

## Ставит ногу: таз, щиколотка, поворот носка (turn) и наклон стопы (tilt > 0: пятка поднята)
static func pose_leg(leg: Array, hip: Vector3, to: Vector3, turn: float, tilt: float) -> void:
	var fwd := Vector3(sin(turn), 0, -cos(turn))
	var right := Vector3(cos(turn), 0, sin(turn))
	var j := _bend(hip, to, THIGH, SHIN, fwd + Vector3(signf(hip.x) * .12, 0, 0))
	_bone(leg[0], hip, j[0], right)
	_bone(leg[1], j[0], j[1], right)
	leg[2].transform = Transform3D(Basis(Vector3.UP, -turn) * Basis(Vector3.RIGHT, -tilt), j[1])

static func charge() -> Node3D:
	var g := Node3D.new()
	part(g, box(), mat("4a3a35"), Vector3(0, .09, 0), Vector3(.42, .18, .28))
	part(g, cyl(), mat("ef5b36"), Vector3(-.1, .2, 0), Vector3(.12, .1, .12))
	part(g, box(), mat("123038", .3), Vector3(.09, .19, 0), Vector3(.16, .03, .14))
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color("ff3a1c")
	lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	g.set_meta("lamp", part(g, ball(), lamp, Vector3(0, .27, 0), Vector3.ONE * .12))
	return g
