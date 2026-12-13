class_name Game
extends Node
## Правила матча, стрельба, гранаты и боты. Не зависит от графики, поэтому проверяется без окна.

signal shot(e: Fighter, k: String, ends: Array)
signal impact(p: Vector3, n: Vector3)
signal blood(p: Vector3)
signal boom(p: Vector3, radius: float)
signal sound(id: String, p: Vector3, own: bool)
signal message(text: String, time: float)
signal killed(by: Fighter, v: Fighter, k: String, head: bool)
signal hit_mark(head: bool)
signal hurt_me(from_yaw: float)
signal round_started
signal map_changed
signal equipped(e: Fighter)
signal match_over(win: bool)
signal talked(e: Fighter, phrase: int)
signal action(cmd: String, arg: Variant) # команда гостя, уходит ведущему

const ROT_CHANCE := .9
const ATTACK_SLOW := 1.9 # насколько медленнее реагирует атакующий на бегу
const SET_BONUS := .3 # насколько быстрее реагирует защитник, который держит угол

var grid := Grid.new()
var ac: Node = null # античит, может отсутствовать
var now := 0.0
var ents: Array[Fighter] = []
var me: Fighter
var bots_on := true # свободные места занимают боты
var dif: Dictionary = Data.DIF[1]
var auto_me := false # игроком управляет бот (для проверки)
var round_n := 0
var score := [0, 0]
var streak := [0, 0]
var phase := "menu" # freeze, live, planted, end, over
var t := 0.0
var buy_t := 0.0
var base := 1
var half := false
var plan := 1
var alarm := 0
var alarm_t := 0.0
var bomb := {st = "none", who = null, p = Vector3.ZERO, t = 0.0, beep = 0.0, flash = 0.0, site = 0}
var nades: Array = []
var smokes: Array = []
var drops: Array = []

var mode: Dictionary = Data.MODES.short
var my_name := "Вы"
var remote := false # гость: матч считает ведущий
var hosting := false
var out: Array = [] # события для гостей
var hist: Array = [] # прошлые позиции для честных попаданий по сети
var drop_id := 0

# ---------- матч и раунды ----------
func set_map(m: MapData) -> void:
	phase = "menu"
	nades.clear()
	smokes.clear()
	drops.clear()
	grid = Grid.new(m)
	map_changed.emit()

## Бесплатное снаряжение: схватка и ожидание соперников
func free_buy() -> bool:
	return is_dm() or phase == "warm"

func teams_ready() -> bool:
	var n := [0, 0]
	for e in ents:
		if not e.absent: n[e.sq] += 1
	return n[0] > 0 and n[1] > 0

func _restart() -> void:
	round_n = 0
	score = [0, 0]
	streak = [0, 0]
	half = false
	for e in ents:
		e.money = mode.cash
		e.alive = false
		e.kills = 0
		e.deaths = 0
	start_round()

## Игрок вышел, места бота для него нет
func vacate(e: Fighter) -> void:
	if bomb.st == "held" and bomb.who == e: _drop_bomb(e)
	e.absent = true
	e.alive = false
	e.name = ""
	e.pos = Vector3(0, -50, 0)

func _drop_bomb(v: Fighter) -> void:
	bomb.st = "drop"
	bomb.who = null
	bomb.p = Vector3(v.pos.x, grid.height(v.pos.x, v.pos.z, v.pos.y), v.pos.z)

func side(e: Fighter) -> int: ## 0 защита, 1 атака
	return (1 - base if half else base) ^ e.sq

func live(s: int) -> Array[Fighter]:
	return ents.filter(func(e): return e.alive and side(e) == s)

func give(e: Fighter, n: int) -> void:
	e.money = clampi(e.money + n, 0, 16000)

## Всё, что видно и слышно, проходит здесь: у себя сразу, гостям через сеть
func fire(kind: String, a: Array) -> void:
	if hosting: out.append([kind, a])
	play_event(kind, a)

func play_event(kind: String, a: Array) -> void:
	match kind:
		"snd": sound.emit(a[0], a[1], a[2] == -2 or a[2] == me.idx)
		"jingle": sound.emit("win" if a[0] == me.sq else "lose", Vector3.ZERO, true)
		"say": _say(a[0], a[1], a[2])
		"shot": shot.emit(ents[a[0]], a[1], a[2])
		"hole": impact.emit(a[0], a[1])
		"blood": blood.emit(a[0])
		"boom": boom.emit(a[0], a[1])
		"hit": if a[0] == me.idx: hit_mark.emit(a[1])
		"hurt": if a[0] == me.idx: hurt_me.emit(a[1])
		"kill": killed.emit(ents[a[0]] if a[0] >= 0 else null, ents[a[1]], a[2], a[3])
		"eq": equipped.emit(ents[a[0]])
		"round": round_started.emit()
		"over": match_over.emit(score[me.sq] > score[1 - me.sq])
		"talk": if ents[a[0]].sq == me.sq: talked.emit(ents[a[0]], a[1])

func _say(kind: String, a: Variant, time: float) -> void:
	var s := ""
	match kind:
		"warm": s = "Ждём соперников. Пока можно тренироваться"
		"round": s = "Схватка: побеждает команда с большим числом убийств" if is_dm() else ("Атака: заложи заряд на A или B" if side(me) else "Защита: удержи точки A и B")
		"win": s = Lang.t(("Матч выигран!" if a[0] == me.sq else "Матч проигран.") if is_dm() else ("Раунд выигран!" if a[0] == me.sq else "Раунд проигран.")) + " " + Lang.why(str(a[1]))
		"carry": if a == me.idx: s = "Заряд у вас"
		"plant": s = Lang.t("Заряд заложен на %s") % ("A" if a == 1 else "B")
	if s != "": message.emit(s, time)

func is_dm() -> bool:
	return mode.has("dm")

## seats: номер места -> [id игрока, имя, номер ввода]
func make_ents(seats := {}) -> void:
	for e in ents: e.tg = null
	ents.clear()
	for q in 2:
		for i in 5:
			var e := Fighter.new()
			e.sq = q
			e.i = i
			e.idx = q * 5 + i
			e.name = Data.NAMES[q][i]
			e.is_bot = auto_me or i > 0 or q > 0
			e.reset_gear()
			if seats.has(e.idx):
				e.is_bot = false
				e.peer = seats[e.idx][0]
				e.name = seats[e.idx][1]
				e.seq = seats[e.idx][2]
			elif e.is_bot and not bots_on:
				e.is_bot = false
				vacate(e)
			ents.append(e)
	me = ents[0]
	me.name = my_name

func new_match(start_side: int, level: int, mode_id := "full", seats := {}) -> void:
	bomb.st = "none"
	make_ents(seats)
	mode = Data.MODES[mode_id]
	for e in ents: e.money = mode.cash
	hist.clear()
	out.clear()
	round_n = 0
	score = [0, 0]
	streak = [0, 0]
	half = false
	base = start_side
	dif = Data.DIF[mini(level, 2)]
	start_round()

func start_round() -> void:
	var warm := not bots_on and not is_dm() and not teams_ready()
	if not warm and not is_dm() and round_n == mode.half and not half:
		half = true
		streak = [0, 0]
		for e in ents:
			e.money = mode.cash
			e.alive = false
	round_n = 0 if warm else round_n + 1
	phase = "warm" if warm else "freeze"
	t = mode.freeze
	buy_t = 1e6 if free_buy() else t + 18.0
	plan = grid.plans.pick_random()
	alarm = 0
	nades.clear()
	smokes.clear()
	drops.clear()
	var sp := [grid.spawn[0].duplicate(), grid.spawn[1].duplicate()]
	sp[0].shuffle()
	sp[1].shuffle()
	var n := [0, 0]
	for e in ents:
		if e.absent: continue
		var s := side(e)
		if not e.alive or round_n <= 1: e.reset_gear()
		e.pos = grid.center(sp[s][n[s]])
		n[s] += 1
		e.vel = Vector3.ZERO
		e.hp = 100
		e.alive = true
		e.yaw = 0.0 if s else PI
		e.pitch = 0.0
		e.px = 0.0
		e.py = 0.0
		e.rl = 0.0
		e.next = 0.0
		e.cr = false
		e.on = true
		e.use = 0.0
		e.seen = -9.0
		e.si = 0
		e.scoped = false
		e.refill()
		e.in_crouch = false
		e.safe = 0.0
		e.cur = 0 if e.weps[0] else 1
		if free_buy(): _dm_gear(e)
		if e.is_bot:
			e.tg = null
			e.scan = randf() * .2
			e.wait = randf() * 7.0
			e.stage = 0
			e.way = grid.ways[plan - 1][e.i % grid.ways[plan - 1].size()]
			e.gk = ""
			e.burst = 0
			e.pause_t = 0.0
			e.look_t = 0.0
			e.lk_t = -9.0
			e.stuck = 0.0
			e.rot = false
			e.kind = (n[0] - 1) % 5 if s == 0 else 0
			_bot_buy(e)
	bomb = {st = "none" if free_buy() else "held", who = null if free_buy() else live(1).pick_random(), p = Vector3.ZERO, t = 0.0, beep = 0.0, flash = 0.0, site = 0}
	if ac: ac.round_start(round_n, score)
	fire("say", ["warm" if warm else "round", 0, 4.0])
	fire("round", [])

func _dm_gear(e: Fighter) -> void:
	e.armor = 100
	e.helm = true
	e.he = true
	if e.is_bot or not e.weps[0]: e.weps[0] = Fighter.weap(["osa", "vyp", "kryazh", "vyp", "kryazh", "bobr", "tsaplya"].pick_random())
	e.refill()
	e.cur = 0

## Возрождение в схватке: свободная клетка подальше от врагов
func _respawn(e: Fighter) -> void:
	var best := 0
	var bd := -1.0
	for _i in 14:
		var k: int = grid.walk.pick_random()
		var d := 1e9
		for o in ents:
			if o.alive and o.sq != e.sq: d = minf(d, o.dist(grid.center(k)))
		if d > bd:
			bd = d
			best = k
	if bd < 0.0: return
	e.pos = grid.center(best)
	e.vel = Vector3.ZERO
	e.hp = 100
	e.alive = true
	e.rl = 0.0
	e.px = 0.0
	e.py = 0.0
	e.tg = null
	e.gk = ""
	e.lk_t = -9.0
	e.safe = now + 1.5
	e.yaw = yaw_to(e.pos, grid.middle())
	_dm_gear(e)
	if ac and e == me: ac.last = {} # возрождение не скачок и не лечение
	fire("eq", [e.idx])

func _win(s: int, why: String) -> void:
	if phase == "end" or phase == "over": return
	phase = "end"
	t = 5.0
	var q := 0 if side(ents[0]) == s else 1
	score[q] += 1
	streak[q] = 0
	streak[1 - q] = mini(4, streak[1 - q] + 1)
	for e in ents: give(e, 3200 if e.sq == q else 1400 + (streak[1 - q] - 1) * 500)
	fire("say", ["win", [q, why], 5.0])
	fire("jingle", [q])
	if score[q] >= mode.win: phase = "over"

func step(dt: float) -> void:
	now += dt
	if hosting:
		var snap := PackedVector3Array()
		for e in ents: snap.append(e.pos)
		hist.append([now, snap])
		while hist.size() > 40: hist.pop_front()
	for e in ents:
		if not e.alive: continue
		if e.is_bot: _bot_tick(e, dt)
		else: _player_tick(e, dt)
		var w = e.weps[e.cur] if e.cur < 3 else null
		if w and w.mag <= 0 and now - e.last_s > .25: reload(e)
	_nades(dt)
	_round_tick(dt)

func _round_tick(dt: float) -> void:
	t -= dt
	buy_t -= dt
	if alarm and now > alarm_t: alarm = 0
	if is_dm():
		_dm_tick()
		return
	if not bots_on and phase != "over":
		if teams_ready() == (phase == "warm"): # соперник пришёл или ушёл последний
			_restart()
			return
		if phase == "warm":
			for e in ents:
				if not e.alive and not e.absent and now - e.died > 2.0: _respawn(e)
			return
	var a := live(1).size()
	var d := live(0).size()
	match phase:
		"freeze":
			if t <= 0.0:
				phase = "live"
				t = mode.time
				fire("snd", ["start", Vector3.ZERO, -2])
		"live":
			if a == 0: _win(0, "Атака уничтожена")
			elif d == 0: _win(1, "Защита уничтожена")
			elif t <= 0.0: _win(0, "Время вышло")
		"planted":
			if d == 0: _win(1, "Защита уничтожена")
		"end":
			if t <= 0.0:
				start_round()
				return
		"over":
			if t <= 0.0:
				phase = "menu"
				fire("over", [])
				return
	if bomb.st == "planted":
		bomb.t -= dt
		bomb.beep -= dt
		bomb.flash -= dt
		if bomb.beep <= 0.0:
			bomb.beep = clampf(bomb.t / 40.0, .09, 1.0)
			bomb.flash = .12
			fire("snd", ["beep", bomb.p, -1])
		if bomb.t <= 0.0:
			bomb.st = "gone"
			if phase == "planted": _win(1, "Заряд взорван")
			_explode(bomb.p, null, 20.0, 320.0, "bomb")
	if bomb.st == "drop":
		for e in live(1):
			if e.dist(bomb.p) < 1.1:
				bomb.st = "held"
				bomb.who = e
				fire("say", ["carry", e.idx, 2.0])
				break
	for i in range(drops.size() - 1, -1, -1):
		var o = drops[i]
		if now - o.t < .6: continue
		for e in ents:
			if e.alive and not e.weps[0] and e.dist(o.p) < 1.0 and absf(e.pos.y - o.p.y) < 1.0:
				e.weps[0] = o.w
				drops.remove_at(i)
				select(e, 0)
				break

func _dm_tick() -> void:
	match phase:
		"freeze":
			if t <= 0.0:
				phase = "live"
				t = mode.time
				fire("snd", ["start", Vector3.ZERO, -2])
		"live":
			for q in 2:
				score[q] = 0
				for e in ents:
					if e.sq == q: score[q] += e.kills
			for e in ents:
				if not e.alive and not e.absent and now - e.died > 3.0: _respawn(e)
			if t <= 0.0:
				phase = "over"
				t = 6.0
				var q := 0 if score[0] > score[1] else 1
				fire("say", ["win", [q, "Счёт %d : %d" % score], 6.0])
				fire("jingle", [q])
		"over":
			if t <= 0.0:
				phase = "menu"
				fire("over", [])

func _use_tick(e: Fighter, held: bool, dt: float) -> void:
	var s := side(e)
	var m := ""
	if s == 1 and bomb.st == "held" and bomb.who == e and phase == "live" and grid.site[grid.cell(e.pos)]: m = "plant"
	if s == 0 and bomb.st == "planted" and phase == "planted" and e.dist(bomb.p) < 1.7: m = "defuse"
	e.use_mode = m
	if m == "" or not held or not e.on or e.speed() > .6:
		e.use = 0.0
		return
	e.use_need = 3.0 if m == "plant" else (5.0 if e.kit else 10.0)
	e.use += dt
	if e.use < e.use_need: return
	e.use = 0.0
	give(e, 300)
	if m == "plant":
		bomb.st = "planted"
		bomb.who = null
		bomb.p = e.pos
		bomb.t = 40.0
		bomb.site = grid.site[grid.cell(e.pos)]
		phase = "planted"
		fire("say", ["plant", bomb.site, 3.0])
		fire("snd", ["plant", Vector3.ZERO, -2])
	else:
		bomb.st = "done"
		_win(0, "Заряд обезврежен")

# ---------- магазин и снаряжение ----------
func buy(e: Fighter, k: String) -> bool:
	if not Data.WP.has(k) and not Data.GEAR.has(k) or k == "nozh": return false
	var price: int = 0 if free_buy() else Data.item(k).price
	if e.money < price or owns(e, k): return false
	match k:
		"armor": e.armor = 100
		"helm":
			e.armor = 100
			e.helm = true
		"kit":
			if side(e): return false
			e.kit = true
		"he": e.he = true
		"smoke": e.sm = true
		_:
			var s: int = Data.WP[k].slot
			if s == 0 and not free_buy(): drop_gun(e)
			e.weps[s] = Fighter.weap(k)
			e.cur = -1
			select(e, s)
	e.money -= price
	return true

func owns(e: Fighter, k: String) -> bool:
	match k:
		"armor": return e.armor >= 100
		"helm": return e.helm and e.armor >= 100
		"kit": return e.kit
		"he": return e.he
		"smoke": return e.sm
	return e.weps.any(func(w): return w and w.k == k)

func _bot_buy(e: Fighter) -> void:
	if not e.weps[0] and randf() < .9:
		if e.money >= 4000: buy(e, "tsaplya" if e.money > 6200 and randf() < .35 else ("vyp" if randf() < .5 else "kryazh"))
		elif e.money >= 2300: buy(e, "osa" if randf() < .75 else "bobr")
	if not buy(e, "helm"): buy(e, "armor")
	if side(e) == 0 and randf() < .5: buy(e, "kit")
	if randf() < .5: buy(e, "he")

func has_slot(e: Fighter, s: int) -> bool:
	return e.he if s == 3 else (e.sm if s == 4 else e.weps[s] != null)

func select(e: Fighter, s: int) -> void:
	if e.cur == s or not has_slot(e, s): return
	e.cur = s
	e.rl = 0.0
	e.si = 0
	e.scoped = false
	e.next = maxf(e.next, now + .45)
	fire("eq", [e.idx])

func cycle(e: Fighter, d: int) -> void:
	var s := e.cur
	for _i in 5:
		s = posmod(s + d, 5)
		if has_slot(e, s): break
	select(e, s)

func drop_gun(e: Fighter) -> void:
	if not e.weps[0]: return
	drop_id += 1
	drops.append({id = drop_id, w = e.weps[0], p = Vector3(e.pos.x, grid.height(e.pos.x, e.pos.z, e.pos.y) + .05, e.pos.z), t = now, yaw = randf() * TAU})
	e.weps[0] = null

func drop_near(e: Fighter) -> int:
	for i in drops.size():
		if e.dist(drops[i].p) < 1.6: return i
	return -1

func pick_up(e: Fighter) -> void:
	var i := drop_near(e)
	if i < 0 or not e.alive or e.use_mode != "": return
	var w = drops[i].w
	drops.remove_at(i)
	drop_gun(e)
	e.weps[0] = w
	e.cur = 1
	select(e, 0)

func reload(e: Fighter) -> void:
	if e.cur > 1 or e.rl > 0.0: return
	var w = e.weps[e.cur]
	if not w or w.mag >= Data.WP[w.k].mag or w.res <= 0: return
	e.rl = now + Data.WP[w.k].rl
	e.scoped = false
	fire("snd", ["reload", e.pos, e.idx])

## Команды человека. У гостя они уходят ведущему.
func act(cmd: String, arg: Variant = null) -> void:
	if remote: action.emit(cmd, arg)
	else: do_act(me, cmd, arg)

func do_act(e: Fighter, cmd: String, arg: Variant) -> void:
	if cmd == "talk":
		if arg is int and arg >= 0 and arg < Data.PHRASES.size() and now > e.look_t:
			e.look_t = now + 1.5 # у людей это поле свободно: пауза между фразами
			fire("talk", [e.idx, arg])
			if arg < 2 and side(e) == 1 and plan != arg + 1 and grid.plans.has(arg + 1):
				plan = arg + 1
				for q in live(1):
					q.gk = ""
					q.stage = 0
					q.way = grid.ways[plan - 1][0]
		return
	if not e.alive: return
	match cmd:
		"buy": if arg is String and buy_t > 0.0 and phase != "end" and buy(e, arg): fire("snd", ["buy", e.pos, e.idx])
		"select": if arg is int and arg >= 0 and arg < 5: select(e, arg)
		"cycle": cycle(e, 1 if arg is int and arg > 0 else -1)
		"reload": reload(e)
		"pick": pick_up(e)
		"scope": # без указания переключает, с указанием ставит
			var w: Dictionary = Data.WP[e.gun_id()]
			e.scoped = w.has("rpm") and not w.has("melee") and e.rl == 0.0 and (arg if arg is bool else not e.scoped)

# ---------- стрельба ----------
static func dir_of(yaw: float, pitch: float) -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

static func yaw_to(a: Vector3, b: Vector3) -> float:
	return atan2(a.x - b.x, a.z - b.z)

func spread(e: Fighter) -> float:
	var w: Dictionary = Data.WP[e.gun_id()]
	if not w.has("rpm"): return .004
	var s: float = .0008 if w.has("zoom") and (e.is_bot or e.scoped) else (w.sp * .6 if e.scoped else w.sp)
	s += w.mv * maxf(0.0, e.speed() / 5.2 - .22) * 1.2 + (0.0 if e.on else .09) + mini(e.si, 12) * (.0011 if w.has("auto") else .002)
	return s * .72 if e.cr else s

## Пересечение луча с вертикальным цилиндром
static func _cyl(o: Vector3, d: Vector3, e: Vector3, r: float, y0: float, y1: float) -> float:
	var a := d.x * d.x + d.z * d.z
	if a < 1e-6: return 1e9
	var fx := o.x - e.x
	var fz := o.z - e.z
	var b := fx * d.x + fz * d.z
	var q := b * b - a * (fx * fx + fz * fz - r * r)
	if q < 0.0: return 1e9
	var s := sqrt(q)
	var lo := maxf((-b - s) / a, 0.0)
	var hi := (-b + s) / a
	if absf(d.y) > 1e-6:
		var u := (y0 - o.y) / d.y
		var v := (y1 - o.y) / d.y
		lo = maxf(lo, minf(u, v))
		hi = minf(hi, maxf(u, v))
	elif o.y < y0 or o.y > y1: return 1e9
	return lo if lo <= hi else 1e9

## Зоны попадания: голова x4, живот x1,25, грудь x1, ноги x0,75
func hit_test(o: Vector3, d: Vector3, e: Fighter) -> Dictionary:
	var best := {t = 1e9, part = "", m = 1.0}
	var v := o - Vector3(e.pos.x - sin(e.yaw) * .02, e.eye(), e.pos.z - cos(e.yaw) * .02)
	var b := v.dot(d)
	var q := b * b - (v.length_squared() - .0256)
	if q >= 0.0 and -b - sqrt(q) > 0.0: best = {t = -b - sqrt(q), part = "head", m = 4.0}
	var k := .68 if e.cr else 1.0
	for z in [[.25, 1.02, 1.46, "chest", 1.0], [.23, .8, 1.02, "stomach", 1.25], [.2, 0.0, .8, "legs", .75]]:
		var tt := _cyl(o, d, e.pos, z[0], e.pos.y + z[1] * k, e.pos.y + z[2] * k)
		if tt < best.t: best = {t = tt, part = z[3], m = z[4]}
	return best

func shoot(e: Fighter) -> void:
	if now < e.next: return
	if e.cur > 2:
		e.next = now + .9
		var k := e.gun_id()
		_throw(e, k, 15.0)
		if k == "he": e.he = false
		else: e.sm = false
		e.cur = 0 if e.weps[0] else 1
		fire("eq", [e.idx])
		return
	var it: Dictionary = e.weps[e.cur]
	var w: Dictionary = Data.WP[it.k]
	var melee: bool = w.has("melee")
	if e.rl > 0.0: return
	if it.mag <= 0:
		e.next = now + .25
		reload(e)
		return
	if now - e.last_s > 60.0 / w.rpm + .22: e.si = 0
	e.next = now + 60.0 / w.rpm
	e.last_s = now
	e.safe = 0.0
	if not melee: it.mag -= 1
	if e == me and ac: ac.shot(e, it.k, now)
	var o := Vector3(e.pos.x, e.eye(), e.pos.z)
	var sp := spread(e)
	var acc := {}
	var ends := []
	var real := _rewind(e)
	for i in w.get("pel", 1):
		var a := randf() * TAU
		var r := sqrt(randf()) * sp
		var d := dir_of(e.yaw + e.py + cos(a) * r, clampf(e.pitch + e.px + sin(a) * r, -1.55, 1.55))
		var g := grid.ray(o, d, 1.9 if melee else 140.0)
		var bt: float = g.t
		var v: Fighter = null
		var b := {}
		for q in ents:
			if q.alive and q.sq != e.sq:
				var c := hit_test(o, d, q)
				if c.t < bt:
					bt = c.t
					b = c
					v = q
		var p := o + d * bt
		if not melee and i < 3: ends.append(p)
		if v:
			fire("blood", [p])
			var dm: float = w.dmg * b.m * pow(w.fall, bt / 25.0)
			if v.armor > 0 and (v.helm if b.part == "head" else b.part != "legs"):
				v.armor = maxi(0, v.armor - int(dm * .22))
				dm *= w.pen
			var s: Array = acc.get(v, [0.0, false])
			acc[v] = [s[0] + dm, s[1] or b.part == "head"]
		elif g.n != Vector3.ZERO and not melee: fire("hole", [p, g.n])
	for q in real: q.pos = real[q]
	fire("shot", [e.idx, it.k, ends])
	var head := false
	for v in acc:
		head = head or acc[v][1]
		hurt(v, maxi(1, roundi(acc[v][0])), e, it.k, acc[v][1])
	if acc.size() and not e.is_bot: fire("hit", [e.idx, head])
	if not melee:
		for q in ents:
			if q.is_bot and q.alive and q.sq != e.sq and not q.tg and q.dist(e.pos) < 26.0:
				q.look_yaw = yaw_to(q.pos, e.pos)
				q.look_t = 1.3
		# предсказуемый рисунок отдачи: вверх, затем влево и вправо
		e.px = minf(.19, e.px + w.rv * (.6 if e.si < 2 else 1.0) * (.8 if e.cr else 1.0))
		e.py += sin(e.si * .62) * w.rh * (1.6 if e.si > 4 else .5)
		e.seen = now
	e.si += 1
	if w.has("zoom"): e.scoped = false

## Для игрока по сети возвращает врагов туда, где он их видел (не дальше 0,35 с назад)
func _rewind(e: Fighter) -> Dictionary:
	var real := {}
	if e.peer == 0 or hist.is_empty(): return real
	var at := clampf(e.view_t, now - .35, now)
	var snap: PackedVector3Array = hist[0][1]
	for f in hist:
		if f[0] > at: break
		snap = f[1]
	for q in ents:
		if q.sq != e.sq and q.alive:
			real[q] = q.pos
			q.pos = snap[q.idx]
	return real

func hurt(v: Fighter, d: int, by: Fighter, k: String, head: bool) -> void:
	if not v.alive or phase == "freeze" or phase == "over" or now < v.safe: return
	v.hp -= d
	if by and v.is_bot:
		v.look_yaw = yaw_to(v.pos, by.pos)
		v.look_t = 1.6
	if by == me and ac: ac.hit(now, k, d, head, v.name)
	if not v.is_bot: fire("hurt", [v.idx, yaw_to(v.pos, by.pos) if by and by != v else INF])
	if v.hp > 0: return
	v.hp = 0
	v.alive = false
	v.deaths += 1
	v.died = now
	v.scoped = false
	if by and by != v:
		by.kills += 1
		give(by, Data.WP[k].rew if Data.WP.has(k) else 300)
	if not free_buy(): drop_gun(v)
	if bomb.st == "held" and bomb.who == v: _drop_bomb(v)
	fire("kill", [by.idx if by else -1, v.idx, k, head])

# ---------- гранаты ----------
func _throw(e: Fighter, k: String, power: float) -> void:
	var d := dir_of(e.yaw, clampf(e.pitch + .16, -1.4, 1.4))
	nades.append({k = k, by = e, p = Vector3(e.pos.x, e.eye(), e.pos.z), v = d * power + Vector3(e.vel.x * .5, 1.5, e.vel.z * .5), t = 1.6 if k == "he" else 1.9, spin = 0.0})
	fire("snd", ["throw", e.pos, e.idx])

func _nades(dt: float) -> void:
	for i in range(nades.size() - 1, -1, -1):
		var n: Dictionary = nades[i]
		var p: Vector3 = n.p
		var v: Vector3 = n.v
		n.t -= dt
		v.y -= 13.0 * dt
		var bounced := false
		if grid.solid(p.x + v.x * dt, p.z, p.y):
			v.x *= -.45
			bounced = true
		else: p.x += v.x * dt
		if grid.solid(p.x, p.z + v.z * dt, p.y):
			v.z *= -.45
			bounced = true
		else: p.z += v.z * dt
		var roof := grid.over(floori(p.x / Grid.S), floori(p.z / Grid.S))
		var g := grid.height(p.x, p.z, p.y) + .06
		if p.y < roof and p.y + v.y * dt > roof - .06: # отскок от потолка
			p.y = roof - .07
			v.y *= -.3
			bounced = true
		else: p.y += v.y * dt
		if p.y < g:
			p.y = g
			bounced = bounced or v.y < -1.5
			v = Vector3(v.x * .6, v.y * -.35, v.z * .6)
		n.p = p
		n.v = v
		n.spin += dt * (absf(v.x) + absf(v.z))
		if bounced: fire("snd", ["bounce", p, -1])
		if n.t <= 0.0:
			nades.remove_at(i)
			if n.k == "he": _explode(p, n.by, 7.5, 105.0, "he")
			else:
				smokes.append({p = p + Vector3(0, 1.2, 0), t = 15.0})
				fire("snd", ["smoke", p, -1])
	for i in range(smokes.size() - 1, -1, -1):
		smokes[i].t -= dt
		if smokes[i].t <= 0.0: smokes.remove_at(i)

func _explode(p: Vector3, by: Fighter, radius: float, dmg: float, k: String) -> void:
	fire("boom", [p, radius])
	for e in ents:
		if not e.alive or (by and e.sq == by.sq and e != by): continue
		var d := e.pos + Vector3(0, .6, 0) - p
		var l := d.length()
		if l > radius: continue
		if k == "he" and l > .6 and grid.ray(p + Vector3(0, .3, 0), d / l, l).t < l - .05: continue
		hurt(e, maxi(1, roundi(dmg * pow(1.0 - l / radius, 1.2) * (.65 if e.armor > 0 else 1.0))), by, k, false)

# ---------- движение ----------
const TALL := 1.78 ## рост стоя
const LOW := 1.25 ## рост в приседе

func _move(e: Fighter, dir: Vector2, dt: float, jump: bool, slow: bool) -> void:
	dir = dir.limit_length(1.0)
	# под низким потолком, например в окне, встать нельзя
	if not e.cr and e.pos.y + TALL > grid.min_lid(e.pos.x, e.pos.z, e.pos.y): e.cr = true
	var tall := LOW if e.cr else TALL
	var moving := dir.length() > .05
	var sp: float = 5.2 * Data.WP[e.gun_id()].spd * (.42 if e.cr else (.5 if slow else 1.0)) * ((.5 if e.optic() else .7) if e.scoped else 1.0)
	if e.on or moving:
		var k := 1.0 - exp(-((11.0 if moving else 9.0) if e.on else 1.6) * dt)
		e.vel.x += (dir.x * sp - e.vel.x) * k
		e.vel.z += (dir.y * sp - e.vel.z) * k
	if jump and e.on:
		e.vel.y = 6.5
		e.on = false
	var top := e.pos.y + .34
	var n := e.pos.x + e.vel.x * dt
	if grid.max_h(n, e.pos.z, e.pos.y) > top or grid.min_lid(n, e.pos.z, e.pos.y) < e.pos.y + tall: e.vel.x = 0.0
	else: e.pos.x = n
	n = e.pos.z + e.vel.z * dt
	if grid.max_h(e.pos.x, n, e.pos.y) > top or grid.min_lid(e.pos.x, n, e.pos.y) < e.pos.y + tall: e.vel.z = 0.0
	else: e.pos.z = n
	e.vel.y -= 18.0 * dt
	var lid := grid.min_lid(e.pos.x, e.pos.z, e.pos.y)
	var g := grid.max_h(e.pos.x, e.pos.z, e.pos.y)
	if e.vel.y > 0.0 and e.pos.y + e.vel.y * dt + tall > lid: e.vel.y = 0.0 # головой в потолок
	e.pos.y += e.vel.y * dt
	if e.pos.y <= g:
		if e.vel.y < -5.0: fire("snd", ["land", e.pos, e.idx])
		e.pos.y = g
		e.vel.y = 0.0
		e.on = true
	elif e.pos.y > g + .02: e.on = false
	for o in ents:
		if o == e or not o.alive or absf(o.pos.y - e.pos.y) > 1.5: continue
		var d := Vector2(e.pos.x - o.pos.x, e.pos.z - o.pos.z)
		var l := d.length()
		if l < .62 and l > .001:
			d *= (.62 - l) * .5 / l
			if grid.max_h(e.pos.x + d.x, e.pos.z + d.y, e.pos.y) <= top and grid.min_lid(e.pos.x + d.x, e.pos.z + d.y, e.pos.y) >= e.pos.y + tall:
				e.pos.x += d.x
				e.pos.z += d.y
	var v := e.speed()
	if e.on and v > 3.1:
		e.step_d += v * dt
		if e.step_d > 2.3:
			e.step_d = 0.0
			fire("snd", ["step", e.pos, e.idx])
	var f := exp(-(2.8 if now < e.next + .1 else 9.0) * dt)
	e.px *= f
	e.py *= f
	if e.rl > 0.0 and now >= e.rl:
		var w: Dictionary = e.weps[e.cur]
		var a: int = mini(Data.WP[w.k].mag - w.mag, w.res)
		w.mag += a
		w.res -= a
		e.rl = 0.0
		e.si = 0

func _player_tick(e: Fighter, dt: float) -> void:
	e.cr = e.in_crouch
	var m := e.in_move
	var frozen := phase == "freeze"
	if frozen or e.use > 0.0: m = Vector2.ZERO
	var s := sin(e.yaw)
	var c := cos(e.yaw)
	_move(e, Vector2(-s * m.y + c * m.x, -c * m.y - s * m.x), dt, e.in_jump and not frozen, e.in_slow)
	if not frozen and e.use <= 0.0 and (e.in_trig or (e.in_fire and Data.WP[e.gun_id()].has("auto"))): shoot(e)
	e.in_trig = false
	_use_tick(e, e.in_use, dt)
	if ac and e == me: ac.tick(e, now, round_n)

## Шаг гостя: своё движение сразу, остальное приходит от ведущего
func guest_step(dt: float) -> void:
	now += dt
	t -= dt
	buy_t -= dt
	if not me.alive: return
	me.cr = me.in_crouch
	var m := Vector2.ZERO if phase == "freeze" or me.use > 0.0 else me.in_move
	var s := sin(me.yaw)
	var c := cos(me.yaw)
	_move(me, Vector2(-s * m.y + c * m.x, -c * m.y - s * m.x), dt, me.in_jump and phase != "freeze", me.in_slow)
	if ac: ac.tick(me, now, round_n)

# ---------- боты ----------
func sees(e: Fighter, o: Fighter, fov: bool) -> bool:
	var a := Vector3(e.pos.x, e.eye(), e.pos.z)
	for ty in [o.eye(), o.pos.y + .9]:
		var d := Vector3(o.pos.x, ty, o.pos.z) - a
		var l := d.length()
		if l > 75.0: return false
		if fov and l > 2.2:
			var f := dir_of(e.yaw, 0.0)
			if (d.x * f.x + d.z * f.z) / maxf(.01, Vector2(d.x, d.z).length()) < .25: return false
		var blocked := false
		for s in smokes:
			if s.t > 14.4: continue
			var k := clampf((s.p - a).dot(d) / (l * l), 0.0, 1.0)
			if (a + d * k).distance_to(s.p) < 2.7: blocked = true
		if not blocked and grid.ray(a, d / l, l).t >= l - .02: return true
	return false

## Куда и зачем идёт бот: {c клетка, p точка?, use?, look?}
func _goal(e: Fighter) -> Dictionary:
	if is_dm():
		if e.gk != "roam" or e.dist(grid.center(e.goal)) < 1.5:
			e.gk = "roam"
			e.goal = grid.roam.pick_random()
		return {c = e.goal}
	if side(e) == 1:
		if bomb.st == "drop" and _closest(live(1)) == e: return {c = grid.ground_cell(bomb.p), p = bomb.p}
		if bomb.st == "planted":
			if e.gk != "guard":
				e.gk = "guard"
				e.goal = grid.near(grid.cell(bomb.p), 4).pick_random()
			return {c = e.goal, look = grid.guard[bomb.site - 1][e.i % 3]}
		var carry: bool = bomb.st == "held" and bomb.who == e
		if e.stage == 0 and t > 35.0:
			var w := Grid.id(e.way.x, e.way.y)
			if grid.field(w)[grid.cell(e.pos)] > 2.5: return {c = w}
		e.stage = 1
		var key := "site" + str(carry)
		if e.gk != key:
			e.gk = key
			e.goal = grid.sites[plan - 1].pick_random()
		return {c = e.goal, use = carry, look = grid.front[plan - 1]}
	if bomb.st == "planted":
		if _closest(live(0)) == e or bomb.t < 14.0: return {c = grid.ground_cell(bomb.p), p = bomb.p, use = true}
		if e.gk != "retake":
			e.gk = "retake"
			e.goal = grid.near(grid.cell(bomb.p), 3).pick_random()
		return {c = e.goal, look = [22,18] if grid.map.id == "port" else Grid.pair(grid.cell(bomb.p))}
	var q: int = [0, 1, 0, 1, 2][e.kind]
	if alarm and (e.kind == 4 or (e.kind > 1 and e.rot)): q = alarm - 1
	if q < 2 and not grid.plans.has(q + 1): q = 1 - q
	if e.gk != "hold%d" % q:
		e.gk = "hold%d" % q
		e.hold = grid.hold[q][(e.kind >> 1) % grid.hold[q].size()]
	return {c = Grid.id(e.hold[0], e.hold[1]), look = [e.hold[2], e.hold[3]]}

func _closest(a: Array[Fighter]) -> Fighter:
	var best: Fighter = null
	var bd := 1e9
	for e in a:
		if not e.is_bot: continue
		var d := e.dist(bomb.p) - (4.0 if e.kit else 0.0)
		if d < bd:
			bd = d
			best = e
	return best

func _bot_see(e: Fighter) -> void:
	var best: Fighter = null
	var bd := 1e9
	for o in ents:
		if o.alive and o.sq != e.sq:
			var d := e.dist(o.pos)
			if d < bd and sees(e, o, o != e.tg):
				best = o
				bd = d
	if best:
		best.seen = now
		if best != e.tg:
			var still := e.speed() < 1.0
			e.react = dif.r * randf_range(.7, 1.4) * ((SET_BONUS if side(e) == 0 else .8) if still else (1.25 if side(e) == 0 or is_dm() else ATTACK_SLOW)) + bd * .004
			var a := randf() * TAU
			var m: float = dif.e * randf_range(1.0, 2.0) * (.6 if still and side(e) == 0 and not is_dm() else 1.0)
			e.err = Vector2(cos(a) * m, sin(a) * m * .5)
			e.aim_head = randf() < .25 + dif.b * .03
		e.lk = best.pos
		e.lk_t = now
		if side(e) == 0 and alarm == 0 and phase == "live":
			alarm = grid.zone(best.pos)
			if alarm:
				alarm_t = now + 22.0
				for q in live(0): q.rot = randf() < ROT_CHANCE
	elif e.tg and e.he and randf() < .35:
		var d := e.dist(e.lk)
		if d > 8.0 and d < 24.0:
			e.yaw = yaw_to(e.pos, e.lk)
			e.pitch = .25
			_throw(e, "he", 6.0 + d * .4)
			e.he = false
	e.tg = best

func _bot_tick(e: Fighter, dt: float) -> void:
	var m := Vector2.ZERO
	var jump := false
	var using := false
	var wy := e.yaw
	var wp := 0.0
	var active := phase != "freeze"
	e.look_t -= dt
	e.scan -= dt
	if e.scan <= 0.0 and active:
		e.scan = randf_range(.1, .16)
		_bot_see(e)
	if e.tg and e.tg.alive:
		var o := e.tg
		var d := maxf(.1, e.dist(o.pos))
		var w: Dictionary = Data.WP[e.gun_id()]
		var melee: bool = w.has("melee")
		var auto: bool = w.has("auto")
		e.react -= dt
		e.err = e.err * exp(-dif.t * .28 * dt) + Vector2(randf() - .5, (randf() - .5) * .6) * dif.e * .05
		wy = yaw_to(e.pos, o.pos) + e.err.x
		var ty := o.eye() - .03 if e.aim_head else o.pos.y + (.8 if o.cr else 1.25)
		wp = atan2(ty - e.eye(), d) + e.err.y - e.px * .75
		e.str_t -= dt
		if e.str_t <= 0.0:
			e.str_t = randf_range(.35, .95)
			e.str_dir = [0.0, 0.0, 1.0, -1.0].pick_random()
		if not (d > 14.0 and e.react <= 0.0 and e.burst > 0): m = Vector2(cos(e.yaw), -sin(e.yaw)) * e.str_dir * .7
		if melee or (e.gun_id() == "bobr" and d > 7.0): m = Vector2(o.pos.x - e.pos.x, o.pos.z - e.pos.z) / d
		var off := absf(wrapf(wy - e.yaw, -PI, PI)) + absf(wp - e.pitch)
		if e.react <= 0.0 and off < .07 + .5 / d:
			e.pause_t -= dt
			if e.pause_t <= 0.0:
				if e.burst <= 0: e.burst = (3 if d > 25.0 else (6 if d > 12.0 else 14)) if auto else 1
				var was := e.last_s
				shoot(e)
				if e.last_s != was:
					e.burst -= 1
					if e.burst <= 0: e.pause_t = randf_range(.25, .55) if auto else .12 + randf() * (.45 - dif.b * .04)
		if e.cur == 0 and e.weps[0].mag <= 0 and d < 15.0: select(e, 1)
	else:
		if e.cur != 0 and e.weps[0] and (e.weps[0].mag > 0 or e.weps[0].res > 0): select(e, 0)
		if e.cur < 2 and e.weps[e.cur].mag < Data.WP[e.weps[e.cur].k].mag * .45: reload(e)
		if active:
			e.wait -= dt
			var g := _goal(e)
			var c := grid.cell(e.pos)
			var to: Vector3 = g.get("p", grid.center(g.c))
			var close := e.dist(to) < (.9 if g.has("p") else .6)
			if not close and (e.wait <= 0.0 or side(e) == 0):
				if c != g.c: to = _next_cell(c, g.c)
				var d := Vector2(to.x - e.pos.x, to.z - e.pos.z)
				m = d.normalized()
				wy = atan2(-d.x, -d.y)
				if e.speed() < .6:
					e.stuck += dt
					if e.stuck > .8:
						jump = true
						m += Vector2(randf_range(-1, 1), randf_range(-1, 1))
						if e.stuck > 1.5: e.stuck = 0.0
				else: e.stuck = 0.0
			elif close:
				if g.get("use", false): using = true
				elif g.has("look"): wy = yaw_to(e.pos, grid.center(Grid.id(g.look[0], g.look[1]))) + sin(now * .7 + e.i * 2) * .3
			if now - e.lk_t < 2.2 and not g.get("use", false): wy = yaw_to(e.pos, e.lk)
			elif e.look_t > 0.0 and not using: wy = e.look_yaw
	var tr: float = dif.t * (1.0 if e.tg else .8)
	e.yaw = wrapf(e.yaw + clampf(wrapf(wy - e.yaw, -PI, PI) * minf(1.0, tr * 1.6 * dt), -tr * dt, tr * dt), -PI, PI)
	e.pitch += clampf(wp - e.pitch, -tr * dt, tr * dt) * .7
	e.cr = using
	_move(e, m if active else Vector2.ZERO, dt, jump, false)
	_use_tick(e, using, dt)

func _next_cell(c: int, g: int) -> Vector3:
	var f := grid.field(g)
	var x := c % Grid.W
	var y := floori(c / float(Grid.W))
	var best := g
	var bv := 1e9
	for n in Grid.N8:
		if not (grid.open8(x, y, n) if grid.h[c] == 0.0 else grid.is_free(x + n.x, y + n.y)): continue
		var k := Grid.id(x + n.x, y + n.y)
		var v := f[k] + (.42 if n.x != 0 and n.y != 0 else 0.0)
		if v < bv:
			bv = v
			best = k
	return grid.center(best)
