extends SceneTree
## Модели бойцов: файлы на месте, скелет полный, поза доходит до костей.
## godot --headless --path warkey --script res://tests/people.gd

func _init() -> void:
	var bad := 0
	for st in Models.LOOKS.size():
		Models.style = st
		for side in 2:
			for n in Models.LOOKS[st][side].size():
				var look: Array = Models.LOOKS[st][side][n]
				var g := Models.fighter(side, n)
				var ok := g.has_meta("skel")
				if ok:
					var sk: Skeleton3D = g.get_meta("skel")
					ok = sk.get_bone_count() == Models.RIG.size() and not g.get_meta("bones").has(-1)
					if ok:
						g.get_meta("up").position = Vector3(0, .5, .1)
						Models.sync(g)
						ok = sk.get_bone_pose_position(g.get_meta("bones")[1]).is_equal_approx(Vector3(0, .5, .1))
				if not ok: bad += 1
				print(look, " в порядке" if ok else " ОШИБКА")
				g.free()
	Models._scenes.clear()
	Models._mats.clear()
	print("Модели бойцов: ошибок ", bad)
	quit(1 if bad else 0)
