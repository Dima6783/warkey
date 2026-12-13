class_name Data
## Баланс игры. Меняйте числа здесь.
## dmg урон, pen доля урона сквозь броню, rpm выстрелов в минуту, rl перезарядка (с),
## sp разброс стоя, mv добавка на бегу, rv/rh отдача вверх и вбок, fall спад урона на 25 м.
## Для нового оружия look: чьи модель и звук взять, например look="vyp".

const WP := {
	"chizh": {n="Чиж", d="Точный первый выстрел", slot=1, price=0, dmg=27.0, pen=.5, rpm=380.0, mag=15, res=60, rl=1.9, sp=.004, mv=.02, rv=.016, rh=.004, fall=.82, spd=1.0, rew=300},
	"filin": {n="Филин", d="Бьёт сквозь броню", slot=1, price=650, dmg=55.0, pen=.85, rpm=200.0, mag=7, res=28, rl=2.2, sp=.003, mv=.05, rv=.05, rh=.01, fall=.86, spd=.98, rew=300},
	"osa": {n="Оса", d="Для ближнего боя", slot=0, price=1350, dmg=25.0, pen=.55, rpm=800.0, mag=30, res=120, rl=2.2, auto=true, sp=.009, mv=.014, rv=.011, rh=.007, fall=.78, spd=.98, rew=500},
	"bobr": {n="Бобёр", d="Дробовик, 9 картечин", slot=0, price=1250, dmg=22.0, pen=.55, rpm=75.0, mag=7, res=28, rl=2.8, pel=9, sp=.04, mv=.012, rv=.06, rh=.01, fall=.5, spd=.93, rew=800},
	"vyp": {n="Выпь", d="Мягкая отдача", slot=0, price=2850, dmg=31.0, pen=.7, rpm=640.0, mag=30, res=90, rl=2.6, auto=true, sp=.0025, mv=.05, rv=.015, rh=.007, fall=.95, spd=.9, rew=300},
	"kryazh": {n="Кряж", d="Мощный, сильная отдача", slot=0, price=2950, dmg=37.0, pen=.78, rpm=580.0, mag=30, res=90, rl=2.5, auto=true, sp=.003, mv=.06, rv=.021, rh=.011, fall=.96, spd=.88, rew=300},
	"tsaplya": {n="Цапля", d="Снайперская, с оптикой", slot=0, price=4600, dmg=112.0, pen=.96, rpm=42.0, mag=6, res=24, rl=3.4, zoom=14.0, sp=.07, mv=.1, rv=.07, rh=.01, fall=.99, spd=.82, rew=100},
	"nozh": {n="Нож", d="", slot=2, price=0, dmg=42.0, pen=.85, rpm=105.0, mag=1, res=0, rl=1.0, sp=0.0, mv=0.0, rv=0.0, rh=0.0, fall=1.0, spd=1.06, rew=1200, melee=true},
	"he": {n="Осколочная", d="Взрыв через 1,6 секунды", slot=3, price=300, spd=1.0, rew=300},
	"smoke": {n="Дым", d="Закрывает обзор на 15 с", slot=4, price=300, spd=1.0, rew=300},
}
const GEAR := {
	"armor": {n="Бронежилет", d="Защита корпуса", price=650},
	"helm": {n="Броня и шлем", d="Корпус и голова", price=1000},
	"kit": {n="Набор сапёра", d="Обезвреживание за 5 с", price=400},
}
const SHOP := ["chizh", "filin", "osa", "bobr", "vyp", "kryazh", "tsaplya", "armor", "helm", "kit", "he", "smoke"]
## Боты: r реакция (с), e ошибка прицела (рад), t скорость поворота, b мастерство
const DIF := [{r=.65, e=.11, t=4.0, b=3}, {r=.38, e=.06, t=7.0, b=5}, {r=.22, e=.035, t=11.0, b=8}]
const NAMES := [["Вы", "Ромашка", "Кефир", "Шмель", "Тихон"], ["Бугор", "Сайра", "Ложка", "Мотор", "Граф"]]

## Режимы: win побед для матча, half раундов до смены сторон, cash деньги на старте
const MODES := {
	"short": {n="Короткий матч", d="До 4 побед, около 5 минут", win=4, half=3, freeze=5.0, time=80.0, cash=3000},
	"full": {n="Полный матч", d="До 7 побед, около 10 минут", win=7, half=6, freeze=7.0, time=105.0, cash=800},
	"dm": {n="Схватка", d="5 минут, возрождение и всё оружие бесплатно", win=0, half=0, freeze=3.0, time=300.0, cash=0, dm=true},
}
const MODE_IDS := ["short", "full", "dm"]
const PHRASES := ["Идём на A", "Идём на B", "Нужна помощь", "Отлично сыграно"]

## Адрес общего сервера: впишите свой, и он будет у всех игроков по умолчанию
const SHARED_SERVER := "127.0.0.1:7777"
## Каталог серверов: откуда игра берёт список и где подают заявку. В своей версии игры впишите свои адреса
const CATALOG := "https://raw.githubusercontent.com/Dima6783/warkey/main/servers/servers.json"
const CATALOG_ADD := "https://github.com/Dima6783/warkey/issues/new?template=server.yml"

## Чья модель и чей звук у оружия
static func look(k: String) -> String:
	return WP[k].get("look", k)

static func item(k: String) -> Dictionary:
	return WP[k] if WP.has(k) else GEAR[k]
