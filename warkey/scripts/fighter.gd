class_name Fighter
extends RefCounted
## Боец: игрок или бот.

var sq := 0
var i := 0
var name := ""
var is_bot := true
var human := false # гость узнаёт от ведущего, кто здесь живой игрок
var absent := false # место пустует: игра без ботов
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var px := 0.0 # отдача вверх
var py := 0.0 # отдача вбок
var hp := 100
var armor := 0
var helm := false
var kit := false
var money := 800
var weps: Array = [null, null, null] # {k, mag, res}
var cur := 1
var he := false
var sm := false
var alive := true
var died := 0.0
var kills := 0
var deaths := 0
var next := 0.0 # когда можно стрелять
var rl := 0.0 # когда закончится перезарядка
var si := 0 # номер выстрела в очереди
var last_s := -9.0
var cr := false
var on := true
var step_d := 0.0
var use := 0.0
var use_need := 3.0
var use_mode := ""
var seen := -9.0
var scoped := false

var idx := 0
var safe := 0.0 # защита после возрождения

# сеть и ввод человека
var peer := 0 # id игрока на сервере, 0 для своих
var seq := 0
var view_t := 0.0 # какой момент времени видел игрок
var in_move := Vector2.ZERO # x вправо, y вперёд
var in_fire := false
var in_trig := false
var in_jump := false
var in_crouch := false
var in_slow := false
var in_use := false

# память бота
var scan := 0.0
var tg: Fighter = null
var react := 0.0
var err := Vector2.ZERO
var aim_head := false
var wait := 0.0
var stage := 0
var way := Vector2i.ZERO
var goal := 0
var gk := ""
var hold: Array = []
var str_dir := 0.0
var str_t := 0.0
var burst := 0
var pause_t := 0.0
var look_yaw := 0.0
var look_t := 0.0
var lk := Vector3.ZERO
var lk_t := -9.0
var stuck := 0.0
var rot := false
var kind := 0

static func weap(k: String) -> Dictionary:
	return {k = k, mag = Data.WP[k].mag, res = Data.WP[k].res}

func reset_gear() -> void:
	weps = [null, weap("chizh"), weap("nozh")]
	armor = 0
	helm = false
	kit = false
	he = false
	sm = false

func clear_input() -> void:
	in_move = Vector2.ZERO
	in_fire = false
	in_trig = false
	in_jump = false
	in_crouch = false
	in_slow = false
	in_use = false

func refill() -> void:
	for w in weps:
		if w:
			w.mag = Data.WP[w.k].mag
			w.res = Data.WP[w.k].res

func gun_id() -> String:
	if cur == 3: return "he"
	if cur == 4: return "smoke"
	return weps[cur].k if weps[cur] else "nozh"

## Смотрит в снайперскую оптику, а не просто целится
func optic() -> bool:
	return scoped and Data.WP[gun_id()].has("zoom")

func eye() -> float:
	return pos.y + (1.12 if cr else 1.62)

func speed() -> float:
	return Vector2(vel.x, vel.z).length()

func dist(p: Vector3) -> float:
	return Vector2(pos.x - p.x, pos.z - p.z).length()
