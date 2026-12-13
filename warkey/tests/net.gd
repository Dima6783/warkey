extends SceneTree
## Проверка сети без окна. Нужен запущенный server.py. Сначала ведущий, потом гость:
## godot --headless --path . --script res://tests/net.gd -- host 127.0.0.1:7777
## godot --headless --path . --script res://tests/net.gd -- guest 127.0.0.1:7777
## Третий параметр local: сервер внутри игры ведущего, гость ищет его в локальной сети.

func _init() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	await create_timer(s).timeout

## Полсекунды тона 440 Гц вместо микрофона
func _tone(m: Node) -> void:
	var b := PackedVector2Array()
	for i in 24000: b.append(Vector2.ONE * sin(i * TAU * 440 / 48000.0) * .4)
	m.voice.feed(b, 48000.0, 1)

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var host := a[0] == "host"
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	await process_frame
	m.hud.opt.server = a[1]
	m.hud.opt.name = "Ведущий" if host else "Гость"
	var g = m.game
	var ev := {}
	var local := a.size() > 2 and a[2] == "local"
	m.hud.opt.touch_ui = 1
	m.hud.opt.map = "sklad"
	m.hud.opt.bots = 3 if local else 1
	m.hud.opt.net_bots = 0 if local else 2
	m.hud.opt.voice = 0 # микрофон в проверке не нужен, голос заменяет тон
	m.hud.opt.voice_to = 1
	m.net.voice.connect(func(who, d):
		ev.voice = ev.get("voice", 0) + 1
		ev.who = who
		ev.top = Array(Voice.decode(d)).max())
	m.hud.touch = true # ввод задаёт проверка, а не клавиатура
	m.net.failed.connect(func(s): print("ОШИБКА: ", s))
	g.shot.connect(func(_e, _k, _p): ev.shot = ev.get("shot", 0) + 1)
	g.message.connect(func(s, _t): print(a[0], " сообщение: ", s))
	if a[0] == "maps": # общие карты: отправить, получить список, скачать
		var res := []
		m.net.map_saved.connect(func(s): res.append(s))
		m.net.maps_listed.connect(func(l): res.append(l))
		m.net.map_received.connect(func(x): res.append(x))
		m.net.failed.connect(func(s): res.append(s))
		m.net.put_map(a[1], MapData.sklad(), "Аня", "")
		while res.size() < 1: await process_frame
		m.net.list_maps(a[1])
		while res.size() < 2: await process_frame
		print("maps: сохранена ", res[0], ", список ", res[1])
		m.net.get_map(a[1], str(res[1][0].id))
		while res.size() < 3: await process_frame
		print("maps: скачана верно: ", res[2] is MapData and res[2].cells == MapData.sklad().cells and res[2].marks == MapData.sklad().marks)
		m.net.stop()
		quit()
		return
	if host:
		m.hud.opt.mode = 0
		var info := {name = "Проверка", player = "Ведущий", mode = "short", password = "", map = "Старый склад", bots = not local}
		if local: m.net.create_local(info)
		else: m.net.create(a[1], info)
		while m.net.names.is_empty(): await process_frame
		var e = null
		for q in g.ents:
			if q.peer: e = q
		for q in g.ents: q.wait = 99.0
		print("host: гость занял место ", e.idx, " имя ", e.name)
		while g.phase in ["freeze", "warm"]: await process_frame
		print("host: фаза ", g.phase, " раунд ", g.round_n, " живых ", g.ents.filter(func(q): return q.alive).size())
		for i in 5:
			await _wait(1.0)
			if i == 1: _tone(m)
			print("host: гость ", e.pos.snapped(Vector3.ONE * .01), " оружие ", e.gun_id(), " патроны ", e.weps[e.cur].mag, " живой ", e.alive)
		print("host: голоса от гостя, пакетов ", ev.get("voice", 0), " от места ", ev.get("who"), " громкость ", ev.get("top"))
		while m.net.names.size(): await process_frame
		await _wait(.3)
		print("host: место гостя снова у бота: ", e.is_bot, ", пусто: ", e.absent, " фаза ", g.phase)
	else:
		var list := []
		var where := []
		m.net.rooms_changed.connect(func(r, address, _sid):
			list.append_array(r)
			if r.size(): where.append(address))
		if local: m.net.discover()
		else: m.net.browse(a[1])
		while list.is_empty(): await process_frame
		print("guest: комната ", list[0])
		if local: print("guest: сервер найден по адресу ", where[0].get_slice(":", 1))
		m.net.join(where[0], {room = int(list[0].id), player = "Гость", password = ""})
		while not m.net.ready_guest: await process_frame
		var me = g.me
		print("guest: карта ", g.grid.map.name, " ", Grid.W, "x", Grid.D)
		print("guest: место ", me.idx, " фаза ", g.phase, " команда ", g.side(me))
		g.act("buy", "osa")
		while g.phase in ["freeze", "warm"]: await process_frame
		m.hud.stick_v = Vector2(0, -1)
		await _wait(1.5)
		m.hud.stick_v = Vector2.ZERO
		me.in_fire = true
		await _wait(1.0)
		me.in_fire = false
		_tone(m)
		await _wait(1.0)
		print("guest: голоса ведущего, пакетов ", ev.get("voice", 0), " от места ", ev.get("who"), " громкость ", ev.get("top"))
		print("guest: я ", me.pos.snapped(Vector3.ONE * .01), " оружие ", me.gun_id(), " патроны ", me.weps[me.cur].mag, " выстрелов видел ", ev.get("shot", 0), " пинг ", m.net.ping_ms)
		await _wait(1.0)
		m.net.stop()
		await _wait(.3)
	quit()
