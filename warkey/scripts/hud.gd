class_name Hud
extends CanvasLayer
## Меню, магазин, счёт, показатели, прицел, миникарта и сенсорные кнопки.

signal play_pressed(new_match: bool)
signal pause_pressed
signal shop_closed
signal left_room
signal map_chosen
signal editor_pressed

const SALT := Color("f6f2e9")
const SEA := Color("0c3f4d")
const DEEP := Color("072a34")
const CORAL := Color("ef5b36")
const TEAL := Color("14808c")
const CFG := "user://settings.cfg"

var game: Game
var view: View
var touch := false
var opt := {bots = 1, side = 1, sens = 10.0, vol = 7.0, mode = 0, name = "", server = Data.SHARED_SERVER, fov = 62.0, cross = 0, cross_size = 10.0,
	map = "port", keys = {}, sens_touch = 10.0, sens_scope = 28.0, invert = 0, crouch_t = 0, touch_ui = 0, pads = {}, pad_size = 100.0, pad_alpha = 60.0, lefty = 0, lens = 0, gfx = -1, people = 0, lang = 0,
	aim_t = 0, net_bots = 0, voice = 1, mic = "", voice_to = 0, voice_vol = 5.0}
var stat := {matches = 0, wins = 0, kills = 0, deaths = 0, heads = 0}
var net: Net
var voice: Voice
var room_local := true # новая комната: в своей сети или на сервере
const CROSS := ["f6f2e9", "7cff6b", "ffe14d", "ff5bd0"]
var ui := {} # именованные узлы
var root := Control.new()
var play_ui := Control.new()
var canvas := Control.new()
var pads := Control.new()
var msg_t := 0.0
var hit_t := 0.0
var hit_head := false
var hurt_t := 0.0
var arrows: Array = []
var map_tex: ImageTexture
# сенсор
var stick_id := -1
var stick_o := Vector2.ZERO
var stick_v := Vector2.ZERO
var look_ids := {}
var held := {} # id пальца -> кнопка
const LAN_WAIT := 10000 # столько мс игра из сети остаётся в списке без ответа
var found := {} # сервер -> {address, rooms, lan: когда отвечал в своей сети или 0, title}
var catalog := Catalog.new()
var browsing := false # ждём список с общего сервера: его молчание не повод прятать найденное в сети
var listing := false # в окне сети показан каталог, а не комнаты
var map_ids: Array = []
var rebind := "" # какое действие ждёт клавишу
var arrange := "" # какую сенсорную кнопку двигают

func sb(c: Color, r := 4, mx := 12.0, my := 4.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.content_margin_left = mx
	s.content_margin_right = mx
	s.content_margin_top = my
	s.content_margin_bottom = my
	return s

func label(p: Node, text := "", size := 18, c := SALT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return l

func button(p: Node, text: String, f: Callable, hot := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override("font_size", 24 if hot else 19)
	var c := CORAL if hot else SALT
	b.add_theme_stylebox_override("normal", sb(c, 4, 26))
	b.add_theme_stylebox_override("hover", sb(c.lightened(.15), 4, 26))
	b.add_theme_stylebox_override("pressed", sb(c.darkened(.15), 4, 26))
	var fo := sb(Color.TRANSPARENT, 4)
	fo.border_color = TEAL
	fo.set_border_width_all(3)
	b.add_theme_stylebox_override("focus", fo)
	for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: b.add_theme_color_override(s, Color.WHITE if hot else DEEP)
	b.pressed.connect(f)
	p.add_child(b)
	return b

func plate(preset: Control.LayoutPreset, off: Vector2, c := Color(DEEP, .78)) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(c))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_anchors_and_offsets_preset(preset)
	p.grow_horizontal = [Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN][int(p.anchor_left * 2)]
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN if p.anchor_top == 1.0 else Control.GROW_DIRECTION_END
	p.offset_left = off.x
	p.offset_right = off.x
	p.offset_top = off.y
	p.offset_bottom = off.y
	play_ui.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -4)
	p.add_child(v)
	return v

func setup(g: Game, v: View, n: Net) -> void:
	game = g
	net = n
	view = v
	var mobile := OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	if mobile: opt.voice = 3 # на телефоне палец нужен для стрельбы: кнопку голоса не держат, а нажимают
	var cf := ConfigFile.new()
	if cf.load(CFG) == OK:
		for k in opt:
			var val = cf.get_value("game", k, opt[k])
			if typeof(val) == typeof(opt[k]): opt[k] = val
		for k in stat: stat[k] = int(cf.get_value("stat", k, 0))
	Lang.use(int(opt.lang))
	if opt.name.strip_edges() in ["", "Игрок"]: opt.name = Lang.t("Игрок")
	# на компьютере сенсорных кругов нет, пока экрана не коснулись пальцем
	touch = [mobile, true, false][clampi(int(opt.touch_ui), 0, 2)]
	if int(opt.gfx) < 0: opt.gfx = 0 if mobile else 2
	Models.style = clampi(int(opt.people), 0, 2)
	Keys.load_from(opt.keys)
	var th := Theme.new()
	var bold := FontVariation.new()
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = .7
	th.default_font = bold
	root.theme = th
	for c in [root, play_ui, canvas, pads]:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	if mobile: _safe_area()
	root.add_child(play_ui)
	play_ui.add_child(canvas)
	canvas.draw.connect(_draw_canvas)
	_build_map()
	g.map_changed.connect(_build_map)
	_build_play()
	play_ui.add_child(pads)
	pads.draw.connect(_draw_pads)
	_build_shop()
	_build_menu()
	play_ui.visible = false
	g.message.connect(func(s: String, t: float):
		ui.msg.text = s
		msg_t = t)
	g.hit_mark.connect(func(h: bool):
		hit_t = .18
		hit_head = h)
	g.hurt_me.connect(func(y: float):
		hurt_t = .5
		if is_finite(y): arrows.append({yaw = y, t = 1.0}))
	g.killed.connect(_feed)
	g.talked.connect(func(e: Fighter, i: int): _line([[Lang.t(e.name) + ":", Color("ffd28a")], [Data.PHRASES[i], SALT]], false))
	g.round_started.connect(func():
		ui.shop.visible = false
		if ui.msg.text.begins_with("Ждём"): msg_t = 4.0
		for c in ui.feed.get_children(): c.queue_free())

## Вырезы экрана. Отступ одинаковый с двух сторон, чтобы прицел остался по центру.
func _safe_area() -> void:
	var win := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if win.x <= 0 or safe.size.x <= 0: return
	var k := get_viewport().get_visible_rect().size.x / win.x
	var x := clampf(maxf(safe.position.x, win.x - safe.end.x) * k, 0, 120)
	root.offset_left = x
	root.offset_right = -x

func set_touch(on: bool) -> void:
	touch = on
	release_touch()
	ui.keys.visible = not on

func set_quality(q: int) -> void:
	opt.gfx = q
	ui.opt_gfx.selected = q
	_save()

# ---------- игровой экран ----------
func _build_play() -> void:
	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.offset_top = 10
	top.add_theme_constant_override("separation", 0)
	play_ui.add_child(top)
	for a in [["us", TEAL], ["clock", DEEP], ["them", CORAL]]:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", sb(a[1], 0))
		p.custom_minimum_size.x = 92
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", -5)
		p.add_child(vb)
		ui[a[0]] = label(vb, "", 30)
		ui[a[0] + "_n"] = label(vb, "", 14)
		for l in vb.get_children(): l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		top.add_child(p)
	var vit := plate(Control.PRESET_BOTTOM_LEFT, Vector2(12, -12))
	ui.vit = vit.get_parent()
	ui.cash = label(vit, "", 24, Color("ffd28a"))
	ui.hp = label(vit, "", 30)
	ui.ar = label(vit, "", 19)
	var am := plate(Control.PRESET_BOTTOM_RIGHT, Vector2(-12, -12))
	ui.am = am.get_parent()
	ui.wn = label(am, "", 18)
	ui.mag = label(am, "", 34)
	ui.gr = label(am, "", 16)
	for l in am.get_children(): l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui.feed = VBoxContainer.new()
	ui.feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	ui.feed.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ui.feed.offset_right = -76
	ui.feed.offset_top = 10
	play_ui.add_child(ui.feed)
	ui.msg = label(play_ui, "", 42)
	ui.msg.add_theme_color_override("font_outline_color", DEEP)
	ui.msg.add_theme_constant_override("outline_size", 10)
	ui.msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.msg.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	ui.msg.offset_top = 150
	var tip := plate(Control.PRESET_CENTER_BOTTOM, Vector2(0, -190))
	ui.tip_p = tip.get_parent()
	ui.tip = label(tip, "", 20)
	var b := button(play_ui, "II", func(): pause_pressed.emit())
	b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	b.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	b.offset_right = -10
	b.offset_left = -62
	b.offset_top = 10
	b.focus_mode = Control.FOCUS_NONE
	var sp := plate(Control.PRESET_TOP_LEFT, Vector2(12, 172))
	ui.voice_p = sp.get_parent()
	ui.voice_l = label(sp, "", 17, Color("b9f5a8"))
	ui.talk = HBoxContainer.new()
	ui.talk.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	ui.talk.grow_horizontal = Control.GROW_DIRECTION_BOTH
	ui.talk.offset_top = 110
	ui.talk.visible = false
	play_ui.add_child(ui.talk)
	for i in Data.PHRASES.size(): button(ui.talk, "", func(): say(i)).focus_mode = Control.FOCUS_NONE
	_say_names()
	ui.score_p = PanelContainer.new()
	ui.score_p.add_theme_stylebox_override("panel", sb(Color(DEEP, .95), 6, 24, 16))
	ui.score_p.set_anchors_preset(Control.PRESET_CENTER)
	ui.score_p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	ui.score_p.grow_vertical = Control.GROW_DIRECTION_BOTH
	ui.score_p.visible = false
	play_ui.add_child(ui.score_p)
	ui.score = GridContainer.new()
	ui.score.columns = 4
	ui.score.add_theme_constant_override("h_separation", 44)
	ui.score_p.add_child(ui.score)

func _say_names() -> void:
	for i in Data.PHRASES.size(): ui.talk.get_child(i).text = "%d  %s" % [i + 1, Lang.t(Data.PHRASES[i])]

func show_score(on: bool) -> void:
	ui.score_p.visible = on
	if not on: return
	for c in ui.score.get_children(): c.queue_free()
	for q in 2:
		var col := Color("ffab8f") if game.side(game.ents[q * 5]) else Color("7fe0e4")
		for s in ["Атака" if game.side(game.ents[q * 5]) else "Защита", "Убийства", "Смерти", "Деньги"]: label(ui.score, s, 18, col)
		var a := game.ents.filter(func(e): return e.sq == q and not e.absent)
		a.sort_custom(func(x, y): return x.kills > y.kills)
		for e in a:
			var c := Color("ffd28a") if e == game.me else Color(SALT, 1.0 if e.alive else .5)
			for s in [e.name, str(e.kills), str(e.deaths), "" if q != game.me.sq or game.free_buy() else str(e.money)]: label(ui.score, s, 20, c)

func _feed(by: Fighter, v: Fighter, k: String, head: bool) -> void:
	var col := func(e): return Color("ffab8f") if game.side(e) else Color("7fe0e4")
	var a := []
	if by and by != v: a.append([by.name, col.call(by)])
	var gun := Lang.t(Data.WP[k].n if Data.WP.has(k) else "Заряд")
	a.append([Lang.t("%s в голову") % gun if head else gun, SALT])
	a.append([v.name, col.call(v)])
	_line(a, by == game.me)
	if by == game.me and by != v:
		stat.kills += 1
		if head: stat.heads += 1
	if v == game.me: stat.deaths += 1

## Строка в ленте событий: [[текст, цвет], ...]
func _line(parts: Array, mine: bool) -> void:
	var p := PanelContainer.new()
	var s := sb(Color(DEEP, .8), 3, 10, 1)
	if mine:
		s.border_color = SALT
		s.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", s)
	p.size_flags_horizontal = Control.SIZE_SHRINK_END
	var h := HBoxContainer.new()
	p.add_child(h)
	for x in parts: label(h, x[0], 17, x[1])
	ui.feed.add_child(p)
	if ui.feed.get_child_count() > 5: ui.feed.get_child(0).queue_free()
	p.create_tween().tween_callback(p.queue_free).set_delay(6.0)

func update(dt: float) -> void:
	var me := game.me
	ui.us.text = str(game.score[me.sq])
	ui.them.text = str(game.score[1 - me.sq])
	ui.us_n.text = Lang.t("живы %d") % game.ents.filter(func(e): return e.alive and e.sq == me.sq).size()
	ui.them_n.text = Lang.t("живы %d") % game.ents.filter(func(e): return e.alive and e.sq != me.sq).size()
	var s := maxi(0, ceili(game.t))
	ui.clock.text = "Заряд" if game.phase == "planted" else "Ждём" if game.phase == "warm" else "%d:%02d" % [floori(s / 60.0), s % 60]
	ui.clock_n.text = Lang.t("%d мс") % net.ping_ms if net.online() else ("убийства" if game.is_dm() else "тренировка" if game.phase == "warm" else Lang.t("раунд %d") % game.round_n)
	ui.hp.text = Lang.t("Здоровье %d") % me.hp
	ui.ar.text = Lang.t("Броня %d, шлем" if me.helm and me.armor else "Броня %d") % me.armor
	ui.cash.text = Lang.t("%d р.") % me.money
	ui.cash.visible = not game.free_buy()
	var w = me.weps[me.cur] if me.cur < 2 else null
	ui.wn.text = Data.WP[me.gun_id()].n
	ui.mag.text = ("..." if me.rl > 0.0 else str(w.mag)) + " / " + str(w.res) if w else ""
	ui.mag.visible = w != null
	var gr: PackedStringArray = []
	if me.he: gr.append(Lang.t("осколочная"))
	if me.sm: gr.append(Lang.t("дым"))
	if game.bomb.who == me and game.bomb.st == "held": gr.append(Lang.t("заряд у вас"))
	ui.gr.text = ", ".join(gr)
	ui.gr.visible = gr.size() > 0
	msg_t -= dt
	if msg_t <= 0.0: ui.msg.text = ""
	hit_t -= dt
	hurt_t -= dt
	for a in arrows: a.t -= dt
	arrows = arrows.filter(func(a): return a.t > 0.0)
	var tip := ""
	var hand := Lang.t("Действие") if touch else Keys.label("use")
	if not me.alive: tip = (Lang.t("Наблюдение: %s. ") % Lang.t(view.watched.name) if view.watched else "") + (Lang.t("Коснитесь, чтобы сменить") if touch else Lang.t("%s: следующий") % Keys.label("jump"))
	elif me.use_mode != "": tip = Lang.t("Держите %s, чтобы заложить" if me.use_mode == "plant" else "Держите %s, чтобы обезвредить") % hand
	elif game.drop_near(me) >= 0: tip = Lang.t("%s: взять %s") % [hand, Lang.t(Data.WP[game.drops[game.drop_near(me)].w.k].n)]
	elif game.phase == "freeze": tip = "Купите оружие" if touch else Lang.t("%s: открыть магазин") % Keys.label("shop")
	ui.tip.text = tip
	ui.tip_p.visible = tip != ""
	var who: PackedStringArray = []
	if voice and net.online():
		if voice.talking: who.append(Lang.t("Вы говорите"))
		elif get_parent().voice_on and voice.mic.playing: who.append(Lang.t("Микрофон включён"))
		for e in game.ents: if e != me and voice.is_heard(e.idx): who.append(Lang.t("%s говорит") % e.name)
	ui.voice_l.text = "\n".join(who)
	ui.voice_p.visible = who.size() > 0
	ui.voice_p.position = Vector2(12, 300 if touch else 172)
	# на сенсорном экране углы заняты кнопками
	if touch:
		ui.vit.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		ui.vit.position = Vector2(12, 172)
		ui.vit.grow_vertical = Control.GROW_DIRECTION_END
		ui.am.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		ui.am.grow_horizontal = Control.GROW_DIRECTION_BOTH
		ui.am.grow_vertical = Control.GROW_DIRECTION_BEGIN
		ui.am.offset_bottom = -10
		ui.am.offset_top = -10
	elif ui.am.grow_horizontal != Control.GROW_DIRECTION_BEGIN:
		ui.vit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)
		ui.vit.grow_vertical = Control.GROW_DIRECTION_BEGIN
		ui.am.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
		ui.am.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pads.visible = touch and not ui.shop.visible
	canvas.queue_redraw()
	pads.queue_redraw()

func _build_map() -> void:
	var im := Image.create(Grid.W, Grid.D, false, Image.FORMAT_RGBA8)
	var g := game.grid
	for r in Grid.D:
		for c in Grid.W:
			var h := g.at(c, r)
			var s := g.site[Grid.id(c, r)]
			if g.over(c, r) < Grid.NO: # внутри дома: пол, окно, мебель
				im.set_pixel(c, r, Color("a9b4b1") if h == 0.0 else (Color("7fb6c4") if h == 1.1 else Color("8a6a48")))
				continue
			im.set_pixel(c, r, Color(DEEP, .75) if h > 2 and not g.crate.has(Grid.id(c, r)) else (Color("b98b52") if h > 0 else (Color("e98f74") if s == 1 else (Color("6fb7bb") if s else Color("d9d3c4")))))
	im.resize(Grid.W * 4, Grid.D * 4, Image.INTERPOLATE_NEAREST)
	map_tex = ImageTexture.create_from_image(im)

func _draw_canvas() -> void:
	var me := game.me
	if not me: return
	var sz := canvas.size
	var mid := sz / 2
	var font := root.theme.default_font
	if me.optic():
		var r := sz.y * .43
		if int(opt.lens) == 1: # классическая оптика с чёрными краями
			var out := sz.length()
			canvas.draw_arc(mid, r + out / 2, 0, TAU, 96, Color("020a0d"), out)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			canvas.draw_line(mid + d * 14, mid + d * r, Color(0, 0, 0, .55), 2.5)
			canvas.draw_line(mid + d * 14, mid + d * r * .5, Color(SALT, .8), 1)
		canvas.draw_circle(mid, 2.5, CORAL)
	elif me.alive and me.scoped: # оружие у глаз: точка вместо перекрестия
		canvas.draw_circle(mid, 4.0, Color(0, 0, 0, .6))
		canvas.draw_circle(mid, 2.5, CORAL)
	elif me.alive and me.gun_id() != "tsaplya":
		var g := 4.0 + tan(minf(game.spread(me), .2)) / tan(deg_to_rad(view.cam.fov / 2)) * mid.y
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			canvas.draw_line(mid + d * (g - 1), mid + d * (g + opt.cross_size + 1), Color(0, 0, 0, .7), 4)
			canvas.draw_line(mid + d * g, mid + d * (g + opt.cross_size), Color(CROSS[int(opt.cross)]), 2)
	if hit_t > 0.0:
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]: canvas.draw_line(mid + d * 7, mid + d * 15, CORAL if hit_head else Color.WHITE, 2.5)
	for a in arrows:
		var d := Vector2.UP.rotated(-wrapf(a.yaw - me.yaw, -PI, PI))
		var o := d.orthogonal()
		canvas.draw_colored_polygon([mid + d * 160, mid + d * 138 + o * 42, mid + d * 138 - o * 42], Color(CORAL, a.t))
	var red := maxf(hurt_t * 1.4, .3 if me.alive and me.hp < 25 else 0.0)
	if red > 0.0:
		for i in 10: canvas.draw_rect(Rect2(Vector2.ONE * i * 9, sz - Vector2.ONE * i * 18), Color(.77, .13, .04, red * (1 - i / 10.0) * .6), false, 9)
	if me.alive and me.use > 0.0:
		var r := Rect2(mid + Vector2(-130, 70), Vector2(260, 14))
		canvas.draw_rect(r, Color(DEEP, .85))
		r.size.x *= me.use / me.use_need
		canvas.draw_rect(r, CORAL)
	# миникарта
	var o := Vector2(12, 10)
	var k := minf(185.0 / (Grid.W * 2), 152.0 / (Grid.D * 2))
	canvas.draw_texture_rect(map_tex, Rect2(o, Vector2(Grid.W, Grid.D) * 2 * k), false)
	for i in game.grid.plans:
		var p := game.grid.center(game.grid.mid(game.grid.sites[i - 1]))
		canvas.draw_string(font, o + Vector2(p.x, p.z) * k + Vector2(-7, 7), "AB"[i - 1], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, DEEP)
	var at := func(p: Vector3) -> Vector2: return o + Vector2(p.x, p.z) * k
	for s in game.smokes: canvas.draw_circle(at.call(s.p), 6, Color("8a9a9acc"))
	for e in game.ents:
		if not e.alive or e == me: continue
		if e.sq == me.sq: canvas.draw_circle(at.call(e.pos), 4, Color("0d8c98"))
		elif game.now - e.seen < 1.5: canvas.draw_circle(at.call(e.pos), 4, Color("e0331a"))
	var b: Dictionary = game.bomb
	if b.st == "planted" or (b.st == "drop" and game.side(me) == 1): canvas.draw_rect(Rect2(at.call(b.p) - Vector2(4, 4), Vector2(8, 8)), Color("ffb300"))
	if me.alive:
		var p: Vector2 = at.call(me.pos)
		var t := PackedVector2Array()
		for q in [Vector2(0, -8), Vector2(6, 6), Vector2(-6, 6)]: t.append(p + q.rotated(-me.yaw))
		canvas.draw_colored_polygon(t, Color.WHITE)
		t.append(t[0])
		canvas.draw_polyline(t, DEEP, 1.5)

# ---------- сенсорные кнопки ----------
func _pad_list(all := false) -> Array: ## [имя, подпись, центр, радиус]
	var s := pads.size
	var a := [["fire", "Огонь", s - Vector2(120, 190), 62], ["jump", "Прыжок", s - Vector2(80, 72), 42], ["crouch", "Сесть", s - Vector2(190, 66), 42],
		["reload", "Зарядить", s - Vector2(240, 290), 42], ["use", "Действие", s - Vector2(90, 320), 42], ["next", "Оружие", s - Vector2(262, 176), 42]]
	a.append(["talk", "Фраза", Vector2(360, 56), 42])
	var me := game.me
	if all or me.he or me.sm: a.append(["nade", "Граната", s - Vector2(350, 240), 42])
	if all or me.cur < 2: a.append(["zoom", "Прицел", s - Vector2(300, 80), 42])
	if all or (net.online() and int(opt.voice) in [1, 3]): a.append(["voice", "Голос", Vector2(458, 56), 42])
	if all or (game.buy_t > 0.0 and me.alive): a.append(["shop", "Купить", Vector2(262, 56), 42])
	for p in a:
		p[1] = Lang.t(p[1])
		if int(opt.lefty) and not p[0] in ["talk", "shop", "voice"]: p[2].x = s.x - p[2].x
		if opt.pads.get(p[0]) is Vector2: p[2] = opt.pads[p[0]] * s
		p[3] *= opt.pad_size / 100.0
		p[2] = p[2].clamp(Vector2.ONE * p[3], s - Vector2.ONE * p[3])
	return a

func _draw_pads() -> void:
	if game.me: _pads_on(pads, false)

func _pads_on(pads: Control, all: bool) -> void:
	var font := root.theme.default_font
	var al: float = opt.pad_alpha / 100.0
	for p in _pad_list(all):
		var on: bool = arrange == p[0] if all else held.values().has(p[0]) or (p[0] == "voice" and voice and (voice.talking or get_parent().voice_on)) or (p[0] == "crouch" and game.me.in_crouch)
		pads.draw_circle(p[2], p[3], Color(CORAL, minf(1, al + .3) if on else minf(1, al + .1)) if p[0] == "fire" or on else Color(DEEP, al))
		pads.draw_arc(p[2], p[3], 0, TAU, 40, Color(SALT, .6), 2)
		var w := font.get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		pads.draw_string(font, p[2] + Vector2(-w / 2, 5), p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, SALT)
	var o := stick_o if stick_id >= 0 else Vector2(pads.size.x - 150 if int(opt.lefty) else 150.0, pads.size.y - 150)
	pads.draw_arc(o, 75, 0, TAU, 48, Color(SALT, .45), 2)
	pads.draw_circle(o + stick_v * 50, 32, Color(SALT, .55))

## Возвращает смещение обзора в пикселях
func touch_event(e: InputEvent) -> Vector2:
	var at: Vector2 = e.position - pads.global_position
	if e is InputEventScreenTouch:
		if e.pressed:
			for p in _pad_list():
				if at.distance_to(p[2]) <= p[3] + 6.0:
					held[e.index] = p[0]
					_pad(p[0], true)
					if p[0] == "fire": look_ids[e.index] = true
					return Vector2.ZERO
			if at.y < 70 and at.x > pads.size.x - 76: return Vector2.ZERO
			if ui.talk.visible and ui.talk.get_global_rect().has_point(e.position): return Vector2.ZERO
			if not game.me.alive: view.spec += 1
			elif (at.x > pads.size.x * .58 if int(opt.lefty) else at.x < pads.size.x * .42) and stick_id < 0:
				stick_id = e.index
				stick_o = at
			else: look_ids[e.index] = true
		else:
			if held.has(e.index): _pad(held[e.index], false)
			held.erase(e.index)
			look_ids.erase(e.index)
			if e.index == stick_id:
				stick_id = -1
				stick_v = Vector2.ZERO
	elif e is InputEventScreenDrag:
		if e.index == stick_id: stick_v = ((at - stick_o) / 75.0).limit_length(1.0)
		elif look_ids.has(e.index): return e.relative
	return Vector2.ZERO

func _pad(k: String, on: bool) -> void:
	var me := game.me
	match k:
		"fire":
			me.in_fire = on
			if on: me.in_trig = true
		"jump": me.in_jump = on
		"use":
			me.in_use = on
			if on and me.alive: game.act("pick")
	if on and k == "talk":
		ui.talk.visible = not ui.talk.visible
		ui.talk.position.y = root.size.y / 2 - 120 # выше кнопок, чтобы не мешали друг другу
	if not on or not me.alive: return
	match k:
		"crouch": me.in_crouch = not me.in_crouch
		"reload": game.act("reload")
		"next": game.act("cycle", 1)
		"nade": game.act("select", 4 if (me.cur == 3 and me.sm) or not me.he else 3)
		"zoom": game.act("scope")
		"shop": toggle_shop()

func release_touch() -> void:
	held.clear()
	look_ids.clear()
	stick_id = -1
	stick_v = Vector2.ZERO

# ---------- магазин ----------
func _build_shop() -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(Color(DEEP, .96), 6, 20, 14))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.visible = false
	root.add_child(p)
	ui.shop = p
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	label(h, "Арсенал", 34).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.shop_cash = label(h, "", 28, Color("ffd28a"))
	h.add_theme_constant_override("separation", 24)
	button(h, "Закрыть", toggle_shop)
	ui.goods = GridContainer.new()
	ui.goods.columns = 4
	ui.goods.add_theme_constant_override("h_separation", 8)
	ui.goods.add_theme_constant_override("v_separation", 8)
	v.add_child(ui.goods)
	for k in Data.SHOP:
		var b := button(ui.goods, "", func():
			game.act("buy", k))
		b.set_meta("k", k)
		b.custom_minimum_size = Vector2(268, 88)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 17)
		for s in ["normal", "hover", "pressed", "disabled"]: b.add_theme_stylebox_override(s, sb({"normal": Color("114d5c"), "hover": TEAL, "pressed": CORAL, "disabled": Color("0d3540")}[s], 4, 14))
		for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: b.add_theme_color_override(s, SALT)
		b.add_theme_color_override("font_disabled_color", Color(SALT, .5))

func fill_shop() -> void:
	ui.shop_cash.text = "Всё бесплатно" if game.free_buy() else Lang.t("%d р.") % game.me.money
	for b in ui.goods.get_children():
		var k: String = b.get_meta("k")
		var d := Data.item(k)
		var own := game.owns(game.me, k)
		b.text = "%s   %s\n%s" % [Lang.t(d.n), Lang.t("уже есть") if own else ("" if game.free_buy() else str(d.price)), Lang.t(d.d)]
		b.disabled = own or (not game.free_buy() and game.me.money < d.price) or (k == "kit" and game.side(game.me) == 1)

func toggle_shop() -> void:
	if ui.shop.visible:
		ui.shop.visible = false
		shop_closed.emit()
	elif not game.me.alive or game.buy_t <= 0.0 or game.phase == "end": game.message.emit("Время покупок вышло", 1.5)
	else:
		fill_shop()
		release_touch()
		ui.shop.visible = true

# ---------- меню ----------
func _build_menu() -> void:
	var m := Control.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(m)
	ui.menu = m
	var bg := TextureRect.new()
	var gt := GradientTexture2D.new()
	gt.gradient = Gradient.new()
	gt.gradient.offsets = PackedFloat32Array([0, .34, .7])
	gt.gradient.colors = PackedColorArray([SEA, SEA, Color(SEA, 0)])
	bg.texture = gt
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.offset_left = -130
	bg.offset_right = 130
	m.add_child(bg)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	v.offset_left = 64
	v.offset_right = 614
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	ui.title = label(v, "WARKEY", 76)
	ui.sub = label(v, "Ключ от боя у тебя. Заложи заряд или не дай его взорвать.", 19)
	ui.sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 20)
	g.add_theme_constant_override("v_separation", 10)
	v.add_child(g)
	for a in [["Режим", "mode", Data.MODE_IDS.map(func(i): return Data.MODES[i].n)], ["Карта", "map", []], ["Боты", "bots", ["Новички", "Обычные", "Опытные", "Без ботов"]], ["Начать за", "side", ["Защиту", "Атаку"]]]:
		label(g, a[0], 19)
		var o := OptionButton.new()
		for s in a[2]: o.add_item(s)
		if a[1] != "map": o.selected = int(opt[a[1]])
		o.clip_text = true
		o.custom_minimum_size = Vector2(300, 46)
		o.add_theme_font_size_override("font_size", 18)
		for s in ["normal", "hover", "pressed"]: o.add_theme_stylebox_override(s, sb(DEEP))
		o.item_selected.connect(func(i: int):
			opt[a[1]] = map_ids[i] if a[1] == "map" else i
			_save()
			if a[1] == "map": map_chosen.emit())
		g.add_child(o)
		ui["m_" + a[1]] = o
		if a[1] == "mode":
			o.item_selected.connect(func(i: int): ui.mode_d.text = Data.MODES[Data.MODE_IDS[i]].d)
			label(g, "")
			ui.mode_d = label(g, Data.MODES[Data.MODE_IDS[int(opt.mode)]].d, 15, Color(SALT, .8))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	ui.go = button(h, "Играть", func(): play_pressed.emit(false), true)
	ui.again = button(h, "Новый матч", func(): play_pressed.emit(true))
	ui.again.visible = false
	var h2 := HBoxContainer.new()
	h2.add_theme_constant_override("separation", 10)
	v.add_child(h2)
	ui.net_b = button(h2, "Игра по сети", func():
		ui.set_p.visible = false
		ui.room_p.visible = false
		ui.net_p.visible = not ui.net_p.visible
		if ui.net_p.visible: _search())
	ui.net_b.visible = not OS.has_feature("web") # в браузере нет обычных TCP-соединений
	button(h2, "Настройки", func():
		ui.net_p.visible = false
		ui.room_p.visible = false
		ui.set_p.visible = not ui.set_p.visible)
	ui.ed = button(h2, "Редактор карт", func(): editor_pressed.emit())
	# язык под рукой, чтобы его нашёл и тот, кто не читает по-русски
	var lg := OptionButton.new()
	for s in Lang.NAMES: lg.add_item(s)
	for s in ["normal", "hover", "pressed"]: lg.add_theme_stylebox_override(s, sb(DEEP))
	lg.custom_minimum_size = Vector2(190, 46)
	lg.add_theme_font_size_override("font_size", 18)
	lg.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	lg.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	lg.offset_right = -40
	lg.offset_top = 16
	lg.item_selected.connect(_language)
	m.add_child(lg)
	ui.lang_top = lg
	# игра в домашней сети нашлась сама
	ui.lan = button(m, "", func():
		ui.set_p.visible = false
		ui.net_p.visible = true
		_search(), true)
	ui.lan.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ui.lan.add_theme_font_size_override("font_size", 18)
	ui.lan.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	ui.lan.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ui.lan.offset_right = -242
	ui.lan.offset_top = 16
	ui.lan.visible = false
	ui.leave = button(h, "Покинуть", func(): left_room.emit())
	ui.leave.visible = false
	button(h, "Выход", func(): get_tree().quit()).visible = not OS.has_feature("web")
	ui.stat = label(v, "", 15, Color("ffd28a"))
	ui.keys = label(v, "Все клавиши можно посмотреть и поменять в настройках. F11: весь экран, Esc: пауза.", 15, Color(SALT, .8))
	ui.keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui.keys.visible = not touch
	_build_side(m)
	fill_maps()
	_apply()
	_show_stat()

func _save() -> void:
	var cf := ConfigFile.new()
	for k in opt: cf.set_value("game", k, opt[k])
	for k in stat: cf.set_value("stat", k, stat[k])
	cf.save(CFG)
	_apply()

func _apply() -> void:
	view.fov_base = opt.fov
	if view.quality != int(opt.gfx): view.set_quality(clampi(int(opt.gfx), 0, 2))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(.0001, opt.vol / 10.0)))

func show_menu(title: String, sub: String, can_resume: bool) -> void:
	ui.title.text = title
	ui.sub.text = sub
	ui.go.text = "Продолжить" if can_resume else "Играть"
	ui.again.visible = can_resume and not net.online()
	ui.leave.visible = net.online()
	ui.net_b.visible = not net.online() and not OS.has_feature("web")
	ui.ed.visible = not net.online()
	for k in ["mode", "map", "bots", "side"]: ui["m_" + k].disabled = net.online()
	_players()
	ui.net_p.visible = false
	ui.room_p.visible = false
	ui.set_p.visible = false
	_show_stat()
	_save()
	ui.menu.visible = true
	ui.shop.visible = false
	play_ui.visible = false
	show_score(false)
	release_touch()

func show_play() -> void:
	ui.menu.visible = false
	play_ui.visible = true

func fill_maps() -> void:
	ui.m_map.clear()
	map_ids.clear()
	for m in MapData.all():
		if not m.problems().is_empty(): continue # недоделанные карты видны только в редакторе
		map_ids.append(m.id)
		ui.m_map.add_item(m.name)
	if not map_ids.has(opt.map): opt.map = "port"
	ui.m_map.selected = map_ids.find(opt.map)

func choose_map(id: String) -> void:
	opt.map = id
	fill_maps()
	_save()

func say(i: int) -> void:
	ui.talk.visible = false
	game.act("talk", i)

func match_done(win: bool) -> void:
	stat.matches += 1
	if win: stat.wins += 1

func _show_stat() -> void:
	ui.stat.text = "" if stat.matches + stat.kills == 0 else Lang.t("Матчей %d, побед %d. Убийств %d, из них в голову %d, смертей %d.") % [stat.matches, stat.wins, stat.kills, stat.heads, stat.deaths]

# ---------- сеть и настройки ----------
func _side_panel(m: Control, title: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(Color(DEEP, .95), 6, 22, 16))
	p.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.offset_right = -40
	p.custom_minimum_size = Vector2(580, 0)
	p.visible = false
	m.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	label(v, title, 30)
	return v

func _edit(p: Node, text: String, hint: String, limit: int, f := Callable()) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.max_length = limit
	e.custom_minimum_size = Vector2(0, 46)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", 18)
	e.add_theme_stylebox_override("normal", sb(SEA))
	if f.is_valid(): e.text_changed.connect(f)
	p.add_child(e)
	return e

func _build_side(m: Control) -> void:
	var v := _side_panel(m, "Игра по сети")
	ui.net_p = v.get_parent()
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	v.add_child(g)
	label(g, "Ваше имя", 18)
	_edit(g, opt.name, "Игрок", 16, func(s: String):
		opt.name = s
		_save())
	label(g, "Адрес сервера", 18)
	ui.addr = _edit(g, opt.server, "адрес:7777", 80, func(s: String):
		opt.server = s
		_save())
	label(g, "Пароль комнаты", 18)
	ui.pw = _edit(g, "", "если нужен", 32)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	button(h, "Найти комнаты", _search).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button(h, "Серверы", func():
		listing = true
		catalog.refresh()).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(catalog)
	catalog.changed.connect(func(t: String): if listing: _servers(t))
	h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	button(h, "Создать на сервере", func(): _new_room(false), true).add_theme_font_size_override("font_size", 19)
	button(h, "Создать в своей сети", func(): _new_room(true), true).add_theme_font_size_override("font_size", 19)
	ui.net_s = label(v, "", 17, Color("ffd28a"))
	ui.net_s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 130)
	v.add_child(sc)
	ui.rooms = VBoxContainer.new()
	ui.rooms.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(ui.rooms)
	net.rooms_changed.connect(func(list: Array, address: String, sid: String):
		var k := sid if sid != "" else address
		found[k] = {address = address, rooms = list, lan = found[k].lan if found.has(k) else 0, title = ""}
		_rooms())
	net.lan_found.connect(_lan)
	net.failed.connect(func(t: String):
		if browsing and found.size(): pass
		else: ui.net_s.text = t
		browsing = false)
	net.notice.connect(func(t: String):
		_line([[t, SALT]], false)
		_players())

	_build_room(m)
	v = _side_panel(m, "Настройки")
	ui.set_p = v.get_parent()
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	var pages := []
	var heads := []
	for t in ["Игра", "Управление", "Клавиши", "Сенсор", "Голос"]:
		var box := ScrollContainer.new()
		box.custom_minimum_size = Vector2(0, 430)
		box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		box.visible = pages.is_empty()
		v.add_child(box)
		g = GridContainer.new()
		g.columns = 2
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_theme_constant_override("h_separation", 24)
		g.add_theme_constant_override("v_separation", 8)
		box.add_child(g)
		var i := pages.size()
		pages.append(box)
		heads.append(button(tabs, t, func():
			rebind = ""
			for q in pages.size():
				pages[q].visible = q == i
				heads[q].modulate = Color("ffb59f") if q == i else Color.WHITE))
		heads[i].custom_minimum_size.y = 44
		heads[i].add_theme_font_size_override("font_size", 17)
		for s in ["normal", "hover", "pressed"]: heads[i].add_theme_stylebox_override(s, sb({"normal": SALT, "hover": Color.WHITE, "pressed": SALT.darkened(.15)}[s], 4, 13))
		if i == 0: heads[i].modulate = Color("ffb59f")
	g = pages[0].get_child(0)
	ui.opt_lang = _choice(g, "Язык / Language", "lang", Lang.NAMES)
	ui.opt_lang.item_selected.connect(_language)
	ui.lang_top.selected = ui.opt_lang.selected
	_choice(g, "Бойцы", "people", ["Объёмные", "Кубические", "Простые"]).item_selected.connect(func(i: int):
		Models.style = i
		view.dress())
	ui.opt_gfx = _choice(g, "Графика", "gfx", ["Быстрая", "Средняя", "Красивая"])
	_slider(g, "Громкость", "vol", 0, 10)
	_slider(g, "Угол обзора", "fov", 52, 80)
	_choice(g, "Цвет прицела", "cross", ["Белый", "Зелёный", "Жёлтый", "Розовый"])
	_slider(g, "Размер прицела", "cross_size", 4, 20)
	_choice(g, "Оптика", "lens", ["Без чёрного круга", "С чёрным кругом"])
	g = pages[1].get_child(0)
	_slider(g, "Чувствительность мыши", "sens", 2, 30)
	_slider(g, "Чувствительность пальца", "sens_touch", 2, 30)
	_slider(g, "Чувствительность в оптике", "sens_scope", 10, 100)
	_choice(g, "Вертикаль", "invert", ["Обычная", "Перевёрнутая"])
	_choice(g, "Присед", "crouch_t", ["Пока держу", "По нажатию"])
	_choice(g, "Прицеливание", "aim_t", ["По нажатию", "Пока держу"])
	g = pages[2].get_child(0)
	ui.binds = {}
	for a in Keys.ACTIONS:
		label(g, a[1], 18).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var b := button(g, "", func():
			rebind = a[0]
			_binds())
		b.custom_minimum_size = Vector2(230, 40)
		b.focus_mode = Control.FOCUS_NONE
		ui.binds[a[0]] = b
	label(g, "", 18)
	button(g, "Вернуть как было", func():
		Keys.reset()
		_keep_keys())
	_binds()
	g = pages[3].get_child(0)
	_choice(g, "Кнопки на экране", "touch_ui", ["Когда играю пальцами", "Всегда", "Никогда"]).item_selected.connect(func(i: int):
		if i: set_touch(i == 1)
		else: set_touch(OS.has_feature("mobile")))
	_choice(g, "Стрельба", "lefty", ["Правой рукой", "Левой рукой"])
	_slider(g, "Размер кнопок, %", "pad_size", 70, 150)
	_slider(g, "Плотность кнопок, %", "pad_alpha", 15, 90)
	label(g, "Расположение", 18)
	button(g, "Расставить кнопки", func(): ui.arr.visible = true)
	_build_arrange(m)
	g = pages[4].get_child(0)
	_choice(g, "Голосовой чат", "voice", ["Выключен", "Держать кнопку", "Всегда включён", "Кнопка включает и выключает"])
	if not OS.has_feature("mobile"): _mic_list(g)
	_choice(g, "Кто меня слышит", "voice_to", ["Моя команда", "Все"])
	_slider(g, "Громкость голосов", "voice_vol", 0, 10)
	label(g, "Микрофон", 18)
	ui.mic_b = button(g, "Проверить микрофон", _mic_test)
	label(g, "", 18)
	ui.mic_v = ProgressBar.new()
	ui.mic_v.show_percentage = false
	ui.mic_v.custom_minimum_size = Vector2(250, 14)
	ui.mic_v.add_theme_stylebox_override("background", sb(SEA, 4, 0, 0))
	ui.mic_v.add_theme_stylebox_override("fill", sb(Color("7cff6b"), 4, 0, 0))
	g.add_child(ui.mic_v)
	label(g, "", 18)
	ui.mic_s = label(g, "", 16, Color("ffd28a"))
	ui.mic_s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label(g, "", 18)
	var hint := label(g, "Голос работает в игре по сети, в том числе в домашней. Микрофон включается только в комнате.", 15, Color(SALT, .8))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	v = _side_panel(m, "Игроки")
	ui.pl_p = v.get_parent()
	ui.pl = VBoxContainer.new()
	v.add_child(ui.pl)

func _language(i: int) -> void:
	opt.lang = i
	Lang.use(i)
	ui.opt_lang.selected = i
	ui.lang_top.selected = i
	_say_names()
	_binds()
	_show_stat()
	_players()
	if found.size(): _rooms()
	_lan_hint()
	_save()

func voice_problem(text: String) -> void:
	ui.mic_s.text = text
	if play_ui.visible: _line([[text, SALT]], false)

## Список микрофонов: обновляется, когда вкладку открывают
func _mic_list(g: Node) -> void:
	label(g, "Какой микрофон", 18)
	var o := OptionButton.new()
	for s in ["normal", "hover", "pressed"]: o.add_theme_stylebox_override(s, sb(SEA))
	o.custom_minimum_size = Vector2(250, 44)
	o.clip_text = true
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fill := func():
		o.clear()
		for n in AudioServer.get_input_device_list():
			o.add_item("Как в системе" if n == "Default" else n)
			o.set_item_metadata(o.item_count - 1, n)
			if n == AudioServer.input_device: o.selected = o.item_count - 1
	if opt.mic in AudioServer.get_input_device_list(): AudioServer.input_device = opt.mic
	fill.call()
	o.visibility_changed.connect(func(): if o.is_visible_in_tree(): fill.call())
	o.item_selected.connect(func(i: int):
		opt.mic = o.get_item_metadata(i)
		AudioServer.input_device = opt.mic
		_save())
	g.add_child(o)

## Проверка микрофона: слышно самого себя
func _mic_test() -> void:
	if voice.test:
		voice.test = false
		voice.close()
		ui.mic_s.text = ""
	else:
		voice.test = voice.open()
		if voice.test: ui.mic_s.text = "Говорите: вы услышите себя"
		elif OS.has_feature("android"): ui.mic_s.text = "Разрешите микрофон"
	ui.mic_b.text = "Остановить проверку" if voice.test else "Проверить микрофон"

func _process(_dt: float) -> void:
	_seek()
	if not voice: return
	if not voice.test and ui.mic_b.is_visible_in_tree() and ui.mic_s.text == "Разрешите микрофон" and voice.mic.playing: _mic_test() # разрешили
	if voice.test and not ui.mic_b.is_visible_in_tree(): _mic_test() # ушли из настроек: микрофон закрываем
	ui.mic_v.value = voice.level * 100.0

func _slider(g: Node, text: String, key: String, lo: float, hi: float) -> void:
	label(g, text, 18)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.value = opt[key]
	s.custom_minimum_size = Vector2(250, 42)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(x: float):
		opt[key] = x
		_save())
	g.add_child(s)

func _choice(g: Node, text: String, key: String, items: Array) -> OptionButton:
	label(g, text, 18)
	var o := OptionButton.new()
	for s in items: o.add_item(s)
	o.selected = clampi(int(opt[key]), 0, items.size() - 1)
	for s in ["normal", "hover", "pressed"]: o.add_theme_stylebox_override(s, sb(SEA))
	o.custom_minimum_size = Vector2(250, 44)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(i: int):
		opt[key] = i
		_save())
	g.add_child(o)
	return o

# ---------- назначение клавиш ----------
func _binds() -> void:
	for k in ui.binds: ui.binds[k].text = "Нажмите клавишу..." if k == rebind else Keys.label(k)

func _keep_keys() -> void:
	rebind = ""
	opt.keys = Keys.map.duplicate()
	_binds()
	_save()

## Ждём новую клавишу. true: событие использовано
func listen(e: InputEvent) -> bool:
	if rebind == "" or not ui.set_p.is_visible_in_tree(): return false
	if not (e is InputEventKey or e is InputEventMouseButton) or not e.pressed or e.device == InputEvent.DEVICE_ID_EMULATION: return false
	var c := Keys.code(e)
	if c == KEY_ESCAPE: # Esc всегда пауза, здесь он отменяет выбор
		rebind = ""
		_binds()
	elif c != 0 and c != KEY_F11:
		Keys.bind(rebind, c)
		_keep_keys()
	return true

# ---------- расстановка сенсорных кнопок ----------
func _build_arrange(m: Control) -> void:
	var c := Panel.new()
	c.add_theme_stylebox_override("panel", sb(Color("16505f"), 0))
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.visible = false
	m.add_child(c)
	ui.arr = c
	c.draw.connect(func(): _pads_on(c, true))
	c.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			arrange = ""
			if e.pressed:
				for p in _pad_list(true):
					if e.position.distance_to(p[2]) <= p[3] + 8.0: arrange = p[0]
			else: _save()
		elif e is InputEventMouseMotion and arrange != "": opt.pads[arrange] = (e.position / c.size).clamp(Vector2.ZERO, Vector2.ONE)
		c.queue_redraw())
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	c.add_child(v)
	label(v, "Перетащите кнопки, как вам удобно", 24)
	button(v, "Готово", func(): c.visible = false, true)
	button(v, "Вернуть как было", func():
		opt.pads = {}
		_save()
		c.queue_redraw())

# ---------- новая комната ----------
const ROOM := [["Режим", "mode"], ["Карта", "map"], ["Боты", "net_bots"], ["Начать за", "side"]]

## Выбор перед боем: режим, карта, боты и их уровень
func _build_room(m: Control) -> void:
	var v := _side_panel(m, "Новая комната")
	ui.room_p = v.get_parent()
	ui.room_w = label(v, "", 16, Color(SALT, .8))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	for a in ROOM:
		label(g, a[0], 18)
		var o := OptionButton.new()
		for s in ["normal", "hover", "pressed"]: o.add_theme_stylebox_override(s, sb(SEA))
		o.custom_minimum_size = Vector2(0, 46)
		o.clip_text = true
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		o.add_theme_font_size_override("font_size", 18)
		o.item_selected.connect(func(i: int):
			if a[1] == "net_bots": opt.net_bots = i
			else: # те же настройки, что слева в меню
				ui["m_" + a[1]].selected = i
				ui["m_" + a[1]].item_selected.emit(i)
			_room_hint()
			_save())
		g.add_child(o)
		ui["r_" + a[1]] = o
	for s in ["Без ботов, только люди", "Новички", "Обычные", "Опытные"]: ui.r_net_bots.add_item(s)
	label(g, "Пароль комнаты", 18)
	ui.r_pw = _edit(g, "", "если нужен", 32)
	ui.room_d = label(v, "", 16, Color("ffd28a"))
	ui.room_d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui.room_d.custom_minimum_size = Vector2(0, 48)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	button(h, "Создать комнату", _create_room, true)
	button(h, "Назад", func():
		ui.room_p.visible = false
		ui.net_p.visible = true)

func _new_room(local: bool) -> void:
	room_local = local
	ui.room_w.text = "В своей сети: друзья в той же Wi-Fi найдут комнату сами" if local else Lang.t("На сервере %s") % opt.server
	for a in ROOM:
		if a[1] == "net_bots": continue
		var o: OptionButton = ui["r_" + a[1]]
		var from: OptionButton = ui["m_" + a[1]]
		o.clear()
		for i in from.item_count:
			o.add_item(from.get_item_text(i))
			o.set_item_auto_translate_mode(i, from.get_item_auto_translate_mode(i))
		o.selected = from.selected
	ui.r_net_bots.selected = clampi(int(opt.net_bots), 0, 3)
	_room_hint()
	ui.net_p.visible = false
	ui.room_p.visible = true

func _room_hint() -> void:
	ui.room_d.text = "Боты займут свободные места и уступят их людям." if int(opt.net_bots) else ("Бой начнётся сразу, люди смогут входить по ходу." if Data.MODE_IDS[int(opt.mode)] == "dm" else "Бой начнётся, когда в обеих командах будут люди.")

func _create_room() -> void:
	ui.room_p.visible = false
	ui.net_p.visible = true
	if room_local:
		net.create_local(_room_info())
		return
	browsing = false
	ui.net_s.text = "Создаю комнату..."
	net.create(opt.server, _room_info())

# ---------- комнаты ----------
func _room_info() -> Dictionary:
	return {name = Lang.t("Комната %s") % opt.name, player = opt.name, mode = Data.MODE_IDS[int(opt.mode)], password = ui.r_pw.text, map = MapData.by_id(opt.map).name, bots = int(opt.net_bots) > 0}

func _search() -> void:
	listing = false
	catalog.stop()
	found.clear()
	for c in ui.rooms.get_children(): c.queue_free()
	ui.net_s.text = "Ищу комнаты..."
	browsing = true
	net.discover()
	net.browse(opt.server)

## Серверы из каталога: нажатие подставляет адрес и ищет там комнаты
func _servers(text: String) -> void:
	for c in ui.rooms.get_children(): c.queue_free()
	for r in catalog.rows:
		var s: String = r.name + (", " + r.region if r.region != "" else "") + "\n"
		match r.state:
			"on": s += Lang.t("Комнат %d, игроков %d, %d мс") % [r.rooms, r.players, r.ping]
			"off": s += Lang.t("Не отвечает")
			_: s += Lang.t("Проверяю...")
		var b := button(ui.rooms, s, func():
			opt.server = r.address
			ui.addr.text = r.address
			_save()
			_search())
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.tooltip_text = r.about
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 16)
		b.disabled = r.state != "on"
	button(ui.rooms, "Разместить свой сервер", func(): OS.shell_open(Data.CATALOG_ADD)).add_theme_font_size_override("font_size", 16)
	ui.net_s.text = text

## Пока открыто меню, игры в домашней сети ищутся сами, а замолчавшие пропадают
func _seek() -> void:
	net.seek = 0 if OS.has_feature("web") or not ui.menu.visible or net.online() else (2 if ui.net_p.visible else 1)
	var gone := found.keys().filter(func(k): return found[k].lan > 0 and Time.get_ticks_msec() - found[k].lan > LAN_WAIT)
	for k in gone: found.erase(k)
	if gone.size():
		_rooms()
		_lan_hint()
	if net.online(): ui.lan.visible = false

func _lan(list: Array, address: String, sid: String, title: String) -> void:
	var k := sid if sid != "" else address
	var old = found.get(k)
	if old == null and found.size() >= 40: return
	# один сервер отвечает с нескольких адресов: держимся первого, но домашняя сеть лучше VPN
	var keep: bool = old != null and (Net.is_home(old.address) or not Net.is_home(address))
	found[k] = {address = old.address if keep else address, rooms = list, lan = Time.get_ticks_msec(), title = title}
	if keep and old.rooms == list and old.title == title: return # список не дёргаем, чтобы не сбить нажатие
	_rooms()
	_lan_hint()

func _lan_hint() -> void:
	var a := []
	for k in found: if found[k].lan > 0: a.append_array(found[k].rooms.filter(_room_ok))
	ui.lan.visible = a.size() > 0 and not net.online()
	if a.size() == 1: ui.lan.text = Lang.t("В вашей сети: %s") % str(a[0].name).left(24)
	elif a.size(): ui.lan.text = Lang.t("Игр в вашей сети: %d") % a.size()

## Список пришёл из сети, проверяем каждую строку
func _room_ok(r: Variant) -> bool:
	return r is Dictionary and r.has_all(["id", "name", "mode", "players", "max", "locked"]) and r.id is float and r.players is float and r.max is float and r.locked is bool

func _rooms() -> void:
	if listing: return
	for c in ui.rooms.get_children(): c.queue_free()
	var n := 0
	for sid in found:
		var address: String = found[sid].address
		if found[sid].lan > 0 and found[sid].rooms.is_empty():
			var sv := button(ui.rooms, Lang.t("Сервер %s: комнат нет, создайте свою") % found[sid].title, func():
				opt.server = address
				ui.addr.text = address
				_save())
			sv.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			sv.alignment = HORIZONTAL_ALIGNMENT_LEFT
			sv.add_theme_font_size_override("font_size", 16)
		for r in found[sid].rooms:
			if not _room_ok(r): continue
			n += 1
			var md: String = Data.MODES[r.mode].n if Data.MODES.has(r.mode) else "?"
			var b := button(ui.rooms, Lang.t("%s, игроков %d из %d") % [str(r.name).left(28), r.players, r.max] + (", " + Lang.t("с паролем") if r.locked else "") + "\n" + ", ".join([Lang.t(md), Lang.t(str(r.get("map", "")).left(28)), Lang.t("с ботами" if r.get("bots", true) else "без ботов")]), func():
				browsing = false
				ui.net_s.text = "Подключаюсь..."
				net.join(address, {room = int(r.id), player = opt.name, password = ui.pw.text}))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.add_theme_font_size_override("font_size", 16)
			b.disabled = r.players >= r.max
	ui.net_s.text = "Комнат пока нет. Создайте свою." if n == 0 else Lang.t("Найдено комнат: %d") % n

## Кто в комнате: голос можно заглушить у себя, а ведущий может и исключить
func _players() -> void:
	if not ui.has("pl"): return
	for c in ui.pl.get_children(): c.queue_free()
	var a := game.ents.filter(func(e): return e != game.me and not e.absent and (e.peer > 0 if net.state == "host" else e.human))
	ui.pl_p.visible = net.online() and a.size() > 0
	for e in a:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		ui.pl.add_child(h)
		label(h, e.name, 20).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var b := button(h, "Вернуть голос" if voice.muted.has(e.idx) else "Заглушить", func():
			voice.hush(e.idx, not voice.muted.has(e.idx))
			_players())
		b.add_theme_font_size_override("font_size", 16)
		if net.state == "host": button(h, "Исключить", func(): net.kick(e.peer)).add_theme_font_size_override("font_size", 16)
