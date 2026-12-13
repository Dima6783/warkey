class_name Net
extends Node
## Связь с сервером на Python. Ведущий считает матч и рассылает снимки, гости шлют ввод.

signal rooms_changed(rooms: Array, address: String, sid: String)
signal lan_found(rooms: Array, address: String, sid: String, title: String) # ответила игра из домашней сети
signal maps_listed(maps: Array)
signal map_received(m: MapData)
signal map_saved(name: String)
signal failed(text: String)
signal hosting_started
signal joined
signal closed(text: String)
signal notice(text: String)
signal seat_changed(idx: int) # место занял или покинул человек
signal voice(who: int, data: PackedByteArray) # кто-то говорит

const PROTOCOL := 4
const PORT := 7777
const SNAP := 1.0 / 20
const INPUT := 1.0 / 30
const DELAY := .1 # гость видит остальных с такой задержкой, зато плавно
const MAX_FRAME := 64 * 1024
const BACKLOG := 512 * 1024

var game: Game
var tcp: StreamPeerTCP = null
var buf := PackedByteArray()
var obuf := PackedByteArray() # ещё не отправленное: медленная сеть не тормозит игру
var local: LanServer = null # сервер внутри игры
var udp: PacketPeerUDP = null # поиск в локальной сети
var seek := 0 # 0: не искать, 1: изредка (открыто меню), 2: часто (открыт список комнат)
var ask_t := 0.0
var sweep_t := 0.0
var state := "off" # off, connecting, lobby, host, guest
var after: Callable # что сделать после соединения
var addr := ""
var wait_t := 0.0
var ping_t := 0.0
var ping_ms := 0
var send_t := 0.0
var names := {} # id -> имя
var ready_guest := false
var snaps: Array = [] # [время, позиции, углы]
var trail := {} # номер ввода -> позиция
var trig := false
var last_phase := ""
var talk_n := {} # ведущий: сколько пакетов голоса ещё можно принять от игрока

func online() -> bool:
	return state == "host" or state == "guest"

# ---------- соединение ----------
func browse(address: String) -> void:
	_with(address, func(): _json({op = "list"}))

func create(address: String, info: Dictionary) -> void:
	_with(address, func(): _json(info.merged({op = "create", protocol = PROTOCOL})))

func join(address: String, info: Dictionary) -> void:
	_with(address, func(): _json(info.merged({op = "join", protocol = PROTOCOL})))

## Комната на этом устройстве, отдельный сервер не нужен
func create_local(info: Dictionary) -> void:
	if online(): return
	stop()
	local = LanServer.new()
	add_child(local)
	if not local.start(opt_name(info)):
		_stop_local()
		failed.emit("Не удалось открыть порт для игры")
		return
	create("127.0.0.1:%d" % local.port, info)

static func opt_name(info: Dictionary) -> String:
	return str(info.get("player", "Игрок"))

func _stop_local() -> void:
	if local:
		local.stop()
		local.queue_free()
	local = null

static func is_home(a: String) -> bool:
	return a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and a.get_slice(".", 1).to_int() in range(16, 32))

## Адреса этого устройства в домашней сети
static func home_addresses() -> PackedStringArray:
	var o: PackedStringArray = []
	for a in IP.get_local_addresses():
		if is_home(a): o.append(a)
	return o

func list_maps(address: String) -> void:
	_with(address, func(): _json({op = "maps"}))

func get_map(address: String, id: String) -> void:
	_with(address, func(): _json({op = "map_get", id = id}))

func put_map(address: String, m: MapData, player: String, password: String) -> void:
	_with(address, func(): _json({op = "map_put", map = m.to_dict(), player = player, password = password}))

func kick(id: int) -> void:
	if state == "host": _json({op = "kick", id = id})

## Спросить сеть прямо сейчас, не дожидаясь очереди
func discover() -> void:
	ask_t = 0.0
	sweep_t = 0.0

## Постоянный поиск игр в домашней сети. Ответы приходят через lan_found
func _discovery(dt: float) -> void:
	if seek == 0 or online():
		if udp: udp.close()
		udp = null
		return
	ask_t -= dt
	sweep_t -= dt
	if ask_t <= 0.0:
		ask_t = 2.0 if seek == 2 else 4.0
		_ask()
	if not udp: return
	for _i in 64:
		if udp.get_available_packet_count() == 0: break
		var d := udp.get_packet()
		var from := udp.get_packet_ip()
		if d.size() > 4096: continue
		var m = JSON.parse_string(d.get_string_from_utf8())
		if m is Dictionary and m.get("rooms") is Array and m.get("port") is float and m.get("protocol") == PROTOCOL:
			lan_found.emit(m.rooms, "%s:%d" % [from, int(m.port)], str(m.get("sid", "")).left(40), str(m.get("name", "")).left(28))

func _ask() -> void:
	if not udp:
		udp = PacketPeerUDP.new()
		udp.set_broadcast_enabled(true)
		if udp.bind(0) != OK:
			udp = null
			return
	var to := {"255.255.255.255": 1, "127.0.0.1": 1}
	for a in home_addresses(): to[a.substr(0, a.rfind(".")) + ".255"] = 1
	# телефоны и некоторые роутеры не пропускают общий запрос, поэтому при открытом списке спрашиваем и каждого отдельно
	if seek == 2 and sweep_t <= 0.0:
		sweep_t = 10.0
		for a in _sweep_addresses():
			for i in range(1, 255): to[a.substr(0, a.rfind(".") + 1) + str(i)] = 1
	for a in to:
		udp.set_dest_address(a, LanServer.UDP_PORT)
		udp.put_packet(LanServer.ASK)

## На телефоне опрашиваем только Wi-Fi: в мобильной сети соседние адреса чужие
static func _sweep_addresses() -> Array:
	var home := home_addresses()
	var o := []
	for f in IP.get_local_interfaces():
		var n := str(f.name)
		if OS.has_feature("android") and not (n.begins_with("wlan") or n.begins_with("swlan") or n.begins_with("ap")): continue
		for a in f.addresses: if home.has(a) and o.size() < 6: o.append(a)
	return o

func _with(address: String, f: Callable) -> void:
	if online(): return
	if state == "lobby" and address == addr:
		f.call()
		return
	_disconnect()
	addr = address
	var host := address.strip_edges()
	var port := PORT
	var i := host.rfind(":")
	if i > 0 and host.substr(i + 1).is_valid_int():
		port = host.substr(i + 1).to_int()
		host = host.substr(0, i)
	if host == "" or port < 1 or port > 65535:
		failed.emit("Адрес сервера указан неверно")
		return
	tcp = StreamPeerTCP.new()
	if tcp.connect_to_host(host, port) != OK:
		tcp = null
		failed.emit("Не удалось подключиться к серверу")
		return
	after = f
	wait_t = 6.0
	state = "connecting"

func stop() -> void:
	_disconnect()
	_stop_local()

func _disconnect() -> void:
	if tcp: tcp.disconnect_from_host()
	tcp = null
	buf.clear()
	obuf.clear()
	names.clear()
	snaps.clear()
	trail.clear()
	talk_n.clear()
	ready_guest = false
	state = "off"
	if game:
		game.hosting = false
		game.remote = false
		game.out.clear()

func _drop(text: String) -> void:
	var was := state
	stop()
	if was == "host" or was == "guest": closed.emit(text)
	else: failed.emit(text)

func _process(dt: float) -> void:
	_discovery(dt)
	if not tcp: return
	tcp.poll()
	var s := tcp.get_status()
	if state == "connecting":
		wait_t -= dt
		if s == StreamPeerTCP.STATUS_CONNECTED:
			tcp.set_no_delay(true)
			state = "lobby"
			after.call()
		elif s == StreamPeerTCP.STATUS_ERROR or wait_t <= 0.0: _drop("Сервер не отвечает")
		return
	if s != StreamPeerTCP.STATUS_CONNECTED:
		_drop("Связь с сервером потеряна")
		return
	ping_t -= dt
	if ping_t <= 0.0:
		ping_t = 2.0
		_json({op = "ping", t = Time.get_ticks_msec()})
	_flush()
	if not tcp: return
	var n := tcp.get_available_bytes()
	if n > 0:
		var r := tcp.get_partial_data(n)
		if r[0] == OK: buf.append_array(r[1])
	var at := 0
	while buf.size() - at >= 5:
		var size := buf.decode_u32(at)
		if size > MAX_FRAME:
			_drop("Сервер прислал неверные данные")
			return
		if buf.size() - at - 5 < size: break
		var kind := buf[at + 4]
		var data := buf.slice(at + 5, at + 5 + size)
		at += 5 + size
		if kind == 74: _control(data)
		elif kind == 68: _data(data)
		if not tcp: return
	if at > 0: buf = buf.slice(at)

func _frame(kind: int, data: PackedByteArray) -> void:
	if not tcp: return
	var h := PackedByteArray()
	h.resize(5)
	h.encode_u32(0, data.size())
	h[4] = kind
	h.append_array(data)
	obuf.append_array(h)
	if obuf.size() > BACKLOG: _drop.call_deferred("Связь слишком медленная")
	elif state != "connecting": _flush()

func _flush() -> void:
	if obuf.is_empty(): return
	var r := tcp.put_partial_data(obuf)
	if r[0] != OK: _drop.call_deferred("Связь с сервером потеряна")
	elif r[1] > 0: obuf = obuf.slice(r[1])

func _json(m: Dictionary) -> void:
	_frame(74, JSON.stringify(m).to_utf8_buffer())

## Ведущий указывает получателя (0 = всем), гость пишет только ведущему
func _send(m: Array, to := 0) -> void:
	var d := var_to_bytes(m)
	if state == "host":
		var h := PackedByteArray()
		h.resize(4)
		h.encode_u32(0, to)
		h.append_array(d)
		d = h
	_frame(68, d)

func _control(data: PackedByteArray) -> void:
	var m = JSON.parse_string(data.get_string_from_utf8())
	if not m is Dictionary: return
	match m.get("op"):
		"pong": ping_ms = int(Time.get_ticks_msec() - float(m.get("t", 0)))
		"list": if m.get("rooms") is Array: rooms_changed.emit(m.rooms, addr, str(m.get("sid", "")))
		"maps": if m.get("maps") is Array: maps_listed.emit(m.maps)
		"map_saved": map_saved.emit(str(m.get("name", "")))
		"map":
			var x := MapData.from_dict(m.get("map"))
			if x and x.problems().is_empty(): map_received.emit(x)
			else: failed.emit("Карта с сервера повреждена")
		"error": failed.emit(str(m.get("text", "Ошибка сервера")))
		"created":
			state = "host"
			game.hosting = true
			hosting_started.emit()
		"joined":
			state = "guest"
			game.remote = true
		"peer_join": if state == "host": _seat(int(m.id), str(m.name).left(16))
		"peer_leave": if state == "host": _unseat(int(m.id))
		"closed": _drop(str(m.get("text", "Комната закрыта")))

# ---------- ведущий ----------
## Новый игрок занимает место бота в той команде, где меньше людей
func _seat(id: int, name: String) -> void:
	var n := [0, 0]
	for e in game.ents:
		if not e.is_bot and not e.absent: n[e.sq] += 1
	var sq := 0 if n[0] < n[1] else 1
	for q in [sq, 1 - sq]:
		for e in game.ents:
			if e.sq == q and (e.is_bot or e.absent):
				if e.absent:
					e.reset_gear()
					e.money = game.mode.cash
					e.died = -99.0
				e.absent = false
				e.is_bot = false
				e.peer = id
				e.seq = 0
				e.name = name
				e.tg = null
				e.clear_input()
				names[id] = name
				seat_changed.emit(e.idx)
				_send(["w", e.idx, game.mode.n, game.grid.map.to_dict()], id)
				notice.emit(Lang.t("%s в игре") % name)
				return

func _unseat(id: int) -> void:
	names.erase(id)
	for e in game.ents:
		if e.peer == id:
			notice.emit(Lang.t("%s выходит") % e.name)
			e.peer = 0
			e.clear_input()
			if game.bots_on:
				e.is_bot = true
				e.name = Data.NAMES[e.sq][e.i]
				e.gk = ""
				if game.phase in ["live", "planted"] and not game.is_dm(): e.way = game.grid.ways[game.plan - 1][0]
			else: game.vacate(e)

func _by_peer(id: int) -> Fighter:
	for e in game.ents:
		if e.peer == id: return e
	return null

func _data(data: PackedByteArray) -> void:
	var from := 0
	if state == "host":
		if data.size() < 8: return
		from = data.decode_u32(0)
		data = data.slice(4)
	elif state != "guest" or data.size() < 4: return
	var m = bytes_to_var(data) # объекты внутри запрещены по умолчанию
	if not m is Array or m.is_empty(): return
	if state == "guest": _guest_data(m)
	else: _host_data(from, m)

## Гостям нельзя верить: проверяем тип, размер и границы каждого поля
func _host_data(from: int, m: Array) -> void:
	var e := _by_peer(from)
	if not e: return
	if m[0] is String and m[0] == "i" and m.size() == 8:
		for i in range(1, 8):
			if not (m[i] is float or m[i] is int) or not is_finite(m[i]): return
		if int(m[1]) <= e.seq: return
		e.seq = int(m[1])
		e.in_move = Vector2(clampf(m[2], -1, 1), clampf(m[3], -1, 1))
		var b := int(m[4])
		e.in_fire = b & 1
		e.in_trig = e.in_trig or (b & 2) > 0
		e.in_jump = b & 4
		e.in_crouch = b & 8
		e.in_slow = b & 16
		e.in_use = b & 32
		if e.alive:
			e.yaw = wrapf(m[5], -PI, PI)
			e.pitch = clampf(m[6], -1.5, 1.5)
		e.view_t = m[7]
		if game.ac: game.ac.remote_input(e, game.now)
	elif m[0] is String and m[0] == "v" and m.size() == 3 and m[1] is PackedByteArray and m[1].size() == Voice.SIZE:
		# не больше 30 пакетов в секунду, обычная речь занимает 25
		if talk_n.get(from, 30.0) < 1.0: return
		talk_n[from] = talk_n.get(from, 30.0) - 1.0
		_spread(e, m[1], m[2] is bool and m[2])
	elif m[0] is String and m[0] == "a" and m.size() == 3 and m[1] is String: game.do_act(e, m[1], m[2])

## Ведущий раздаёт голос: своей команде или всем. Пока ждём соперников, слышат все
func _spread(e: Fighter, d: PackedByteArray, all: bool) -> void:
	all = all or game.phase in ["warm", "over"]
	for o in game.ents:
		if o == e or o.is_bot or o.absent or not (all or o.sq == e.sq): continue
		if o == game.me: voice.emit(e.idx, d)
		elif o.peer: _send(["v", e.idx, d], o.peer)

func speak(d: PackedByteArray, all: bool) -> void:
	if state == "host": _spread(game.me, d, all)
	elif state == "guest" and ready_guest: _send(["v", d, all])

func _pack() -> Array:
	var a := []
	for e in game.ents:
		var f := 0
		var bits := [e.alive, e.helm, e.kit, e.he, e.sm, e.cr, e.on, e.scoped]
		for i in 8: f |= int(bits[i]) << i
		f |= int(e.absent) << 8 | int(e.is_bot) << 9
		a.append([e.pos, e.yaw, e.pitch, e.hp, e.armor, f, e.cur, e.weps[0], e.weps[1], e.kills, e.deaths, e.money, e.px, e.py, e.rl, e.next, e.died, e.seen, e.use, e.use_need, e.use_mode, Vector2(e.vel.x, e.vel.z), e.si, e.name, e.seq])
	var b := game.bomb
	return ["s", game.now, game.phase, game.t, game.buy_t, game.score, game.round_n, game.half, game.base, a,
		[b.st, b.who.idx if b.who else -1, b.p, b.flash, b.site],
		game.nades.map(func(n): return [n.k, n.p, n.spin]), game.smokes, game.drops]

## Вызывается каждый кадр после шага игры
func update(dt: float) -> void:
	send_t -= dt
	if state == "host":
		for id in talk_n: talk_n[id] = minf(30.0, talk_n[id] + dt * 30.0)
		if game.out.size():
			if names.size(): _send(["e", game.out])
			game.out.clear()
		if send_t <= 0.0:
			send_t = SNAP
			if names.size(): _send(_pack())
	elif state == "guest" and ready_guest:
		var me := game.me
		trig = trig or me.in_trig
		me.in_trig = false
		_interpolate()
		if send_t <= 0.0:
			send_t = INPUT
			me.seq += 1
			trail[me.seq] = me.pos
			trail.erase(me.seq - 90)
			var b := int(me.in_fire) | int(trig) << 1 | int(me.in_jump) << 2 | int(me.in_crouch) << 3 | int(me.in_slow) << 4 | int(me.in_use) << 5
			trig = false
			_send(["i", me.seq, me.in_move.x, me.in_move.y, b, me.yaw, me.pitch, game.now - DELAY])

func send_action(cmd: String, arg: Variant) -> void:
	if state == "guest": _send(["a", cmd, arg])

# ---------- гость ----------
func _guest_data(m: Array) -> void:
	match m[0]:
		"w":
			var x := MapData.from_dict(m[3]) if m.size() > 3 else null
			if not x or not x.problems().is_empty():
				_drop.call_deferred("Карта комнаты повреждена")
				return
			game.set_map(x)
			game.make_ents()
			game.me = game.ents[m[1]]
			for e in game.ents: e.is_bot = false
			for id in Data.MODE_IDS:
				if Data.MODES[id].n == m[2]: game.mode = Data.MODES[id]
			game.nades.clear()
			game.smokes.clear()
			game.drops.clear()
		"s": if game.ents.size(): _apply(m)
		"v": if m.size() == 3 and m[1] is int and m[1] >= 0 and m[1] < game.ents.size() and m[2] is PackedByteArray: voice.emit(m[1], m[2])
		"e":
			if not ready_guest: return
			for v in m[1]:
				# свои шаги гость уже озвучил сам
				if v[0] == "snd" and v[1][0] in ["step", "land"] and v[1][2] == game.me.idx: continue
				game.play_event(v[0], v[1])

func _apply(m: Array) -> void:
	var g := game
	var first := not ready_guest
	g.now = m[1] if first or absf(g.now - m[1]) > .4 else lerpf(g.now, m[1], .1)
	var fresh: bool = first or g.round_n != m[6] or (m[2] == "freeze" and g.phase != "freeze")
	g.phase = m[2]
	g.t = m[3]
	g.buy_t = m[4]
	g.score = m[5]
	g.round_n = m[6]
	g.half = m[7]
	g.base = m[8]
	var ps := PackedVector3Array()
	var ang := PackedVector2Array()
	for i in g.ents.size():
		var e: Fighter = g.ents[i]
		var a: Array = m[9][i]
		var mine := e == g.me
		var was := [e.alive, e.gun_id()]
		ps.append(a[0])
		ang.append(Vector2(a[1], a[2]))
		e.hp = a[3]
		e.armor = a[4]
		var f: int = a[5]
		var born := (f & 1) > 0 and not e.alive
		e.alive = f & 1
		e.absent = f & 256
		if e.human != ((f & 768) == 0) or (e.human and e.name != a[23]): seat_changed.emit(e.idx)
		e.human = (f & 768) == 0
		e.helm = f & 2
		e.kit = f & 4
		e.he = f & 8
		e.sm = f & 16
		e.scoped = f & 128
		e.cur = a[6]
		e.weps[0] = a[7]
		e.weps[1] = a[8]
		e.kills = a[9]
		e.deaths = a[10]
		e.money = a[11]
		e.px = a[12]
		e.py = a[13]
		e.rl = a[14]
		e.next = a[15]
		e.died = a[16]
		e.seen = a[17]
		e.use = a[18]
		e.use_need = a[19]
		e.use_mode = a[20]
		e.si = a[22]
		e.name = a[23]
		if not mine:
			e.cr = f & 32
			e.on = f & 64
			e.vel = Vector3(a[21].x, 0, a[21].y)
			if fresh or born: e.pos = a[0]
		elif fresh or born or not e.alive:
			e.pos = a[0]
			e.vel = Vector3.ZERO
			if fresh or born:
				e.yaw = a[1]
				e.pitch = a[2]
			trail.clear()
			if g.ac: g.ac.last = {}
		elif trail.has(int(a[24])):
			# сверяем своё движение с ведущим по номеру ввода
			var d: Vector3 = a[0] - trail[int(a[24])]
			var before := e.pos
			if d.length() > 2.0: e.pos = a[0]
			elif absf(d.y) < 1.0: e.pos += Vector3(d.x, 0, d.z) * .25
			if d.length() > 2.0: trail.clear()
			else:
				for k in trail: trail[k] += Vector3(d.x, 0, d.z) * .25
			# поправка от ведущего не скачок: античит её не считает
			if g.ac and not g.ac.last.is_empty(): g.ac.last.pos += e.pos - before
		if mine and not first and (was[0] != e.alive or was[1] != e.gun_id()): g.equipped.emit(e)
	if fresh: snaps.clear()
	snaps.append([m[1], ps, ang])
	if snaps.size() > 20: snaps.pop_front()
	var b: Array = m[10]
	g.bomb.st = b[0]
	g.bomb.who = g.ents[b[1]] if b[1] >= 0 else null
	g.bomb.p = b[2]
	g.bomb.flash = b[3]
	g.bomb.site = b[4]
	g.nades = m[11].map(func(n): return {k = n[0], p = n[1], spin = n[2]})
	g.smokes = m[12]
	g.drops = m[13]
	if first:
		ready_guest = true
		joined.emit()
		g.round_started.emit()

func _interpolate() -> void:
	if snaps.is_empty(): return
	var at := game.now - DELAY
	var a: Array = snaps[0]
	var b: Array = snaps[0]
	for s in snaps:
		b = s
		if s[0] >= at: break
		a = s
	var k := clampf((at - a[0]) / maxf(.001, b[0] - a[0]), 0, 1)
	for i in game.ents.size():
		var e: Fighter = game.ents[i]
		if e == game.me or not e.alive: continue
		e.pos = b[1][i] if a[1][i].distance_to(b[1][i]) > 3.0 else a[1][i].lerp(b[1][i], k)
		e.yaw = lerp_angle(a[2][i].x, b[2][i].x, k)
		e.pitch = lerpf(a[2][i].y, b[2][i].y, k)
