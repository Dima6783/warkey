extends SceneTree
## Проверка без окна: godot --headless --path . --script res://tests/sim.gd

var G: GDScript = load("res://scripts/game.gd")

func _init() -> void:
	var g = G.new()
	var a := OS.get_cmdline_user_args()
	if a.size(): g.set_map(MapData.by_id(a[0]))
	for m in MapData.all(): print(m.name, " ошибки: ", m.problems())
	print(g.grid.map.name, " защита ", g.grid.hold, " пути ", g.grid.ways)
	var f: PackedFloat32Array = g.grid.field(g.grid.spawn[1][0])
	var lost := 0
	for k in f.size():
		if g.grid.h[k] == 0.0 and f[k] > 1e8: lost += 1
	print("Недоступных клеток: ", lost)
	g.auto_me = true
	var why := {}
	g.message.connect(func(s: String, _t: float):
		if s.begins_with("Раунд"):
			var w := s.get_slice(" ", 2) + " " + s.get_slice(" ", 3)
			why[w] = why.get(w, 0) + 1)
	var wins := [0, 0]
	var t0 := Time.get_ticks_msec()
	var steps := 0
	for m in 9:
		g.new_match(m % 2, 1, "dm" if m == 0 else "full")
		while g.phase != "menu":
			var b: Array = g.score.duplicate()
			g.step(1.0 / 60)
			steps += 1
			for q in 2:
				if not g.is_dm() and g.score[q] > b[q]: wins[g.side(g.ents[q * 5])] += 1
		print(g.mode.n, " ", g.score, " минут: %.1f" % (g.now / 60.0))
		g.now = 0.0
	print("Защита/атака: ", wins, " ", why)
	print("Мс на шаг: ", float(Time.get_ticks_msec() - t0) / steps)
	# без ботов: ожидание, приход соперника, уход
	g.auto_me = false
	g.bots_on = false
	g.new_match(1, 3, "short")
	for i in 200: g.step(1.0 / 60)
	print("Один без ботов: ", g.phase, " живых ", g.ents.filter(func(e): return e.alive).size())
	var foe: Fighter = g.ents[5]
	foe.absent = false
	for i in 60: g.step(1.0 / 60)
	print("Пришёл соперник: ", g.phase, " раунд ", g.round_n, " живых ", g.ents.filter(func(e): return e.alive).size(), " заряд ", g.bomb.st)
	g.vacate(foe)
	g.step(1.0 / 60)
	print("Соперник ушёл: ", g.phase)
	g.bots_on = true
	g.set_map(MapData.port())
	# попадания: цель в 14 м, первый выстрел стоя
	g.new_match(1, 1)
	g.phase = "live"
	var me: Fighter = g.me
	var en: Fighter = g.ents[5]
	for e in g.ents: e.pos = Vector3(45, 0, 8)
	for c in [["голова", 0.0], ["корпус", -.03]]:
		for k in ["osa", "vyp", "kryazh"]:
			var n := 0
			for i in 100:
				me.pos = Vector3(45, 0, 38)
				en.pos = Vector3(45, 0, 24)
				me.weps[0] = Fighter.weap(k)
				me.cur = 0
				me.yaw = 0.0; me.pitch = c[1]; me.px = 0.0; me.py = 0.0; me.si = 0; me.next = 0.0; me.last_s = -9.0; me.rl = 0.0
				en.hp = 100; en.armor = 0; en.alive = true
				g.shoot(me)
				if en.hp < 100: n += 1
			print("Попаданий ", c[0], " ", k, ": ", n, "/100")
	g.free()
	quit()
