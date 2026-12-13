class_name MapData
extends RefCounted
## Карта как данные: клетки, метки, имя, освещение. Хранится в JSON, передаётся по сети.

const MIN_N := 16
const MAX_N := 64
const DIR := "user://maps"
const TILES := ".#w123rdotc" ## пол, здание, низкая стена, 1–3 ящика, комната, дверной проём, окно, стол, шкаф
const OPEN := [0, 6, 7] ## клетки, по которым ходят
const ROOFED := [6, 7, 8, 9, 10] ## клетки внутри здания, над ними крыша
const MARKS := ".ABTD" ## нет, точка A, точка B, старт атаки, старт защиты
const THEMES := ["День", "Закат", "Пасмурно", "Ночь"]
const BUILTIN := ["port", "sklad"]
const SHIPPED := "res://maps" ## карты JSON из этой папки встраиваются в игру
const MAX_BYTES := 60000

var id := ""
var name := "Новая карта"
var w := 32
var d := 28
var theme := 0
var cells := PackedByteArray()
var marks := PackedByteArray()

## Встроенную карту нельзя перезаписать или удалить из игры
static func is_builtin(i: String) -> bool:
	return i in BUILTIN or FileAccess.file_exists(SHIPPED.path_join(i + ".json"))

static func blank(width: int, depth: int) -> MapData:
	var m := MapData.new()
	m.w = width
	m.d = depth
	m.cells.resize(width * depth)
	m.cells.fill(1)
	m.marks.resize(width * depth)
	return m

func copy() -> MapData:
	var m := MapData.new()
	m.id = id
	m.name = name
	m.w = w
	m.d = d
	m.theme = theme
	m.cells = cells.duplicate()
	m.marks = marks.duplicate()
	return m

func fill(a: Array, tile: int) -> void:
	for r in range(a[1], a[3] + 1):
		for c in range(a[0], a[2] + 1): cells[r * w + c] = tile

func mark(a: Array, m: int) -> void:
	for r in range(a[1], a[3] + 1):
		for c in range(a[0], a[2] + 1): marks[r * w + c] = m

func resized(nw: int, nd: int) -> MapData:
	var m := blank(clampi(nw, MIN_N, MAX_N), clampi(nd, MIN_N, MAX_N))
	m.id = id
	m.name = name
	m.theme = theme
	for r in mini(d, m.d):
		for c in mini(w, m.w):
			m.cells[r * m.w + c] = cells[r * w + c]
			m.marks[r * m.w + c] = marks[r * w + c]
	return m

# ---------- проверка ----------
func cells_of(m: int) -> Array[int]:
	var o: Array[int] = []
	for k in marks.size():
		if marks[k] == m and cells[k] in OPEN: o.append(k)
	return o

## Что мешает играть на карте. Пустой список: всё в порядке.
func problems() -> PackedStringArray:
	var o: PackedStringArray = []
	var at := cells_of(3)
	var df := cells_of(4)
	var a := cells_of(1)
	if at.size() < 5: o.append(Lang.t("Старт атаки: нужно 5 свободных клеток, есть %d") % at.size())
	if df.size() < 5: o.append(Lang.t("Старт защиты: нужно 5 свободных клеток, есть %d") % df.size())
	if a.size() < 2: o.append(Lang.t("Точка A: нужно хотя бы 2 свободные клетки"))
	if at.is_empty(): return o
	var seen := PackedByteArray()
	seen.resize(w * d)
	var q: Array[int] = [at[0]]
	seen[at[0]] = 1
	var i := 0
	while i < q.size():
		var k := q[i]
		i += 1
		var c := k % w
		for n in [k - 1 if c > 0 else -1, k + 1 if c < w - 1 else -1, k - w, k + w]:
			if n >= 0 and n < w * d and not seen[n] and cells[n] in OPEN:
				seen[n] = 1
				q.append(n)
	for x in [[at, "Старт атаки"], [df, "Старт защиты"], [a, "Точка A"], [cells_of(2), "Точка B"]]:
		for k in x[0]:
			if not seen[k]:
				o.append(Lang.t("%s: нет прохода от старта атаки") % Lang.t(x[1]))
				break
	return o

# ---------- запись и чтение ----------
static func _enc(b: PackedByteArray, abc: String) -> String:
	var o := PackedByteArray()
	var a := abc.to_ascii_buffer()
	o.resize(b.size())
	for i in b.size(): o[i] = a[b[i]]
	return o.get_string_from_ascii()

static func _dec(s: String, abc: String, n: int) -> PackedByteArray:
	var o := PackedByteArray()
	if s.length() != n: return o
	o.resize(n)
	for i in n:
		var v := abc.find(s[i])
		if v < 0: return PackedByteArray()
		o[i] = v
	return o

func to_dict() -> Dictionary:
	return {v = 1, name = name, w = w, d = d, theme = theme, cells = _enc(cells, TILES), marks = _enc(marks, MARKS)}

static func _int(x: Dictionary, k: String, lo: int, hi: int) -> int:
	var v = x.get(k)
	if not (v is int or v is float) or not is_finite(v) or v < lo or v > hi: return -1
	return int(v)

static func clean_name(s: String) -> String:
	var o := ""
	for c in s.left(60):
		if c.unicode_at(0) >= 32: o += c
	o = o.strip_edges().left(28)
	return o if o != "" else "Без названия"

## Карта может прийти от чужого человека, поэтому проверяется каждое поле. null: карта неверна.
static func from_dict(x: Variant) -> MapData:
	if not x is Dictionary: return null
	var m := MapData.new()
	m.w = _int(x, "w", MIN_N, MAX_N)
	m.d = _int(x, "d", MIN_N, MAX_N)
	if m.w < 0 or m.d < 0 or not x.get("cells") is String or not x.get("marks") is String: return null
	m.theme = maxi(0, _int(x, "theme", 0, THEMES.size() - 1))
	m.name = clean_name(str(x.get("name", "")))
	m.cells = _dec(x.cells, TILES, m.w * m.d)
	m.marks = _dec(x.marks, MARKS, m.w * m.d)
	if m.cells.is_empty() or m.marks.is_empty(): return null
	return m

## Короткий текст, которым можно поделиться в любом мессенджере
func to_code() -> String:
	return "WARKEY1:" + Marshalls.raw_to_base64(JSON.stringify(to_dict()).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))

static func from_code(s: String) -> MapData:
	s = s.strip_edges()
	if not s.begins_with("WARKEY1:") or s.length() > MAX_BYTES: return null
	var raw := Marshalls.base64_to_raw(s.substr(8))
	if raw.is_empty(): return null
	var b := raw.decompress_dynamic(MAX_BYTES, FileAccess.COMPRESSION_DEFLATE)
	return null if b.is_empty() else from_dict(JSON.parse_string(b.get_string_from_utf8()))

static func read(path: String) -> MapData:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f or f.get_length() > MAX_BYTES: return null
	return from_dict(JSON.parse_string(f.get_as_text()))

func write(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f: return false
	f.store_string(JSON.stringify(to_dict()))
	return true

func save() -> bool:
	if id == "" or is_builtin(id): id = "m%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]
	return write(DIR.path_join(id + ".json"))

static func remove(i: String) -> void:
	if i.is_valid_filename() and not is_builtin(i): DirAccess.remove_absolute(DIR.path_join(i + ".json"))

static func by_id(i: String) -> MapData:
	if i == "sklad": return sklad()
	if i != "port" and i.is_valid_filename():
		var m := read((SHIPPED if is_builtin(i) else DIR).path_join(i + ".json"))
		if m:
			m.id = i
			return m
	return port()

## Все карты: встроенные, затем свои
static func all() -> Array[MapData]:
	var o: Array[MapData] = [port(), sklad()]
	for dir in [SHIPPED, DIR]:
		if not DirAccess.dir_exists_absolute(dir): continue
		for f in DirAccess.get_files_at(dir):
			if f.get_extension() != "json" or (dir == DIR and is_builtin(f.get_basename())): continue
			var m := read(dir.path_join(f))
			if m:
				m.id = f.get_basename()
				o.append(m)
	return o

# ---------- встроенные карты ----------
static func port() -> MapData:
	var m := blank(44, 36)
	m.id = "port"
	m.name = "Соляной порт"
	for a in [[15,31,28,34],[4,29,39,31],[36,12,40,31],[28,5,41,13],[3,18,6,31],[3,16,11,20],[2,4,14,14],[8,14,10,17],[3,14,4,17],[20,12,24,30],[24,17,32,19],[30,13,32,19],[11,17,20,19],[17,2,26,7],[14,5,17,7],[26,5,28,8],[20,7,23,12]]: m.fill(a, 0)
	for a in [[20,20,22,20],[22,25,24,25]]: m.fill(a, 1)
	m.mark([33,7,38,11], 1)
	m.mark([5,6,10,10], 2)
	m.mark([18,2,25,5], 4)
	m.mark([17,32,27,34], 3)
	m._crates([[32,8,2],[33,8,1],[36,10,1],[39,6,2],[38,6,1],[31,11,2],[35,6,1],[5,7,2],[6,7,1],[10,10,1],[11,6,2],[3,11,2],[8,5,1],[12,12,1],[20,22,1],[24,15,1],[23,28,2],[24,28,1],[38,22,2],[39,22,1],[36,17,1],[40,27,2],[27,17,1],[15,19,1],[3,24,1],[6,28,2],[18,33,1],[25,33,1],[19,4,1],[9,18,1],[22,9,1]])
	# дом у точки B: сквозной проход из середины
	m._house([[16,9,18,15]], [[15,12],[19,10],[17,16]], [[15,14],[19,13]], [[17,11]], [[16,9],[18,15]])
	# западный дом: две комнаты
	m._house([[8,21,12,27],[14,21,18,27]], [[7,23],[10,28],[13,24],[16,20],[19,26]], [[7,26],[9,20],[19,23],[16,28]], [[10,24],[12,26],[16,23],[16,24],[14,21]], [[8,21],[12,21],[14,27],[18,21]])
	# восточный дом: две комнаты
	m._house([[26,21,29,27],[31,21,34,27]], [[25,23],[28,20],[30,22],[35,25],[32,28]], [[25,26],[27,28],[35,22],[31,20]], [[27,25],[28,25],[33,24],[34,21]], [[26,21],[29,27],[31,27]])
	return m

static func sklad() -> MapData:
	var m := blank(30, 27)
	m.id = "sklad"
	m.name = "Старый склад"
	m.theme = 1
	for a in [[11,22,18,25],[3,20,26,22],[3,9,6,21],[23,9,26,21],[13,7,16,21],[2,3,10,9],[19,3,27,9],[11,2,18,7],[7,13,12,15],[17,13,22,15]]: m.fill(a, 0)
	m.mark([3,4,7,7], 2)
	m.mark([22,4,26,7], 1)
	m.mark([12,2,17,4], 4)
	m.mark([12,23,17,25], 3)
	m.fill([14,11,15,11], 2)
	m.fill([4,14,4,15], 2)
	m.fill([25,14,25,15], 2)
	m._crates([[7,4,2],[4,7,1],[9,8,1],[2,9,2],[22,4,2],[25,7,1],[20,8,1],[27,9,2],[13,17,1],[16,18,2],[9,13,1],[20,15,1],[3,18,1],[26,18,1],[8,20,2],[21,20,2],[11,6,1],[18,6,1]])
	m._house([[8,17,11,18]], [[7,17],[12,18]], [[10,16],[10,19]], [[9,18]], [[11,17]])
	m._house([[18,17,21,18]], [[22,17],[17,17]], [[19,16],[19,19]], [[20,18]], [[18,18]])
	return m

## Дом, в который можно войти: комнаты, дверные проёмы, окна, столы и шкафы
func _house(rooms: Array, doors: Array, windows: Array, tables: Array, shelves: Array) -> void:
	for a in rooms: fill(a, 6)
	var i := 7
	for list in [doors, windows, tables, shelves]:
		for x in list: cells[x[1] * w + x[0]] = i
		i += 1

func _crates(a: Array) -> void:
	for x in a: cells[x[1] * w + x[0]] = 2 + x[2]
