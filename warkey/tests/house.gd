extends SceneTree
## Дома: двери, окна, потолок, мебель. godot --headless --path . --script res://tests/house.gd
## С папкой после -- и без --headless делает ещё и снимки.

var bad := 0

func _init() -> void:
	_run.call_deferred()

func _ok(name: String, yes: bool) -> void:
	print("верно: " if yes else "ОШИБКА: ", name)
	if not yes: bad += 1

func _at(c: float, r: float, y := 0.0) -> Vector3:
	return Vector3(c * 2 + 1, y, r * 2 + 1)

func _run() -> void:
	var g = load("res://scripts/game.gd").new()
	for id in MapData.BUILTIN:
		g.set_map(MapData.by_id(id))
		var f: PackedFloat32Array = g.grid.field(g.grid.spawn[1][0])
		var lost := 0
		for k in f.size():
			if g.grid.h[k] == 0.0 and f[k] > 1e8: lost += 1
		_ok("%s: все комнаты доступны" % id, lost == 0 and g.grid.map.problems().is_empty())
	g.set_map(MapData.port())
	g.new_match(1, 1)
	var gr: Grid = g.grid
	var ray := func(a: Vector3, b: Vector3) -> Dictionary:
		var l := a.distance_to(b)
		return {free = gr.ray(a, (b - a) / l, l).t > l - .02, n = gr.ray(a, (b - a) / l, l).n}
	_ok("через дверь видно", ray.call(_at(6, 23, 1.6), _at(8, 23, 1.6)).free)
	_ok("через окно видно", ray.call(_at(6, 26, 1.6), _at(8, 26, 1.6)).free)
	_ok("под окном не видно", not ray.call(_at(6, 26, .8), _at(8, 26, .8)).free)
	_ok("над дверью стена", not ray.call(_at(6, 23, 2.7), _at(8, 23, 2.7)).free)
	_ok("потолок держит пулю", ray.call(_at(9, 23, 1.6), _at(9, 24, 8)).n == Vector3.DOWN)
	_ok("крыша держит пулю", ray.call(_at(9, 23, 12), _at(9, 24, 1)).n == Vector3.UP)
	_ok("стена сбоку", not ray.call(_at(6, 24, 1.6), _at(8, 24, 1.6)).free)
	var e: Fighter = g.me
	var go := func(a: Vector3, d: Vector2, n: int, jump: bool, cr: bool) -> Vector3:
		e.pos = a
		e.vel = Vector3.ZERO
		e.on = true
		for i in n:
			e.cr = cr
			g._move(e, d, 1.0 / 60, jump, false)
			if e.pos.y + (1.25 if e.cr else 1.78) > gr.min_lid(e.pos.x, e.pos.z, e.pos.y) + .001: return Vector3(0, -1, 0)
		return e.pos
	var p: Vector3 = go.call(_at(6, 23), Vector2(1, 0), 90, false, false)
	_ok("в дверь можно войти %s" % p, p.x > 16.5 and p.y == 0.0)
	p = go.call(_at(9, 23), Vector2.ZERO, 40, true, false)
	_ok("в комнате не прыгнуть сквозь потолок %s" % p, p.y >= 0.0 and p.y < 1.2)
	p = go.call(_at(6, 26), Vector2(1, 0), 120, false, false)
	_ok("в окно пешком не пройти %s" % p, p.x < 14.0 and p.y == 0.0)
	p = go.call(_at(6, 26), Vector2(1, 0), 240, true, true)
	_ok("в окно можно влезть, присев в прыжке %s" % p, p.x > 16.0 and p.y >= 0.0)
	# граната в комнате не вылетает сквозь потолок и стены
	var high := 0.0
	var seen := true
	for i in 40:
		g.nades.append({k = "smoke", by = e, p = _at(9, 23, 1.6), v = Vector3(randf_range(-9, 9), randf_range(2, 14), randf_range(-9, 9)), t = 1.9, spin = 0.0})
	for i in 110:
		g._nades(1.0 / 60)
		for n in g.nades:
			if gr.over(floori(n.p.x / 2), floori(n.p.z / 2)) < Grid.NO: high = maxf(high, n.p.y)
			if gr.solid(n.p.x, n.p.z, n.p.y): seen = false
	_ok("граната не проходит сквозь потолок, выше всего %.2f" % high, high < 2.9 and seen)
	g.free()
	var a := OS.get_cmdline_user_args()
	if a.size(): await _shots(a[0])
	print("Дома: ошибок ", bad)
	quit(1 if bad else 0)

func _shots(dir: String) -> void:
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	m.hud.opt.map = "port"
	m.hud.touch = false
	m.play(true)
	m.set_process(false)
	var v := [["yard", 5.0, 20.5, 0.0, -2.2], ["door", 5.2, 23.0, 0.0, -PI / 2], ["west", 8.3, 25.4, 0.0, -.75], ["west2", 12.2, 22.6, 0.0, 2.4],
		["east", 14.2, 25.2, 0.0, -.8], ["window", 8.2, 26.0, 0.0, PI / 2], ["house3", 29.2, 22.0, 0.0, 2.6], ["house4", 33.6, 26.6, 0.0, .5], ["mid", 22.0, 12.5, 0.0, 1.2], ["small", 16.6, 14.4, 0.0, -.2]]
	for e in m.game.ents: if e != m.game.me: e.pos = _at(22, 33)
	for x in v:
		m.game.me.pos = _at(x[1], x[2])
		m.game.me.yaw = x[4]
		m.game.me.pitch = -.05
		for i in 8:
			m.view.update(1.0 / 60)
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(dir.path_join("h_" + x[0] + ".png"))
