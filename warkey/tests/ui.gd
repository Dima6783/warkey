extends SceneTree
## Снимки меню, настроек и редактора: godot --path . --script res://tests/ui.gd -- <папка>

var m: Node

func _init() -> void:
	_run.call_deferred()

func _snap(n: String, frames := 8) -> void:
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(n + ".png"))

func _mouse(p: Vector2, down: int, button := MOUSE_BUTTON_LEFT) -> void:
	var e: InputEvent
	if down < 0:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		e = InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down == 1
	e.position = p
	e.global_position = p
	root.push_input(e)

func _run() -> void:
	m = load("res://main.tscn").instantiate()
	root.add_child(m)
	m.splash.finish()
	await process_frame
	var h = m.hud
	print("Сенсорные кнопки при запуске: ", h.touch, ", экран сообщает о сенсоре: ", DisplayServer.is_touchscreen_available())
	await _snap("menu", 20)
	var tabs: Node = h.ui.set_p.get_child(0).get_child(1)
	h.ui.set_p.visible = true
	for i in 5:
		tabs.get_child(i).pressed.emit()
		await _snap("set%d" % i)
	# назначение клавиши и обмен занятой
	h.rebind = "jump"
	var k := InputEventKey.new()
	k.physical_keycode = KEY_E
	k.pressed = true
	m._input(k)
	print("Прыжок: ", Keys.label("jump"), ", действие: ", Keys.label("use"))
	Keys.reset()
	h._keep_keys()
	h.ui.arr.visible = true
	await _snap("arrange")
	h.ui.arr.visible = false
	h.ui.set_p.visible = false
	h.ui.net_p.visible = true
	await _snap("netp")
	h.ui.net_p.visible = false
	# редактор
	var ed = m.editor
	m._open_editor()
	ed.map = MapEditor._room(32, 28)
	ed.undo.clear()
	await _snap("editor")
	var o: Vector2 = ed.view.global_position + ed.off
	var at := func(c: int, r: int) -> Vector2: return o + (Vector2(c, r) + Vector2(.5, .5)) * ed.zoom
	ed.sym = 1
	ed.item = 1
	ed._tool("rect")
	_mouse(at.call(8, 10), -1)
	await process_frame
	_mouse(at.call(8, 10), 1)
	print("Нажатие дошло: ", ed.drag, " ", ed.start)
	_mouse(at.call(11, 14), -1)
	_mouse(at.call(11, 14), 0)
	ed.item = 4
	ed._tool("brush")
	_mouse(at.call(4, 18), 1)
	_mouse(at.call(7, 18), -1)
	_mouse(at.call(7, 18), 0)
	var id := func(c: int, r: int) -> int: return ed.map.cells[r * ed.map.w + c]
	print("Область и отражение: ", id.call(8, 10), id.call(11, 14), id.call(23, 10), " кисть: ", id.call(4, 18), id.call(6, 18), id.call(25, 18), " отмен: ", ed.undo.size())
	ed.undo.size()
	ed._undo()
	print("После отмены кисти: ", id.call(4, 18), ", область цела: ", id.call(8, 10))
	ed._redo()
	var code: String = ed.map.to_code()
	var back = MapData.from_code(code)
	print("Код карты: ", code.length(), " знаков, прочитан верно: ", back and back.cells == ed.map.cells and back.marks == ed.map.marks, ", мусор отвергнут: ", MapData.from_code("WARKEY1:AAAA") == null and MapData.from_dict({w = 16, d = 16, cells = "x", marks = 5}) == null)
	await _snap("editor2")
	ed._panel("open")
	await _snap("edopen")
	ed.ui.panel.visible = false
	ed.map.theme = 3
	ed._preview()
	await _snap("preview", 20)
	ed._back()
	ed.map.name = "Проверка редактора"
	ed._play()
	await _snap("edplay", 60)
	var made: String = ed.map.id
	print("Играем на: ", m.game.grid.map.name, " фаза ", m.game.phase, " в бою: ", m.running)
	# снайперский прицел и ПК без кругов
	var g = m.game
	g.me.money = 16000
	g.buy(g.me, "tsaplya")
	g.phase = "live"
	g.me.scoped = true
	g.me.hp = 100
	for e in g.ents: if e.is_bot: e.wait = 99
	await _snap("scope", 3)
	m.pause()
	await _snap("pause")
	MapData.remove(made)
	h.choose_map("port")
	h._save()
	quit()
