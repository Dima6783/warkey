extends Node
## Связывает правила, графику, звук, интерфейс и ввод.

var game := Game.new()
var view := View.new()
var sfx := Sfx.new()
var hud := Hud.new()
var net := Net.new()
var voice := Voice.new()
var editor := MapEditor.new()
var splash: Splash
var mobile := OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
var paused := false # по сети матч идёт и под меню
var running := false
var started := false
var previewing := false
var slow_t := 0.0
var voice_on := false # микрофон включён кнопкой-переключателем
var voice_was := false
var voice_t := 0.0

func _ready() -> void:
	game.ac = get_node_or_null("/root/AntiCheat")
	net.game = game
	for n in [game, view, sfx, hud, net, voice]: add_child(n)
	hud.voice = voice
	voice.send = func(d): net.speak(d, int(hud.opt.voice_to) == 1)
	voice.problem.connect(hud.voice_problem)
	net.seat_changed.connect(func(i): voice.hush(i, false))
	net.voice.connect(func(who, d): if int(hud.opt.voice): voice.hear(who, d))
	view.setup(game)
	hud.setup(game, view, net)
	hud.root.add_child(editor)
	editor.setup(hud, net)
	game.action.connect(net.send_action)
	net.hosting_started.connect(func(): play(true))
	net.joined.connect(_enter)
	net.closed.connect(_closed)
	hud.left_room.connect(func(): _closed("Вы вышли из комнаты"))
	game.sound.connect(func(id, p, own): sfx.play(id, p, own))
	game.shot.connect(func(e, k, _ends): sfx.play(Data.look(k), e.pos, e == game.me))
	game.boom.connect(func(p, _r): sfx.play("boom", p, false))
	game.hit_mark.connect(func(h): sfx.play("head" if h else "hit"))
	game.hurt_me.connect(func(_y): sfx.play("hurt"))
	game.killed.connect(func(_b, v, _k, _h): sfx.play("die", v.pos, v == game.me))
	game.match_over.connect(_over)
	hud.play_pressed.connect(play)
	hud.pause_pressed.connect(pause)
	hud.shop_closed.connect(grab)
	hud.map_chosen.connect(func(): if not started: _use_map(MapData.by_id(hud.opt.map)))
	hud.editor_pressed.connect(_open_editor)
	editor.closed.connect(func():
		hud.ui.menu.visible = true
		_use_map(MapData.by_id(hud.opt.map)))
	editor.maps_changed.connect(hud.fill_maps)
	editor.play_map.connect(func(m: MapData):
		hud.choose_map(m.id)
		play(true))
	editor.preview.connect(func(m: MapData):
		previewing = m != null
		if m: game.set_map(m))
	if hud.opt.map != "port": _use_map(MapData.by_id(hud.opt.map))
	splash = Splash.new(sfx)
	add_child(splash)

func _use_map(m: MapData) -> void:
	if not m.problems().is_empty(): m = MapData.port()
	if JSON.stringify(m.to_dict()) == JSON.stringify(game.grid.map.to_dict()) and m.id == game.grid.map.id: return
	game.set_map(m)

func _open_editor() -> void:
	if net.online(): return
	started = false
	hud.ui.menu.visible = false
	editor.open()

func play(fresh: bool) -> void:
	if not net.online(): net.stop()
	elif not fresh:
		_enter()
		return
	var level := mini(int(hud.opt.bots), 2) if int(hud.opt.bots) < 3 else 1
	if net.state == "host": level = clampi(int(hud.opt.net_bots) - 1, 0, 2) # в комнате уровень свой: 0 без ботов, дальше по силе
	game.dif = Data.DIF[level]
	game.my_name = hud.opt.name if net.online() else "Вы"
	if fresh or not started:
		game.bots_on = int(hud.opt.net_bots) > 0 if net.state == "host" else int(hud.opt.bots) < 3
		_use_map(MapData.by_id(hud.opt.map))
		game.new_match(int(hud.opt.side), level, Data.MODE_IDS[int(hud.opt.mode)])
	_enter()

func _enter() -> void:
	started = true
	running = true
	paused = false
	hud.show_play()
	grab()

func _closed(text: String) -> void:
	net.stop()
	voice.reset()
	_stop()
	started = false
	hud.show_menu("WARKEY", text, false)

func pause() -> void:
	if not running or paused: return
	if net.online():
		paused = true
		game.me.clear_input()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else: _stop()
	var s := Lang.t("Раунд %d, счёт %d : %d") % [game.round_n, game.score[game.me.sq], game.score[1 - game.me.sq]]
	if game.phase == "warm": s = Lang.t("Тренировка на карте «%s»") % Lang.t(game.grid.map.name)
	if net.local:
		var a := Net.home_addresses()
		for i in a.size(): a[i] += ":%d" % net.local.port
		s += "\n" + Lang.t("Адрес для друзей: %s") % (", ".join(a) if a.size() else Lang.t("нет домашней сети"))
	hud.show_menu("Пауза", s, true)

func _over(win: bool) -> void:
	hud.match_done(win)
	if net.state == "host": # комната остаётся, сразу новый матч
		var seats := {}
		for e in game.ents:
			if e.peer: seats[e.idx] = [e.peer, e.name, e.seq]
		game.new_match.call_deferred(1 - game.base, Data.DIF.find(game.dif), Data.MODE_IDS[int(hud.opt.mode)], seats)
		return
	if net.state == "guest": return
	_stop()
	started = false
	hud.show_menu("Победа" if win else "Поражение", Lang.t("Счёт матча %d : %d. Убийств: %d, смертей: %d.") % [game.score[game.me.sq], game.score[1 - game.me.sq], game.me.kills, game.me.deaths], false)

func _stop() -> void:
	running = false
	if game.me: game.me.clear_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func grab() -> void:
	if running and not paused and not hud.touch: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED: # свернули игру: микрофон отдаём
		voice_on = false
		if not voice.test: voice.close()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED: pause()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST: # кнопка «Назад» на телефоне
		if editor.visible:
			if editor.ui.pv.visible: editor._back()
			else: editor.close()
		elif running and hud.ui.shop.visible: hud.toggle_shop()
		else: pause()

func _process(dt: float) -> void:
	dt = minf(dt, .1)
	if mobile: _watch_speed(dt)
	_voice(dt)
	if not running:
		if previewing: view.preview_camera(editor.eye.x, editor.eye.y, editor.eye.z, editor.eye_at)
		elif not started: view.menu_camera(dt)
		return
	var me := game.me
	if paused: pass
	elif not hud.touch:
		me.in_move = Vector2(Keys.axis("right", "left"), Keys.axis("fwd", "back"))
		me.in_jump = Keys.held("jump")
		if int(hud.opt.crouch_t) == 0: me.in_crouch = Keys.held("crouch")
		me.in_slow = Keys.held("slow")
		me.in_use = Keys.held("use")
		me.in_fire = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Keys.held("fire")
	else:
		me.in_move = Vector2(hud.stick_v.x, -hud.stick_v.y)
		me.in_slow = hud.stick_v.length() < .55
	if hud.ui.shop.visible:
		hud.fill_shop()
		me.in_fire = false
		me.in_trig = false
		if game.buy_t <= 0.0 or not me.alive: hud.toggle_shop()
	var n := maxi(1, ceili(dt / .017))
	for i in n:
		if game.phase == "menu": break
		if game.remote: game.guest_step(dt / n)
		else: game.step(dt / n)
	net.update(dt)
	if not running: return
	view.update(dt)
	hud.update(dt)

## Микрофон открыт только в комнате и пока идёт проверка
func _voice(dt: float) -> void:
	voice.volume = hud.opt.voice_vol / 5.0
	if voice.test:
		voice.tick(dt, 1)
		return
	var mode := int(hud.opt.voice)
	var press: bool = hud.held.values().has("voice") or (not hud.touch and not paused and DisplayServer.window_is_focused() and Keys.held("voice"))
	var hit := press and not voice_was
	voice_was = press
	if not net.online() or mode == 0:
		voice_on = false
		voice.close()
		return
	if mode != 3: voice_on = false
	elif hit: voice_on = not voice_on
	# разрешение на телефоне спрашиваем, когда игрок сам захотел говорить
	var want := 2 if mode == 2 or voice_on else (1 if press and mode == 1 else 0)
	voice_t -= dt
	if not voice.mic.playing and (hit or (want > 0 and voice_t <= 0.0)) and not voice.asked:
		voice_t = 8.0 # не вышло: попробуем ещё раз, но не каждый кадр
		voice.open()
	voice.tick(dt, want)

## Телефон не справляется: качество снижается само
func _watch_speed(dt: float) -> void:
	slow_t = slow_t + dt if running and Engine.get_frames_per_second() < 27.0 else maxf(0.0, slow_t - dt * 2)
	if slow_t > 5.0 and view.quality > 0:
		slow_t = 0.0
		hud.set_quality(view.quality - 1)
		game.message.emit("Графика упрощена, чтобы игра шла плавно", 3.0)

func look(d: Vector2, m: float) -> void:
	var me := game.me
	if not me.alive: return
	var k: float = .00022 * m * (hud.opt.sens_touch if hud.touch else hud.opt.sens) * (hud.opt.sens_scope / 100.0 if me.optic() else (.75 if me.scoped else 1.0))
	me.yaw = wrapf(me.yaw - d.x * k, -PI, PI)
	me.pitch = clampf(me.pitch - d.y * k * (-1.0 if int(hud.opt.invert) else 1.0), -1.5, 1.5)

## Сенсорные кнопки видны только тем, кто играет пальцами
func _touch_mode(e: InputEvent) -> void:
	if int(hud.opt.touch_ui) != 0: return
	if e is InputEventScreenTouch and not hud.touch:
		hud.set_touch(true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif hud.touch and not mobile and e.device != InputEvent.DEVICE_ID_EMULATION and (e is InputEventKey or e is InputEventMouseButton):
		hud.set_touch(false)
		grab()

func _input(e: InputEvent) -> void:
	if hud.listen(e):
		get_viewport().set_input_as_handled()
		return
	_touch_mode(e)
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_F11:
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	if not running or paused: return
	if hud.touch and (e is InputEventScreenTouch or e is InputEventScreenDrag):
		if hud.ui.shop.visible: return
		var d := hud.touch_event(e)
		if d != Vector2.ZERO: look(d, 2.0)
		return
	var me := game.me
	var free := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if e is InputEventMouseMotion:
		if free: look(e.screen_relative, 1.0)
		return
	if e is InputEventMouseButton:
		if not free: return
	elif not e is InputEventKey or e.echo: return
	if e is InputEventKey and e.physical_keycode == KEY_ESCAPE:
		if e.pressed:
			if hud.ui.shop.visible: hud.toggle_shop()
			else: pause()
		return
	var id := Keys.find(e)
	if id == "score":
		hud.show_score(e.pressed)
		get_viewport().set_input_as_handled()
	if id == "scope" and int(hud.opt.aim_t) and me.alive and not hud.ui.shop.visible: # держу: целюсь, отпустил: нет
		game.act("scope", e.pressed)
		return
	if not e.pressed: return
	if hud.ui.talk.visible and e is InputEventKey:
		var i: int = e.physical_keycode - KEY_1
		if i >= 0 and i < Data.PHRASES.size():
			hud.say(i)
			return
	if not me.alive and id in ["jump", "fire"]: view.spec += 1
	match id:
		"talk": hud.ui.talk.visible = not hud.ui.talk.visible
		"shop":
			hud.toggle_shop()
			if hud.ui.shop.visible: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not me.alive or hud.ui.shop.visible: return
	match id:
		"fire": me.in_trig = true
		"scope": game.act("scope")
		"next": game.act("cycle", 1)
		"prev": game.act("cycle", -1)
		"reload": game.act("reload")
		"use": game.act("pick")
		"crouch": if int(hud.opt.crouch_t): me.in_crouch = not me.in_crouch
		"sel1", "sel2", "sel3", "sel4", "sel5": game.act("select", id[3].to_int() - 1)
