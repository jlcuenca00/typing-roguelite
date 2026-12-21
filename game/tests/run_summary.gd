extends "res://tests/crowd_combat.gd"

func _run() -> void:
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	_reset()
	_take("smg_damage")
	var uid := _enemy(Vector2(110, 0), 10)
	game._apply_combat_hit(uid, 4, [], [], Color.WHITE, center, 0, "smg")
	game.pending_reactions.append({"position": center, "reaction": {
		"id": "shatter", "area_radius": 150, "area_damage": 50}})
	game._process_pending_reactions()
	game._process_pending_reactions()
	_check(game.damage_by_source == {"smg": 4.0, "shatter": 6.0}, "Exclude overkill")
	_check(game.kills_by_source == {"shatter": 1} and game.kills == 1, "One lethal source")
	game.correct_keys = 3
	game.incorrect_keys = 1
	game._end_run()
	_check("75.0%" in game.death_summary.text, "Accuracy")
	game.summary_page = 1
	game._show_summary()
	_check("Hotter Feed" in game.death_summary.text, "History")
	print("Summary failures: ", failures)
	game.free()
	quit(1 if failures else 0)
