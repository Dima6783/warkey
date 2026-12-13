extends RefCounted
## Ваш античит. Любой из методов можно удалить, если он не нужен.

## Каждый шаг: at, pos, yaw, pitch, hp, armor, money, mag, reserve, weapon, speed, round
func on_tick(_s: Dictionary) -> void:
	pass

## at, weapon, yaw, pitch
func on_shot(_e: Dictionary) -> void:
	pass

## at, weapon, damage, head, victim
func on_hit(_e: Dictionary) -> void:
	pass

## Ввод другого игрока, приходит только ведущему: at, name, peer, yaw, pitch, fire
func on_remote_input(_e: Dictionary) -> void:
	pass

func on_round(_n: int, _score: Array) -> void:
	pass

## Сработала встроенная или ваша проверка: AntiCheat.flag("причина", число)
func on_flag(why: String, value: float) -> void:
	print("Подозрение: ", why, " ", value)
