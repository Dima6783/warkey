class_name Grid
extends RefCounted
## Карта: сетка высот с клеткой 2 м. Столкновения, лучи и поиск пути.

## размер текущей карты в клетках, меняется при загрузке карты
static var W := 44
static var D := 36
const S := 2.0
const BR := .36
const NO := 99.0 # над клеткой нет крыши
const N8: Array[Vector2i] = [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(-1,-1)]

var map: MapData
var h := PackedFloat32Array()
var site := PackedByteArray()
var crate := {}
var lid := PackedFloat32Array() # низ потолка над клеткой, NO: открытое небо
var roof := PackedFloat32Array() # верх крыши
var cost := PackedFloat32Array()
var fields := {}
# подсказки ботам
var sites: Array = [[], []] # свободные клетки точек A и B
var spawn: Array = [[], []] # защита, атака
var plans: Array[int] = [] # какие точки есть: 1 = A, 2 = B
var hold: Array = [[], [], []] # позиции защиты у A, у B и посередине: клетка и куда смотреть
var ways: Array = [[], []] # откуда атака выходит на точку
var guard: Array = [[], []] # куда смотреть после закладки
var front: Array = [[], []] # откуда на точку приходит защита
var walk: Array[int] = [] # все клетки, куда можно дойти
var roam: Array[int] = [] # точки обхода для схватки

func _init(m: MapData = null) -> void:
	map = m if m else MapData.port()
	W = map.w
	D = map.d
	h.resize(W * D)
	site.resize(W * D)
	cost.resize(W * D)
	lid.resize(W * D)
	lid.fill(NO)
	roof.resize(W * D)
	for r in D:
		for c in W:
			var k := id(c, r)
			var t := map.cells[k]
			# пол, здание, низкая стена, ящики, комната, дверь, окно, стол, шкаф
			h[k] = [0.0, wall_h(c, r), 2.4, 1.1, 2.2, 3.3, 0.0, 0.0, 1.1, .8, 2.0][t]
			if t > 2 and t < 6: crate[k] = true
			if t in MapData.ROOFED:
				lid[k] = 2.4 if t == 7 or t == 8 else 2.9
				roof[k] = wall_h(c, r)
			if map.marks[k] < 3 and t != 1 and t != 2: site[k] = map.marks[k]
	for r in D:
		for c in W:
			cost[id(c, r)] = 1.0
			for n in N8:
				if not is_free(c + n.x, r + n.y): cost[id(c, r)] = 1.35
	sites = [map.cells_of(1), map.cells_of(2)]
	spawn = [map.cells_of(4), map.cells_of(3)]
	for i in 2:
		if sites[i].size(): plans.append(i + 1)
	_routes()

# ---------- подсказки ботам ----------
func _routes() -> void:
	if spawn[0].is_empty() or spawn[1].is_empty() or plans.is_empty(): return
	var at := mid(spawn[1])
	var df := mid(spawn[0])
	var f := field(at)
	for k in W * D:
		if f[k] < 1e8: walk.append(k)
	for i in mini(24, walk.size()): roam.append(walk[int(hash2(i, 3.7) * walk.size())])
	if map.id == "port": # маршруты главной карты подобраны вручную
		hold = [[[30,7,32,16],[40,12,38,26],[29,11,32,17]],[[4,5,4,16],[13,12,9,17],[7,9,9,18]],[[21,8,23,20]]]
		ways = [[Vector2i(31,18), Vector2i(38,21)], [Vector2i(15,18), Vector2i(5,22), Vector2i(18,10)]]
		guard = [[[28,7],[32,16],[38,18]], [[15,6],[9,17],[4,17]]]
		front = [[28,7], [15,6]]
		return
	for s in 2:
		if sites[s].is_empty(): continue
		var goal := mid(sites[s])
		var one := path(at, goal, cost)
		# второй маршрут ищем в обход первого
		var c2 := cost.duplicate()
		for k in one.slice(3, -4):
			for q in near(k, 1): c2[q] += 3.0
		var two := path(at, goal, c2)
		var back := path(df, goal, cost)
		var a := _before(one, 9)
		var b := _before(two, 9)
		var d := _before(back, 6)
		ways[s] = [vec(a), vec(b)]
		front[s] = pair(d)
		guard[s] = [pair(d), pair(_before(one, 6)), pair(_before(two, 6))]
		var used: Array[int] = []
		for look in [_before(one, 8), _before(two, 8), a]:
			var k := _post(goal, look, used)
			used.append(k)
			hold[s].append(pair(k) + pair(look))
	var m := df
	if plans.size() == 2:
		var p := path(mid(sites[0]), mid(sites[1]), cost)
		m = p[p.size() >> 1]
	hold[2] = [pair(m) + pair(_before(path(at, m, cost), 7))]

## Место для защитника: рядом с точкой, у стены, видно нужный проход
func _post(goal: int, look: int, used: Array[int]) -> int:
	var best := goal
	var bs := -1e9
	var f := field(goal)
	var b := center(look) + Vector3(0, 1.4, 0)
	for k in near(goal, 8):
		if f[k] > 12.0: continue
		var a := center(k) + Vector3(0, 1.6, 0)
		var l := a.distance_to(b)
		if l < 7.0: continue
		var s := (3.0 if cost[k] > 1.0 else 0.0) - absf(l - 15.0) * .25 - f[k] * .35
		for u in used:
			if center(u).distance_to(center(k)) < 6.0: s -= 6.0
		if s > bs and ray(a, (b - a) / l, l).t >= l - .02:
			bs = s
			best = k
	return best

static func vec(k: int) -> Vector2i:
	return Vector2i(k % W, floori(k / float(W)))

static func pair(k: int) -> Array:
	return [k % W, floori(k / float(W))]

func _before(p: Array[int], n: int) -> int:
	return p[maxi(mini(p.size() - 1, 2), p.size() - 1 - n)]

## Клетка из списка, ближайшая к его середине
func mid(a: Array) -> int:
	var c := Vector3.ZERO
	for k in a: c += center(k)
	c /= a.size()
	var best: int = a[0]
	for k in a:
		if center(k).distance_to(c) < center(best).distance_to(c): best = k
	return best

func path(from: int, to: int, with: PackedFloat32Array) -> Array[int]:
	var f := field(to) if with == cost else _flood(to, with)
	var o: Array[int] = [from]
	var k := from
	while k != to and o.size() < 500:
		var c := k % W
		var r := floori(k / float(W))
		var best := -1
		for n in N8:
			if open8(c, r, n):
				var m := id(c + n.x, r + n.y)
				if f[m] < f[k] and (best < 0 or f[m] < f[best]): best = m
		if best < 0: break
		k = best
		o.append(k)
	return o

## К какой точке относится место: 1 = A, 2 = B, 0 = ни к какой
func zone(p: Vector3) -> int:
	if map.id == "port":
		var c := p.x / S
		return 1 if c > 27.0 else (2 if c < 16.0 else 0)
	var best := 0
	var bd := 22.0
	for s in plans:
		var l := center(mid(sites[s - 1])).distance_to(Vector3(p.x, 0, p.z))
		if l < bd:
			bd = l
			best = s
	return best

func middle() -> Vector3:
	return Vector3(W * S / 2, 0, D * S / 2)

static func id(c: int, r: int) -> int:
	return r * W + c

static func hash2(a: float, b: float) -> float:
	var s := sin(a * 127.1 + b * 311.7) * 43758.5453
	return s - floorf(s)

func wall_h(c: int, r: int) -> float:
	return 4.6 + floorf(hash2(c >> 2, r >> 2) * 3.0) * 1.3

func at(c: int, r: int) -> float:
	return 9.0 if c < 0 or r < 0 or c >= W or r >= D else h[r * W + c]

## Нижний край потолка над клеткой
func over(c: int, r: int) -> float:
	return NO if c < 0 or r < 0 or c >= W or r >= D else lid[r * W + c]

## Опора под точкой на высоте y: в комнате это пол, а над потолком уже крыша
func height(x: float, z: float, y := 0.0) -> float:
	var c := floori(x / S)
	var r := floori(z / S)
	return roof[r * W + c] if y >= over(c, r) else at(c, r)

func max_h(x: float, z: float, y := 0.0) -> float:
	return maxf(maxf(height(x - BR, z - BR, y), height(x + BR, z - BR, y)), maxf(height(x - BR, z + BR, y), height(x + BR, z + BR, y)))

## Потолок над бойцом, который стоит на высоте y
func min_lid(x: float, z: float, y: float) -> float:
	var o := NO
	for a in [-BR, BR]:
		for b in [-BR, BR]:
			var l := over(floori((x + a) / S), floori((z + b) / S))
			if y < l: o = minf(o, l)
	return o

## Твёрдо ли в этой точке
func solid(x: float, z: float, y: float) -> bool:
	var c := floori(x / S)
	var r := floori(z / S)
	return y < at(c, r) or (y >= over(c, r) and y < roof[r * W + c])

func is_free(c: int, r: int) -> bool:
	return c >= 0 and r >= 0 and c < W and r < D and h[r * W + c] == 0.0

func open8(c: int, r: int, n: Vector2i) -> bool:
	return is_free(c + n.x, r + n.y) and (n.x == 0 or n.y == 0 or (is_free(c + n.x, r) and is_free(c, r + n.y)))

func cell(p: Vector3) -> int:
	return id(clampi(floori(p.x / S), 0, W - 1), clampi(floori(p.z / S), 0, D - 1))

func center(k: int) -> Vector3:
	return Vector3((k % W + .5) * S, 0, (floori(k / float(W)) + .5) * S)

func ground_cell(p: Vector3) -> int:
	var k := cell(p)
	if h[k] == 0.0: return k
	var n := near(k, 1)
	return k if n.is_empty() else n[0]

func near(k: int, n: int) -> Array[int]:
	var c := k % W
	var r := floori(k / float(W))
	var o: Array[int] = []
	for y in range(r - n, r + n + 1):
		for x in range(c - n, c + n + 1):
			if is_free(x, y): o.append(id(x, y))
	return o

## Точный луч по высотам. n == ZERO значит «ни во что не попал».
func ray(o: Vector3, d: Vector3, mx: float) -> Dictionary:
	var c := floori(o.x / S)
	var r := floori(o.z / S)
	var sx := 1 if d.x > 0 else -1
	var sz := 1 if d.z > 0 else -1
	var ix := 1e9 if absf(d.x) < 1e-7 else absf(S / d.x)
	var iz := 1e9 if absf(d.z) < 1e-7 else absf(S / d.z)
	var tx := 1e9 if absf(d.x) < 1e-7 else ((c + 1 if d.x > 0 else c) * S - o.x) / d.x
	var tz := 1e9 if absf(d.z) < 1e-7 else ((r + 1 if d.z > 0 else r) * S - o.z) / d.z
	var t := 0.0
	var n := Vector3.UP
	for _i in 200:
		var hh := at(c, r)
		var te := minf(minf(tx, tz), mx)
		if t > 0.0 and o.y + d.y * t < hh: return {t = t, n = n}
		var l := over(c, r)
		if l < NO:
			var y0 := o.y + d.y * t
			var y1 := o.y + d.y * te
			var up := roof[r * W + c]
			if t > 0.0 and y0 >= l and y0 < up: return {t = t, n = n}
			if y0 < l and y1 >= l: return {t = maxf(t, (l - o.y) / d.y), n = Vector3.DOWN}
			if y0 >= up and y1 < up: return {t = maxf(t, (up - o.y) / d.y), n = Vector3.UP}
		if o.y + d.y * te < hh: return {t = maxf(t, (hh - o.y) / d.y) if d.y < 0 else t, n = Vector3.UP}
		if te >= mx: break
		if tx < tz:
			t = tx; tx += ix; c += sx; n = Vector3(-sx, 0, 0)
		else:
			t = tz; tz += iz; r += sz; n = Vector3(0, 0, -sz)
	return {t = mx, n = Vector3.ZERO}

## Поле расстояний до клетки g. Считается один раз и запоминается.
func field(g: int) -> PackedFloat32Array:
	if fields.has(g): return fields[g]
	if fields.size() > 400: fields.clear()
	fields[g] = _flood(g, cost)
	return fields[g]

func _flood(g: int, with: PackedFloat32Array) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	f.resize(W * D)
	f.fill(1e9)
	f[g] = 0.0
	var q: Array[int] = [g]
	var i := 0
	while i < q.size():
		var k := q[i]
		i += 1
		var c := k % W
		var r := floori(k / float(W))
		for n in N8:
			if not open8(c, r, n): continue
			var m := id(c + n.x, r + n.y)
			var v := f[k] + with[m] * (1.42 if n.x != 0 and n.y != 0 else 1.0)
			if v < f[m] - .001:
				f[m] = v
				q.append(m)
	return f
