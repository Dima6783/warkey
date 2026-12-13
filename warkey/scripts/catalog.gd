class_name Catalog
extends Node
## Каталог серверов: скачивает общий список и сам опрашивает каждый сервер.

signal changed(text: String) ## обновился список, text: что показать над ним

const MAX := 60
const WAIT := 6.0

var rows: Array = [] # {name, address, region, about, state: "wait", "on" или "off", rooms, players, ping, ...}
var http: HTTPRequest

func _ready() -> void:
	http = HTTPRequest.new()
	http.timeout = 12.0
	http.body_size_limit = 256 * 1024
	http.request_completed.connect(_got)
	add_child(http)
	set_process(false)

func refresh() -> void:
	stop()
	changed.emit("Загружаю список серверов...")
	if http.request(Data.CATALOG) != OK: changed.emit("Каталог серверов недоступен")

func stop() -> void:
	http.cancel_request()
	for r in rows: _close(r)
	rows.clear()
	set_process(false)

func _got(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		changed.emit("Каталог серверов недоступен")
		return
	fill(JSON.parse_string(body.get_string_from_utf8()))

## Список пришёл из сети: берём только понятные строки
func fill(x: Variant) -> void:
	for r in rows: _close(r)
	rows.clear()
	if not x is Dictionary or not x.get("servers") is Array:
		changed.emit("Каталог серверов недоступен")
		return
	var ok := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9.-]{0,79}:[0-9]{1,5}$")
	for s in x.servers.slice(0, MAX):
		if not s is Dictionary or not s.get("address") is String or not ok.search(s.address): continue
		var port: int = s.address.get_slice(":", 1).to_int()
		if port < 1 or port > 65535: continue
		rows.append({name = MapData.clean_name(str(s.get("name", ""))), address = s.address, region = str(s.get("region", "")).left(24), about = str(s.get("about", "")).left(80),
			host = s.address.get_slice(":", 0), port = port, state = "wait", rooms = 0, players = 0, ping = 0, t = WAIT,
			dns = IP.resolve_hostname_queue_item(s.address.get_slice(":", 0), IP.TYPE_IPV4), tcp = null, sent = false, at = 0, buf = PackedByteArray()})
	set_process(not rows.is_empty())
	_tell()

func _tell() -> void:
	var on := rows.filter(func(r): return r.state == "on").size()
	if rows.is_empty(): changed.emit("В каталоге пока нет серверов. Разместите свой первым.")
	elif rows.any(func(r): return r.state == "wait"): changed.emit("Проверяю серверы...")
	else: changed.emit(Lang.t("Серверов в сети: %d из %d") % [on, rows.size()])

func _close(r: Dictionary) -> void:
	if r.dns >= 0: IP.erase_resolve_item(r.dns)
	r.dns = -1
	if r.tcp: r.tcp.disconnect_from_host()
	r.tcp = null

func _done(r: Dictionary, state: String) -> void:
	_close(r)
	r.state = state
	# сначала живые и людные
	var rank := {"on": 0, "wait": 1, "off": 2}
	rows.sort_custom(func(a, b): return rank[a.state] < rank[b.state] if a.state != b.state else (a.players > b.players if a.players != b.players else a.ping < b.ping))
	_tell()

func _process(dt: float) -> void:
	for r in rows.duplicate():
		if r.state != "wait": continue
		r.t -= dt
		if r.t <= 0.0: _done(r, "off")
		elif r.dns >= 0: _resolve(r)
		else: _talk(r)
	if not rows.any(func(r): return r.state == "wait"): set_process(false)

func _resolve(r: Dictionary) -> void:
	var s := IP.get_resolve_item_status(r.dns)
	if s == IP.RESOLVER_STATUS_WAITING: return
	var ip := IP.get_resolve_item_address(r.dns) if s == IP.RESOLVER_STATUS_DONE else ""
	IP.erase_resolve_item(r.dns)
	r.dns = -1
	r.tcp = StreamPeerTCP.new()
	r.at = Time.get_ticks_msec()
	if ip == "" or r.tcp.connect_to_host(ip, r.port) != OK: _done(r, "off")

func _talk(r: Dictionary) -> void:
	var tcp: StreamPeerTCP = r.tcp
	tcp.poll()
	match tcp.get_status():
		StreamPeerTCP.STATUS_CONNECTING: return
		StreamPeerTCP.STATUS_CONNECTED: pass
		_:
			_done(r, "off")
			return
	if not r.sent:
		r.sent = true
		r.ping = Time.get_ticks_msec() - r.at
		var d := "{\"op\":\"list\"}".to_utf8_buffer()
		var h := PackedByteArray()
		h.resize(5)
		h.encode_u32(0, d.size())
		h[4] = 74
		tcp.put_data(h + d)
		return
	var n := tcp.get_available_bytes()
	if n > 0:
		var got := tcp.get_partial_data(n)
		if got[0] == OK: r.buf += got[1]
	if r.buf.size() < 5: return
	var size: int = r.buf.decode_u32(0)
	if size > Net.MAX_FRAME or r.buf[4] != 74: _done(r, "off")
	elif r.buf.size() >= size + 5:
		var m = JSON.parse_string(r.buf.slice(5, 5 + size).get_string_from_utf8())
		if not m is Dictionary or m.get("protocol") != Net.PROTOCOL or not m.get("rooms") is Array:
			_done(r, "off")
			return
		r.rooms = m.rooms.size()
		for x in m.rooms:
			if x is Dictionary and x.get("players") is float: r.players += clampi(int(x.players), 0, 10)
		_done(r, "on")
