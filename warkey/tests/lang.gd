extends SceneTree
## Проверка переводов и снимки на всех языках: godot --path . --script res://tests/lang.gd -- <папка>

var m: Node
var dir := ""

func _init() -> void:
	_run.call_deferred()

func _snap(n: String, frames := 8) -> void:
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(n + ".png"))

func _specs(s: String) -> Array:
	var r := RegEx.create_from_string("%[ds]")
	return r.search_all(s).map(func(x): return x.get_string())

func _check() -> void:
	var bad := 0
	var font := ThemeDB.fallback_font
	for s in Lang.T:
		if Lang.T[s].size() != Lang.IDS.size() - 1: print("Не хватает перевода: ", s); bad += 1
		for x in Lang.T[s]:
			if _specs(x) != _specs(s): print("Подстановки: ", s, " -> ", x); bad += 1
			if x.begins_with(" ") != s.begins_with(" ") or x.ends_with(" ") != s.ends_with(" "): print("Пробелы: ", s); bad += 1
			for c in x: if not font.has_char(c.unicode_at(0)): print("Нет буквы ", c, " в: ", x); bad += 1
	# каждая русская строка в коде должна быть в таблице
	var r := RegEx.create_from_string("\"([^\"]*[а-яА-ЯёЁ][^\"]*)\"")
	for f in ["data", "editor", "game", "hud", "keys", "lan_server", "main", "map_data", "net", "view", "voice"]:
		for line in FileAccess.get_file_as_string("res://scripts/%s.gd" % f).split("\n"):
			if line.strip_edges().begins_with("#"): continue
			for x in r.search_all(line.split(" #")[0]):
				if not Lang.T.has(x.get_string(1)) and not x.get_string(1) in ["Ширина", "Глубина", "Счёт %d : %d", "Счёт ", "Язык / Language"]: print("Нет перевода (", f, "): ", x.get_string(1)); bad += 1
	# и каждый ответ сервера тоже
	r = RegEx.create_from_string("(?:text|error)\\s*=\\s*\"([^\"]*[а-я][^\"]*)\"")
	for x in r.search_all(FileAccess.get_file_as_string("res://../server/server.py")):
		if not Lang.T.has(x.get_string(1)): print("Нет перевода (сервер): ", x.get_string(1)); bad += 1
	print("Строк: ", Lang.T.size(), ", ошибок: ", bad)

## Подписи, которым не хватает места на экране
func _fit(id: String) -> void:
	var wide := root.get_visible_rect()
	for n in m.hud.root.find_children("*", "Control", true, false):
		if not n.is_visible_in_tree() or not (n is Label or n is Button): continue
		if n is OptionButton and n.clip_text: continue
		var up: Node = n.get_parent()
		while up and not up is ScrollContainer: up = up.get_parent()
		if up: continue # список прокручивается
		var q: Rect2 = n.get_global_rect()
		if q.position.x < -1 or q.end.x > wide.end.x + 1 or q.end.y > wide.end.y + 200: print(id, ": не влезает «", n.text, "» ", q)

func _run() -> void:
	dir = OS.get_cmdline_user_args()[0]
	_check()
	m = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	var h = m.hud
	var keep: Dictionary = h.opt.duplicate(true)
	for i in range(1, Lang.NAMES.size()):
		var id: String = Lang.IDS[i - 1]
		Lang.use(i)
		h._say_names()
		h._binds()
		h.opt.map = "port"
		h.show_menu("WARKEY", "Ключ от боя у тебя. Заложи заряд или не дай его взорвать.", false)
		var tabs: Node = h.ui.set_p.get_child(0).get_child(1)
		h.ui.set_p.visible = true
		for t in 5:
			tabs.get_child(t).pressed.emit()
			if t == 0: await _snap(id + "_menu")
			else: await _snap(id + "_set%d" % t)
			_fit(id)
		h.ui.set_p.visible = false
		h.ui.net_p.visible = true
		h.found = {"x": {address = "1.2.3.4:7777", lan = 1 << 60, title = "LMC", rooms = [{id = 1.0, name = Lang.t("Комната %s") % "LMC", mode = "short", players = 2.0, max = 10.0, locked = true, map = "Соляной порт", bots = true}]}}
		h._rooms()
		await _snap(id + "_net")
		_fit(id)
		h._new_room(true)
		await _snap(id + "_room")
		_fit(id)
		h.ui.room_p.visible = false
		m._open_editor()
		m.editor.map = MapEditor._room(32, 28)
		m.editor._refresh()
		await _snap(id + "_editor")
		_fit(id)
		m.editor._panel("share")
		await _snap(id + "_share")
		_fit(id)
		m.editor.ui.panel.visible = false
		m.editor.visible = false
		m.play(true)
		h.toggle_shop()
		await _snap(id + "_shop")
		_fit(id)
		h.toggle_shop()
		h.touch = true
		h._pad("talk", true)
		await _snap(id + "_play", 14)
		_fit(id)
		h.ui.talk.visible = false
		h.touch = false
		m.game.play_event("say", ["win", [m.game.me.sq, "Счёт 4 : 3"], 5.0])
		m.game.play_event("kill", [0, 6, "kryazh", true])
		h.show_score(true)
		await _snap(id + "_score")
		_fit(id)
		h.show_score(false)
		m.pause()
		await _snap(id + "_pause")
	h.opt = keep
	h._save()
	quit()
