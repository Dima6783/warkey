class_name Keys
## Назначение клавиш и кнопок мыши. Код больше нуля: клавиша, меньше нуля: кнопка мыши.

const ACTIONS := [
	["fwd", "Вперёд", KEY_W], ["back", "Назад", KEY_S], ["left", "Влево", KEY_A], ["right", "Вправо", KEY_D],
	["jump", "Прыжок", KEY_SPACE], ["crouch", "Присесть", KEY_C], ["slow", "Тихий шаг", KEY_SHIFT],
	["fire", "Огонь", -MOUSE_BUTTON_LEFT], ["scope", "Прицел", -MOUSE_BUTTON_RIGHT], ["reload", "Перезарядка", KEY_R],
	["use", "Действие", KEY_E], ["shop", "Магазин", KEY_B], ["next", "Следующее оружие", -MOUSE_BUTTON_WHEEL_DOWN],
	["prev", "Предыдущее оружие", -MOUSE_BUTTON_WHEEL_UP], ["sel1", "Основное оружие", KEY_1], ["sel2", "Пистолет", KEY_2],
	["sel3", "Нож", KEY_3], ["sel4", "Осколочная", KEY_4], ["sel5", "Дым", KEY_5], ["voice", "Голос", KEY_V], ["talk", "Фразы", KEY_Z], ["score", "Счёт", KEY_TAB],
]
const MOUSE := {1: "ЛКМ", 2: "ПКМ", 3: "Колесо", 4: "Колесо вверх", 5: "Колесо вниз", 8: "Мышь 4", 9: "Мышь 5"}

static var map := {}

static func reset() -> void:
	for a in ACTIONS: map[a[0]] = int(a[2])

static func load_from(d: Dictionary) -> void:
	reset()
	for k in map:
		if d.get(k) is int and d[k] != 0: map[k] = d[k]

## Назначает клавишу. Если она занята, действия меняются клавишами.
static func bind(id: String, code: int) -> void:
	for k in map:
		if k != id and map[k] == code: map[k] = map[id]
	map[id] = code

static func held(id: String) -> bool:
	var c: int = map[id]
	if id == "crouch" and not map.values().has(KEY_CTRL) and Input.is_physical_key_pressed(KEY_CTRL): return true
	return Input.is_physical_key_pressed(c as Key) if c > 0 else Input.is_mouse_button_pressed(-c as MouseButton)

static func axis(a: String, b: String) -> float:
	return float(held(a)) - float(held(b))

static func code(e: InputEvent) -> int:
	if e is InputEventKey: return e.physical_keycode if e.physical_keycode else e.keycode
	if e is InputEventMouseButton: return -e.button_index
	return 0

static func find(e: InputEvent) -> String:
	var c := code(e)
	if c != 0:
		for k in map:
			if map[k] == c: return k
	return ""

static func label(id: String) -> String:
	var c: int = map[id]
	if c < 0: return Lang.t(MOUSE[-c]) if MOUSE.has(-c) else Lang.t("Мышь %d") % -c
	if c == KEY_SPACE: return Lang.t("Пробел")
	return OS.get_keycode_string(c)
