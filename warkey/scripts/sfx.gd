class_name Sfx
extends Node3D
## Все звуки синтезируются при запуске, внешних файлов нет.

const RATE := 22050
## [длина, громкость шума, срез шума в начале, в конце, громкость тона, тон в начале, в конце]
const DEF := {
	"chizh": [.16, .8, .6, .08, .5, 240, 60], "filin": [.3, .9, .5, .05, .7, 170, 40], "osa": [.13, .8, .65, .1, .4, 260, 80],
	"bobr": [.42, 1, .4, .03, .8, 130, 34], "vyp": [.2, .9, .6, .06, .5, 210, 50], "kryazh": [.25, 1, .48, .05, .7, 160, 42],
	"tsaplya": [.7, 1, .55, .02, .9, 120, 28], "nozh": [.12, .4, .3, .1, 0, 1, 1], "boom": [1.2, 1, .25, .01, 1, 75, 24],
	"step": [.08, .7, .16, .04, 0, 1, 1], "land": [.12, .8, .12, .03, 0, 1, 1], "reload": [.1, .5, .7, .3, 0, 1, 1],
	"beep": [.09, 0, 1, 1, .5, 1250, 1250], "bounce": [.05, 0, 1, 1, .5, 900, 400], "throw": [.15, .4, .25, .08, 0, 1, 1],
	"smoke": [1.4, .5, .4, .1, 0, 1, 1], "hit": [.06, 0, 1, 1, .5, 700, 500], "head": [.12, 0, 1, 1, .6, 1500, 1900],
	"hurt": [.14, .8, .12, .03, .3, 120, 60], "die": [.25, .8, .15, .03, 0, 1, 1], "win": [.9, 0, 1, 1, .5, 520, 780],
	"lose": [.9, 0, 1, 1, .5, 330, 220], "start": [.3, 0, 1, 1, .5, 600, 900], "logo": [1.3, .12, .3, .05, .55, 196, 294], "plant": [.5, 0, 1, 1, .5, 700, 1100], "buy": [.1, 0, 1, 1, .5, 500, 900],
}
var bank := {}
var far: Array[AudioStreamPlayer3D] = []
var own: Array[AudioStreamPlayer] = []
var fi := 0
var oi := 0

func _ready() -> void:
	for k in DEF: bank[k] = _synth(DEF[k])
	for i in 24:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 9.0
		p.max_distance = 110.0
		add_child(p)
		far.append(p)
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		own.append(p)

func _synth(d: Array) -> AudioStreamWAV:
	var n := int(d[0] * RATE)
	var b := PackedByteArray()
	b.resize(n * 2)
	var low := 0.0
	var ph := 0.0
	for i in n:
		var k := float(i) / n
		low += (randf_range(-1, 1) - low) * d[2] * pow(float(d[3]) / d[2], k)
		ph += TAU * d[5] * pow(float(d[6]) / d[5], k) / RATE
		var v: float = (low * d[1] * 1.5 + sin(ph) * d[4]) * pow(1.0 - k, 2.2) * minf(1.0, i / 12.0)
		b.encode_s16(i * 2, int(clampf(v, -1, 1) * 30000))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = b
	return s

func play(id: String, p := Vector3.ZERO, mine := true, db := 0.0) -> void:
	if not bank.has(id): return
	if id == "step": db -= 14.0 if mine else 4.0
	if mine:
		oi = (oi + 1) % own.size()
		own[oi].stream = bank[id]
		own[oi].volume_db = db - 9.0
		own[oi].play()
	else:
		fi = (fi + 1) % far.size()
		far[fi].stream = bank[id]
		far[fi].position = p
		far[fi].volume_db = db + (6.0 if id == "boom" else -2.0)
		far[fi].play()
