class_name View
extends Node3D
## Показывает состояние Game: бойцов, оружие в руках, эффекты и камеру.

var game: Game
var cam := Camera3D.new()
var rig := Node3D.new() # оружие в руках
var flash_s: Sprite3D
var rig_hover := false
var rig_work: Node3D # руки с зарядом, пока боец его ставит
var work_k := 0.0
var rig_gun: Node3D
var left: Node3D # левая рука
var land := 0.0
var was_on := true
var fov_base := 62.0
var soft: GradientTexture2D
var bodies := {}
var fx: Array = []
var holes: Array = []
var nade_n: Array = []
var smoke_n: Array = []
var drop_n := {}
var charge: Node3D
var watched: Fighter = null # за кем наблюдаем после смерти
var spec := 0
var kick := 0.0
var flash := 0.0
var sway := 0.0
var bob := 0.0
var swap := 0.0
var last_yaw := 0.0
var shake := 0.0
var cam_y := 1.62
var aim := 0.0 # насколько оружие поднято к глазам
var orbit := 0.0
var port: Port
## Высота линии прицеливания над рукояткой
const SIGHT := {"chizh": .07, "filin": .084, "osa": .092, "bobr": .092, "vyp": .145, "kryazh": .12}
var quality := 2 # 0 низкое, 1 среднее, 2 высокое

func setup(g: Game) -> void:
	game = g
	soft = GradientTexture2D.new()
	soft.width = 64
	soft.height = 64
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(.5, .5)
	soft.fill_to = Vector2(.5, 0)
	var gr := Gradient.new()
	gr.set_color(0, Color.WHITE)
	gr.set_color(1, Color(1, 1, 1, 0))
	gr.add_point(.5, Color(1, 1, 1, .7))
	soft.gradient = gr
	set_map()
	g.map_changed.connect(set_map)
	cam.near = .05 # ближе нельзя: на телефонах буфер глубины грубый, стены начинают мерцать
	cam.far = 500.0
	add_child(cam)
	# маленькое оружие у самой камеры выглядит так же и не проходит сквозь стены
	rig.scale = Vector3.ONE * .35
	cam.add_child(rig)
	cam.make_current()
	charge = Models.charge()
	charge.visible = false
	add_child(charge)
	g.shot.connect(_on_shot)
	g.impact.connect(_on_impact)
	g.blood.connect(_on_blood)
	g.boom.connect(_on_boom)
	g.round_started.connect(_on_round)
	g.equipped.connect(func(e: Fighter):
		if e == game.me: rebuild_rig())
	g.killed.connect(func(_b, v: Fighter, _k, _h):
		if v == game.me: rebuild_rig())

func set_map() -> void:
	if port: port.queue_free()
	port = Port.new(game.grid)
	add_child(port)
	for n in bodies.values(): n.queue_free()
	bodies.clear()
	for n in holes: n.queue_free()
	holes.clear()
	for f in fx: f.n.queue_free()
	fx.clear()
	_things()
	set_quality(quality)

## Качество графики: тени, сглаживание и разрешение трёхмерной картинки
func set_quality(q: int) -> void:
	quality = q
	if port: port.sun.shadow_enabled = q > 0
	var v := get_viewport()
	if not v: return
	v.msaa_3d = Viewport.MSAA_2X if q == 2 else Viewport.MSAA_DISABLED
	v.scaling_3d_scale = [.8, .9, 1.0][q]
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][q], true)

func sprite(c: Color, size: float) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = soft
	s.pixel_size = 1.0 / 64
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.modulate = c
	s.scale = Vector3.ONE * size
	return s

func _add(n: Node3D, life: float, f: Callable) -> void:
	add_child(n)
	fx.append({n = n, life = life, age = 0.0, f = f})

## Создаёт тела бойцов заново: в начале раунда и когда в настройках сменили их вид
func dress() -> void:
	for n in bodies.values(): n.queue_free()
	bodies.clear()
	for e in game.ents:
		var b := Models.fighter(game.side(e), e.i)
		add_child(b)
		bodies[e] = b
	if game.me: rebuild_rig()

func _on_round() -> void:
	dress()
	for h in holes: h.queue_free()
	holes.clear()
	cam_y = game.me.eye()
	watched = null
	rebuild_rig()

func rebuild_rig() -> void:
	for c in rig.get_children():
		rig.remove_child(c)
		c.queue_free()
	var me := game.me
	if not me.alive: return
	var g := Models.gun(me.gun_id())
	rig.add_child(g)
	var u := Models.uniform(game.side(me))
	# [кулак, направление к локтю]. Правая рука сзади рукояти, левая снизу под цевьём
	var arms := Models.fp_arm(game.side(me), me.i, 0) != null
	var hover := arms and Models.style == 1 # у кубических бойцов оружие парит перед руками
	var hands := [[Vector3(.018, -.075, .03), Vector3(.10, -.42, .9)]]
	if me.cur == 0: hands.append([g.get_meta("fore", Vector3(0, -.01, -.36)) + Vector3(-.012, -.03, 0), Vector3(-.16, -.75, .62)])
	elif me.cur == 1: hands.append([Vector3(-.03, -.095, .02), Vector3(-.26, -.45, .85)])
	if hover:
		hands = [[Vector3(.115, -.15, .10), Vector3(.02, -.25, .95)]]
		if me.cur < 2: hands.append([Vector3(-.115, -.15, -.04), Vector3(-.02, -.25, .95)])
	rig_hover = hover
	if me.cur == 2: # лезвие видно из-за кисти
		g.position = Vector3(-.01, .05, -.05)
		g.rotation = Vector3(.5, .3, 0)
	rig_gun = g
	left = null
	for h in hands:
		var n := Node3D.new()
		rig.add_child(n)
		if arms:
			var arm := Models.fp_arm(game.side(me), me.i, 0 if h == hands[0] else 1)
			n.add_child(arm)
			Models.pose_fp(arm, h[0], h[0] + h[1])
		else:
			Models.part(n, Models.ball(), Models.mat("25333a", .9), h[0], Vector3(.075, .085, .1))
			for f in 4: Models.part(n, Models.cyl(), Models.mat("1d292f", .9), h[0] + Vector3(-.026 + f * .017, .012, -.045), Vector3(.018, .05, .018), Vector3(.9, 0, 0))
			Models.limb(n, u, h[0] + Vector3(0, 0, .03), h[0] + h[1] * .5, .066)
		if h != hands[0]: left = n
	flash_s = sprite(Color(1.0, .85, .5), .3)
	flash_s.position = g.get_meta("muzzle") - Vector3(0, 0, .06)
	flash_s.visible = false
	rig.add_child(flash_s)
	_work_rig()
	for m in rig.find_children("*", "GeometryInstance3D", true, false): m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	swap = 1.0

## Заряд в двух руках. Живёт отдельно от оружия: то уходит вниз, а эти руки поднимаются
func _work_rig() -> void:
	if not rig_work:
		rig_work = Node3D.new()
		rig_work.scale = Vector3.ONE * .35
		cam.add_child(rig_work)
	for c in rig_work.get_children():
		rig_work.remove_child(c)
		c.queue_free()
	var me := game.me
	var b := Models.charge()
	b.position = Vector3(0, -.01, 0)
	b.rotation = Vector3(.5, 0, 0)
	rig_work.add_child(b)
	rig_work.set_meta("bomb", b)
	for i in 2:
		var s := 1.0 - i * 2.0
		var at := Vector3(s * (.29 if Models.style == 1 else .2), -.04, .04)
		var to := at + Vector3(s * .2, -.45, .8)
		var arm := Models.fp_arm(game.side(me), me.i, i)
		if arm:
			rig_work.add_child(arm)
			Models.pose_fp(arm, at, to)
		else: Models.limb(rig_work, Models.uniform(game.side(me)), at, to, .07)
	rig_work.visible = false
	for m in rig_work.find_children("*", "GeometryInstance3D", true, false): m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _on_shot(e: Fighter, k: String, ends: Array) -> void:
	var melee: bool = Data.WP[k].has("melee")
	if e == game.me:
		kick = 1.0
		if not melee: flash = .045
	if melee: return
	var d := Game.dir_of(e.yaw + e.py, e.pitch + e.px)
	var a := Vector3(e.pos.x, e.eye(), e.pos.z) + d * .9 + Vector3(cos(e.yaw), 0, -sin(e.yaw)) * .13 - Vector3(0, .13, 0)
	for p in ends: _tracer(a, p)
	if e != game.me:
		var s := sprite(Color(1.0, .85, .5), .5)
		s.position = a
		_add(s, .05, func(_n, _t): pass)

func _tracer(a: Vector3, b: Vector3) -> void:
	var l := a.distance_to(b)
	if l < 3.0: return
	var d := (b - a) / l
	var n := minf(5.0, l * .4)
	var m: StandardMaterial3D = StandardMaterial3D.new() if not Models._mats.has("tracer") else Models._mats["tracer"]
	m.albedo_color = Color(1, .91, .69, .75)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	Models._mats["tracer"] = m
	var o := MeshInstance3D.new()
	o.mesh = Models.box()
	o.material_override = m
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	o.transform = Transform3D(Basis(Quaternion(Vector3.FORWARD, d) if d.z < .999 else Basis.IDENTITY) * Basis.from_scale(Vector3(.018, .018, n)), a + d * n / 2)
	_add(o, l / 190.0, func(q, t): q.position = a + d * (n / 2 + (l - n) * t))

func _on_impact(p: Vector3, n: Vector3) -> void:
	var h := Models.part(self, Models.cyl(), Models.mat("2a2420"), p + n * .004, Vector3(.08, .008, .08), Vector3(0 if n.z == 0 else PI / 2, 0, 0 if n.x == 0 else PI / 2))
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holes.append(h)
	if holes.size() > 90: holes.pop_front().queue_free()
	var s := sprite(Color("efe6d6b0"), .25)
	s.position = p + n * .1
	_add(s, .35, func(q, t):
		q.scale = Vector3.ONE * (.2 + t * .5)
		q.modulate.a = .7 * (1 - t))

func _on_blood(p: Vector3) -> void:
	var s := sprite(Color("b3291a"), .2)
	s.position = p
	_add(s, .25, func(q, t):
		q.scale = Vector3.ONE * (.15 + t * .45)
		q.modulate.a = .85 * (1 - t))

func _on_boom(p: Vector3, r: float) -> void:
	var s := sprite(Color("ffd08a"), r)
	s.position = p + Vector3(0, .6, 0)
	_add(s, .22, func(q, t):
		q.scale = Vector3.ONE * r * (.6 + t)
		q.modulate.a = 1 - t)
	for i in 9:
		var a := randf() * TAU
		var d := Vector3(cos(a), .6, sin(a)) * randf() * r * .5
		var c := sprite(Color("5b4d43") if i % 2 else Color("c9bba6"), 1.5)
		var o := p + Vector3(0, .6, 0)
		c.position = o
		_add(c, randf_range(.9, 1.4), func(q, t):
			q.position = o + d * sqrt(t)
			q.scale = Vector3.ONE * (1.2 + t * r * .4)
			q.modulate.a = .8 * (1 - t))
	shake = maxf(shake, .5 / (1 + cam.position.distance_to(p) * .12))

func update(dt: float) -> void:
	for i in range(fx.size() - 1, -1, -1):
		var f: Dictionary = fx[i]
		f.age += dt
		if f.age >= f.life:
			f.n.queue_free()
			fx.remove_at(i)
		else: f.f.call(f.n, f.age / f.life)
	_things()
	for e in game.ents: _body(e, dt)
	_camera(dt)

func _things() -> void:
	if not charge: return
	while nade_n.size() > game.nades.size(): nade_n.pop_back().n.queue_free()
	for i in game.nades.size():
		var n: Dictionary = game.nades[i]
		if i >= nade_n.size(): nade_n.append({k = "", n = Node3D.new()})
		if nade_n[i].k != n.k:
			nade_n[i].n.queue_free()
			nade_n[i] = {k = n.k, n = Models.gun(n.k)}
			add_child(nade_n[i].n)
		nade_n[i].n.position = n.p
		nade_n[i].n.rotation.x = n.spin
	while smoke_n.size() > game.smokes.size(): smoke_n.pop_back().queue_free()
	for i in game.smokes.size():
		if i >= smoke_n.size():
			var g := Node3D.new()
			for j in 20:
				var p := sprite(Color("dfe3de") if j % 3 else Color("c6ceca"), .3)
				var r := sqrt(j / 20.0) * 2.5
				p.position = Vector3(cos(j * 2.4) * r, -.7 + (j * 7 % 10) * .21, sin(j * 2.4) * r)
				g.add_child(p)
			add_child(g)
			smoke_n.append(g)
		var s: Dictionary = game.smokes[i]
		smoke_n[i].position = s.p
		for p in smoke_n[i].get_children():
			p.scale = Vector3.ONE * (.3 + minf(1.0, (15.0 - s.t) / .8) * 3.4)
			p.modulate.a = .9 * clampf(s.t / 2.0, 0, 1)
	var ids := game.drops.map(func(d): return d.id)
	for w in drop_n.keys():
		if not ids.has(w):
			drop_n[w].queue_free()
			drop_n.erase(w)
	for w in game.drops:
		if not drop_n.has(w.id):
			var g := Models.gun(w.w.k)
			g.position = w.p
			g.rotation = Vector3(0, w.yaw, PI / 2)
			add_child(g)
			drop_n[w.id] = g
	var b: Dictionary = game.bomb
	charge.visible = b.st in ["drop", "planted", "done"]
	charge.position = b.p
	charge.get_meta("lamp").visible = b.st != "planted" or b.flash > 0.0

func _body(e: Fighter, dt: float) -> void:
	var b: Node3D = bodies.get(e)
	if not b: return
	b.get_meta("hand").visible = true
	b.visible = e != game.me and not e.absent and (e.alive or game.now - e.died < 14.0) and (e != watched or not e.alive)
	if not b.visible: return
	var up: Node3D = b.get_meta("up")
	var legs: Array = b.get_meta("legs")
	b.position = e.pos
	b.rotation = Vector3(0, e.yaw, 0)
	if not e.alive:
		_fall(e, b, up, legs)
		Models.sync(b)
		return
	if b.get_meta("gun") != e.gun_id():
		b.set_meta("gun", e.gun_id())
		b.set_meta("draw", 1.0)
		var h: Node3D = b.get_meta("hand")
		for c in h.get_children(): c.queue_free()
		var w := Models.gun(e.gun_id())
		h.add_child(w)
		b.set_meta("model", w)
	# заряд: за поясом у того, кто его несёт, и в руках, пока он его ставит
	var has: bool = game.bomb.st == "held" and game.bomb.who == e
	if has and not b.has_meta("bomb"):
		var n := Models.charge()
		up.add_child(n)
		b.set_meta("bomb", n)
	if b.has_meta("bomb"): b.get_meta("bomb").visible = has
	# скорость в системе бойца: вперёд и вбок. Сглаживание не зависит от частоты кадров
	var k := 1.0 - exp(-12.0 * dt)
	var vel: Vector2 = b.get_meta("vel", Vector2.ZERO)
	vel = vel.lerp(Vector2(e.vel.x * cos(e.yaw) - e.vel.z * sin(e.yaw), -e.vel.x * sin(e.yaw) - e.vel.z * cos(e.yaw)), k)
	b.set_meta("vel", vel)
	var v := vel.length()
	var lat := vel.x
	var fwd := vel.y
	var run := clampf(v / 5.2, 0, 1)
	var sit: float = lerpf(b.get_meta("sit", 0.0), 1.0 if e.cr else 0.0, k)
	b.set_meta("sit", sit)
	var air: float = lerpf(b.get_meta("air", 0.0), 0.0 if e.on else 1.0, k)
	b.set_meta("air", air)
	var draw: float = b.get_meta("draw", 0.0) * exp(-7 * dt)
	b.set_meta("draw", draw)
	# поворот на месте: боец переступает
	var spin: float = lerpf(b.get_meta("spin", 0.0), clampf(absf(wrapf(e.yaw - b.get_meta("yaw", e.yaw), -PI, PI)) / maxf(dt, .001) * .4, 0, 1), k)
	b.set_meta("spin", spin)
	b.set_meta("yaw", e.yaw)
	# шаг: стопа стоит на земле долю duty цикла и за это время проходит под телом 2 * step
	var step := lerpf(lerpf(.14, .43, run), .2, sit)
	var duty := lerpf(lerpf(.62, .37, run), .6, sit)
	var ph: float = fposmod(b.get_meta("ph") + (v * duty / (2.0 * step) + spin * 1.5 * (1.0 - minf(1.0, v))) * dt, 1.0)
	b.set_meta("ph", ph)
	var go := smoothstep(.15, 1.1, v)
	var lift := maxf(go, spin * .6)
	var way := vel / v if v > .05 else Vector2.ZERO
	# бёдра довёрнуты туда, куда боец бежит
	var turn: float = atan2(lat, fwd) if v > .2 else 0.0
	if absf(turn) > PI * .55: turn -= signf(turn) * PI
	turn = lerpf(b.get_meta("turn", 0.0), clampf(turn, -1.0, 1.0) * .75 * go, k)
	b.set_meta("turn", turn)
	var hip := lerpf(lerpf(.86, .83, run), .41, sit) - cos(TAU * 2.0 * (ph - duty / 2.0)) * .028 * run * (1.0 - sit)
	for i in 2:
		var side := i * 2.0 - 1.0
		var u := fposmod(ph + i * .5, 1.0)
		var s := 0.0 # сдвиг стопы вдоль движения
		var y := 0.0
		var tilt := 0.0
		if u < duty:
			var w := u / duty
			s = step * (1.0 - 2.0 * w)
			tilt = lerpf(-.22, 0.0, minf(1.0, w * 4.0)) + smoothstep(.6, 1.0, w) * .65
		else:
			var w := (u - duty) / (1.0 - duty)
			s = step * (2.0 * smoothstep(0.0, 1.0, w) - 1.0)
			y = sin(PI * pow(w, .8)) * lerpf(lerpf(.07, .3, run), .1, sit)
			tilt = lerpf(lerpf(.65, 1.0, smoothstep(0.0, .3, w)), -.22, smoothstep(.3, 1.0, w))
		# стоя: одна нога чуть впереди. В приседе на месте: стойка на колене
		var still := Vector3(side * .115, .085, lerpf([-.09, .1][i], [-.24, .3][i], sit))
		var rest := sit * float(i) * 1.1
		var side_on := Vector3(side * lerpf(.1, .13, sit), 0, 0).rotated(Vector3.UP, -turn)
		var moving := side_on + Vector3(way.x * s, .085 + y + sin(maxf(0.0, tilt)) * .11, -way.y * s)
		var at := still.lerp(moving, lift)
		at = at.lerp(Vector3(side * .12, [.42, .24][i], [-.16, .2][i]), air)
		Models.pose_leg(legs[i], Vector3(side * .095, hip, 0).rotated(Vector3.UP, -turn), at, turn + side * .12 * (1.0 - lift), lerpf(lerpf(rest, tilt * clampf(fwd + .6, -.6, 1.0), lift), [.3, .8][i], air))
	var breath := sin(game.now * 1.9 + e.idx) * .006
	up.position.y = hip + breath
	var fire := exp(-(game.now - e.last_s) * 13.0) if game.now >= e.last_s else 0.0
	var roll := sin(TAU * (ph - duty / 2.0)) * run
	up.rotation = Vector3(e.pitch * .55 - clampf(fwd / 5.2, -1, 1) * .13 - sit * .12 + fire * .05, roll * .09, -clampf(lat / 5.2, -1, 1) * .1)
	b.get_meta("head").rotation = Vector3(e.pitch * .4 + clampf(fwd / 5.2, -1, 1) * .12 + sit * .12, -roll * .09, 0)
	# руки держат оружие, при перезарядке левая меняет магазин
	var hand: Node3D = b.get_meta("hand")
	var long := e.cur == 0
	var work := e.use > 0.0
	hand.position = Vector3(.08, .42 - draw * .25 + breath, (-.3 if long else -.42) + fire * .05)
	hand.rotation = Vector3(-draw * .9, 0, 0)
	if e.scoped: hand.position += Vector3(-.05, .1, 0)
	if e.cur == 2: hand.rotation.x = fire * -1.1
	if work:
		hand.position = Vector3(.12, .12, -.4)
		hand.rotation = Vector3(-.7, 0, .3)
	var right := hand.position + Vector3(0, -.07, .02)
	var left: Vector3 = hand.position + (b.get_meta("model").get_meta("fore", Vector3(0, -.01, -.3)) + Vector3(-.01, -.02, 0) if long else Vector3(-.04, -.08, .01))
	if e.cur > 1: left = Vector3(-.2, .12, -.2)
	var hover: bool = b.get_meta("float", false) and not work
	if hover: # оружие парит между руками и чуть впереди них
		right = hand.position + Vector3(.13, -.12, .15)
		left = hand.position + (Vector3(-.15, -.12, .06) if e.cur < 2 else Vector3(-.36, -.35, .2))
	b.get_meta("model").visible = not work
	if has:
		var n: Node3D = b.get_meta("bomb")
		n.position = Vector3(0, .0, -.46) if work else Vector3(0, .12, .19 if b.get_meta("float", false) else .13)
		n.rotation = Vector3(.45, 0, 0) if work else Vector3(PI / 2, 0, 0)
	if work: # обе руки держат заряд или тянутся к нему
		right = Vector3(.19, -.02 + sin(game.now * 8.0) * .015, -.42)
		left = Vector3(-.19, -.02 - sin(game.now * 8.0) * .015, -.42)
	b.get_meta("model").position = Vector3(0, .03 + sin(game.now * 2.4 + e.idx) * .012, -.05) if hover else Vector3.ZERO
	var r := 0.0
	if e.rl > 0.0:
		r = clampf(1.0 - (e.rl - game.now) / Data.WP[e.gun_id()].rl, 0, 1)
		left = left.lerp(_mag_path(r, hand.position + Vector3(0, -.16, -.15)), _bell(r))
		hand.rotation += Vector3(.22, 0, .35) * _bell(r)
	var m: Node3D = b.get_meta("model")
	m.get_meta("mag").visible = r < .2 or r > .55
	var arms: Array = b.get_meta("arms")
	var sh: float = b.get_meta("sh", .21)
	Models.pose_arm(arms[0], Vector3(sh, .48, 0), right)
	Models.pose_arm(arms[1], Vector3(-sh, .48, 0), left)
	Models.sync(b)

static func _bell(r: float) -> float:
	return smoothstep(0.0, .15, r) * (1.0 - smoothstep(.82, 1.0, r))

## Путь левой руки: к магазину, вниз к поясу и обратно
static func _mag_path(r: float, at: Vector3) -> Vector3:
	return at.lerp(Vector3(-.16, .05, -.05), smoothstep(.18, .36, r) * (1.0 - smoothstep(.42, .6, r)))

## Падение: колени подгибаются, тело валится в свою для каждого сторону
func _fall(e: Fighter, b: Node3D, up: Node3D, legs: Array) -> void:
	var t := clampf((game.now - e.died) * 1.7, 0, 1)
	var drop := smoothstep(0.0, .45, t)
	var fall := pow(smoothstep(.2, 1.0, t), 1.6)
	var back := e.idx % 3 != 0
	b.position.y = game.grid.height(e.pos.x, e.pos.z, e.pos.y) + fall * .13
	b.rotation.x = fall * PI / 2 * (1.0 if back else -1.0)
	b.rotation.z = fall * (.35 if e.idx % 2 else -.35)
	var knee := drop * (1.0 - fall * .75)
	var hip := .86 - knee * .34
	for i in 2:
		var side := i * 2.0 - 1.0
		# сначала стопы стоят и колени сгибаются, потом ноги расслабленно вытягиваются
		var at := Vector3(side * .115, .085, [-.06, .1][i]).lerp(Vector3(side * (.2 + i * .06), .08 + i * .17, -.04 + i * .12), fall)
		Models.pose_leg(legs[i], Vector3(side * .095, hip, 0), at, side * .3 * fall, knee * .5 + fall * .5)
	b.set_meta("turn", 0.0)
	up.position.y = hip
	up.rotation = Vector3(sin(t * PI) * -.35, fall * .3, 0)
	b.get_meta("head").rotation = Vector3(0, fall * .6, fall * .25)
	b.get_meta("hand").visible = game.is_dm() and t < .3
	var arms: Array = b.get_meta("arms")
	for i in 2:
		var s := 1.0 - i * 2.0
		Models.pose_arm(arms[i], Vector3(b.get_meta("sh", .21) * s, .48, 0), Vector3(.1 * s, .35, -.35).lerp(Vector3(.55 * s, .62 - i * .4, .05), fall))

func _camera(dt: float) -> void:
	var me := game.me
	shake *= exp(-5 * dt)
	var fov := fov_base
	if me.alive:
		var ey := me.eye()
		cam_y = ey if absf(cam_y - ey) > 1.0 else lerpf(cam_y, ey, minf(1.0, dt * (18.0 if me.on else 60.0)))
		cam.position = Vector3(me.pos.x, cam_y, me.pos.z)
		cam.rotation = Vector3(clampf(me.pitch + me.px, -1.55, 1.55) + randf_range(-.05, .05) * shake, me.yaw + me.py + randf_range(-.05, .05) * shake, 0)
		aim = lerpf(aim, 1.0 if me.scoped else 0.0, 1.0 - exp(-16.0 * dt))
		fov = Data.WP[me.gun_id()].zoom if me.optic() else fov_base * (1.0 - .24 * aim)
		watched = null
	else:
		var a := game.ents.filter(func(e): return e.alive and e.sq == game.me.sq)
		watched = null if a.is_empty() else a[posmod(spec, a.size())]
		if watched:
			cam.position = Vector3(watched.pos.x, watched.eye(), watched.pos.z)
			cam.rotation = Vector3(watched.pitch + watched.px, watched.yaw + watched.py, 0)
		else: cam.position.y = lerpf(cam.position.y, 6.0, dt)
	cam.fov = fov
	rig.visible = me.alive and not me.optic()
	if rig_work: rig_work.visible = false
	if not rig.visible: return
	var w: Dictionary = Data.WP[me.gun_id()]
	var melee: bool = w.has("melee")
	var v := me.speed()
	bob += v * dt * 1.9
	kick *= exp(-14 * dt)
	swap *= exp(-9 * dt)
	flash -= dt
	sway = lerpf(sway, clampf(wrapf(me.yaw - last_yaw, -PI, PI) * 1.6, -.06, .06), minf(1.0, dt * 10))
	last_yaw = me.yaw
	if me.on and not was_on: land = 1.0
	was_on = me.on
	land *= exp(-9 * dt)
	var r := clampf(1.0 - (me.rl - game.now) / w.rl, 0, 1) if me.rl > 0.0 else 0.0
	var bell := _bell(r)
	var b := minf(1.0, v / 5.0)
	var idle := Vector3(sin(game.now * .9) * .0025, sin(game.now * 1.7) * .003, 0)
	# удар ножом: замах и дуга
	var cut := clampf((game.now - me.last_s) * 3.2, 0, 1) if melee else 1.0
	var arc := sin(cut * PI)
	rig.position = (Vector3(.15 + sway + sin(bob) * .011 * b, -.145 - absf(cos(bob)) * .012 * b - swap * .28 - land * .035 - bell * .02, -.47 + kick * (0.0 if melee else .06)) + idle + Vector3(-.16, .05, -.16) * arc) * .35
	rig.rotation = Vector3(kick * (0.0 if melee else .08) + bell * .32 - swap * .9 - arc * .7, sway * 1.6 + .03 + arc * .7, bell * .42 - sway * 1.2 - sin(bob) * .02 * b)
	if aim > .01 and SIGHT.has(Data.look(me.gun_id())): # прицел встаёт ровно по центру экрана
		rig.position = rig.position.lerp(Vector3(sway * .2 + sin(bob) * .002 * b, -rig_gun.get_meta("sight", SIGHT[Data.look(me.gun_id())]) - absf(cos(bob)) * .002 * b, -.36 + kick * .03) * .35, aim)
		rig.rotation = rig.rotation.lerp(Vector3(kick * .012, 0, -sway * .4), aim)
	# ставим или снимаем заряд: оружие опущено
	work_k = lerpf(work_k, 1.0 if me.use > 0.0 else 0.0, 1.0 - exp(-11.0 * dt))
	rig.position.y -= work_k * .16
	rig.rotation.x -= work_k * .8
	if rig_work and work_k > .02:
		rig_work.visible = true
		rig_work.get_meta("bomb").visible = me.use_mode != "defuse"
		rig_work.position = Vector3(sin(game.now * 9.0) * .0015, -.075 - (1.0 - work_k) * .16, -.22)
	# после последнего толчка передёргиваем в конце перезарядки
	if r > .8: rig.position.z += sin(smoothstep(.8, .95, r) * PI) * .02
	if rig_gun:
		if rig_hover and me.cur != 2: rig_gun.position.y = sin(game.now * 2.4) * .006 * (1.0 - aim)
		var mg: Node3D = rig_gun.get_meta("mag")
		var away := smoothstep(.15, .36, r) * (1.0 - smoothstep(.5, .68, r))
		mg.position = Vector3(-.04, -.34, .06) * away
		mg.rotation.x = away * .5
		if left: left.position = (Vector3(0, -.09, .2) if me.cur == 0 else Vector3(0, -.05, .02)) * bell + Vector3(-.04, -.3, .06) * away
	flash_s.visible = flash > 0.0

## Облёт карты за главным меню
func menu_camera(dt: float) -> void:
	orbit += dt * .05
	rig.visible = false
	cam.fov = 46.0
	var k := Vector3(Grid.W / 44.0, 1, Grid.D / 36.0)
	cam.position = Vector3(54 + sin(orbit) * 10, 15, 58 + cos(orbit) * 6) * k
	cam.look_at(Vector3(50 + sin(orbit) * 5, 2, 22) * k)

## Осмотр карты из редактора
func preview_camera(yaw: float, pitch: float, dist: float, at: Vector3) -> void:
	rig.visible = false
	charge.visible = false
	cam.fov = 50.0
	cam.position = at + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.look_at(at)
