class_name MapEditor
extends Control
## Редактор карт: рисование мышью или пальцем, метки, проверка, осмотр в 3D, обмен картами.

signal closed
signal play_map(m: MapData)
signal preview(m: MapData) ## показать карту в 3D, null: закончить осмотр
signal maps_changed

const DRAFT := "user://draft.json"
const TOOLS := [["brush", "Кисть"], ["rect", "Область"], ["fill", "Заливка"], ["hand", "Рука"]]
## подпись, слой (0 клетки, 1 метки), значение, цвет
const ITEMS := [
	["Пол", 0, 0, "d9d3c4"], ["Здание", 0, 1, "2c5560"], ["Низкая стена", 0, 2, "8a9aa0"],
	["Ящик", 0, 3, "c99a62"], ["Два ящика", 0, 4, "a8763f"], ["Три ящика", 0, 5, "7a5228"],
	["Комната", 0, 6, "b9a284"], ["Дверной проём", 0, 7, "e6cfa6"], ["Окно", 0, 8, "7fb6c4"], ["Стол", 0, 9, "94603a"], ["Шкаф", 0, 10, "5f3d26"],
	["Точка A", 1, 1, "ef5b36"], ["Точка B", 1, 2, "14808c"], ["Старт атаки", 1, 3, "ffb300"], ["Старт защиты", 1, 4, "4f9bff"],
	["Убрать метку", 1, 0, "f6f2e9"],
]
const SYM := ["Без симметрии", "Слева направо", "Сверху вниз", "Поворот"]

var hud: Hud
var net: Net
var map := MapData.blank(32, 28)
var tool := "brush"
var item := 0
var sym := 0
var brush := 1
var zoom := 20.0
var off := Vector2(20, 20)
var undo: Array[MapData] = []
var redo: Array[MapData] = []
var img: ImageTexture
var ui := {}
var view := Control.new()
var pane: Control # весь редактор, прячется при осмотре
var drag := ""
var start := Vector2i.ZERO
var last := Vector2i.ZERO
var hover := Vector2i(-1, -1)
var fingers := {}
var confirm := ""
var eye := Vector3(.6, .9, 80) # поворот, наклон и расстояние осмотра
var eye_at := Vector3.ZERO

func setup(ui_: Hud, n: Net) -> void:
	hud = ui_
	net = n
	visible = false
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bg := Panel.new()
	bg.add_theme_stylebox_override("panel", hud.sb(Hud.DEEP, 0))
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(bg)
	pane = bg
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 8)
	bg.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	v.add_child(top)
	ui.name = hud._edit(top, map.name, "Имя карты", 28, func(s: String): map.name = MapData.clean_name(s))
	ui.name.custom_minimum_size.x = 170
	ui.undo = _btn(top, "Отменить", _undo)
	ui.redo = _btn(top, "Вернуть", _redo)
	_btn(top, "Новая", func(): _panel("new"))
	_btn(top, "Открыть", func(): _panel("open"))
	_btn(top, "Сохранить", _save)
	_btn(top, "Обмен", func(): _panel("share"))
	_btn(top, "Осмотр 3D", _preview)
	_btn(top, "Играть", _play, true)
	_btn(top, "Закрыть", close)
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = SIZE_EXPAND_FILL
	v.add_child(mid)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.x = 226
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mid.add_child(sc)
	var l := VBoxContainer.new()
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.add_theme_constant_override("separation", 4)
	sc.add_child(l)
	var tg := GridContainer.new()
	tg.columns = 2
	l.add_child(tg)
	ui.tools = {}
	for t in TOOLS: ui.tools[t[0]] = _btn(tg, t[1], func(): _tool(t[0]))
	for b in tg.get_children(): b.size_flags_horizontal = SIZE_EXPAND_FILL
	ui.items = []
	for i in ITEMS.size():
		var b := _btn(l, ITEMS[i][0], func():
			item = i
			if tool == "hand": tool = "brush"
			_refresh())
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 34
		var im := Image.create(18, 18, false, Image.FORMAT_RGB8)
		im.fill(Color(ITEMS[i][3]))
		b.icon = ImageTexture.create_from_image(im)
		ui.items.append(b)
	ui.brush = _choice(l, ["Кисть 1 клетка", "Кисть 2 клетки", "Кисть 3 клетки"], func(i: int): brush = i + 1)
	_choice(l, SYM, func(i: int):
		sym = i
		view.queue_redraw())
	ui.theme = _choice(l, Array(MapData.THEMES), func(i: int):
		_push()
		map.theme = i)
	for x in [["Ширина", Vector2i(2, 0)], ["Глубина", Vector2i(0, 2)]]:
		var h := HBoxContainer.new()
		l.add_child(h)
		_btn(h, "−", func(): _resize(-x[1]))
		var s := hud.label(h, "", 16)
		s.size_flags_horizontal = SIZE_EXPAND_FILL
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ui[x[0]] = s
		_btn(h, "+", func(): _resize(x[1]))
	view.size_flags_horizontal = SIZE_EXPAND_FILL
	view.clip_contents = true
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.resized.connect(fit)
	view.draw.connect(_draw_map)
	view.gui_input.connect(_map_input)
	view.mouse_exited.connect(func():
		hover = Vector2i(-1, -1)
		view.queue_redraw())
	mid.add_child(view)
	var bottom := HBoxContainer.new()
	v.add_child(bottom)
	_btn(bottom, "−", func(): _zoom(1 / 1.25, view.size / 2))
	_btn(bottom, "+", func(): _zoom(1.25, view.size / 2))
	_btn(bottom, "Вся карта", fit)
	ui.info = hud.label(bottom, "", 16, Color("ffd28a"))
	ui.info.size_flags_horizontal = SIZE_EXPAND_FILL
	ui.info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_panel()
	_build_preview()
	net.maps_listed.connect(_server_maps)
	net.map_received.connect(func(m: MapData):
		if visible:
			m.id = ""
			_load(m)
			say(Lang.t("Карта «%s» загружена с сервера. Сохраните её, чтобы играть.") % m.name))
	net.map_saved.connect(func(n2: String): if visible: say(Lang.t("Карта «%s» теперь на общем сервере") % n2))
	net.failed.connect(func(s: String): if visible: say(s))

func _btn(p: Node, text: String, f: Callable, hot := false) -> Button:
	var b := hud.button(p, text, f, hot)
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 16)
	b.focus_mode = FOCUS_NONE
	for s in ["normal", "hover", "pressed"]:
		var x: StyleBoxFlat = b.get_theme_stylebox(s)
		x.content_margin_left = 12
		x.content_margin_right = 12
	return b

func _choice(p: Node, list: Array, f: Callable) -> OptionButton:
	var o := OptionButton.new()
	for s in list: o.add_item(s)
	o.custom_minimum_size = Vector2(0, 38)
	o.add_theme_font_size_override("font_size", 16)
	o.focus_mode = FOCUS_NONE
	for s in ["normal", "hover", "pressed"]: o.add_theme_stylebox_override(s, hud.sb(Hud.SEA))
	o.item_selected.connect(f)
	p.add_child(o)
	return o

func say(s: String) -> void:
	ui.info.text = s

# ---------- открыть, сохранить, закрыть ----------
func open() -> void:
	visible = true
	if undo.is_empty() and map.cells.count(1) == map.cells.size():
		var m := MapData.read(DRAFT)
		map = m if m else _room(32, 28)
	_refresh()
	fit()
	say("Рисуйте левой кнопкой. Колесо меняет масштаб, правая кнопка двигает карту. На телефоне двигайте двумя пальцами.")

func close() -> void:
	map.write(DRAFT) # незаконченная работа не пропадёт
	visible = false
	closed.emit()

static func _room(w: int, d: int) -> MapData:
	var m := MapData.blank(w, d)
	m.name = Lang.t("Моя карта")
	m.fill([1, 1, w - 2, d - 2], 0)
	var c := w >> 1
	m.mark([c - 3, 1, c + 2, 2], 4)
	m.mark([c - 3, d - 3, c + 2, d - 2], 3)
	m.mark([2, 4, 6, 7], 2)
	m.mark([w - 7, 4, w - 3, 7], 1)
	return m

func _load(m: MapData) -> void:
	_push()
	map = m
	ui.panel.visible = false
	_refresh()
	fit()

func _save() -> void:
	if map.save():
		maps_changed.emit()
		var p := map.problems()
		say(Lang.t("Сохранено. ") + (Lang.t("Карта готова к игре") if p.is_empty() else Lang.t("Для игры исправьте: ") + ". ".join(p)))
	else: say("Не удалось сохранить карту")

func _play() -> void:
	var p := map.problems()
	if p.size():
		say(Lang.t("Пока нельзя играть. ") + ". ".join(p))
		return
	if not map.save():
		say("Не удалось сохранить карту")
		return
	maps_changed.emit()
	map.write(DRAFT)
	visible = false
	play_map.emit(map.copy())

# ---------- изменения ----------
func _push() -> void:
	undo.append(map.copy())
	if undo.size() > 80: undo.pop_front()
	redo.clear()

func _undo() -> void:
	if undo.is_empty(): return
	redo.append(map)
	map = undo.pop_back()
	_refresh()

func _redo() -> void:
	if redo.is_empty(): return
	undo.append(map)
	map = redo.pop_back()
	_refresh()

func _resize(d: Vector2i) -> void:
	var m := map.resized(map.w + d.x, map.d + d.y)
	if m.w == map.w and m.d == map.d: return
	_push()
	map = m
	_refresh()
	fit()

func _tool(t: String) -> void:
	tool = t
	_refresh()

func _refresh() -> void:
	if ui.name.text != map.name: ui.name.text = map.name
	ui.theme.selected = map.theme
	ui["Ширина"].text = Lang.t("Ширина %d") % map.w
	ui["Глубина"].text = Lang.t("Глубина %d") % map.d
	ui.undo.disabled = undo.is_empty()
	ui.redo.disabled = redo.is_empty()
	for t in ui.tools: ui.tools[t].modulate = Color("ffb59f") if t == tool else Color.WHITE
	for i in ui.items.size(): ui.items[i].modulate = Color("ffb59f") if i == item and tool != "hand" else Color.WHITE
	_paint()

func _paint() -> void:
	var im := Image.create(map.w, map.d, false, Image.FORMAT_RGB8)
	for r in map.d:
		for c in map.w:
			var k := r * map.w + c
			var col := Color(ITEMS[map.cells[k]][3])
			if map.marks[k]: col = col.lerp(Color(ITEMS[10 + map.marks[k]][3]), .55)
			im.set_pixel(c, r, col)
	img = ImageTexture.create_from_image(im)
	view.queue_redraw()

func _put(c: int, r: int) -> void:
	if c < 0 or r < 0 or c >= map.w or r >= map.d: return
	var it: Array = ITEMS[item]
	_cell_set(c, r, it[1], it[2])
	if sym == 0: return
	var v: int = it[2]
	# у отражения точки A и B или стороны меняются местами
	if it[1] == 1:
		if sym != 2: v = [0, 2, 1, v, v][v]
		if sym != 1: v = [0, v, v, 4, 3][v]
	_cell_set(map.w - 1 - c if sym != 2 else c, map.d - 1 - r if sym != 1 else r, it[1], v)

func _cell_set(c: int, r: int, layer: int, v: int) -> void:
	var k := r * map.w + c
	if layer == 0:
		map.cells[k] = v
		if v in [1, 2, 8, 9, 10]: map.marks[k] = 0
	else:
		map.marks[k] = v
		if v and map.cells[k] in [1, 2, 8, 9, 10]: map.cells[k] = 0

func _stroke(a: Vector2i, b: Vector2i) -> void:
	var n := maxi(1, maxi(absi(b.x - a.x), absi(b.y - a.y)))
	for i in n + 1:
		var p := Vector2(a).lerp(Vector2(b), float(i) / n).round()
		for y in brush:
			for x in brush: _put(int(p.x) + x - (brush >> 1), int(p.y) + y - (brush >> 1))
	_paint()

func _fill(p: Vector2i) -> void:
	if not _inside(p): return
	var from := p.y * map.w + p.x
	var layer: PackedByteArray = map.cells.duplicate()
	var marks: PackedByteArray = map.marks.duplicate()
	var q: Array[int] = [from]
	var seen := {from: true}
	while q.size():
		var k: int = q.pop_back()
		var c := k % map.w
		_put(c, floori(k / float(map.w)))
		for n in [k - 1 if c > 0 else -1, k + 1 if c < map.w - 1 else -1, k - map.w, k + map.w]:
			if n >= 0 and n < layer.size() and not seen.has(n) and layer[n] == layer[from] and marks[n] == marks[from]:
				seen[n] = true
				q.append(n)
	_paint()

# ---------- поле карты ----------
func fit() -> void:
	if view.size.x < 50: return # окно ещё не разложено
	zoom = clampf(minf((view.size.x - 24) / map.w, (view.size.y - 24) / map.d), 4, 60)
	off = (view.size - Vector2(map.w, map.d) * zoom) / 2
	view.queue_redraw()

func _zoom(k: float, at: Vector2) -> void:
	var z := clampf(zoom * k, 4, 60)
	off = at - (at - off) * z / zoom
	zoom = z
	view.queue_redraw()

func _cell(p: Vector2) -> Vector2i:
	return Vector2i(((p - off) / zoom).floor())

func _inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < map.w and c.y < map.d

func _area(a: Vector2i, b: Vector2i) -> Rect2i:
	var lo := a.min(b).clamp(Vector2i.ZERO, Vector2i(map.w - 1, map.d - 1))
	var hi := a.max(b).clamp(Vector2i.ZERO, Vector2i(map.w - 1, map.d - 1))
	return Rect2i(lo, hi - lo + Vector2i.ONE)

func _map_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed: fingers[e.index] = e.position
		else: fingers.erase(e.index)
		if fingers.size() == 2: _cancel()
		return
	if e is InputEventScreenDrag:
		if fingers.size() == 2 and fingers.has(e.index):
			var other: Vector2 = fingers.values()[0] if fingers.keys()[1] == e.index else fingers.values()[1]
			var was: Vector2 = fingers[e.index]
			fingers[e.index] = e.position
			off += (e.position - was) / 2
			_zoom(clampf(e.position.distance_to(other) / maxf(1, was.distance_to(other)), .8, 1.25), (e.position + other) / 2)
		return
	if fingers.size() > 1: return
	if e is InputEventMouseButton:
		var c := _cell(e.position)
		match e.button_index:
			MOUSE_BUTTON_WHEEL_UP: if e.pressed: _zoom(1.15, e.position)
			MOUSE_BUTTON_WHEEL_DOWN: if e.pressed: _zoom(1 / 1.15, e.position)
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE: drag = "pan" if e.pressed else ""
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					start = c
					last = c
					if tool == "hand": drag = "pan"
					else:
						_push()
						drag = tool
						if tool == "brush": _stroke(c, c)
						elif tool == "fill":
							_fill(c)
							drag = ""
							_refresh()
				else: _finish()
	elif e is InputEventMouseMotion:
		var c := _cell(e.position)
		if drag == "pan": off += e.relative
		elif drag == "brush" and c != last:
			_stroke(last, c)
		last = c
		if c != hover or drag != "":
			hover = c
			view.queue_redraw()

func _finish() -> void:
	if drag == "rect":
		var a := _area(start, last)
		for r in range(a.position.y, a.end.y):
			for c in range(a.position.x, a.end.x): _put(c, r)
	var done := drag in ["rect", "brush"]
	drag = ""
	if done:
		_refresh()
		var p := map.problems()
		say("Карта готова к игре" if p.is_empty() else ". ".join(p))

## Второй палец: это было движение карты, а не рисование
func _cancel() -> void:
	if drag in ["brush", "rect"] and undo.size(): map = undo.pop_back()
	drag = ""
	_refresh()

func _draw_map() -> void:
	if not img: return
	var sz := Vector2(map.w, map.d) * zoom
	view.draw_rect(Rect2(Vector2.ZERO, view.size), Color("04161c"))
	view.draw_texture_rect(img, Rect2(off, sz), false)
	if zoom > 9:
		var col := Color(0, 0, 0, .18)
		for c in map.w + 1: view.draw_line(off + Vector2(c * zoom, 0), off + Vector2(c * zoom, sz.y), col)
		for r in map.d + 1: view.draw_line(off + Vector2(0, r * zoom), off + Vector2(sz.x, r * zoom), col)
	if sym in [1, 3]: view.draw_line(off + Vector2(sz.x / 2, 0), off + Vector2(sz.x / 2, sz.y), Hud.CORAL, 2)
	if sym in [2, 3]: view.draw_line(off + Vector2(0, sz.y / 2), off + Vector2(sz.x, sz.y / 2), Hud.CORAL, 2)
	var font := get_theme_default_font()
	for m in range(1, 5):
		var n := 0
		var at := Vector2.ZERO
		for k in map.marks.size():
			if map.marks[k] == m:
				n += 1
				at += Vector2(k % map.w + .5, floori(k / float(map.w)) + .5)
		if n == 0: continue
		var s := Lang.t(["", "A", "B", "Атака", "Защита"][m])
		var fs := int(clampf(zoom * 1.3, 14, 40))
		var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var p := off + at / n * zoom + Vector2(-w / 2, fs * .35)
		view.draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Hud.DEEP)
		view.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Hud.SALT)
	if drag == "rect":
		var a := _area(start, last)
		view.draw_rect(Rect2(off + Vector2(a.position) * zoom, Vector2(a.size) * zoom), Color(Hud.CORAL, .45))
	elif _inside(hover) and tool != "hand":
		var n := brush if tool == "brush" else 1
		view.draw_rect(Rect2(off + Vector2(hover - Vector2i.ONE * (n >> 1)) * zoom, Vector2.ONE * zoom * n), Hud.CORAL, false, 2)

# ---------- окна ----------
func _build_panel() -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", hud.sb(Hud.SEA, 6, 22, 16))
	p.set_anchors_preset(PRESET_CENTER)
	p.grow_horizontal = GROW_DIRECTION_BOTH
	p.grow_vertical = GROW_DIRECTION_BOTH
	p.custom_minimum_size = Vector2(620, 0)
	p.visible = false
	pane.add_child(p)
	ui.panel = p
	var v := VBoxContainer.new()
	p.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	ui.title = hud.label(h, "", 26)
	ui.title.size_flags_horizontal = SIZE_EXPAND_FILL
	_btn(h, "Закрыть окно", func(): p.visible = false)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 400
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	ui.list = VBoxContainer.new()
	ui.list.size_flags_horizontal = SIZE_EXPAND_FILL
	sc.add_child(ui.list)

func _panel(kind: String) -> void:
	for c in ui.list.get_children(): c.queue_free()
	ui.panel.visible = true
	var l: Node = ui.list
	match kind:
		"new":
			ui.title.text = "Новая карта"
			_btn(l, "Простая заготовка 32 × 28", func(): _load(_room(32, 28)))
			_btn(l, "Большая заготовка 48 × 40", func(): _load(_room(48, 40)))
			_btn(l, "Сплошная застройка 32 × 28", func(): _load(MapData.blank(32, 28)))
			hud.label(l, "Текущую карту можно вернуть кнопкой «Отменить».", 16)
		"open":
			ui.title.text = "Открыть карту"
			for m in MapData.all():
				var h := HBoxContainer.new()
				l.add_child(h)
				var own := not MapData.is_builtin(m.id)
				var b := _btn(h, "%s, %d × %d%s" % [Lang.t(m.name), m.w, m.d, "" if own else Lang.t(" (копия встроенной)")], func():
					if not own:
						m.id = ""
						m.name = MapData.clean_name(Lang.t("Копия: %s") % Lang.t(m.name))
					_load(m))
				b.size_flags_horizontal = SIZE_EXPAND_FILL
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				if own:
					var x := _btn(h, "Удалить", func(): pass)
					x.pressed.connect(func():
						if x.text == "Удалить":
							x.text = "Точно удалить?"
							return
						MapData.remove(m.id)
						if map.id == m.id: map.id = ""
						maps_changed.emit()
						h.queue_free())
		"share":
			ui.title.text = "Обмен картами"
			_btn(l, "Скопировать код карты", func():
				DisplayServer.clipboard_set(map.to_code())
				say("Код карты скопирован. Отправьте его другу."))
			_btn(l, "Вставить код карты", func():
				var m := MapData.from_code(DisplayServer.clipboard_get())
				if m: _load(m)
				else: say("В буфере обмена нет кода карты"))
			hud.label(l, Lang.t("Общий сервер %s") % hud.opt.server, 18)
			ui.pw = hud._edit(l, "", "Пароль для загрузки, если нужен", 64)
			_btn(l, "Отправить карту на сервер", func():
				var p := map.problems()
				if p.size(): say(Lang.t("Сначала исправьте карту. ") + ". ".join(p))
				else:
					say("Отправляю...")
					net.put_map(hud.opt.server, map, hud.opt.name, ui.pw.text))
			_btn(l, "Показать карты сервера", func():
				say("Загружаю список...")
				net.list_maps(hud.opt.server))
			ui.shared = VBoxContainer.new()
			l.add_child(ui.shared)

func _server_maps(list: Array) -> void:
	if not visible or not ui.has("shared") or not is_instance_valid(ui.shared): return
	for c in ui.shared.get_children(): c.queue_free()
	say(Lang.t("Карт на сервере: %d") % list.size())
	for m in list.slice(0, 300):
		if not m is Dictionary or not m.has_all(["id", "name", "w", "d", "author"]): continue
		var b := _btn(ui.shared, Lang.t("%s, %d × %d, автор %s") % [str(m.name).left(28), int(m.w), int(m.d), str(m.author).left(16)], func(): net.get_map(hud.opt.server, str(m.id)))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT

# ---------- осмотр ----------
func _build_preview() -> void:
	var p := Control.new()
	p.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	p.visible = false
	add_child(p)
	ui.pv = p
	p.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseMotion and e.button_mask:
			if e.button_mask & MOUSE_BUTTON_MASK_RIGHT: eye_at += Vector3(-e.relative.x, 0, -e.relative.y).rotated(Vector3.UP, eye.x) * eye.z * .0015
			else:
				eye.x -= e.relative.x * .006
				eye.y = clampf(eye.y + e.relative.y * .006, .12, 1.5)
		elif e is InputEventMouseButton and e.pressed:
			if e.button_index == MOUSE_BUTTON_WHEEL_UP: eye.z = maxf(12, eye.z * .9)
			elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN: eye.z = minf(220, eye.z * 1.1))
	var h := HBoxContainer.new()
	h.position = Vector2(12, 12)
	p.add_child(h)
	_btn(h, "Вернуться к рисованию", _back, true)
	_btn(h, "Ближе", func(): eye.z = maxf(12, eye.z * .8))
	_btn(h, "Дальше", func(): eye.z = minf(220, eye.z * 1.25))

func _preview() -> void:
	pane.visible = false
	ui.pv.visible = true
	eye_at = Vector3(map.w, 0, map.d)
	eye.z = maxf(map.w, map.d) * 2.2
	preview.emit(map.copy())

func _back() -> void:
	pane.visible = true
	ui.pv.visible = false
	preview.emit(null)

func _unhandled_key_input(e: InputEvent) -> void:
	if not visible or not e.pressed: return
	if e.keycode == KEY_ESCAPE:
		if ui.pv.visible: _back()
		elif ui.panel.visible: ui.panel.visible = false
		else: close()
	elif e.ctrl_pressed and e.keycode == KEY_Z:
		if e.shift_pressed: _redo()
		else: _undo()
	elif e.ctrl_pressed and e.keycode == KEY_Y: _redo()
	elif e.ctrl_pressed and e.keycode == KEY_S: _save()
	else: return
	get_viewport().set_input_as_handled()
