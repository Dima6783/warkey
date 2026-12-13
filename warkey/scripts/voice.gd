class_name Voice
extends Node
## Голосовой чат. Микрофон открыт только в сетевой игре или на время проверки в настройках.
## Звук сжимается в 4 бита на отсчёт (IMA ADPCM) и идёт тем же путём, что и игра: по домашней сети и через сервер.

signal problem(text: String)

const RATE := 12000
const N := 480 # отсчётов в пакете, 40 мс
const SIZE := N / 2 + 3 # начальное значение, шаг и сами данные
const LATE := RATE / 3 # больше трети секунды не копим: лучше пропуск, чем отставание
const STEPS := [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]
const MOVE := [-1, -1, -1, -1, 2, 4, 6, 8]

var send := Callable() # куда отдавать готовые пакеты
var volume := 1.0
var level := 0.0 # громкость микрофона для индикатора
var talking := false
var test := false # слышу сам себя
var mic: AudioStreamPlayer
var cap: AudioEffectCapture
var pos := 0.0 # дробная часть при понижении частоты
var acc := 0.0
var cnt := 0
var frame := PackedFloat32Array()
var gain := 2.0
var hold := 0.0 # сколько ещё передавать после последнего громкого звука
var silent_t := 0.0
var again := 0.0 # когда снова пробовать открыть микрофон
var asked := false # ждём ответа на вопрос о разрешении
var noise := .006 # шум комнаты, к нему подстраивается порог
var early: Array[PackedFloat32Array] = [] # звук перед первым громким: без него теряются начала слов
var low := 0.0 # состояние фильтра, который убирает гул
var phone := OS.has_feature("mobile")
var speakers := {} # номер бойца -> {p плеер, b отсчёты, on пошёл ли звук, t сколько молчит}
var muted := {}

func _ready() -> void:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, "Mic")
	AudioServer.set_bus_mute(i, true) # себя не слышим
	cap = AudioEffectCapture.new()
	cap.buffer_length = .5
	AudioServer.add_bus_effect(i, cap)
	mic = AudioStreamPlayer.new()
	mic.bus = "Mic"
	add_child(mic)
	get_tree().on_request_permissions_result.connect(_allowed)

## Ответ на вопрос о разрешении: второй раз нажимать не нужно
func _allowed(permission: String, granted: bool) -> void:
	if not asked or not "RECORD_AUDIO" in permission: return
	asked = false
	if granted: open()
	else: problem.emit("Микрофон запрещён: разрешите его в настройках телефона")

# ---------- микрофон ----------
func open() -> bool:
	if mic.playing: return true
	if OS.has_feature("android") and not "android.permission.RECORD_AUDIO" in OS.get_granted_permissions():
		asked = true
		OS.request_permission("android.permission.RECORD_AUDIO")
		return false
	if AudioServer.get_input_device_list().is_empty():
		problem.emit("Микрофон не найден")
		return false
	if not mic.stream: mic.stream = AudioStreamMicrophone.new()
	cap.clear_buffer()
	silent_t = 0.0
	mic.play()
	return mic.playing

func close() -> void:
	if mic.playing:
		mic.stop()
		mic.stream = null # отпускаем устройство
	talking = false
	level = 0.0
	hold = 0.0
	frame.clear()
	early.clear()

## Каждый кадр. want: 0 молчим, 1 говорим, 2 говорим, только когда есть голос
func tick(dt: float, want: int) -> void:
	if not mic.playing: return
	var n := cap.get_frames_available()
	if n == 0:
		silent_t += dt
		if silent_t > 1.2 and silent_t - dt <= 1.2: # микрофон забрала другая программа: берём его заново
			mic.stop()
			mic.play()
		if silent_t > 3.0:
			silent_t = -60.0
			problem.emit("Микрофон молчит: проверьте, разрешён ли он в системе")
		return
	silent_t = 0.0
	feed(cap.get_buffer(n), AudioServer.get_mix_rate(), want)

## Понижает частоту усреднением, выравнивает громкость и режет на пакеты
func feed(b: PackedVector2Array, rate: float, want: int) -> void:
	var k := RATE / rate
	for s in b:
		acc += (s.x + s.y) * .5
		cnt += 1
		pos += k
		if pos < 1.0: continue
		pos -= 1.0
		frame.append(acc / cnt)
		acc = 0.0
		cnt = 0
		if frame.size() < N: continue
		_ready_frame(want)
		frame.clear()

func _ready_frame(want: int) -> void:
	var top := 0.0
	for i in N: # убираем гул ниже 90 Гц: ветер, вентилятор, стук по столу
		low += (frame[i] - low) * .046
		frame[i] -= low
		top = maxf(top, absf(frame[i]))
	level = maxf(top * gain, level * .8)
	# тихий микрофон усиливаем, шум не трогаем
	noise = lerpf(noise, top, .15 if top < noise else .004)
	# голос соперника из динамика телефона не должен включать микрофон
	var gate := clampf(noise * 2.5, .012, .12)
	if phone and not test and speakers.values().any(func(s): return s.t < .25): gate = maxf(gate * 2.0, .06)
	if top > gate: gain = lerpf(gain, clampf(.6 / top, 1.0, 8.0), .25 if top * gain > .9 else .03)
	# кнопку отпустили: ещё пятая доля секунды, чтобы не обрезать слово
	if want == 1: hold = .2
	elif want == 2 and top > gate: hold = .5
	else: hold -= float(N) / RATE
	talking = hold > 0.0
	if not talking:
		if want == 2: # вместе с первым громким куском уйдут два предыдущих
			early.append(frame.duplicate())
			if early.size() > 2: early.pop_front()
		return
	for f in early: _send(f)
	early.clear()
	_send(frame)

func _send(f: PackedFloat32Array) -> void:
	var x := PackedFloat32Array()
	x.resize(N)
	for i in N:
		var a := f[i] * gain
		x[i] = a if absf(a) < .7 else signf(a) * (.7 + .3 * tanh((absf(a) - .7) / .3)) # громкое мягко прижимаем
	var d := encode(x)
	if test: hear(-1, d)
	elif send.is_valid(): send.call(d)

# ---------- сжатие ----------
static func encode(x: PackedFloat32Array) -> PackedByteArray:
	var o := PackedByteArray()
	o.resize(SIZE)
	var v := int(x[0] * 32000)
	# стартовый шаг подбираем по началу пакета: каждый пакет читается сам по себе
	var diff := 0.0
	for i in range(1, 16): diff = maxf(diff, absf(x[i] - x[i - 1]) * 32000)
	var si := 0
	while si < 88 and STEPS[si] < diff: si += 1
	o.encode_s16(0, v)
	o[2] = si
	for i in N:
		var st: int = STEPS[si]
		var d := int(x[i] * 32000) - v
		var c := 0
		if d < 0:
			c = 8
			d = -d
		var q := st >> 3
		if d >= st:
			c |= 4
			d -= st
			q += st
		if d >= st >> 1:
			c |= 2
			d -= st >> 1
			q += st >> 1
		if d >= st >> 2:
			c |= 1
			q += st >> 2
		v = clampi(v - q if c & 8 else v + q, -32768, 32767)
		si = clampi(si + MOVE[c & 7], 0, 88)
		o[3 + (i >> 1)] |= c << (4 * (i & 1))
	return o

static func decode(d: PackedByteArray) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	if d.size() != SIZE: return o
	o.resize(N)
	var v := d.decode_s16(0)
	var si := mini(d[2], 88)
	for i in N:
		var c := d[3 + (i >> 1)] >> (4 * (i & 1)) & 15
		var st: int = STEPS[si]
		var q := st >> 3
		if c & 4: q += st
		if c & 2: q += st >> 1
		if c & 1: q += st >> 2
		v = clampi(v - q if c & 8 else v + q, -32768, 32767)
		si = clampi(si + MOVE[c & 7], 0, 88)
		o[i] = v / 32768.0
	return o

# ---------- воспроизведение ----------
func hear(who: int, d: PackedByteArray) -> void:
	if muted.has(who) or d.size() != SIZE: return
	if not speakers.has(who):
		var p := AudioStreamPlayer.new()
		var g := AudioStreamGenerator.new()
		g.mix_rate = RATE
		g.buffer_length = .2
		p.stream = g
		add_child(p)
		speakers[who] = {p = p, b = PackedFloat32Array(), on = false, t = 0.0}
	var s: Dictionary = speakers[who]
	s.b.append_array(decode(d))
	if s.b.size() > LATE: s.b = s.b.slice(s.b.size() - LATE / 2)
	s.t = 0.0

func is_heard(who: int) -> bool:
	return speakers.has(who) and speakers[who].t < .3

func hush(who: int, on: bool) -> void:
	if on: muted[who] = true
	else: muted.erase(who)
	if on and speakers.has(who): speakers[who].b.clear()

func _process(dt: float) -> void:
	for who in speakers.keys():
		var s: Dictionary = speakers[who]
		s.t += dt
		if s.t > 4.0:
			s.p.queue_free()
			speakers.erase(who)
			continue
		s.p.volume_db = linear_to_db(maxf(.0001, volume))
		if not s.p.playing: s.p.play()
		# запас в два пакета сглаживает неровную сеть
		if not s.on and (s.b.size() >= N * 2 or (s.t > .1 and s.b.size() > 0)): s.on = true
		if not s.on: continue
		var out: AudioStreamGeneratorPlayback = s.p.get_stream_playback()
		var n := mini(out.get_frames_available(), s.b.size())
		if n > 0:
			var f := PackedVector2Array()
			f.resize(n)
			for i in n: f[i] = Vector2.ONE * s.b[i]
			out.push_buffer(f)
			s.b = s.b.slice(n)
		if s.b.is_empty() and s.t > .15: s.on = false

func reset() -> void:
	for s in speakers.values(): s.p.queue_free()
	speakers.clear()
	muted.clear()
