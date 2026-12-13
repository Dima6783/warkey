class_name LanServer
extends Node
## Сервер внутри игры: одна комната для домашней сети. Протокол тот же, что у server/server.py.

const UDP_PORT := 7778
static var ASK := "WARKEY??".to_ascii_buffer()
const MAX_FRAME := 64 * 1024
const BACKLOG := 512 * 1024
const IDLE := 20.0
const MAX_CLIENTS := 24

class Peer:
	var id := 0
	var tcp: StreamPeerTCP
	var inb := PackedByteArray()
	var out := PackedByteArray()
	var name := "Игрок"
	var member := false
	var idle := 0.0
	var win := 0.0
	var frames := 0
	var bytes := 0
	var dead := false

var tcp := TCPServer.new()
var udp := PacketPeerUDP.new()
var port := 0
var title := ""
var sid := "%08x%04x" % [randi(), randi() % 65536]
var peers: Array[Peer] = []
var host: Peer = null
var room := {}
var password := ""
var next_id := 1

func start(owner_name: String) -> bool:
	title = Lang.t("Игра: %s") % owner_name
	for p in range(7777, 7788): # 7777 может занимать server.py
		if tcp.listen(p) == OK:
			port = p
			if udp.bind(UDP_PORT) != OK: udp = null
			return true
	return false

func stop() -> void:
	for p in peers:
		if p.member and p != host:
			_json(p, {op = "closed", text = "Ведущий закрыл комнату"})
			p.tcp.put_partial_data(p.out)
		p.tcp.disconnect_from_host()
	peers.clear()
	tcp.stop()
	if udp: udp.close()

func _process(dt: float) -> void:
	while tcp.is_connection_available():
		var s := tcp.take_connection()
		if peers.size() >= MAX_CLIENTS:
			s.disconnect_from_host()
			continue
		s.set_no_delay(true)
		var p := Peer.new()
		p.tcp = s
		p.id = next_id
		next_id += 1
		peers.append(p)
	for p in peers.duplicate(): _serve(p, dt)
	for p in peers.duplicate(): _flush(p)
	for p in peers.filter(func(x): return x.dead):
		_leave(p)
		p.tcp.disconnect_from_host()
		peers.erase(p)
	if udp: _answer()

func _serve(p: Peer, dt: float) -> void:
	p.tcp.poll()
	if p.tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		p.dead = true
		return
	p.idle += dt
	p.win += dt
	if p.win >= 1.0:
		p.win = 0.0
		p.frames = 0
		p.bytes = 0
	var n := p.tcp.get_available_bytes()
	if n > 0:
		var r := p.tcp.get_partial_data(n)
		if r[0] == OK: p.inb.append_array(r[1])
		p.idle = 0.0
	if p.idle > IDLE: p.dead = true
	var at := 0
	while p.inb.size() - at >= 5 and not p.dead:
		var size := p.inb.decode_u32(at)
		if size > MAX_FRAME:
			p.dead = true
			break
		if p.inb.size() - at - 5 < size: break
		var kind := p.inb[at + 4]
		var data := p.inb.slice(at + 5, at + 5 + size)
		at += 5 + size
		p.frames += 1
		p.bytes += size + 5
		if p != host and (p.frames > 150 or p.bytes > 60000): p.dead = true
		elif kind == 68: _relay(p, data)
		elif kind == 74: _control(p, data)
		else: p.dead = true
	if at > 0: p.inb = p.inb.slice(at)

func _send(p: Peer, kind: int, data: PackedByteArray) -> void:
	if p.dead: return
	var h := PackedByteArray()
	h.resize(5)
	h.encode_u32(0, data.size())
	h[4] = kind
	p.out.append_array(h)
	p.out.append_array(data)
	if p.out.size() > BACKLOG: p.dead = true

func _flush(p: Peer) -> void:
	if p.out.is_empty() or p.dead: return
	var r := p.tcp.put_partial_data(p.out)
	if r[0] != OK: p.dead = true
	elif r[1] > 0: p.out = p.out.slice(r[1])

func _json(p: Peer, m: Dictionary) -> void:
	_send(p, 74, JSON.stringify(m).to_utf8_buffer())

func _relay(p: Peer, data: PackedByteArray) -> void:
	if not p.member or not host: return
	if p != host:
		var h := PackedByteArray()
		h.resize(4)
		h.encode_u32(0, p.id)
		h.append_array(data)
		_send(host, 68, h)
		return
	if data.size() < 4: return
	var to := data.decode_u32(0)
	var body := data.slice(4)
	for q in peers:
		if q.member and q != host and (to == 0 or q.id == to): _send(q, 68, body)

func _info() -> Dictionary:
	var r := room.duplicate()
	r.players = peers.filter(func(q): return q.member).size()
	return r

func _rooms() -> Array:
	return [_info()] if host else []

func _control(p: Peer, data: PackedByteArray) -> void:
	var m = JSON.parse_string(data.get_string_from_utf8())
	if not m is Dictionary: return
	match m.get("op"):
		"ping": _json(p, {op = "pong", t = m.t if m.get("t") is float else 0.0})
		"list": _json(p, {op = "list", protocol = Net.PROTOCOL, sid = sid, name = title, rooms = _rooms()})
		"create":
			# комнату открывает только сама игра с этого же устройства
			if host or p.tcp.get_connected_host() != "127.0.0.1" or m.get("protocol") != Net.PROTOCOL:
				_json(p, {op = "error", text = "Здесь уже есть комната"})
				return
			host = p
			p.member = true
			p.name = str(m.get("player", "Игрок")).left(16)
			password = str(m.get("password", "")).strip_edges().left(32)
			room = {id = p.id, name = str(m.get("name", "")).left(28), mode = str(m.get("mode", "short")), host = p.name, map = str(m.get("map", "")).left(28), bots = m.get("bots") != false, max = 10, locked = password != ""}
			_json(p, {op = "created", room = p.id, id = p.id})
		"join": _join(p, m)
		"leave": _leave(p)
		"kick":
			if p != host: return
			for q in peers:
				if m.get("id") is float and q.id == int(m.id) and q.member and q != host:
					_leave(q)
					_json(q, {op = "closed", text = "Ведущий исключил вас из комнаты"})
		"maps", "map_get", "map_put": _json(p, {op = "error", text = "Общие карты хранит только отдельный сервер"})

func _join(p: Peer, m: Dictionary) -> void:
	var err := ""
	if m.get("protocol") != Net.PROTOCOL: err = "Версия игры не подходит этому серверу"
	elif p.member: err = "Вы уже в комнате"
	elif not host or m.get("room") != float(room.id): err = "Комната уже закрыта"
	elif _info().players >= 10: err = "Комната заполнена"
	elif password != "" and str(m.get("password", "")).strip_edges() != password: err = "Неверный пароль"
	if err != "":
		_json(p, {op = "error", text = err})
		return
	p.member = true
	p.name = MapData.clean_name(str(m.get("player", "Игрок"))).left(16)
	_json(p, {op = "joined", room = room.id, id = p.id, mode = room.mode})
	_json(host, {op = "peer_join", id = p.id, name = p.name})

func _leave(p: Peer) -> void:
	if not p.member: return
	p.member = false
	if p == host:
		host = null
		for q in peers:
			if q.member:
				q.member = false
				_json(q, {op = "closed", text = "Ведущий закрыл комнату"})
	elif host: _json(host, {op = "peer_leave", id = p.id})

func _answer() -> void:
	for _i in 16:
		if udp.get_available_packet_count() == 0: return
		var d := udp.get_packet()
		if d != ASK: continue
		udp.set_dest_address(udp.get_packet_ip(), udp.get_packet_port())
		udp.put_packet(JSON.stringify({protocol = Net.PROTOCOL, sid = sid, name = title, port = port, rooms = _rooms()}).to_utf8_buffer())
