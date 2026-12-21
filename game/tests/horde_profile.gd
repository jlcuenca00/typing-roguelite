extends "res://tests/crowd_combat.gd"

func _run() -> void:
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	_reset()
	game.rng.seed = 11
	for i in 336:
		_enemy(Vector2(110 + (i % 16) * 18, (i / 16 - 10) * 18), 1000)
	var start := Time.get_ticks_usec()
	for frame in 20:
		game._update_enemies(0.016)
	print("Movement us/frame ", (Time.get_ticks_usec() - start) / 20)
	for i in 12:
		game.pending_reactions.append({"position": center + Vector2(230, 0),
			"reaction": {"id": "overload", "area_radius": 96, "area_damage": 1}})
	start = Time.get_ticks_usec()
	game._process_pending_reactions()
	print("12 overlapping reactions us ", Time.get_ticks_usec() - start, " damage ", game.damage_by_source)
	_check(game.damage_by_source.get("overload", 0) > 500, "Overlapping fronts")
	game.free()
	quit(1 if failures else 0)
