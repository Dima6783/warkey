extends SceneTree
## Новая комната в своей сети: боты и их уровень. godot --headless --path . --script res://tests/room.gd

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var m: Node = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	await process_frame
	var h = m.hud
	var keep: Dictionary = h.opt.duplicate(true)
	h.opt.voice = 0
	h.opt.map = "port"
	var bad := 0
	for i in 4:
		h._new_room(true)
		h.ui.r_mode.selected = 1
		h.ui.r_mode.item_selected.emit(1)
		h.ui.r_net_bots.selected = i
		h.ui.r_net_bots.item_selected.emit(i)
		h._create_room()
		for f in 400:
			await process_frame
			if m.net.state == "host" and m.running: break
		var bots: int = m.game.ents.filter(func(e): return e != m.game.me and e.is_bot and not e.absent).size()
		var ok: bool = m.net.state == "host" and m.game.bots_on == (i > 0) and bots == (9 if i else 0) and (i == 0 or m.game.dif == Data.DIF[i - 1]) and m.game.mode.n == Data.MODES[Data.MODE_IDS[1]].n
		print("верно: " if ok else "ОШИБКА: ", h.ui.r_net_bots.get_item_text(i), ", ботов ", bots, ", связь ", m.net.state, ", режим ", m.game.mode.n)
		if not ok: bad += 1
		m._closed("")
		await process_frame
	h.opt.merge(keep, true)
	h._save()
	print("Комната: ошибок ", bad)
	quit(1 if bad else 0)
