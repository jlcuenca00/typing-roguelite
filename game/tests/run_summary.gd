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
	var survivor := _enemy(Vector2(100, 0), 10)
	_enemy(Vector2.ZERO, 10)
	game.hp = 1
	game.wave_spawning = false
	game.wave_intermission = false
	game.pending_reactions.append({"position": center, "reaction": {
		"id": "overload", "area_radius": 150, "area_damage": 50}})
	game._process(0.016)
	_check(game.run_over and _hp(survivor) == 10 and game.kills == 1, "Freeze at death")
	_check("75.0%" in game.death_summary.text, "Accuracy")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_TAB
	game._unhandled_key_input(key)
	_check("Hotter Feed" in game.death_summary.text, "History")
	game._unhandled_key_input(key)
	_check(game.summary_page == 0 and "Shatter" in game.death_summary.text, "Cycle to damage")
	key.keycode = KEY_F6
	game._unhandled_key_input(key)
	game._unhandled_key_input(key)
	_check(game.fx_intensity == 0.0, "Reduce effects to zero")
	game.particles.clear()
	game._spawn_impact_particles(center, Color.WHITE, 10)
	_check(game.particles.is_empty(), "Muted impacts")
	game._spawn_xp_particles(center, 1)
	var xp_count := 0
	for particle in game.particles:
		if particle.kind == "xp":
			xp_count += 1
	game._unhandled_key_input(key)
	game._spawn_impact_particles(center, Color.WHITE, 700)
	game._trim_visual_feedback()
	var retained := 0
	var value := 0
	for particle in game.particles:
		if particle.kind == "xp":
			retained += 1
			value += int(particle.amount)
	_check(xp_count > 0 and retained == xp_count and value == 1, "Preserve XP through feedback cap")
	print("Summary failures: ", failures)
	game.free()
	quit(1 if failures else 0)
