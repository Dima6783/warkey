extends SceneTree
## Сетевой матч до конца: ведущий с клавиатурой, гость в телефонном режиме. Сначала host, потом guest:
## godot --headless --path . --script res://tests/match.gd -- host

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var role := OS.get_cmdline_user_args()[0]
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	await process_frame
	var g = m.game
	m.hud.opt.touch_ui = 1 if role == "guest" else 2
	m.hud.touch = role == "guest"
	m.hud.opt.map = "port"
	m.hud.opt.bots = 1
	m.hud.opt.mode = 0
	m.net.failed.connect(func(s): print(role, " ОШИБКА: ", s))
	m.net.closed.connect(func(s): print(role, " связь закрыта: ", s))
	var st := {over = 0, far = 0.0, n = 0}
	g.match_over.connect(func(win):
		st.over += 1
		print(role, ": матч окончен, победа: ", win, ", счёт ", g.score))
	if role == "host":
		m.net.create_local({name = "Матч", player = "ПК", mode = "short", password = "", map = "Соляной порт", bots = true})
		while m.net.names.is_empty(): await process_frame
		g.score = [3, 3] # решает один раунд
	else:
		var to := []
		m.net.rooms_changed.connect(func(r, a, _s): if r.size(): to.append([a, r[0].id]))
		m.net.discover()
		while to.is_empty(): await process_frame
		m.net.join(to[0][0], {room = int(to[0][1]), player = "Телефон", password = ""})
		while not m.net.ready_guest: await process_frame
	print(role, ": в игре, сенсор ", m.hud.touch)
	var t0 := Time.get_ticks_msec()
	while st.over == 0 and Time.get_ticks_msec() - t0 < 170000:
		if role == "guest": m.hud.stick_v = Vector2(0, -1).rotated(Time.get_ticks_msec() / 900.0)
		await create_timer(.2).timeout
	await create_timer(3.0).timeout
	var names: Array = g.ents.filter(func(e): return e.name in ["ПК", "Телефон"] or e == g.me).map(func(e): return e.name)
	print(role, ": дальше фаза ", g.phase, " раунд ", g.round_n, " счёт ", g.score, " на связи ", m.net.state, " игроки ", names)
	print(role, ": тревоги античита за матч: ", g.ac.flags)
	if role == "guest": # настоящий телепорт должен быть замечен
		while g.phase != "live" or not g.me.alive: await process_frame
		await create_timer(.3).timeout
		var had: int = g.ac.flags.size()
		g.me.pos.x += 1.5
		await create_timer(.3).timeout
		print("телепорт замечен: ", g.ac.flags.size() > had)
	else: await create_timer(14.0).timeout
	m.net.stop()
	quit()
