extends Node
## Точка подключения античита. Доступна отовсюду как AntiCheat.
## Свой код пишите в res://anticheat/my_anticheat.gd, он подключается сам.
##
## memory: блок 128 байт в памяти процесса с меткой ASCII "WARKEY01", дальше Float64 little-endian:
## 8 счётчик, 16 x, 24 y, 32 z, 40 поворот, 48 наклон, 56 здоровье, 64 броня, 72 деньги,
## 80 патроны, 88 запас, 96 скорость, 104 раунд, 112 число флагов.

signal flagged(why: String, value: float)

var memory := PackedByteArray()
var plugins: Array = []
var flags: Array = []
var last := {}
var _seq := 0
var _shot := {k = "", t = -9.0}

func _ready() -> void:
	memory.resize(128)
	var tag := "WARKEY01".to_ascii_buffer()
	for i in 8: memory[i] = tag[i]
	if ResourceLoader.exists("res://anticheat/my_anticheat.gd"): register(load("res://anticheat/my_anticheat.gd").new())

func register(p: Object) -> void:
	plugins.append(p)

func flag(why: String, value := 0.0) -> void:
	if flags.size() < 200: flags.append({why = why, value = value})
	flagged.emit(why, value)
	_call("on_flag", [why, value])

func _call(m: String, args: Array) -> void:
	for p in plugins:
		if p.has_method(m): p.callv(m, args)

func round_start(n: int, score: Array) -> void:
	last = {}
	_call("on_round", [n, score.duplicate()])

func hit(at: float, weapon: String, damage: int, head: bool, victim: String) -> void:
	_call("on_hit", [{at = at, weapon = weapon, damage = damage, head = head, victim = victim}])

func shot(e: Fighter, k: String, at: float) -> void:
	if _shot.k == k and at >= _shot.t and at - _shot.t < 60.0 / Data.WP[k].rpm * .85: flag("слишком частая стрельба", at - _shot.t)
	_shot = {k = k, t = at}
	_call("on_shot", [{at = at, weapon = k, yaw = e.yaw, pitch = e.pitch}])

## Ввод игрока по сети на стороне ведущего: проверяем резкие развороты перед выстрелом
var _aim := {}
func remote_input(e: Fighter, at: float) -> void:
	var p: Array = _aim.get(e.peer, [e.yaw, at, 0])
	var turn := absf(wrapf(e.yaw - p[0], -PI, PI))
	var n: int = p[2]
	if turn > 1.2 and at - p[1] < .05 and e.in_trig:
		n += 1
		if n % 5 == 0: flag("мгновенная наводка: " + e.name, n)
	_aim[e.peer] = [e.yaw, at, n]
	_call("on_remote_input", [{at = at, name = e.name, peer = e.peer, yaw = e.yaw, pitch = e.pitch, fire = e.in_fire or e.in_trig}])

func tick(e: Fighter, at: float, round_n: int) -> void:
	_seq += 1
	var w = e.weps[e.cur] if e.cur < 3 else null
	var s := {at = at, pos = e.pos, yaw = e.yaw, pitch = e.pitch, hp = e.hp, armor = e.armor, money = e.money,
		mag = w.mag if w else 0, reserve = w.res if w else 0, weapon = e.gun_id(), speed = e.speed(), round = round_n}
	if not last.is_empty():
		var dt: float = at - last.at
		var d := Vector2(s.pos.x - last.pos.x, s.pos.z - last.pos.z).length()
		if dt > 0.0 and d > dt * 8.0 + .15: flag("скачок позиции", d)
		if s.hp > last.hp: flag("здоровье выросло", s.hp - last.hp)
	if s.money < 0 or s.money > 16000: flag("неверные деньги", s.money)
	if w and w.mag > Data.WP[w.k].mag: flag("неверный магазин", w.mag)
	last = s
	var v := [_seq, e.pos.x, e.pos.y, e.pos.z, e.yaw, e.pitch, e.hp, e.armor, e.money, s.mag, s.reserve, s.speed, round_n, flags.size()]
	for i in v.size(): memory.encode_double(8 + i * 8, v[i])
	_call("on_tick", [s.duplicate()])
