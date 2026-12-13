extends SceneTree
## Проверка голоса без микрофона: godot --headless --path . --script res://tests/voice.gd

var got: Array = []
var bad := 0

func _init() -> void:
	_run.call_deferred()

## Секунды звука 48 кГц: шум комнаты и поверх него тон
func _sound(sec: float, tone: float, hum := 0.0) -> PackedVector2Array:
	var b := PackedVector2Array()
	for i in int(sec * 48000): b.append(Vector2.ONE * (randf_range(-.004, .004) + sin(i * TAU * 300 / 48000.0) * tone + sin(i * TAU * 40 / 48000.0) * hum))
	return b

func _is(name: String, ok: bool, what = "") -> void:
	print("верно: " if ok else "ОШИБКА: ", name, " ", what)
	if not ok: bad += 1

func _run() -> void:
	seed(1)
	var v := Voice.new()
	root.add_child(v)
	v.send = func(d): got.append(d)
	v.feed(_sound(2, 0), 48000, 2)
	_is("тишина не передаётся", got.is_empty(), got.size())
	v.feed(_sound(1, .2), 48000, 2)
	_is("речь передаётся вместе с началом", got.size() >= 25, got.size())
	var top: float = Array(Voice.decode(got[-1])).max()
	_is("громкость выровнена", top > .3 and top <= 1.0, top)
	got.clear()
	v.feed(_sound(2, 0), 48000, 2)
	_is("после речи микрофон замолкает", got.size() < 16 and not v.talking, got.size())
	got.clear()
	v.feed(_sound(1, .2), 48000, 1)
	v.feed(_sound(1, .2), 48000, 0)
	_is("кнопка: конец фразы не обрезан", got.size() >= 28 and got.size() <= 32 and not v.talking, got.size())
	got.clear()
	v.feed(_sound(1, .2), 48000, 0)
	_is("без кнопки звук не уходит", got.is_empty(), got.size())
	v.phone = true
	for i in 3: v.hear(5, Voice.encode(PackedFloat32Array(range(Voice.N).map(func(i): return sin(i * .15) * .3))))
	v.feed(_sound(1, .03), 48000, 2)
	_is("тихое эхо из динамика не передаётся", got.is_empty(), got.size())
	v.feed(_sound(1, .3), 48000, 2)
	_is("свой голос поверх чужого передаётся", got.size() > 20, got.size())
	print("Голос: ошибок ", bad)
	quit(1 if bad else 0)
