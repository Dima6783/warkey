extends SceneTree
## Снимки экрана: godot --path . --script res://tests/shots.gd -- <папка>

func _init() -> void:
	_run.call_deferred()

func _snap(dir: String, n: String, frames := 12) -> void:
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(n + ".png"))

func _run() -> void:
	var dir := OS.get_cmdline_user_args()[0]
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	await _snap(dir, "menu", 20)
	m.hud.touch = false
	m.play(true)
	var g = m.game
	var me = g.me
	me.money = 16000
	g.buy(me, "vyp")
	g.buy(me, "helm")
	g.buy(me, "he")
	me.pos = Vector3(45, 0, 48)
	me.yaw = 0.0
	g.t = 60.0
	for a in [[1, 43.4, 44, .4], [5, 44.2, 42, PI], [7, 46.6, 43, 2.5]]:
		g.ents[a[0]].pos = Vector3(a[1], 0, a[2])
		g.ents[a[0]].yaw = a[3]
	await _snap(dir, "play", 60)
	m.hud.toggle_shop()
	await _snap(dir, "shop")
	m.hud.toggle_shop()
	me.pos = Vector3(58, 0, 24)
	me.yaw = -1.2
	g.smokes.append({p = Vector3(74, 1.2, 14), t = 13.0})
	m.hud.touch = true
	await _snap(dir, "touch", 30)
	# позы: бег, присед, перезарядка, падение
	m.hud.touch = false
	m.set_process(false)
	me.pos = Vector3(45, 0, 38)
	me.yaw = 0.0
	var pose := [[1, 42.5, PI * .6, Vector3(-3, 0, 4)], [2, 44.0, PI, Vector3.ZERO], [3, 45.6, PI, Vector3.ZERO], [5, 47.0, PI * .8, Vector3.ZERO], [6, 41.3, PI, Vector3(0, 0, 5)]]
	for p in pose:
		var e = g.ents[p[0]]
		e.pos = Vector3(p[1], 0, 33.5)
		e.yaw = p[2]
		e.vel = p[3]
		e.weps[0] = Fighter.weap("kryazh")
		e.cur = 0
	g.ents[2].cr = true
	g.ents[3].rl = g.now + 1.2
	g.ents[5].alive = false
	g.ents[5].died = g.now - .35
	me.rl = g.now + 1.5
	for i in 25:
		m.view.update(1.0 / 60)
		await process_frame
	await _snap(dir, "pose", 1)
	g.ents[3].rl = 0.0
	me.rl = 0.0
	m.set_process(true)
	m.hud.touch = true
	me.pos = Vector3(58, 0, 24)
	await create_timer(2.5).timeout
	print("Кадров в секунду: ", Engine.get_frames_per_second())
	# проверка сенсора и античита
	var fire := InputEventScreenTouch.new()
	fire.index = 1
	fire.pressed = true
	fire.position = m.hud.pads.size - Vector2(120, 190)
	g.phase = "live"
	g.t = 90.0
	for e in g.ents:
		if e.is_bot: e.wait = 99.0
	var z: Vector3 = me.pos
	var stick := InputEventScreenTouch.new()
	stick.index = 2
	stick.pressed = true
	stick.position = Vector2(150, 500)
	m._input(stick)
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.position = Vector2(150, 420)
	m._input(drag)
	m._input(fire)
	for i in 40: await process_frame
	var ac = root.get_node_or_null("AntiCheat")
	if ac: print("Метка: ", ac.memory.slice(0, 8).get_string_from_ascii(), " патроны: ", ac.memory.decode_double(80), " флаги: ", ac.flags)
	print("Прошёл: ", z.distance_to(me.pos), " осталось патронов: ", me.weps[0].mag)
	await _snap(dir, "fire", 1)
	quit()
