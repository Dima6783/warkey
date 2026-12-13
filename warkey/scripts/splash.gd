class_name Splash
extends CanvasLayer
## Заставка студии LMC. Буквы показывают свои слова: полоса загрузки, игра, сигнал.
## Штрихи под буквами: полное название студии азбукой Морзе.

signal done

const BG := Color("061a21")
const SALT := Color("f6f2e9")
const CORAL := Color("ef5b36")
const TIME := 3.4
const M_SHAPE := [Vector2(0, 220), Vector2(0, 0), Vector2(46, 0), Vector2(100, 90), Vector2(154, 0), Vector2(200, 0), Vector2(200, 220), Vector2(156, 220), Vector2(156, 78), Vector2(100, 168), Vector2(44, 78), Vector2(44, 220)]
## [сдвиг по x, строки кода]. Точка: 1, тире: 3, пауза: 1, между буквами: 3
const CODE := [
	[0.0, [".-.. --- .- -.. .. -. --."]],
	[250.0, ["--. .- -- .. -. --."]],
	[500.0, ["... .. --. -. .- .-.. .. - -.--", "... -.-- ... - . -- ..."]],
]

var t := 0.0
var sfx: Sfx
var ticks := 0
var over := false
var face := Control.new()

func _init(s: Sfx = null) -> void:
	sfx = s
	layer = 20
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.draw.connect(_draw_logo)
	add_child(face)

func _process(dt: float) -> void:
	t += minf(dt, .05)
	# пять щелчков, пока заполняется полоса L, затем аккорд
	var n := clampi(int((t - .35) / .16) + 1, 0, 5) if t > .35 else 0
	if n > ticks and sfx:
		ticks = n
		sfx.play("beep", Vector3.ZERO, true, -12.0)
		if n == 5: sfx.play("logo", Vector3.ZERO, true, -2.0)
	if t >= TIME: finish()
	else: face.queue_redraw()

func _input(e: InputEvent) -> void:
	if over: return
	get_viewport().set_input_as_handled()
	if t > .2 and (e is InputEventKey or e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: finish()

func finish() -> void:
	if over: return
	over = true
	done.emit()
	queue_free()

static func _ease(x: float) -> float:
	x = clampf(x, 0, 1)
	return 1.0 - pow(1.0 - x, 3)

func _draw_logo() -> void:
	var out := 1.0 - smoothstep(TIME - .45, TIME, t)
	face.draw_rect(Rect2(Vector2.ZERO, face.size), Color(BG, smoothstep(0.0, .4, out)))
	var k := minf(face.size.x / 1100.0, face.size.y / 560.0)
	var o := face.size / 2 - Vector2(350, 145) * k
	var sh := func(i: int) -> Transform2D: # каждая буква поднимается на своё место
		var a := _ease((t - i * .28) / .55)
		return Transform2D(0.0, Vector2(k, k), 0.0, o + Vector2(i * 250, (1 - a) * 46) * k)
	var al := func(i: int, late := 0.0) -> float: return clampf((t - i * .28 - late) / .35, 0, 1) * out
	# L: полоса загрузки
	face.draw_set_transform_matrix(sh.call(0))
	face.draw_rect(Rect2(0, 0, 44, 220), Color(SALT, al.call(0)))
	for i in 5:
		var on := clampf((t - .35 - i * .16) / .1, 0, 1)
		face.draw_rect(Rect2(54 + i * 31, 176, 23, 44), Color(SALT.lerp(CORAL, on), (.16 + .84 * on) * al.call(0)))
	# M: игра, в середине кнопка
	face.draw_set_transform_matrix(sh.call(1))
	face.draw_colored_polygon(PackedVector2Array(M_SHAPE), Color(SALT, al.call(1)))
	var b := 15.0 * _ease((t - .95) / .3) * (1.0 + .35 * maxf(0, sin((t - .95) * 14.0)) * exp(-(t - .95) * 4.0))
	if t > .95: face.draw_colored_polygon(PackedVector2Array([Vector2(100, 30 - b), Vector2(100 + b, 30), Vector2(100, 30 + b), Vector2(100 - b, 30)]), Color(CORAL, out))
	# C: источник и расходящийся сигнал
	face.draw_set_transform_matrix(sh.call(2))
	var c := Vector2(106, 110)
	face.draw_arc(c, 84, PI * .25, PI * .25 + PI * 1.5 * _ease((t - .6) / .7), 72, Color(SALT, al.call(2)), 44, true)
	face.draw_circle(c, 13, Color(CORAL, al.call(2, .25)), true, -1, true)
	for i in 2:
		var w := clampf((t - 1.25 - i * .18) / .25, 0, 1)
		face.draw_arc(c, 34 + i * 26, -.55, .55, 24, Color(CORAL, w * out), 9, true)
	# шифр проявляется слева направо
	face.draw_set_transform_matrix(Transform2D(0.0, Vector2(k, k), 0.0, o))
	var head := _ease((t - .7) / 1.3)
	for part in CODE:
		for row in part[1].size():
			for r in marks(part[1][row]):
				if r.x < head: face.draw_rect(Rect2(part[0] + r.x * 200, 262 + row * 16, r.y * 200, 7), Color(SALT, .62 * out))

## Переводит код в штрихи: начало и длина в долях ширины строки
static func marks(code: String) -> Array:
	var o := []
	var x := 0.0
	for s in code:
		if s == " ":
			x += 2.0
			continue
		var w := 1.0 if s == "." else 3.0
		o.append(Vector2(x, w))
		x += w + 1.0
	for i in o.size(): o[i] /= x - 1.0
	return o
