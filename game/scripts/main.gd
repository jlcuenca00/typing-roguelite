extends Node2D

const CombatSystemScript = preload("res://scripts/combat/combat_system.gd")
const ProjectileHits = preload("res://scripts/combat/projectile_hits.gd")
const HordeFormation = preload("res://scripts/combat/horde_formation.gd")

const UPGRADES_PATH := "res://data/combat/upgrades.json"
const ENEMIES_PATH := "res://data/combat/enemies.json"

const PLAYER_RADIUS := 14.0
const ENEMY_RADIUS := 10.0
const BULLET_RADIUS := 3.0
const DANGER_RADIUS := 42.0
const BASE_MAX_HP := 100.0
const SPAWN_MARGIN_MIN := 18.0
const SPAWN_MARGIN_MAX := 42.0

const WORD_BUFFER := 24
const TYPING_LINE_WIDTH := 614.0
const TYPING_LINE_HEIGHT := 36.0
const TYPING_LEFT_X := 48.0

const TOTAL_WAVES := 10
# Horde size and XP are authored separately: more bodies must not accelerate
# upgrade income or react to player damage.
const WAVE_THREAT_BUDGETS := [8, 22, 44, 76, 124, 196, 308, 476, 720, 1040]
const WAVE_XP_BUDGETS := [8, 12, 18, 28, 42, 68, 100, 160, 280, 440]

const MAX_TYPES_PER_WAVE := 5
const PRIORITY_CAPS := [
	0,
	0,
	0,
	1,
	1,
	1,
	2,
	2,
	3,
	3
]

const NORMAL_KNOCKBACK_MULTIPLIER := 0.45
const ELITE_KNOCKBACK_MULTIPLIER := 0.28
const BOSS_KNOCKBACK_MULTIPLIER := 0.04

const PRIORITY_ACTIVATION_INSET := 34.0
const PRIORITY_CAST_DURATION := 0.55

const ELITE_START_WAVE := 7
const ELITE_THREAT_SURCHARGE := 6
const ELITE_HP_MULTIPLIER := 1.55
const ELITE_RADIUS_MULTIPLIER := 1.16
const ELITE_REGEN_DELAY := 1.35
const ELITE_REGEN_RATE := 0.055

const BOSS_WAVE := 10
const BOSS_ID := "overseer"
const BOSS_PHASE_THRESHOLDS := [0.66, 0.33]

# Whole formations enter together, followed by a gap between pulses. These
# timers schedule hordes, not individual enemies. Capacity/gates hold a pulse.
const WAVE_HORDE_SIZES := [8, 12, 18, 26, 36, 48, 64, 80, 100, 120]
const WAVE_HORDE_GAPS := [2.8, 3.0, 3.2, 3.4, 3.6, 3.8, 4.0, 4.0, 4.0, 4.0]
const WAVE_ACTIVE_CAPS := [16, 32, 52, 80, 116, 160, 212, 272, 336, 400]

const MAX_VISUAL_PARTICLES := 520
const MAX_DAMAGE_NUMBERS := 110
const MAX_REACTION_WAVES := 24

const XP_GOAL_BASE := 8.0
const XP_GOAL_GROWTH := 1.45
const XP_GOAL_POWER := 0.80

var rng := RandomNumberGenerator.new()
var combat = CombatSystemScript.new()
var enemy_definitions: Dictionary = {}
var next_enemy_uid := 1
var locked_target_uid := -1
var priority_mode_active := false
var priority_typed_prefix := ""

# Typing state ----------------------------------------------------------------
var word_pool: Array[String] = []
var word_queue: Array[String] = []
var active_word_index := 0
var typed_index := 0
var typing_line_offset_y := 0.0

var caret_target_x := TYPING_LEFT_X
var caret_target_y := 4.0
var caret_visual_x := TYPING_LEFT_X
var caret_visual_y := 4.0
var caret_initialized := false
var caret_idle_time := 0.0

# World -----------------------------------------------------------------------
var enemies: Array[Dictionary] = []
var bullets: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var damage_numbers: Array[Dictionary] = []
var pending_reactions: Array[Dictionary] = []
var reaction_waves: Array[Dictionary] = []
var lightning_arcs: Array[Dictionary] = []
const MAX_LIGHTNING_ARCS := 96

var spawn_timer := 0.0
var spawn_interval := 2.8
var horde_positions: Array[Vector2] = []
var horde_slot := 0
var horde_pulse_index := 0
var horde_speed := 50.0
var elapsed := 0.0
var error_flash := 0.0
var player_recoil := 0.0
var shake_time := 0.0
var shake_strength := 0.0

# Run state -------------------------------------------------------------------
var kills := 0
var damage_by_source := {}
var kills_by_source := {}
var upgrade_history: Array[String] = []
var summary_page := 0
var words_completed := 0
var streak := 0
var best_streak := 0
var max_hp := BASE_MAX_HP
var hp := BASE_MAX_HP
var run_over := false
var run_complete := false

var current_wave := 1
var wave_spawned_count := 0
var wave_resolved_count := 0
var wave_spawning := true
var wave_intermission := false
var wave_continue_waiting := false
var wave_continue_typed := ""
var wave_spawn_plan: Array[Dictionary] = []

var correct_keys := 0
var incorrect_keys := 0
var typed_characters := 0

# XP / level ups --------------------------------------------------------------
var level := 1
var xp_total := 0
var xp_in_level := 0
var xp_required := 8
var pending_level_ups := 0
var level_up_open := false
var upgrade_definitions: Array = []
var upgrade_levels: Dictionary = {}
var current_upgrade_choices: Array[Dictionary] = []
var upgrade_candidate_index := -1
var upgrade_typed := ""
var upgrade_error_time := 0.0
var xp_hud_pulse := 0.0
var xp_bar_jump_time := 0.0
var xp_bar_base_y := 0.0

var reaction_counts := {
	"shatter": 0,
	"overload": 0
}

# Development testing ---------------------------------------------------------
var dev_god_mode := false

# UI --------------------------------------------------------------------------
@onready var typing_viewport: Control = $HUD/TypingViewport
@onready var typing_panel: RichTextLabel = $HUD/TypingViewport/TypingPanel
@onready var typing_caret: ColorRect = $HUD/TypingViewport/TypingCaret
@onready var stats_label: Label = $HUD/Stats

@onready var xp_panel: Control = $HUD/XPPanel
@onready var xp_bar_background: Control = $HUD/XPPanel/XPBarBackground
@onready var xp_bar_fill: ColorRect = $HUD/XPPanel/XPBarBackground/XPBarFill
@onready var xp_count_label: Label = $HUD/XPPanel/XPCount
@onready var level_label: Label = $HUD/XPPanel/LevelLabel
@onready var wave_label: Label = $HUD/WaveLabel
@onready var dev_panel: ColorRect = $HUD/DevPanel
@onready var dev_label: Label = $HUD/DevPanel/DevLabel

@onready var upgrade_overlay: ColorRect = $HUD/UpgradeOverlay
@onready var upgrade_title: Label = $HUD/UpgradeOverlay/Title
@onready var upgrade_subtitle: RichTextLabel = $HUD/UpgradeOverlay/Subtitle
@onready var upgrade_card_nodes: Array[ColorRect] = [
	$HUD/UpgradeOverlay/Card1,
	$HUD/UpgradeOverlay/Card2,
	$HUD/UpgradeOverlay/Card3
]
@onready var upgrade_card_labels: Array[RichTextLabel] = [
	$HUD/UpgradeOverlay/Card1/Text,
	$HUD/UpgradeOverlay/Card2/Text,
	$HUD/UpgradeOverlay/Card3/Text
]

@onready var death_overlay: ColorRect = $HUD/DeathOverlay
@onready var run_end_title: Label = $HUD/DeathOverlay/GameOver
@onready var death_summary: Label = $HUD/DeathOverlay/Summary


@export_range(0.0, 1.0) var fx_intensity := 1.0
var voices := {}
var fx_rng := RandomNumberGenerator.new()

func _cue(id: String) -> void:
	if DisplayServer.get_name() == "headless" or fx_intensity <= 0 or not voices.has(id):
		return
	var voice: AudioStreamPlayer = voices[id]
	if not voice.playing:
		voice.volume_db = linear_to_db(0.16 * fx_intensity)
		voice.play()

func _ready() -> void:
	var pitches := {"smg": 320, "pistol": 165, "shotgun": 105, "arc_coil": 890,
		"shatter": 1550, "overload": 530, "impact_blast": 80, "death": 225}
	for id in pitches:
		var sample := AudioStreamWAV.new()
		sample.format = AudioStreamWAV.FORMAT_16_BITS
		sample.mix_rate = 22050
		var pcm := PackedByteArray()
		var frames := 1400 if id in ["smg", "death"] else 3400
		pcm.resize(frames * 2)
		for i in frames:
			var t := float(i) / frames
			var phase := TAU * float(pitches[id]) * i / sample.mix_rate
			pcm.encode_s16(i * 2, int(26000 * sin(phase * (1 - 0.42 * t)) * pow(1 - t, 3)))
		sample.data = pcm
		var voice := AudioStreamPlayer.new()
		voice.stream = sample
		add_child(voice)
		voices[id] = voice
	rng.randomize()
	combat.load_definitions("starter")
	_load_words()
	_load_upgrades()
	_load_enemy_definitions()
	xp_bar_base_y = xp_bar_background.position.y
	_prepare_wave_spawn_plan(current_wave)
	spawn_interval = _spawn_interval_for_wave(current_wave)

	for i in range(WORD_BUFFER):
		_append_random_word()

	_update_typing_ui()
	_update_xp_ui()
	_update_wave_ui()
	_update_stats()
	dev_panel.visible = OS.is_debug_build()
	_update_dev_hud()
	queue_redraw()


func _process(delta: float) -> void:
	_update_typing_line_motion(delta)
	_update_typing_caret(delta)
	_update_xp_hud(delta)
	upgrade_error_time = maxf(upgrade_error_time - delta, 0.0)

	if run_over or run_complete or level_up_open or wave_intermission:
		# Combat pauses for decisions/death/wave breaks, while existing visual feedback
		# gets a chance to settle.
		_update_particles(delta)
		_update_damage_numbers(delta)
		_update_reaction_waves(delta)
		_update_lightning_arcs(delta)
		queue_redraw()
		return

	elapsed += delta
	error_flash = maxf(error_flash - delta, 0.0)
	player_recoil = maxf(player_recoil - delta, 0.0)
	shake_time = maxf(shake_time - delta, 0.0)

	if wave_spawning:
		_update_horde_spawning(delta)

	_update_enemies(delta)
	if run_over:
		# The summary already reflects the lethal contact. Freeze outstanding attacks.
		position = Vector2.ZERO
		queue_redraw()
		return
	_update_bullets(delta)
	_process_pending_reactions()
	_update_reaction_waves(delta)
	_update_lightning_arcs(delta)
	_update_particles(delta)
	_update_damage_numbers(delta)
	_trim_visual_feedback()

	if (
		not wave_spawning
		and wave_resolved_count >= wave_spawn_plan.size()
		and enemies.is_empty()
		and pending_reactions.is_empty()
		and not _has_pending_xp_particles()
		and not wave_intermission
	):
		_finish_wave()

	_update_wave_ui()
	_update_stats()
	_update_canvas_shake()
	queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return

	if event.keycode == KEY_F6:
		fx_intensity = 0.4 if fx_intensity > 0.5 else (0.0 if fx_intensity > 0 else 1.0)
		_spawn_combat_text(get_viewport_rect().size * 0.5, "FX %d%%" % roundi(100 * fx_intensity), Color.WHITE)
		return
	if OS.is_debug_build() and _handle_dev_key(event):
		return

	if run_over or run_complete:
		if event.keycode == KEY_TAB:
			summary_page = (summary_page + 1) % (1 + ceili(upgrade_history.size() / 10.0))
			_show_summary()
		if event.keycode == KEY_R:
			get_tree().reload_current_scene()
		return

	if wave_continue_waiting:
		if event.unicode != 0:
			var continue_key := char(event.unicode).to_lower()
			if continue_key.length() == 1 and continue_key >= "a" and continue_key <= "z":
				_handle_wave_continue_typing(continue_key)
		return

	if wave_intermission and not level_up_open:
		return

	if level_up_open:
		if event.unicode != 0:
			var upgrade_key := char(event.unicode).to_lower()
			if upgrade_key.length() == 1 and upgrade_key >= "a" and upgrade_key <= "z":
				_handle_upgrade_typing(upgrade_key)
		return

	if event.keycode == KEY_TAB:
		_toggle_priority_mode()
		return

	if event.unicode == 0:
		return

	var typed := char(event.unicode).to_lower()
	if typed.length() != 1 or typed < "a" or typed > "z":
		return

	if priority_mode_active:
		_handle_priority_typing(typed)
		return

	typed_characters += 1
	caret_idle_time = 0.0

	var current := _get_current_word()
	if current.is_empty():
		return

	var expected := current.substr(typed_index, 1)

	if typed == expected:
		correct_keys += 1
		typed_index += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		player_recoil = 0.07

		_emit_combat_trigger("correct_key", {
			"character": typed,
			"word": current,
			"word_length": current.length(),
			"streak": streak
		})

		if typed_index >= current.length():
			_complete_word(current)
	else:
		incorrect_keys += 1
		streak = 0
		error_flash = 0.16

	_update_typing_ui()


# Development testing ---------------------------------------------------------

func _handle_dev_key(event: InputEvent) -> bool:
	match event.keycode:
		KEY_F1:
			if not run_complete:
				hp = max_hp
				if run_over:
					run_over = false
					death_overlay.visible = false
					wave_spawning = wave_spawned_count < wave_spawn_plan.size()
				_update_stats()
				_spawn_combat_text(
					get_viewport_rect().size * 0.5 + Vector2(0.0, -52.0),
					"DEV HEAL",
					Color(0.60, 1.0, 0.72)
				)
			return true

		KEY_F2:
			dev_god_mode = not dev_god_mode
			_update_dev_hud()
			_spawn_combat_text(
				get_viewport_rect().size * 0.5 + Vector2(0.0, -52.0),
				"GOD ON" if dev_god_mode else "GOD OFF",
				Color(1.0, 0.86, 0.48)
			)
			return true

		KEY_F3:
			_dev_perfect_clear_wave()
			return true

		KEY_F4:
			get_tree().reload_current_scene()
			return true

	return false


func _update_dev_hud() -> void:
	if not is_instance_valid(dev_label):
		return

	dev_label.text = "DEV CONTROLS\nF1  Heal / Revive\nF2  God Mode: %s\nF3  Clear Wave\nF4  Restart\n\nEnemies %d   Bullets %d\nParticles %d" % [
		"ON" if dev_god_mode else "OFF",
		enemies.size(),
		bullets.size(),
		particles.size()
	]


func _dev_perfect_clear_wave() -> void:
	if (
		run_complete
		or wave_intermission
		or level_up_open
		or wave_continue_waiting
	):
		return

	var remaining_xp := 0

	# Collect XP already travelling to the bar before removing the particles.
	for particle in particles:
		if String(particle.get("kind", "")) == "xp":
			remaining_xp += int(particle.get("amount", 0))

	# Existing planned enemies are treated as killed. Caller summons do not
	# count toward the authored wave budget and remain worth zero XP.
	for enemy in enemies:
		if bool(enemy.get("counts_for_wave", true)):
			remaining_xp += int(enemy.get("xp_value", 0))

	# Add the value of enemies that have not spawned yet.
	for i in range(wave_spawned_count, wave_spawn_plan.size()):
		remaining_xp += int(
			wave_spawn_plan[i].get("xp_value", 0)
		)

	enemies.clear()
	bullets.clear()
	particles.clear()
	damage_numbers.clear()
	pending_reactions.clear()
	reaction_waves.clear()
	lightning_arcs.clear()

	locked_target_uid = -1
	priority_mode_active = false
	priority_typed_prefix = ""

	horde_positions.clear()
	horde_slot = 0
	wave_spawned_count = wave_spawn_plan.size()
	wave_resolved_count = wave_spawn_plan.size()
	wave_spawning = false

	if remaining_xp > 0:
		_grant_xp(remaining_xp)

	_finish_wave()
	_update_wave_ui()
	_update_stats()


# Priority enemies ------------------------------------------------------------

func _get_enemy_index_by_uid(uid: int) -> int:
	if uid < 0:
		return -1

	for i in range(enemies.size()):
		if int(enemies[i].get("uid", -1)) == uid:
			return i

	return -1


func _get_visible_priority_indices() -> Array[int]:
	var viewport_rect := get_viewport_rect()
	var result: Array[int] = []

	for i in range(enemies.size()):
		if not bool(enemies[i].get("priority", false)):
			continue

		var pos: Vector2 = enemies[i]["position"]
		if viewport_rect.has_point(pos):
			result.append(i)

	return result


func _get_priority_candidate_indices(prefix: String) -> Array[int]:
	var result: Array[int] = []

	for index in _get_visible_priority_indices():
		var command := String(
			enemies[index].get("priority_word", "")
		).to_lower()

		if prefix.is_empty() or command.begins_with(prefix):
			result.append(index)

	return result


func _toggle_priority_mode() -> void:
	if priority_mode_active:
		priority_mode_active = false
		priority_typed_prefix = ""
		return

	if _get_visible_priority_indices().is_empty():
		return

	priority_mode_active = true
	priority_typed_prefix = ""


func _handle_priority_typing(typed: String) -> void:
	typed_characters += 1
	caret_idle_time = 0.0

	var proposed := priority_typed_prefix + typed
	var candidates := _get_priority_candidate_indices(proposed)

	# If the current sequence stops matching, immediately treat this key as
	# the possible start of another visible priority word. This keeps the mode
	# fast and lets the player's typing choose the target instead of a cursor.
	if candidates.is_empty():
		candidates = _get_priority_candidate_indices(typed)

		if candidates.is_empty():
			incorrect_keys += 1
			streak = 0
			priority_typed_prefix = ""
			error_flash = 0.16
			return

		priority_typed_prefix = typed
	else:
		priority_typed_prefix = proposed

	correct_keys += 1
	streak += 1
	best_streak = maxi(best_streak, streak)

	for index in candidates:
		var enemy := enemies[index]
		enemy["flash"] = 0.08
		enemies[index] = enemy

	# Resolve whichever visible command the typed sequence exactly matches.
	# Other priority enemies can share early letters; the typed word itself is
	# the selector, so the player never has to inspect a target highlight first.
	for index in candidates:
		var enemy := enemies[index]
		var command := String(
			enemy.get("priority_word", "")
		).to_lower()

		if command == priority_typed_prefix:
			var position: Vector2 = enemy["position"]
			priority_mode_active = false
			priority_typed_prefix = ""

			if bool(enemy.get("boss", false)) and bool(enemy.get("boss_shielded", false)):
				enemy["boss_shielded"] = false
				enemy["priority"] = false
				enemy["priority_active"] = false
				enemy["priority_casting"] = false
				enemy["priority_word"] = ""
				enemy["flash"] = 0.16
				enemies[index] = enemy
				_spawn_combat_text(
					position + Vector2(0.0, -42.0),
					"BREACH",
					Color(0.70, 0.95, 1.0)
				)
				locked_target_uid = int(enemy.get("uid", -1))
			else:
				_spawn_combat_text(
					position + Vector2(0.0, -34.0),
					"PURGED",
					Color(0.72, 0.95, 1.0)
				)
				_kill_enemy(index, position)
			return


func _random_priority_word() -> String:
	var existing: Array[String] = []

	for enemy in enemies:
		if bool(enemy.get("priority", false)):
			var used_word := String(
				enemy.get("priority_word", "")
			).to_lower()
			if not used_word.is_empty():
				existing.append(used_word)

	var candidates: Array[String] = []

	for word in word_pool:
		if word.length() < 4 or word.length() > 7:
			continue

		var safe := true
		for used in existing:
			# Avoid duplicate commands and prefix ambiguity such as "rate"
			# versus "rather" while both are alive.
			if word == used or word.begins_with(used) or used.begins_with(word):
				safe = false
				break

		if safe:
			candidates.append(word)

	if candidates.is_empty():
		return "signal"

	return candidates[rng.randi_range(0, candidates.size() - 1)]


func _get_visible_priority_mechanic(mechanic_id: String) -> Dictionary:
	var viewport_rect := get_viewport_rect()

	for enemy in enemies:
		if not bool(enemy.get("priority", false)):
			continue
		if not bool(enemy.get("priority_active", false)):
			continue
		if String(enemy.get("mechanic", "")) != mechanic_id:
			continue

		var pos: Vector2 = enemy["position"]
		if viewport_rect.has_point(pos):
			return enemy

	return {}


func _has_visible_priority_mechanic(mechanic_id: String) -> bool:
	return not _get_visible_priority_mechanic(mechanic_id).is_empty()


func _priority_activation_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	var inset := PRIORITY_ACTIVATION_INSET
	return Rect2(
		Vector2(inset, inset),
		Vector2(
			maxf(viewport_size.x - inset * 2.0, 1.0),
			maxf(viewport_size.y - inset * 2.0, 1.0)
		)
	)


func _priority_cast_label(mechanic_id: String, active: bool) -> String:
	match mechanic_id:
		"jam":
			return "JAMMED" if active else "JAMMING"
		"shield":
			return "SHIELD UP" if active else "SHIELDING"
		"summon":
			return "CALLING" if active else "CHANNELING"
		_:
			return "ACTIVE" if active else "CASTING"


# Typing stream ---------------------------------------------------------------

func _load_words() -> void:
	var raw := FileAccess.get_file_as_string("res://data/words/common.txt")
	for line in raw.split("\n", false):
		var cleaned := line.strip_edges().to_lower()
		if cleaned.length() > 0:
			word_pool.append(cleaned)

	if word_pool.is_empty():
		word_pool = ["type", "fire", "word", "game", "light", "world"]


func _append_random_word() -> void:
	word_queue.append(word_pool[rng.randi_range(0, word_pool.size() - 1)])


func _ensure_word_buffer() -> void:
	while word_queue.size() < WORD_BUFFER:
		_append_random_word()


func _get_current_word() -> String:
	if active_word_index < 0 or active_word_index >= word_queue.size():
		return ""
	return word_queue[active_word_index]


func _measure_text_width(value: String) -> float:
	if value.is_empty():
		return 0.0

	var font := typing_panel.get_theme_font("normal_font")
	var font_size := typing_panel.get_theme_font_size("normal_font_size")
	return font.get_string_size(
		value,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size
	).x


func _build_typing_lines() -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	var start_index := 0
	var line_width := 0.0
	var space_width := _measure_text_width(" ")

	for i in range(word_queue.size()):
		var word_width := _measure_text_width(word_queue[i])
		var added_width := word_width
		if i > start_index:
			added_width += space_width

		if line_width > 0.0 and line_width + added_width > TYPING_LINE_WIDTH:
			lines.append({
				"start": start_index,
				"end": i,
				"width": line_width
			})
			start_index = i
			line_width = word_width
		else:
			line_width += added_width

		if lines.size() >= 2:
			break

	if lines.size() < 2 and start_index < word_queue.size():
		lines.append({
			"start": start_index,
			"end": word_queue.size(),
			"width": line_width
		})

	return lines


func _complete_word(completed_word: String) -> void:
	words_completed += 1
	typed_index = 0
	active_word_index += 1
	_ensure_word_buffer()

	# Completed words remain in place and fade. Only after an entire line is
	# finished do we move the next line upward, matching Monkeytype's rhythm.
	var lines := _build_typing_lines()
	if lines.size() >= 2:
		var second_line_start := int(lines[1]["start"])
		if active_word_index >= second_line_start:
			var remove_count := second_line_start
			for i in range(remove_count):
				word_queue.pop_front()
			active_word_index -= remove_count
			_ensure_word_buffer()
			typing_line_offset_y = TYPING_LINE_HEIGHT

	_update_typing_ui()

	_emit_combat_trigger("word_complete", {
		"word": completed_word,
		"word_length": completed_word.length(),
		"streak": streak
	})


func _update_typing_ui() -> void:
	if word_queue.is_empty():
		return

	var lines := _build_typing_lines()
	var rendered_lines: Array[String] = []

	for line_index in range(mini(2, lines.size())):
		var line: Dictionary = lines[line_index]
		var pieces: Array[String] = []

		for i in range(int(line["start"]), int(line["end"])):
			if i < active_word_index:
				pieces.append("[color=#454c58]" + word_queue[i] + "[/color]")
			elif i == active_word_index:
				pieces.append("[color=#ffffff]" + word_queue[i] + "[/color]")
			else:
				pieces.append("[color=#697180]" + word_queue[i] + "[/color]")

		rendered_lines.append(" ".join(pieces))

	typing_panel.text = "\n".join(rendered_lines)
	typing_panel.position.x = TYPING_LEFT_X
	typing_panel.position.y = typing_line_offset_y


func _update_typing_line_motion(delta: float) -> void:
	if typing_line_offset_y <= 0.01:
		typing_line_offset_y = 0.0
		typing_panel.position.y = 0.0
		return

	var follow := 1.0 - exp(-22.0 * delta)
	typing_line_offset_y = lerpf(typing_line_offset_y, 0.0, follow)
	typing_panel.position.y = typing_line_offset_y


func _get_active_word_line_data() -> Dictionary:
	var lines := _build_typing_lines()

	for line_index in range(lines.size()):
		var line: Dictionary = lines[line_index]
		var start := int(line["start"])
		var end := int(line["end"])

		if active_word_index >= start and active_word_index < end:
			var prefix_words: Array[String] = []
			for i in range(start, active_word_index):
				prefix_words.append(word_queue[i])

			var prefix := ""
			if not prefix_words.is_empty():
				prefix = " ".join(prefix_words) + " "

			return {
				"line": line_index,
				"prefix_width": _measure_text_width(prefix)
			}

	return {
		"line": 0,
		"prefix_width": 0.0
	}


func _update_typing_caret(delta: float) -> void:
	if word_queue.is_empty():
		return

	if priority_mode_active:
		typing_caret.visible = false
		typing_panel.modulate.a = 0.42
		return

	typing_caret.visible = true
	typing_panel.modulate.a = 1.0
	caret_idle_time += delta

	var current := _get_current_word()
	var completed := current.substr(0, typed_index)
	var completed_width := _measure_text_width(completed)
	var line_data := _get_active_word_line_data()

	caret_target_x = TYPING_LEFT_X + float(line_data["prefix_width"]) + completed_width - typing_caret.size.x * 0.5
	caret_target_y = 4.0 + float(line_data["line"]) * TYPING_LINE_HEIGHT + typing_line_offset_y

	if not caret_initialized:
		caret_visual_x = caret_target_x
		caret_visual_y = caret_target_y
		caret_initialized = true

	var follow := 1.0 - exp(-38.0 * delta)
	caret_visual_x = lerpf(caret_visual_x, caret_target_x, follow)
	caret_visual_y = lerpf(caret_visual_y, caret_target_y, follow)
	typing_caret.position = Vector2(caret_visual_x, caret_visual_y)

	if error_flash > 0.0:
		typing_caret.color = Color(1.0, 0.36, 0.42, 1.0)
		typing_caret.modulate.a = 1.0
	elif caret_idle_time > 0.65:
		typing_caret.color = Color(0.56, 0.94, 0.76, 1.0)
		var blink_phase := (sin((caret_idle_time - 0.65) * TAU * 1.15) + 1.0) * 0.5
		typing_caret.modulate.a = lerpf(0.22, 1.0, blink_phase)
	else:
		typing_caret.color = Color(0.56, 0.94, 0.76, 1.0)
		typing_caret.modulate.a = 1.0


# Combat ----------------------------------------------------------------------

func _emit_combat_trigger(trigger_id: String, context: Dictionary = {}) -> void:
	for attack in combat.build_attacks(trigger_id, context):
		_execute_attack(attack)


func _execute_attack(attack: Dictionary) -> void:
	var count := maxi(1, int(attack.get("projectile_count", 1)))
	var total_spread := float(attack.get("spread_radians", 0.0))
	var damage := float(attack.get("damage", 1.0))

	var jammer := _get_visible_priority_mechanic("jam")
	if not jammer.is_empty():
		damage *= float(jammer.get("player_damage_multiplier", 0.72))

	var speed := float(attack.get("projectile_speed", 720.0))
	var tags: Array = attack.get("tags", [])
	var effects: Array = attack.get("effects", [])
	var weapon_id := String(attack.get("weapon_id", "unknown"))
	var projectile_color := Color.from_string(
		String(attack.get("color", "#ffe680")),
		Color(1.0, 0.9, 0.5)
	)

	if String(attack.get("attack_type", "projectile")) == "chain":
		_execute_chain_attack(attack, damage, projectile_color)
		return

	var targets: Array[int] = []
	if count > 1 and bool(attack.get("split_targets", false)):
		targets = _split_target_uids()
	for i in range(count):
		var angle := 0.0
		if count > 1:
			var ratio := float(i) / float(count - 1)
			angle = lerpf(-total_spread * 0.5, total_spread * 0.5, ratio)

		_fire_at_nearest_enemy(
			damage,
			angle,
			speed,
			tags,
			effects,
			weapon_id,
			projectile_color,
			attack,
			int(targets[i % targets.size()]) if not targets.is_empty() else -1
		)


func _spawn_interval_for_wave(wave_number: int) -> float:
	return float(WAVE_HORDE_GAPS[clampi(wave_number - 1, 0, WAVE_HORDE_GAPS.size() - 1)])


func _horde_size_for_wave(wave_number: int) -> int:
	return int(WAVE_HORDE_SIZES[clampi(wave_number - 1, 0, WAVE_HORDE_SIZES.size() - 1)])


func _update_horde_spawning(delta: float) -> void:
	spawn_timer -= delta
	if spawn_timer > 0.0:
		return
	if wave_spawned_count >= wave_spawn_plan.size():
		wave_spawning = false
		horde_positions.clear()
		return
	if horde_slot >= horde_positions.size():
		var count := mini(_horde_size_for_wave(current_wave), wave_spawn_plan.size() - wave_spawned_count)
		# Two of every three later pulse attacks from two opposite fronts.
		var fronts := 2 if current_wave >= 6 and horde_pulse_index % 3 != 0 else 1
		horde_positions = HordeFormation.entry_positions(count, get_viewport_rect().size, rng, fronts)
		horde_slot = 0
		horde_pulse_index += 1
		horde_speed = rng.randf_range(46.0, 54.0)
	while horde_slot < horde_positions.size() and enemies.size() < _active_enemy_cap_for_wave(current_wave):
		if not _prepare_next_spawn_slot():
			break
		var boss := bool(wave_spawn_plan[wave_spawned_count].get("boss", false))
		_spawn_enemy(Vector2.INF if boss else horde_positions[horde_slot], horde_speed)
		wave_spawned_count += 1
		horde_slot += 1
	if wave_spawned_count >= wave_spawn_plan.size():
		wave_spawning = false
		horde_positions.clear()
	elif horde_slot >= horde_positions.size():
		spawn_timer = _next_spawn_delay()
	else:
		# Keep the remainder of this formation intact while a gate/cap clears.
		spawn_timer = 0.12


func _next_spawn_delay() -> float:
	var progress := 0.0
	if not wave_spawn_plan.is_empty():
		progress = clampf(
			float(wave_spawned_count) / float(wave_spawn_plan.size()),
			0.0,
			1.0
		)

	# Each wave starts a touch calmer and compresses toward the back half.
	# Small jitter prevents enemies from arriving on a metronome.
	var pressure_mult := lerpf(1.10, 0.82, progress)
	var jitter := rng.randf_range(0.86, 1.14)
	return maxf(0.10, spawn_interval * pressure_mult * jitter)


func _active_enemy_cap_for_wave(wave_number: int) -> int:
	var index := clampi(
		wave_number - 1,
		0,
		WAVE_ACTIVE_CAPS.size() - 1
	)
	return int(WAVE_ACTIVE_CAPS[index])


func _has_active_priority_enemy() -> bool:
	for enemy in enemies:
		if bool(enemy.get("priority", false)):
			return true
	return false


func _prepare_next_spawn_slot() -> bool:
	if wave_spawned_count < 0 or wave_spawned_count >= wave_spawn_plan.size():
		return false

	var next_spec: Dictionary = wave_spawn_plan[wave_spawned_count]

	if bool(next_spec.get("boss", false)):
		# The boss is the finale, not just the last item in the spawn queue.
		# Wait until the authored horde and any Caller leftovers are gone.
		return (
			wave_resolved_count >= wave_spawn_plan.size() - 1
			and enemies.is_empty()
			and pending_reactions.is_empty()
			and not _has_pending_xp_particles()
		)

	if not bool(next_spec.get("priority", false)):
		return true

	if not _has_active_priority_enemy():
		return true

	# Only borrow a nearby normal enemy. Looking too far ahead drains the whole
	# normal tail and leaves a slow priority-only cleanup at the end of the wave.
	var lookahead_end := mini(
		wave_spawned_count + 6,
		wave_spawn_plan.size()
	)

	for i in range(wave_spawned_count + 1, lookahead_end):
		var candidate: Dictionary = wave_spawn_plan[i]
		if (
			not bool(candidate.get("priority", false))
			and not bool(candidate.get("boss", false))
		):
			var held := wave_spawn_plan[wave_spawned_count]
			wave_spawn_plan[wave_spawned_count] = candidate
			wave_spawn_plan[i] = held
			return true

	return false


func _spawn_enemy(formation_position: Vector2 = Vector2.INF, formation_speed: float = -1.0) -> void:
	if wave_spawned_count < 0 or wave_spawned_count >= wave_spawn_plan.size():
		return

	var spec: Dictionary = wave_spawn_plan[wave_spawned_count]
	var viewport_size := get_viewport_rect().size
	var margin := rng.randf_range(SPAWN_MARGIN_MIN, SPAWN_MARGIN_MAX)
	var edge := rng.randi_range(0, 3)
	var position := Vector2.ZERO

	match edge:
		0: # top
			position = Vector2(
				rng.randf_range(-margin, viewport_size.x + margin),
				-margin
			)
		1: # right
			position = Vector2(
				viewport_size.x + margin,
				rng.randf_range(-margin, viewport_size.y + margin)
			)
		2: # bottom
			position = Vector2(
				rng.randf_range(-margin, viewport_size.x + margin),
				viewport_size.y + margin
			)
		_: # left
			position = Vector2(
				-margin,
				rng.randf_range(-margin, viewport_size.y + margin)
			)

	if formation_position != Vector2.INF:
		position = formation_position

	# Movement speed is now primarily an archetype property. Later-wave pressure
	# comes from density, composition, elites, and priority mechanics rather than
	# globally accelerating every enemy.
	var base_speed := formation_speed if formation_speed > 0.0 else rng.randf_range(40.0, 60.0)
	var base_hp := float(spec.get("base_hp", 44.0))
	var is_elite := bool(spec.get("elite", false))
	var is_boss := bool(spec.get("boss", false))
	var radius := ENEMY_RADIUS * float(spec.get("radius_multiplier", 1.0))
	var hp_value := base_hp * float(spec.get("hp_multiplier", 1.0))
	var speed := base_speed * float(spec.get("speed_multiplier", 1.0))
	var xp_value := int(spec.get("xp_value", 0))

	if is_elite:
		radius *= ELITE_RADIUS_MULTIPLIER
		hp_value *= ELITE_HP_MULTIPLIER

	var is_priority := bool(spec.get("priority", false))
	var uid := next_enemy_uid
	next_enemy_uid += 1
	var priority_word := _random_priority_word() if is_priority else ""
	var base_color := Color.from_string(
		String(spec.get("color", "#f25561")),
		Color(0.95, 0.33, 0.38)
	)

	enemies.append({
		"uid": uid,
		"position": position,
		"enemy_id": String(spec.get("enemy_id", "basic")),
		"boss": is_boss,
		"boss_phase": 0,
		"boss_shielded": false,
		"boss_stop_radius": float(spec.get("boss_stop_radius", 145.0)),
		"boss_attack_interval": float(spec.get("boss_attack_interval", 3.2)),
		"boss_attack_damage": float(spec.get("boss_attack_damage", 8.0)),
		"boss_attack_timer": float(spec.get("boss_attack_interval", 3.2)),
		"elite": is_elite,
		"elite_trait": String(spec.get("elite_trait", "")),
		"elite_regen_delay": float(spec.get("elite_regen_delay", ELITE_REGEN_DELAY)),
		"elite_regen_rate": float(spec.get("elite_regen_rate", ELITE_REGEN_RATE)),
		"time_since_hit": 0.0,
		"elite_regen_fx_timer": 0.0,
		"priority": is_priority,
		"priority_word": priority_word,
		"priority_active": false,
		"priority_casting": false,
		"priority_cast_timer": PRIORITY_CAST_DURATION,
		"mechanic": String(spec.get("mechanic", "")),
		"player_damage_multiplier": float(spec.get("player_damage_multiplier", 1.0)),
		"protected_damage_multiplier": float(spec.get("protected_damage_multiplier", 1.0)),
		"summon_interval": float(spec.get("summon_interval", 0.0)),
		"summon_count": int(spec.get("summon_count", 0)),
		"ability_timer": float(spec.get("summon_interval", 0.0)),
		"counts_for_wave": true,
		"speed": speed,
		"hp": hp_value,
		"max_hp": hp_value,
		"xp_value": xp_value,
		"radius": radius,
		"base_color": base_color,
		"flash": 0.0,
		"knockback": Vector2.ZERO,
		"statuses": {}
	})


func _activate_boss_lock_if_needed(
	enemy: Dictionary,
	position: Vector2
) -> bool:
	if not bool(enemy.get("boss", false)):
		return false
	if bool(enemy.get("boss_shielded", false)):
		return false

	var phase := int(enemy.get("boss_phase", 0))
	if phase >= BOSS_PHASE_THRESHOLDS.size():
		return false

	var threshold := float(BOSS_PHASE_THRESHOLDS[phase])
	var max_hp_value := maxf(float(enemy.get("max_hp", 1.0)), 1.0)
	var threshold_hp := max_hp_value * threshold

	if float(enemy.get("hp", max_hp_value)) > threshold_hp:
		return false

	# Phase gates cannot be skipped by a giant late-game hit. Damage may reach
	# the threshold, but the boss must be breached through a priority command
	# before normal fire can continue.
	enemy["hp"] = maxf(float(enemy.get("hp", threshold_hp)), threshold_hp)
	enemy["boss_phase"] = phase + 1
	enemy["boss_shielded"] = true
	enemy["priority"] = true
	enemy["priority_active"] = true
	enemy["priority_casting"] = false
	enemy["priority_word"] = _random_priority_word()
	enemy["flash"] = 0.16
	locked_target_uid = -1

	_spawn_combat_text(
		position + Vector2(0.0, -48.0),
		"LOCKED",
		Color(0.64, 0.82, 1.0)
	)
	return true


func _update_enemies(delta: float) -> void:
	# Snapshot local neighbors before movement. Each cell spans one separation radius.
	var cells := {}
	for body in enemies:
		var cell := Vector2i((Vector2(body.position) / 28.0).floor())
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(body)
	var center := get_viewport_rect().size * 0.5

	for i in range(enemies.size() - 1, -1, -1):
		var enemy := enemies[i]
		var pos: Vector2 = enemy["position"]
		var knockback: Vector2 = enemy["knockback"]
		var priority_cast_pauses_movement := false

		if (
			bool(enemy.get("priority", false))
			and not bool(enemy.get("boss", false))
			and not bool(enemy.get("priority_active", false))
		):
			var is_casting := bool(enemy.get("priority_casting", false))

			if (
				not is_casting
				and _priority_activation_rect().has_point(pos)
			):
				is_casting = true
				enemy["priority_casting"] = true
				enemy["priority_cast_timer"] = PRIORITY_CAST_DURATION
				enemy["knockback"] = Vector2.ZERO
				knockback = Vector2.ZERO
				_spawn_combat_text(
					pos + Vector2(0.0, -36.0),
					_priority_cast_label(
						String(enemy.get("mechanic", "")),
						false
					),
					Color(0.72, 0.66, 1.0)
				)

			if is_casting:
				priority_cast_pauses_movement = true
				var cast_timer := float(
					enemy.get("priority_cast_timer", PRIORITY_CAST_DURATION)
				) - delta
				enemy["priority_cast_timer"] = cast_timer

				if cast_timer <= 0.0:
					enemy["priority_casting"] = false
					enemy["priority_active"] = true
					priority_cast_pauses_movement = false
					enemy["flash"] = 0.14
					_spawn_impact_particles(
						pos,
						Color(0.68, 0.56, 1.0),
						8
					)
					_spawn_combat_text(
						pos + Vector2(0.0, -36.0),
						_priority_cast_label(
							String(enemy.get("mechanic", "")),
							true
						),
						Color(0.76, 0.92, 1.0)
					)

		if bool(enemy.get("boss", false)):
			if get_viewport_rect().has_point(pos):
				var boss_attack_timer := float(
					enemy.get("boss_attack_timer", 3.2)
				) - delta

				if boss_attack_timer <= 0.0:
					if not dev_god_mode:
						hp = maxf(
							0.0,
							hp - float(enemy.get("boss_attack_damage", 8.0))
						)

					if hp <= 0.0:
						_end_run()
						return

					_spawn_reaction_wave(
						pos,
						150.0,
						Color(1.0, 0.72, 0.30, 0.75)
					)
					_spawn_combat_text(
						pos + Vector2(0.0, -38.0),
						"PULSE",
						Color(1.0, 0.80, 0.42)
					)
					boss_attack_timer = float(
						enemy.get("boss_attack_interval", 3.2)
					)

				enemy["boss_attack_timer"] = boss_attack_timer

		if (
			bool(enemy.get("elite", false))
			and String(enemy.get("elite_trait", "")) == "regenerator"
		):
			var time_since_hit := float(enemy.get("time_since_hit", 0.0)) + delta
			enemy["time_since_hit"] = time_since_hit

			if (
				time_since_hit >= float(enemy.get("elite_regen_delay", ELITE_REGEN_DELAY))
				and float(enemy["hp"]) < float(enemy["max_hp"])
			):
				var heal_amount := (
					float(enemy["max_hp"])
					* float(enemy.get("elite_regen_rate", ELITE_REGEN_RATE))
					* delta
				)
				enemy["hp"] = minf(
					float(enemy["max_hp"]),
					float(enemy["hp"]) + heal_amount
				)

				var regen_fx_timer := float(
					enemy.get("elite_regen_fx_timer", 0.0)
				) - delta

				if regen_fx_timer <= 0.0:
					_spawn_impact_particles(
						pos,
						Color(0.58, 1.0, 0.66),
						3
					)
					regen_fx_timer = 0.32

				enemy["elite_regen_fx_timer"] = regen_fx_timer

		if (
			String(enemy.get("mechanic", "")) == "summon"
			and bool(enemy.get("priority_active", false))
			and get_viewport_rect().has_point(pos)
		):
			var ability_timer := float(enemy.get("ability_timer", 0.0)) - delta
			if ability_timer <= 0.0:
				_spawn_summoned_swarmers(
					pos,
					int(enemy.get("summon_count", 2))
				)
				_spawn_impact_particles(
					pos,
					Color(0.90, 0.55, 1.0),
					10
				)
				ability_timer = float(enemy.get("summon_interval", 4.5))
			enemy["ability_timer"] = ability_timer

		var previous_hp := float(enemy.hp)
		var status_damage := _update_enemy_statuses(enemy, delta)
		if bool(enemy.get("boss_shielded", false)):
			status_damage = 0.0

		if status_damage > 0.0:
			enemy["hp"] = float(enemy["hp"]) - status_damage
			enemy["time_since_hit"] = 0.0
			_spawn_damage_number(
				pos,
				int(round(status_damage)),
				Color(1.0, 0.48, 0.30)
			)

		_activate_boss_lock_if_needed(enemy, pos)
		if status_damage > 0:
			_record_damage("burn", previous_hp, enemy.hp)

		if float(enemy["hp"]) <= 0.0:
			_kill_enemy(i, pos, "burn")
			continue

		var to_player := center - pos
		var distance := to_player.length()
		var speed_multiplier := _get_enemy_speed_multiplier(enemy)

		enemy["flash"] = maxf(float(enemy["flash"]) - delta, 0.0)
		pos += knockback * delta
		enemy["knockback"] = knockback.move_toward(
			Vector2.ZERO,
			900.0 * delta
		)

		var stop_radius := (
			float(enemy.get("boss_stop_radius", 145.0))
			if bool(enemy.get("boss", false))
			else DANGER_RADIUS
		)

		if priority_cast_pauses_movement:
			enemy["position"] = pos
			enemies[i] = enemy
		elif distance > stop_radius:
			# Steer sideways so packed ranks cannot stall the approach.
			if speed_multiplier > 0 and not enemy.get("boss", false) and not enemy.get("priority_active", false):
				var lateral := to_player.normalized().orthogonal()
				var pressure := 0.0
				var cell := Vector2i((pos / 28.0).floor())
				for x in range(cell.x - 1, cell.x + 2):
					for y in range(cell.y - 1, cell.y + 2):
						var key := Vector2i(x, y)
						if not cells.has(key):
							continue
						for other in cells[key]:
							var gap := pos - Vector2(other.position)
							if gap.length_squared() < 784 and not is_same(enemy, other):
								var side := gap.dot(lateral)
								if absf(side) < 0.001:
									side = float(enemy.uid) - float(other.uid)
								pressure += signf(side) * (28.0 - gap.length())
				pos += lateral * clampf(pressure * 3, -36, 36) * delta * speed_multiplier
			pos += to_player.normalized() * float(enemy["speed"]) * speed_multiplier * delta
			enemy["position"] = pos
			enemies[i] = enemy
		elif bool(enemy.get("boss", false)):
			enemy["position"] = pos
			enemies[i] = enemy
		else:
			if not dev_god_mode:
				hp = maxf(0.0, hp - 14.0)

			_spawn_impact_particles(
				pos,
				Color(1.0, 0.28, 0.34),
				7
			)
			var removed_uid := int(enemy.get("uid", -1))
			var counts_for_wave := bool(enemy.get("counts_for_wave", true))
			enemies.remove_at(i)
			if counts_for_wave:
				wave_resolved_count += 1

			if removed_uid == locked_target_uid:
				locked_target_uid = -1

			if _get_visible_priority_indices().is_empty():
				priority_mode_active = false
				priority_typed_prefix = ""

			if hp <= 0.0:
				_end_run()
				return


func _spawn_summoned_swarmers(origin: Vector2, count: int) -> void:
	if not enemy_definitions.has("swarmer"):
		return

	var definition: Dictionary = enemy_definitions["swarmer"]

	for i in range(maxi(count, 0)):
		var angle := rng.randf_range(0.0, TAU)
		var spawn_pos := origin + Vector2.RIGHT.rotated(angle) * rng.randf_range(14.0, 30.0)
		var uid := next_enemy_uid
		next_enemy_uid += 1
		var base_hp := float(definition.get("base_hp", 34.0))
		var base_speed := rng.randf_range(48.0, 62.0)
		var color := Color.from_string(
			String(definition.get("color", "#ffb36b")),
			Color(1.0, 0.70, 0.42)
		)

		enemies.append({
			"uid": uid,
			"position": spawn_pos,
			"enemy_id": "swarmer",
			"boss": false,
			"boss_phase": 0,
			"boss_shielded": false,
			"boss_stop_radius": 0.0,
			"boss_attack_interval": 0.0,
			"boss_attack_damage": 0.0,
			"boss_attack_timer": 0.0,
			"elite": false,
			"elite_trait": "",
			"elite_regen_delay": 0.0,
			"elite_regen_rate": 0.0,
			"time_since_hit": 0.0,
			"elite_regen_fx_timer": 0.0,
			"priority": false,
			"priority_word": "",
			"priority_active": false,
			"priority_casting": false,
			"priority_cast_timer": 0.0,
			"mechanic": "",
			"player_damage_multiplier": 1.0,
			"protected_damage_multiplier": 1.0,
			"summon_interval": 0.0,
			"summon_count": 0,
			"ability_timer": 0.0,
			"counts_for_wave": false,
			"speed": base_speed * float(definition.get("speed_multiplier", 1.65)),
			"hp": base_hp * float(definition.get("hp_multiplier", 0.42)),
			"max_hp": base_hp * float(definition.get("hp_multiplier", 0.42)),
			"xp_value": 0,
			"radius": ENEMY_RADIUS * float(definition.get("radius_multiplier", 0.62)),
			"base_color": color,
			"flash": 0.0,
			"knockback": Vector2.ZERO,
			"statuses": {}
		})


func _update_enemy_statuses(enemy: Dictionary, delta: float) -> float:
	var statuses: Dictionary = enemy.get("statuses", {})
	var total_tick_damage := 0.0
	var expired: Array[String] = []

	for effect_key in statuses.keys():
		var effect_id := String(effect_key)
		var state: Dictionary = statuses[effect_id]
		var definition := combat.get_effect_definition(effect_id)

		state["remaining"] = float(state.get("remaining", 0.0)) - delta

		var tick_interval := float(definition.get("tick_interval", 0.0))
		if tick_interval > 0.0:
			state["tick_timer"] = float(
				state.get("tick_timer", tick_interval)
			) - delta

			while float(state["tick_timer"]) <= 0.0 and float(state["remaining"]) > 0.0:
				var stacks := int(state.get("stacks", 1))
				total_tick_damage += float(
					definition.get("tick_damage", 0.0)
				) * stacks
				state["tick_timer"] = float(state["tick_timer"]) + tick_interval

		if float(state["remaining"]) <= 0.0:
			expired.append(effect_id)
		else:
			statuses[effect_id] = state

	for effect_id in expired:
		statuses.erase(effect_id)

	enemy["statuses"] = statuses
	return total_tick_damage


func _get_enemy_speed_multiplier(enemy: Dictionary) -> float:
	var multiplier := 1.0
	var statuses: Dictionary = enemy.get("statuses", {})

	for effect_key in statuses.keys():
		var definition := combat.get_effect_definition(String(effect_key))
		multiplier *= float(
			definition.get("speed_multiplier", 1.0)
		)

	return multiplier


func _get_locked_target_index() -> int:
	var existing := _get_enemy_index_by_uid(locked_target_uid)

	if existing >= 0 and not bool(enemies[existing].get("priority", false)):
		return existing

	locked_target_uid = -1

	var viewport_rect := get_viewport_rect()
	var center := viewport_rect.size * 0.5
	var nearest_index := -1
	var nearest_distance_sq := INF

	for i in range(enemies.size()):
		if bool(enemies[i].get("priority", false)):
			continue

		var enemy_pos: Vector2 = enemies[i]["position"]
		if not viewport_rect.has_point(enemy_pos):
			continue

		var distance_sq := center.distance_squared_to(enemy_pos)
		if distance_sq < nearest_distance_sq:
			nearest_distance_sq = distance_sq
			nearest_index = i

	if nearest_index >= 0:
		locked_target_uid = int(enemies[nearest_index].get("uid", -1))

	return nearest_index


func _fire_at_nearest_enemy(
	damage: float,
	spread: float,
	speed: float,
	tags: Array,
	effects: Array,
	weapon_id: String,
	projectile_color: Color,
	attack: Dictionary = {},
	target_uid: int = -1
) -> void:
	if enemies.is_empty():
		return

	var target_index := _get_enemy_index_by_uid(target_uid) if target_uid >= 0 else _get_locked_target_index()
	if target_index < 0:
		return

	var center := get_viewport_rect().size * 0.5
	var target: Vector2 = enemies[target_index]["position"]
	var direction := (target - center).normalized().rotated(spread)

	_cue(weapon_id)
	bullets.append({
		"position": center + direction * 16.0,
		"velocity": direction * speed,
		"damage": damage,
		"life": 1.1,
		"tags": tags.duplicate(),
		"effects": effects.duplicate(true),
		"weapon_id": weapon_id,
		"target_uid": int(enemies[target_index]["uid"]),
		"strict_target": absf(spread) < 0.001 and int(attack.get("pierce", 0)) == 0,
		"remaining_hits": 1 + int(attack.get("pierce", 0)),
		"hit_uids": [],
		"explosion_radius": float(attack.get("explosion_radius", 0.0)),
		"explosion_ratio": float(attack.get("explosion_ratio", 0.0)),
		"color": projectile_color
	})


func _update_bullets(delta: float) -> void:
	for bullet_index in range(bullets.size() - 1, -1, -1):
		var bullet := bullets[bullet_index]
		var start: Vector2 = bullet["position"]
		# Sweep only the remaining lifetime, so slow frames cannot extend range.
		var travel_time := minf(delta, maxf(float(bullet["life"]), 0.0))
		var finish := start + Vector2(bullet["velocity"]) * travel_time
		bullet["position"] = finish
		bullet["life"] = float(bullet["life"]) - delta
		for hit in ProjectileHits.find_hits(start, finish, bullet, enemies):
			var uid := int(hit["uid"])
			var index := _get_enemy_index_by_uid(uid)
			if index < 0 or bool(enemies[index].get("priority", false)):
				continue
			var position: Vector2 = enemies[index]["position"]
			_apply_combat_hit(uid, float(bullet["damage"]), bullet.get("tags", []),
				bullet.get("effects", []), bullet.get("color", Color.GOLD),
				Vector2.INF, 92.0, bullet.get("weapon_id", "other"))
			bullet["hit_uids"].append(uid)
			bullet["remaining_hits"] = int(bullet["remaining_hits"]) - 1
			if float(bullet.get("explosion_ratio", 0.0)) > 0.0:
				# Queue splash after direct hits, preventing index invalidation or
				# recursive bullet explosions. Elemental reactions remain separate.
				pending_reactions.append({"position": position, "reaction": {
					"id": "impact_blast", "name": "",
					"area_radius": bullet["explosion_radius"],
					"area_damage": float(bullet["damage"]) * float(bullet["explosion_ratio"]),
					"color": "#ffad66", "tags": ["blast"]
				}})
			if int(bullet["remaining_hits"]) <= 0:
				break
		if int(bullet.get("remaining_hits", 1)) <= 0 or float(bullet["life"]) <= 0.0:
			bullets.remove_at(bullet_index)
		else:
			bullets[bullet_index] = bullet


func _apply_combat_hit(
	uid: int, damage: float, tags: Array, effects: Array, color: Color,
	push_origin: Vector2 = Vector2.INF, push_strength: float = 92.0, source: String = "other"
) -> void:
	var index := _get_enemy_index_by_uid(uid)
	if index < 0:
		return
	_hit_at(index, damage, tags, effects, color, push_origin, push_strength, source,
		_get_visible_priority_mechanic("shield"))


func _hit_at(index: int, damage: float, tags: Array, effects: Array, color: Color,
		push_origin: Vector2, push_strength: float, source: String, bulwark: Dictionary) -> void:
	if bool(enemies[index].get("priority", false)):
		return
	var enemy := enemies[index]
	var position: Vector2 = enemy["position"]
	if not bulwark.is_empty():
		damage *= float(bulwark.get("protected_damage_multiplier", 0.55))
	var previous_hp := float(enemy.hp)
	enemy.hp = previous_hp - damage
	enemy["time_since_hit"] = 0.0
	enemy["flash"] = 0.075
	var origin := get_viewport_rect().size * 0.5 if push_origin == Vector2.INF else push_origin
	enemy["knockback"] = Vector2(enemy["knockback"]) + (
		position - origin).normalized() * push_strength * _knockback_multiplier_for(enemy)
	_spawn_impact_particles(position, color, 3)
	_spawn_damage_number(position, int(round(damage)), color)
	_apply_attack_effects(enemy, effects)
	if not tags.is_empty():
		_queue_matching_reactions(enemy, tags, position)
	_activate_boss_lock_if_needed(enemy, position)
	_record_damage(source, previous_hp, enemy.hp)
	if float(enemy["hp"]) <= 0.0:
		_kill_enemy(index, position, source)
	else:
		enemies[index] = enemy


func _split_target_uids() -> Array[int]:
	var result: Array[int] = []
	var locked_index := _get_locked_target_index()
	if locked_index < 0:
		return result
	result.append(int(enemies[locked_index]["uid"]))
	var center := get_viewport_rect().size * 0.5
	var candidates: Array[Dictionary] = []
	for enemy in enemies:
		var uid := int(enemy["uid"])
		if uid == result[0] or bool(enemy.get("priority", false)):
			continue
		if get_viewport_rect().has_point(Vector2(enemy["position"])):
			candidates.append({"uid": uid, "distance": center.distance_squared_to(enemy["position"])})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["distance"]) < float(b["distance"])
	)
	for candidate in candidates:
		result.append(int(candidate["uid"]))
	return result


func _execute_chain_attack(attack: Dictionary, damage: float, color: Color) -> void:
	var index := _get_locked_target_index()
	if index < 0:
		return
	var uid := int(enemies[index]["uid"])
	var origin := get_viewport_rect().size * 0.5
	var visited: Array[int] = []
	var reach := float(attack.get("chain_range", 150.0))
	for jump in range(maxi(1, int(attack.get("chain_count", 1)))):
		index = _get_enemy_index_by_uid(uid)
		if index < 0:
			break
		var destination: Vector2 = enemies[index]["position"]
		visited.append(uid)
		_cue("arc_coil")
		if lightning_arcs.size() >= MAX_LIGHTNING_ARCS:
			lightning_arcs.pop_front()
		lightning_arcs.append({"start": origin, "finish": destination, "color": color, "life": 0.16})
		_apply_combat_hit(uid, damage, attack.get("tags", []), attack.get("effects", []), color,
			Vector2.INF, 92.0, "arc_coil")
		origin = destination
		uid = -1
		var nearest := reach * reach
		for enemy in enemies:
			var candidate_uid := int(enemy["uid"])
			if visited.has(candidate_uid) or bool(enemy.get("priority", false)):
				continue
			var position: Vector2 = enemy["position"]
			if not get_viewport_rect().has_point(position):
				continue
			var distance := origin.distance_squared_to(position)
			if distance <= nearest:
				nearest = distance
				uid = candidate_uid
		if uid < 0:
			break


func _update_lightning_arcs(delta: float) -> void:
	for i in range(lightning_arcs.size() - 1, -1, -1):
		lightning_arcs[i]["life"] = float(lightning_arcs[i]["life"]) - delta
		if float(lightning_arcs[i]["life"]) <= 0.0:
			lightning_arcs.remove_at(i)


func _apply_attack_effects(enemy: Dictionary, bindings: Array) -> void:
	if bindings.is_empty():
		return

	var statuses: Dictionary = enemy.get("statuses", {})

	for raw_binding in bindings:
		var binding: Dictionary = raw_binding
		var chance := float(binding.get("chance", 1.0))

		if rng.randf() > chance:
			continue

		var effect_id := String(binding.get("effect_id", ""))
		var definition := combat.get_effect_definition(effect_id)

		if effect_id.is_empty() or definition.is_empty():
			continue

		var duration := float(definition.get("duration", 1.0))
		var max_stacks := int(definition.get("max_stacks", 1))
		var existing: Dictionary = statuses.get(effect_id, {})
		var stacks := mini(
			int(existing.get("stacks", 0)) + 1,
			max_stacks
		)

		statuses[effect_id] = {
			"remaining": duration,
			"stacks": stacks,
			"tick_timer": float(
				definition.get("tick_interval", 0.0)
			)
		}

	enemy["statuses"] = statuses


func _queue_matching_reactions(
	enemy: Dictionary,
	incoming_tags: Array,
	position: Vector2
) -> void:
	var statuses: Dictionary = enemy.get("statuses", {})
	var matches := combat.resolve_reactions(
		statuses,
		incoming_tags
	)

	for reaction in matches:
		combat.consume_reaction_effects(
			statuses,
			reaction
		)
		pending_reactions.append({
			"reaction": reaction,
			"position": position
		})

	enemy["statuses"] = statuses


func _process_pending_reactions() -> void:
	if pending_reactions.is_empty():
		return

	# Priority shields cannot be removed by splash. Reverse traversal keeps indices valid.
	var bulwark := _get_visible_priority_mechanic("shield")
	var queued := pending_reactions.duplicate()
	pending_reactions.clear()

	for item in queued:
		var reaction: Dictionary = item["reaction"]
		var center: Vector2 = item["position"]
		var radius := float(
			reaction.get("area_radius", 0.0)
		)
		var damage := float(
			reaction.get("area_damage", 0.0)
		)
		var reaction_color := Color.from_string(
			String(reaction.get("color", "#ffffff")),
			Color.WHITE
		)

		_spawn_impact_particles(
			center,
			reaction_color,
			20
		)
		if not String(reaction.get("name", "")).is_empty():
			_spawn_combat_text(center + Vector2(0.0, -22.0),
				String(reaction["name"]), reaction_color)
		_spawn_reaction_wave(
			center,
			radius,
			reaction_color
		)

		var reaction_id := String(
			reaction.get("id", "")
		)
		_cue(reaction_id)
		reaction_waves.back()["style"] = reaction_id
		if reaction_counts.has(reaction_id):
			reaction_counts[reaction_id] = int(
				reaction_counts[reaction_id]
			) + 1

		shake_time = maxf(shake_time, 0.11)
		shake_strength = 3.0 * fx_intensity

		for i in range(enemies.size() - 1, -1, -1):
			if bool(enemies[i].get("priority", false)):
				continue

			var enemy_pos: Vector2 = enemies[i]["position"]

			if center.distance_squared_to(enemy_pos) > radius * radius:
				continue

			_hit_at(i, damage,
				reaction.get("tags", []), [], reaction_color, center, 145.0,
				"pistol" if reaction_id == "impact_blast" else reaction_id, bulwark)


func _spawn_reaction_wave(
	center: Vector2,
	radius: float,
	color: Color
) -> void:
	if reaction_waves.size() >= MAX_REACTION_WAVES:
		reaction_waves.pop_front()
	reaction_waves.append({
		"center": center,
		"radius": radius,
		"life": 0.34,
		"max_life": 0.34,
		"color": color
	})


func _update_reaction_waves(delta: float) -> void:
	for i in range(reaction_waves.size() - 1, -1, -1):
		var wave := reaction_waves[i]
		wave["life"] = float(wave["life"]) - delta

		if float(wave["life"]) <= 0.0:
			reaction_waves.remove_at(i)
		else:
			reaction_waves[i] = wave


func _record_damage(source: String, before: float, after: float) -> void:
	var dealt := maxf(0, before - maxf(0, after))
	if dealt > 0:
		damage_by_source[source] = float(damage_by_source.get(source, 0)) + dealt

func _kill_enemy(index: int, position: Vector2, source: String = "command") -> void:
	if index < 0 or index >= enemies.size():
		return

	var enemy_uid := int(enemies[index].get("uid", -1))
	var xp_value := int(enemies[index].get("xp_value", 1))
	var counts_for_wave := bool(enemies[index].get("counts_for_wave", true))
	enemies.remove_at(index)

	if enemy_uid == locked_target_uid:
		locked_target_uid = -1

	if _get_visible_priority_indices().is_empty():
		priority_mode_active = false
		priority_typed_prefix = ""

	kills += 1
	kills_by_source[source] = int(kills_by_source.get(source, 0)) + 1
	if counts_for_wave:
		wave_resolved_count += 1

	_cue("death")
	_spawn_impact_particles(position, Color.WHITE, 3)
	_spawn_death_particles(position)
	if xp_value > 0:
		_spawn_xp_particles(position, xp_value)


# XP / progression ------------------------------------------------------------

func _grant_xp(amount: int) -> void:
	xp_total += amount
	xp_in_level += amount

	while xp_in_level >= xp_required:
		xp_in_level -= xp_required
		level += 1
		pending_level_ups += 1
		xp_required = _xp_required_for_level(level)

	_update_xp_ui()


func _xp_required_for_level(current_level: int) -> int:
	# Adapted from the useful part of shatAAAAp!'s model: level costs rise
	# nonlinearly while each wave's available XP budget also ramps upward.
	var pick_index := float(maxi(current_level - 1, 0))
	return int(round(
		XP_GOAL_BASE
		* pow(
			XP_GOAL_GROWTH,
			pow(pick_index, XP_GOAL_POWER)
		)
	))


func _update_xp_ui() -> void:
	if not is_instance_valid(xp_bar_fill):
		return

	var ratio := 0.0
	if xp_required > 0:
		ratio = clampf(
			float(xp_in_level) / float(xp_required),
			0.0,
			1.0
		)

	var fill_width := maxf(xp_bar_background.size.x - 2.0, 0.0)
	xp_bar_fill.size.x = fill_width * ratio
	level_label.text = "LV %d" % level
	xp_count_label.text = "%d/%d" % [xp_in_level, xp_required]


func _update_xp_hud(delta: float) -> void:
	xp_hud_pulse = maxf(xp_hud_pulse - delta, 0.0)
	xp_bar_jump_time = maxf(xp_bar_jump_time - delta, 0.0)

	var pulse := clampf(xp_hud_pulse / 0.18, 0.0, 1.0)
	xp_bar_fill.color = Color(0.42, 0.95, 0.72, 1.0).lerp(
		Color(0.82, 1.0, 0.91, 1.0),
		pulse * 0.55
	)

	var jump := 0.0
	if xp_bar_jump_time > 0.0:
		var progress := 1.0 - xp_bar_jump_time / 0.22
		jump = sin(progress * PI) * 3.5

	xp_bar_background.position.y = xp_bar_base_y - jump


func _load_upgrades() -> void:
	if not FileAccess.file_exists(UPGRADES_PATH):
		push_error("Missing upgrades file: %s" % UPGRADES_PATH)
		return

	var parsed = JSON.parse_string(
		FileAccess.get_file_as_string(UPGRADES_PATH)
	)

	if parsed == null or not (parsed is Dictionary):
		push_error("Invalid upgrades file.")
		return

	upgrade_definitions = parsed.get("upgrades", [])


func _open_level_up() -> void:
	if run_over or pending_level_ups <= 0:
		return

	pending_level_ups -= 1
	current_upgrade_choices = _roll_upgrade_choices(3)

	if current_upgrade_choices.is_empty():
		_open_wave_continue()
		return

	level_up_open = true
	upgrade_candidate_index = -1
	upgrade_typed = ""
	upgrade_overlay.visible = true
	upgrade_title.text = "WAVE %d COMPLETE" % current_wave
	upgrade_subtitle.text = "[center]%d upgrade%s banked — type one command word[/center]" % [
		pending_level_ups + 1,
		"" if pending_level_ups == 0 else "s"
	]
	_refresh_upgrade_cards()


func _roll_upgrade_choices(count: int) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []

	for raw_upgrade in upgrade_definitions:
		var upgrade: Dictionary = raw_upgrade
		if _upgrade_is_available(upgrade):
			candidates.append(_upgrade_for_next_rank(upgrade))

	candidates.shuffle()
	var result: Array[Dictionary] = []
	var used_first_letters: Dictionary = {}
	# Reserve a compatible pair before filling the last slot. A shared command
	# initial must not accidentally remove all damage choices from the offer.
	if count >= 2:
		for crowd in candidates:
			if String(crowd.get("category", "")) != "crowd":
				continue
			for damage in candidates:
				if String(damage.get("category", "")) != "damage":
					continue
				var crowd_initial := String(crowd["command"]).left(1)
				var damage_initial := String(damage["command"]).left(1)
				if crowd_initial == damage_initial:
					continue
				result.append(crowd)
				result.append(damage)
				used_first_letters[crowd_initial] = true
				used_first_letters[damage_initial] = true
				break
			if result.size() >= 2:
				break
	var fill_categories: Array = ["any"] if result.size() >= 2 else ["crowd", "damage", "any"]
	for category in fill_categories:
		for upgrade in candidates:
			if result.size() >= count:
				return result
			if category != "any" and String(upgrade.get("category", "")) != category:
				continue
			var command := String(upgrade.get("command", "")).to_lower()
			if command.is_empty() or used_first_letters.has(command.left(1)):
				continue
			result.append(upgrade)
			used_first_letters[command.left(1)] = true
			if category != "any":
				break

	return result


func _upgrade_for_next_rank(upgrade: Dictionary) -> Dictionary:
	var resolved := upgrade.duplicate(true)
	var ranks: Array = upgrade.get("ranks", [])
	if not ranks.is_empty():
		var picks := int(upgrade_levels.get(String(upgrade.get("id", "")), 0))
		var rank: Dictionary = ranks[clampi(picks, 0, ranks.size() - 1)]
		resolved.merge(rank, true)
	# Choices are snapshots; resolving them again must not stack or switch ranks.
	resolved.erase("ranks")
	return resolved


func _upgrade_is_available(upgrade: Dictionary) -> bool:
	var upgrade_id := String(upgrade.get("id", ""))
	var picks := int(upgrade_levels.get(upgrade_id, 0))
	var max_picks := int(upgrade.get("max_picks", 1))

	if picks >= max_picks:
		return false

	for prerequisite in upgrade.get("requires_upgrades", []):
		if int(upgrade_levels.get(String(prerequisite), 0)) <= 0:
			return false

	var required_weapon := String(
		upgrade.get("requires_weapon", "")
	)
	if not required_weapon.is_empty() and not combat.is_weapon_active(required_weapon):
		return false

	if String(upgrade.get("action", "")) == "unlock_weapon":
		var weapon_id := String(
			upgrade.get("weapon_id", "")
		)
		if combat.is_weapon_active(weapon_id):
			return false

	if bool(upgrade.get("requires_missing_hp", false)) and hp >= max_hp:
		return false

	if String(upgrade.get("action", "")) == "effect_chance":
		if combat.get_effect_binding_chance(String(upgrade.get("weapon_id", "")),
			String(upgrade.get("effect_id", ""))) >= 1.0:
			return false

	if String(upgrade.get("action", "")) in ["reaction_damage_mult", "reaction_radius_mult"]:
		var has_blast := combat.is_weapon_active("shotgun") or int(upgrade_levels.get("pistol_explosion", 0)) > 0
		var has_status := (
			combat.get_effect_binding_chance("smg", "freeze") > 0.0
			or combat.get_effect_binding_chance("pistol", "shock") > 0.0
			or combat.is_weapon_active("arc_coil")
		)
		if not has_blast or not has_status:
			return false

	return true


func _handle_upgrade_typing(typed: String) -> void:
	if current_upgrade_choices.is_empty():
		return

	if upgrade_candidate_index < 0:
		for i in range(current_upgrade_choices.size()):
			var command := String(
				current_upgrade_choices[i].get("command", "")
			).to_lower()

			if command.begins_with(typed):
				upgrade_candidate_index = i
				upgrade_typed = typed
				_refresh_upgrade_cards()

				if upgrade_typed.length() >= command.length():
					_choose_upgrade(i)
				return

		_upgrade_typing_error()
		return

	var selected_command := String(
		current_upgrade_choices[upgrade_candidate_index].get("command", "")
	).to_lower()
	var expected_index := upgrade_typed.length()

	if expected_index < selected_command.length() and typed == selected_command.substr(expected_index, 1):
		upgrade_typed += typed
		_refresh_upgrade_cards()

		if upgrade_typed.length() >= selected_command.length():
			_choose_upgrade(upgrade_candidate_index)
	else:
		# A wrong key resets the command, but the same key can immediately start
		# another card if it matches that card's unique first letter.
		_upgrade_typing_error()
		for i in range(current_upgrade_choices.size()):
			var command := String(
				current_upgrade_choices[i].get("command", "")
			).to_lower()
			if command.begins_with(typed):
				upgrade_candidate_index = i
				upgrade_typed = typed
				_refresh_upgrade_cards()
				return


func _upgrade_typing_error() -> void:
	upgrade_candidate_index = -1
	upgrade_typed = ""
	upgrade_error_time = 0.18
	_refresh_upgrade_cards()


func _refresh_upgrade_cards() -> void:
	for i in range(upgrade_card_labels.size()):
		var card := upgrade_card_nodes[i]
		var label := upgrade_card_labels[i]

		if i >= current_upgrade_choices.size():
			card.visible = false
			continue

		card.visible = true
		var upgrade: Dictionary = current_upgrade_choices[i]
		var command := String(upgrade.get("command", "")).to_lower()
		var picks := int(
			upgrade_levels.get(
				String(upgrade.get("id", "")),
				0
			)
		)

		var command_markup := "[color=#f2f5f7]" + command.to_upper() + "[/color]"
		if i == upgrade_candidate_index:
			var done := command.substr(0, upgrade_typed.length()).to_upper()
			var remaining := command.substr(upgrade_typed.length()).to_upper()
			command_markup = "[color=#65e6a6]" + done + "[/color][color=#ffffff]" + remaining + "[/color]"
			card.color = Color(0.13, 0.22, 0.20, 1.0)
		elif upgrade_candidate_index >= 0:
			card.color = Color(0.075, 0.085, 0.11, 1.0)
		else:
			card.color = Color(0.12, 0.14, 0.18, 1.0)

		if upgrade_error_time > 0.0 and upgrade_candidate_index < 0:
			card.color = card.color.lerp(Color(0.34, 0.10, 0.12, 1.0), 0.35)

		label.text = "[center][font_size=22][b]%s[/b][/font_size]\n\n%s\n\n[font_size=26][b]%s[/b][/font_size]\n[color=#7f8998]%s | Rank %d/%d[/color][/center]" % [
			String(upgrade.get("name", "Upgrade")),
			String(upgrade.get("description", "")),
			command_markup,
			String(upgrade.get("category", "power")).to_upper(),
			picks + 1,
			int(upgrade.get("max_picks", 1))
		]


func _choose_upgrade(index: int) -> void:
	if index < 0 or index >= current_upgrade_choices.size():
		return

	var upgrade := current_upgrade_choices[index]
	_apply_upgrade(upgrade)

	var upgrade_id := String(
		upgrade.get("id", "")
	)
	upgrade_levels[upgrade_id] = int(
		upgrade_levels.get(upgrade_id, 0)
	) + 1

	level_up_open = false
	upgrade_overlay.visible = false
	current_upgrade_choices.clear()
	upgrade_candidate_index = -1
	upgrade_typed = ""

	if pending_level_ups > 0:
		call_deferred("_open_level_up")
	else:
		_open_wave_continue()


func _apply_upgrade(upgrade: Dictionary) -> void:
	upgrade = _upgrade_for_next_rank(upgrade)
	upgrade_history.append("%s  /  Rank %d" % [upgrade.name, int(upgrade_levels.get(upgrade.id, 0)) + 1])
	var action := String(
		upgrade.get("action", "")
	)
	var weapon_id := String(
		upgrade.get("weapon_id", "")
	)

	match action:
		"unlock_weapon":
			combat.unlock_weapon(weapon_id)

		"weapon_damage_mult":
			combat.multiply_weapon_stat(
				weapon_id,
				"damage",
				float(upgrade.get("factor", 1.0))
			)

		"weapon_projectile_add":
			combat.add_weapon_stat(
				weapon_id,
				"projectile_count",
				float(upgrade.get("amount", 1))
			)

		"weapon_stat_add":
			combat.add_weapon_stat(weapon_id, String(upgrade.get("stat", "")),
				float(upgrade.get("amount", 0.0)))

		"weapon_spread_mult":
			combat.multiply_weapon_stat(
				weapon_id,
				"spread_radians",
				float(upgrade.get("factor", 1.0))
			)

		"effect_chance":
			combat.add_or_increase_effect_binding(
				weapon_id,
				String(upgrade.get("effect_id", "")),
				float(upgrade.get("chance_delta", 0.0))
			)

		"reaction_damage_mult":
			combat.multiply_reaction_damage(
				float(upgrade.get("factor", 1.0))
			)

		"reaction_radius_mult":
			combat.multiply_reaction_radius(float(upgrade.get("factor", 1.0)))

		"global_damage_mult":
			combat.multiply_global_damage(
				float(upgrade.get("factor", 1.0))
			)

		"max_hp":
			var amount := float(
				upgrade.get("amount", 0.0)
			)
			max_hp += amount
			hp = minf(
				max_hp,
				hp + float(upgrade.get("heal", amount))
			)

		"heal":
			hp = minf(
				max_hp,
				hp + float(upgrade.get("amount", 0.0))
			)

	for raw_bonus in upgrade.get("stat_bonuses", []):
		var bonus: Dictionary = raw_bonus
		combat.add_weapon_stat(weapon_id, String(bonus["stat"]), float(bonus["amount"]))

	_update_stats()


func _load_enemy_definitions() -> void:
	if not FileAccess.file_exists(ENEMIES_PATH):
		push_error("Missing enemy definitions: %s" % ENEMIES_PATH)
		return

	var parsed = JSON.parse_string(
		FileAccess.get_file_as_string(ENEMIES_PATH)
	)

	if parsed == null or not (parsed is Dictionary):
		push_error("Invalid enemy definitions.")
		return

	enemy_definitions = parsed


func _wave_threat_budget(wave_number: int) -> int:
	var index := clampi(
		wave_number - 1,
		0,
		WAVE_THREAT_BUDGETS.size() - 1
	)
	return int(WAVE_THREAT_BUDGETS[index])


func _priority_cap_for_wave(wave_number: int) -> int:
	var index := clampi(
		wave_number - 1,
		0,
		PRIORITY_CAPS.size() - 1
	)
	return int(PRIORITY_CAPS[index])


func _count_priority_specs() -> int:
	var count := 0
	for spec in wave_spawn_plan:
		if bool(spec.get("priority", false)):
			count += 1
	return count


func _non_priority_candidates(candidates: Array[String]) -> Array[String]:
	var result: Array[String] = []

	for enemy_id in candidates:
		if not enemy_definitions.has(enemy_id):
			continue

		var definition: Dictionary = enemy_definitions[enemy_id]
		if not bool(definition.get("priority", false)):
			result.append(enemy_id)

	return result


func _knockback_multiplier_for(enemy: Dictionary) -> float:
	if bool(enemy.get("boss", false)):
		return BOSS_KNOCKBACK_MULTIPLIER
	if bool(enemy.get("elite", false)):
		return ELITE_KNOCKBACK_MULTIPLIER
	return NORMAL_KNOCKBACK_MULTIPLIER


func _available_enemy_ids(wave_number: int) -> Array[String]:
	var normal_specials: Array[Dictionary] = []
	var priority_specials: Array[Dictionary] = []

	for enemy_id in enemy_definitions.keys():
		if String(enemy_id) == "basic":
			continue

		var definition: Dictionary = enemy_definitions[enemy_id]
		if bool(definition.get("spawn_only", false)):
			continue

		var unlock_wave := int(definition.get("unlock_wave", 1))
		if unlock_wave > wave_number:
			continue

		var entry := {
			"id": String(enemy_id),
			"unlock_wave": unlock_wave
		}

		if bool(definition.get("priority", false)):
			priority_specials.append(entry)
		else:
			normal_specials.append(entry)

	normal_specials.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return int(a["unlock_wave"]) > int(b["unlock_wave"])
	)
	priority_specials.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return int(a["unlock_wave"]) > int(b["unlock_wave"])
	)

	var result: Array[String] = []
	if enemy_definitions.has("basic"):
		result.append("basic")

	# Keep normal enemy variety alive in late waves instead of allowing the
	# newest priority archetypes to replace the entire normal roster.
	var normal_slots := mini(2, normal_specials.size())
	for i in range(normal_slots):
		result.append(String(normal_specials[i]["id"]))

	var remaining_slots := maxi(MAX_TYPES_PER_WAVE - result.size(), 0)
	for i in range(mini(remaining_slots, priority_specials.size())):
		result.append(String(priority_specials[i]["id"]))

	return result


func _weighted_enemy_choice(
	candidates: Array[String],
	remaining_budget: int
) -> String:
	var affordable: Array[String] = []
	var total_weight := 0.0

	for enemy_id in candidates:
		var definition: Dictionary = enemy_definitions[enemy_id]
		var cost := int(definition.get("threat_cost", 1))
		if cost <= remaining_budget:
			affordable.append(enemy_id)
			total_weight += maxf(float(definition.get("weight", 1.0)), 0.01)

	if affordable.is_empty():
		return "basic"

	var roll := rng.randf() * total_weight
	var cursor := 0.0

	for enemy_id in affordable:
		var definition: Dictionary = enemy_definitions[enemy_id]
		cursor += maxf(float(definition.get("weight", 1.0)), 0.01)
		if roll <= cursor:
			return enemy_id

	return affordable.back()


func _elite_count_for_wave(wave_number: int) -> int:
	if wave_number < ELITE_START_WAVE:
		return 0
	if wave_number >= 9:
		return 2
	return 1


func _elite_candidate_ids(available: Array[String]) -> Array[String]:
	var result: Array[String] = []

	for enemy_id in available:
		if not enemy_definitions.has(enemy_id):
			continue

		var definition: Dictionary = enemy_definitions[enemy_id]
		if bool(definition.get("priority", false)):
			continue
		if bool(definition.get("spawn_only", false)):
			continue

		result.append(enemy_id)

	return result


func _append_elites_to_wave_plan(
	wave_number: int,
	available: Array[String],
	remaining_budget: int
) -> int:
	var elite_count := _elite_count_for_wave(wave_number)
	if elite_count <= 0:
		return remaining_budget

	var candidates := _elite_candidate_ids(available)
	if candidates.is_empty():
		return remaining_budget

	for i in range(elite_count):
		var affordable: Array[String] = []

		for enemy_id in candidates:
			var definition: Dictionary = enemy_definitions[enemy_id]
			var total_cost := (
				maxi(int(definition.get("threat_cost", 1)), 1)
				+ ELITE_THREAT_SURCHARGE
			)

			if total_cost <= remaining_budget:
				affordable.append(enemy_id)

		if affordable.is_empty():
			break

		var enemy_id := affordable[rng.randi_range(0, affordable.size() - 1)]
		var definition: Dictionary = enemy_definitions[enemy_id]
		var base_cost := maxi(int(definition.get("threat_cost", 1)), 1)
		var elite_cost := base_cost + ELITE_THREAT_SURCHARGE
		var spawn_spec := definition.duplicate(true)

		spawn_spec["enemy_id"] = enemy_id
		spawn_spec["elite"] = true
		spawn_spec["elite_trait"] = "regenerator"
		spawn_spec["elite_regen_delay"] = ELITE_REGEN_DELAY
		spawn_spec["elite_regen_rate"] = ELITE_REGEN_RATE
		spawn_spec["threat_cost"] = elite_cost

		wave_spawn_plan.append(spawn_spec)
		remaining_budget -= elite_cost

	return remaining_budget


func _spread_priority_spawns() -> void:
	var priorities: Array[Dictionary] = []
	var others: Array[Dictionary] = []

	for spec in wave_spawn_plan:
		if bool(spec.get("priority", false)):
			priorities.append(spec)
		else:
			others.append(spec)

	others.shuffle()
	priorities.shuffle()
	wave_spawn_plan = others

	if priorities.is_empty():
		return

	# Priority threats occupy broad bands across the wave. The first one cannot
	# appear immediately, and the last one cannot consume the tail of the wave.
	# This guarantees normal enemies keep arriving before and after each spike.
	var final_count := others.size() + priorities.size()

	for i in range(priorities.size()):
		var ratio := float(i + 1) / float(priorities.size() + 1)
		var min_ratio := 0.22
		var max_ratio := 0.76
		ratio = lerpf(min_ratio, max_ratio, ratio)
		ratio += rng.randf_range(-0.035, 0.035)
		ratio = clampf(ratio, min_ratio, max_ratio)

		var slot := int(round(ratio * float(final_count - 1)))
		slot = clampi(slot, 2, maxi(wave_spawn_plan.size() - 2, 2))
		wave_spawn_plan.insert(slot, priorities[i])


func _prepare_wave_spawn_plan(wave_number: int) -> void:
	wave_spawn_plan.clear()

	var remaining_budget := _wave_threat_budget(wave_number)
	var available := _available_enemy_ids(wave_number)

	if available.is_empty():
		available = ["basic"]

	var boss_spec: Dictionary = {}
	if wave_number == BOSS_WAVE and enemy_definitions.has(BOSS_ID):
		var boss_definition: Dictionary = enemy_definitions[BOSS_ID]
		var boss_cost := maxi(int(boss_definition.get("threat_cost", 80)), 1)
		if boss_cost <= remaining_budget:
			boss_spec = boss_definition.duplicate(true)
			boss_spec["enemy_id"] = BOSS_ID
			boss_spec["elite"] = false
			boss_spec["elite_trait"] = ""
			remaining_budget -= boss_cost

	remaining_budget = _append_elites_to_wave_plan(
		wave_number,
		available,
		remaining_budget
	)

	while remaining_budget > 0:
		var candidates := available
		if _count_priority_specs() >= _priority_cap_for_wave(wave_number):
			candidates = _non_priority_candidates(available)

		if candidates.is_empty():
			candidates = ["basic"]

		var enemy_id := _weighted_enemy_choice(
			candidates,
			remaining_budget
		)
		if not enemy_definitions.has(enemy_id):
			break

		var definition: Dictionary = enemy_definitions[enemy_id]
		var cost := maxi(int(definition.get("threat_cost", 1)), 1)

		if cost > remaining_budget:
			enemy_id = "basic"
			definition = enemy_definitions.get("basic", {})
			cost = maxi(int(definition.get("threat_cost", 1)), 1)

		if cost > remaining_budget:
			break

		var spawn_spec := definition.duplicate(true)
		spawn_spec["enemy_id"] = enemy_id
		spawn_spec["elite"] = false
		spawn_spec["elite_trait"] = ""
		wave_spawn_plan.append(spawn_spec)
		remaining_budget -= cost

	_spread_priority_spawns()

	# The boss is intentionally appended after the distributed horde instead of
	# participating in the shuffle, so Wave 10 builds toward a final encounter.
	if not boss_spec.is_empty():
		wave_spawn_plan.append(boss_spec)

	_assign_wave_xp(wave_number)

	wave_spawned_count = 0
	wave_resolved_count = 0
	horde_positions.clear()
	horde_slot = 0
	horde_pulse_index = 0


func _assign_wave_xp(wave_number: int) -> void:
	# Cumulative rounding preserves the exact wave XP budget, including when
	# individual cheap enemies are worth zero XP. Contact losses still lose XP.
	var index := clampi(wave_number - 1, 0, WAVE_XP_BUDGETS.size() - 1)
	var xp_budget := int(WAVE_XP_BUDGETS[index])
	var threat_budget := _wave_threat_budget(wave_number)
	var cumulative_threat := 0
	var assigned_xp := 0
	for i in range(wave_spawn_plan.size()):
		var spec: Dictionary = wave_spawn_plan[i]
		cumulative_threat += int(spec.get("threat_cost", 1))
		var target_xp := int(round(float(cumulative_threat * xp_budget) / float(threat_budget)))
		spec["xp_value"] = target_xp - assigned_xp
		wave_spawn_plan[i] = spec
		assigned_xp = target_xp


func _has_pending_xp_particles() -> bool:
	for particle in particles:
		if String(particle.get("kind", "")) == "xp":
			return true
	return false


func _finish_wave() -> void:
	if wave_intermission or run_over or run_complete:
		return

	wave_intermission = true

	# Wave 1 is our onboarding beat: clearing it always unlocks the first
	# upgrade decision, even if a few enemies reached the player.
	if current_wave == 1 and level == 1:
		var first_level_top_up := maxi(xp_required - xp_in_level, 0)
		if first_level_top_up > 0:
			_grant_xp(first_level_top_up)

	if current_wave >= TOTAL_WAVES:
		_complete_run()
		return

	if pending_level_ups > 0:
		call_deferred("_open_level_up")
	else:
		_open_wave_continue()


func _open_wave_continue() -> void:
	level_up_open = false
	wave_continue_waiting = true
	wave_continue_typed = ""
	upgrade_overlay.visible = true
	upgrade_title.text = "WAVE %d CLEARED" % current_wave
	_refresh_wave_continue_indicator()

	for card in upgrade_card_nodes:
		card.visible = false


func _handle_wave_continue_typing(typed: String) -> void:
	const COMMAND := "ready"
	var expected_index := wave_continue_typed.length()

	if expected_index < COMMAND.length() and typed == COMMAND.substr(expected_index, 1):
		wave_continue_typed += typed
	else:
		wave_continue_typed = typed if typed == "r" else ""

	_refresh_wave_continue_indicator()

	if wave_continue_typed.length() >= COMMAND.length():
		wave_continue_waiting = false
		wave_continue_typed = ""
		_start_next_wave()


func _refresh_wave_continue_indicator() -> void:
	const COMMAND := "ready"
	var shown := wave_continue_typed.to_upper()
	var remaining := COMMAND.substr(wave_continue_typed.length()).to_upper()
	var command_markup := "[color=#65e6a6][b]%s[/b][/color][color=#67717f]%s[/color]" % [
		shown,
		remaining
	]

	upgrade_subtitle.text = "[center][color=#8b94a2]NEXT: WAVE %d  •  THREAT %d[/color]\n\n[font_size=30]%s[/font_size]\n[color=#68717d]TYPE TO START[/color][/center]" % [
		current_wave + 1,
		_wave_threat_budget(current_wave + 1),
		command_markup
	]


func _start_next_wave() -> void:
	if run_over or run_complete:
		return

	level_up_open = false
	wave_continue_waiting = false
	locked_target_uid = -1
	priority_mode_active = false
	priority_typed_prefix = ""
	upgrade_overlay.visible = false
	wave_intermission = false
	current_wave += 1
	wave_spawning = true
	spawn_timer = 0.30
	spawn_interval = _spawn_interval_for_wave(current_wave)
	_prepare_wave_spawn_plan(current_wave)
	_reset_typing_for_new_wave()
	_update_wave_ui()


func _reset_typing_for_new_wave() -> void:
	word_queue.clear()
	active_word_index = 0
	typed_index = 0
	typing_line_offset_y = 0.0
	caret_idle_time = 0.0
	caret_initialized = false
	caret_target_x = TYPING_LEFT_X
	caret_target_y = 4.0
	caret_visual_x = TYPING_LEFT_X
	caret_visual_y = 4.0
	typing_panel.position.y = 0.0

	for i in range(WORD_BUFFER):
		_append_random_word()

	_update_typing_ui()


func _complete_run() -> void:
	run_complete = true
	wave_intermission = true
	wave_spawning = false
	run_end_title.text = "RUN COMPLETE"
	death_overlay.visible = true
	_show_summary()


func _update_wave_ui() -> void:
	if not is_instance_valid(wave_label):
		return

	if run_complete:
		wave_label.text = "WAVE %d / %d   COMPLETE" % [
			TOTAL_WAVES,
			TOTAL_WAVES
		]
	elif wave_intermission:
		wave_label.text = "WAVE %d / %d   CLEARED" % [current_wave, TOTAL_WAVES]
	else:
		var total_enemies := wave_spawn_plan.size()
		var remaining := maxi(total_enemies - wave_resolved_count, 0)
		wave_label.text = "WAVE %d / %d   ENEMIES %d" % [
			current_wave,
			TOTAL_WAVES,
			remaining
		]


func _show_summary() -> void:
	var attempts := correct_keys + incorrect_keys
	var accuracy := 100.0 * correct_keys / maxi(1, attempts)
	var lines := PackedStringArray([
		"Wave %d/%d     Level %d     %d kills     %d words     Best streak %d" % [
			current_wave, TOTAL_WAVES, level, kills, words_completed, best_streak],
		"%d WPM     %.1f%% accuracy     %d correct     %d errors" % [
			_get_current_wpm(), accuracy, correct_keys, incorrect_keys], ""])
	if summary_page == 0:
		lines.append("DAMAGE SOURCES")
		var sources := damage_by_source.duplicate()
		sources.merge(kills_by_source)
		for id in sources:
			lines.append("%s     %.1f damage     %d kills" % [
				String(id).capitalize(), damage_by_source.get(id, 0), kills_by_source.get(id, 0)])
		if sources.is_empty():
			lines.append("No damage dealt")
	else:
		var first := (summary_page - 1) * 10
		for i in range(first, mini(first + 10, upgrade_history.size())):
			lines.append("%02d     %s" % [i + 1, upgrade_history[i]])
	lines.append("")
	lines.append("R   Restart" if upgrade_history.is_empty() else "Tab   Damage / Upgrade history      R   Restart")
	death_summary.add_theme_font_size_override("font_size", 17)
	death_summary.text = "\n".join(lines)


func _end_run() -> void:
	if run_over:
		return

	run_over = true
	hp = 0.0
	wave_spawning = false
	run_end_title.text = "RUN OVER"
	death_overlay.visible = true
	_show_summary()
	_update_stats()


# Particles / feedback --------------------------------------------------------

func _spawn_impact_particles(
	position: Vector2,
	color: Color,
	amount: int
) -> void:
	for i in range(roundi(amount * fx_intensity)):
		var angle := fx_rng.randf_range(0.0, TAU)
		particles.append({
			"position": position,
			"velocity": Vector2.RIGHT.rotated(angle) * fx_rng.randf_range(35.0, 105.0),
			"life": fx_rng.randf_range(0.12, 0.24),
			"max_life": 0.24,
			"color": color,
			"size": fx_rng.randf_range(1.5, 3.0),
			"kind": "impact"
		})


func _spawn_death_particles(position: Vector2) -> void:
	_spawn_impact_particles(
		position,
		Color(1.0, 0.30, 0.38),
		9
	)


func _random_xp_color() -> Color:
	var roll := fx_rng.randf()
	if roll < 0.34:
		return Color(0.44, 1.0, 0.70)
	if roll < 0.67:
		return Color(0.70, 1.0, 0.55)
	return Color(0.90, 1.0, 0.72)


func _spawn_xp_particles(position: Vector2, amount: int) -> void:
	var screen_width := get_viewport_rect().size.x
	var normalized_x := clampf(position.x / screen_width, 0.0, 1.0)
	var bar_left := xp_bar_background.global_position.x
	var bar_width := xp_bar_background.size.x
	var target_x := bar_left + normalized_x * bar_width
	var target_y := xp_bar_background.global_position.y + xp_bar_background.size.y + 2.0

	# Reference feel: messy, varied death burst first; then several tiny motes
	# peel away toward the XP bar at slightly different times and curves.
	var burst_count := fx_rng.randi_range(12, 20)
	for i in range(roundi(burst_count * fx_intensity)):
		var angle := fx_rng.randf_range(0.0, TAU)
		var speed := fx_rng.randf_range(35.0, 185.0)
		var life := fx_rng.randf_range(0.18, 0.56)
		particles.append({
			"position": position + Vector2(
				fx_rng.randf_range(-3.0, 3.0),
				fx_rng.randf_range(-3.0, 3.0)
			),
			"velocity": Vector2.RIGHT.rotated(angle) * speed,
			"life": life,
			"max_life": life,
			"color": _random_xp_color(),
			"size": fx_rng.randf_range(1.0, 4.2),
			"shape": "square" if fx_rng.randf() < 0.62 else "dot",
			"kind": "impact"
		})

	var tracer_count := fx_rng.randi_range(6, 10)
	for i in range(tracer_count):
		var launch_angle := fx_rng.randf_range(-2.9, 0.25)
		var life := fx_rng.randf_range(1.65, 2.15)
		particles.append({
			"position": position + Vector2(
				fx_rng.randf_range(-5.0, 5.0),
				fx_rng.randf_range(-5.0, 5.0)
			),
			"velocity": Vector2.RIGHT.rotated(launch_angle) * fx_rng.randf_range(55.0, 150.0),
			"target": Vector2(
				target_x + fx_rng.randf_range(-8.0, 8.0),
				target_y + fx_rng.randf_range(-2.5, 2.5)
			),
			"homing_delay": fx_rng.randf_range(0.07, 0.28),
			"homing_speed": fx_rng.randf_range(430.0, 610.0),
			"homing_gain": fx_rng.randf_range(3.8, 6.0),
			"wander_phase": fx_rng.randf_range(0.0, TAU),
			"wander_speed": fx_rng.randf_range(7.0, 14.0),
			"wander_strength": fx_rng.randf_range(12.0, 42.0),
			"life": life,
			"max_life": life,
			"color": _random_xp_color(),
			"size": fx_rng.randf_range(1.2, 3.1),
			"shape": "square" if fx_rng.randf() < 0.72 else "dot",
			"kind": "xp",
			"amount": amount if i == 0 else 0
		})


func _update_particles(delta: float) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var particle := particles[i]
		particle["life"] = float(particle["life"]) - delta

		if particle["kind"] == "xp":
			var delay := float(
				particle.get("homing_delay", 0.0)
			) - delta
			particle["homing_delay"] = delay

			var phase := float(
				particle.get("wander_phase", 0.0)
			) + float(
				particle.get("wander_speed", 0.0)
			) * delta
			particle["wander_phase"] = phase

			if delay <= 0.0:
				var pos: Vector2 = particle["position"]
				var target: Vector2 = particle["target"]
				var to_target := target - pos
				var direction := to_target.normalized()
				var tangent := Vector2(-direction.y, direction.x)
				var wander := tangent * sin(phase) * float(
					particle.get("wander_strength", 0.0)
				)
				var desired := direction * float(
					particle.get("homing_speed", 520.0)
				) + wander
				var follow := 1.0 - exp(
					-float(particle.get("homing_gain", 4.8)) * delta
				)
				particle["velocity"] = Vector2(
					particle["velocity"]
				).lerp(desired, follow)

				if to_target.length() < 12.0:
					var amount := int(particle.get("amount", 0))
					if amount > 0:
						_grant_xp(amount)
						xp_hud_pulse = 0.18
						_trigger_xp_bar_impact(target.x)

					_spawn_xp_landing_particles(target, amount > 0)
					particles.remove_at(i)
					continue
		else:
			particle["velocity"] = Vector2(
				particle["velocity"]
			) * pow(0.08, delta)

		particle["position"] = Vector2(
			particle["position"]
		) + Vector2(
			particle["velocity"]
		) * delta

		if float(particle["life"]) <= 0.0:
			if particle["kind"] == "xp":
				var amount := int(particle.get("amount", 0))
				if amount > 0:
					_grant_xp(amount)
					xp_hud_pulse = 0.18
					var target: Vector2 = particle["target"]
					_trigger_xp_bar_impact(target.x)
					_spawn_xp_landing_particles(target, true)
			particles.remove_at(i)
		else:
			particles[i] = particle


func _spawn_xp_landing_particles(position: Vector2, strong: bool) -> void:
	var count := fx_rng.randi_range(7, 11) if strong else fx_rng.randi_range(2, 4)

	for i in range(roundi(count * fx_intensity)):
		var angle := fx_rng.randf_range(0.15, PI - 0.15)
		var life := fx_rng.randf_range(0.16, 0.34)
		particles.append({
			"position": position + Vector2(
				fx_rng.randf_range(-2.0, 2.0),
				fx_rng.randf_range(-1.0, 2.0)
			),
			"velocity": Vector2.RIGHT.rotated(angle) * fx_rng.randf_range(35.0, 120.0),
			"life": life,
			"max_life": life,
			"color": _random_xp_color(),
			"size": fx_rng.randf_range(1.0, 3.2),
			"shape": "square" if fx_rng.randf() < 0.70 else "dot",
			"kind": "impact"
		})


func _trigger_xp_bar_impact(_global_x: float) -> void:
	xp_bar_jump_time = 0.22


func _spawn_damage_number(
	position: Vector2,
	amount: int,
	color: Color = Color(1.0, 0.91, 0.62)
) -> void:
	damage_numbers.append({
		"position": position + Vector2(0.0, -14.0),
		"text": str(amount),
		"life": 0.42,
		"max_life": 0.42,
		"color": color,
		"font_size": 13
	})


func _spawn_combat_text(
	position: Vector2,
	value: String,
	color: Color
) -> void:
	damage_numbers.append({
		"position": position,
		"text": value,
		"life": 0.62,
		"max_life": 0.62,
		"color": color,
		"font_size": 15
	})


func _update_damage_numbers(delta: float) -> void:
	for i in range(damage_numbers.size() - 1, -1, -1):
		var number := damage_numbers[i]
		number["life"] = float(
			number["life"]
		) - delta
		number["position"] = Vector2(
			number["position"]
		) + Vector2(0.0, -24.0) * delta

		if float(number["life"]) <= 0.0:
			damage_numbers.remove_at(i)
		else:
			damage_numbers[i] = number


func _trim_visual_feedback() -> void:
	while damage_numbers.size() > MAX_DAMAGE_NUMBERS:
		damage_numbers.pop_front()

	while reaction_waves.size() > MAX_REACTION_WAVES:
		reaction_waves.pop_front()

	if particles.size() <= MAX_VISUAL_PARTICLES:
		return

	# XP particles carry progression and are never discarded. Only transient
	# visual particles are trimmed when late-game chaos becomes excessive.
	var excess := particles.size() - MAX_VISUAL_PARTICLES
	var kept := 0
	for particle in particles:
		if excess > 0 and particle.get("kind", "") != "xp":
			excess -= 1
			continue
		particles[kept] = particle
		kept += 1
	particles.resize(kept)


# HUD / drawing ---------------------------------------------------------------

func _get_current_wpm() -> int:
	var minutes := maxf(
		elapsed / 60.0,
		0.0167
	)
	return int(
		round(
			(correct_keys / 5.0) / minutes
		)
	)


func _update_stats() -> void:
	var total_attempts := correct_keys + incorrect_keys
	var accuracy := 100.0

	if total_attempts > 0:
		accuracy = (
			float(correct_keys)
			/ float(total_attempts)
		) * 100.0

	stats_label.text = "HP %d/%d   KILLS %d   WPM %d   ACC %.1f%%   STREAK %d" % [
		int(hp),
		int(max_hp),
		kills,
		_get_current_wpm(),
		accuracy,
		streak
	]

	if OS.is_debug_build():
		_update_dev_hud()


func _update_canvas_shake() -> void:
	if shake_time > 0.0:
		position = Vector2(
			fx_rng.randf_range(
				-shake_strength,
				shake_strength
			),
			fx_rng.randf_range(
				-shake_strength,
				shake_strength
			)
		)
	else:
		position = Vector2.ZERO


func _draw() -> void:
	var center := get_viewport_rect().size * 0.5

	var player_size := PLAYER_RADIUS + (
		2.0 if player_recoil > 0.0 else 0.0
	)
	draw_circle(
		center,
		player_size,
		Color(0.40, 0.90, 0.72)
	)
	draw_circle(
		center,
		5.0,
		Color(0.93, 1.0, 0.97)
	)
	draw_arc(
		center,
		DANGER_RADIUS,
		0.0,
		TAU,
		64,
		Color(0.35, 0.39, 0.48, 0.35),
		1.0
	)

	var world_font := ThemeDB.fallback_font

	if _has_visible_priority_mechanic("jam"):
		draw_arc(
			center,
			PLAYER_RADIUS + 9.0,
			0.0,
			TAU,
			32,
			Color(0.69, 0.49, 1.0, 0.80),
			2.0
		)
		draw_string(
			world_font,
			center + Vector2(-28.0, -28.0),
			"JAMMED",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			Color(0.79, 0.66, 1.0, 0.90)
		)

	for enemy in enemies:
		var pos: Vector2 = enemy["position"]
		var enemy_color := _get_enemy_draw_color(enemy)

		if float(enemy["flash"]) > 0.0:
			enemy_color = enemy_color.lerp(
				Color.WHITE,
				0.72
			)

		var enemy_radius := float(enemy.get("radius", ENEMY_RADIUS))
		draw_circle(
			pos,
			enemy_radius,
			enemy_color
		)

		if bool(enemy.get("boss", false)):
			draw_arc(
				pos,
				enemy_radius + 13.0,
				0.0,
				TAU,
				48,
				Color(1.0, 0.78, 0.32, 0.96),
				3.0
			)

			var boss_bar_width := 88.0
			var boss_bar_height := 5.0
			var boss_ratio := clampf(
				float(enemy["hp"]) / maxf(float(enemy["max_hp"]), 1.0),
				0.0,
				1.0
			)
			var boss_bar_pos := pos + Vector2(
				-boss_bar_width * 0.5,
				-enemy_radius - 30.0
			)
			draw_rect(
				Rect2(
					boss_bar_pos,
					Vector2(boss_bar_width, boss_bar_height)
				),
				Color(0.07, 0.08, 0.10, 0.96)
			)
			draw_rect(
				Rect2(
					boss_bar_pos,
					Vector2(
						boss_bar_width * boss_ratio,
						boss_bar_height
					)
				),
				Color(1.0, 0.72, 0.30, 0.98)
			)
			draw_string(
				world_font,
				pos + Vector2(-34.0, -enemy_radius - 36.0),
				"OVERSEER",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				12,
				Color(1.0, 0.84, 0.52, 0.95)
			)

		if bool(enemy.get("elite", false)):
			draw_arc(
				pos,
				enemy_radius + 9.0,
				0.0,
				TAU,
				32,
				Color(1.0, 0.82, 0.34, 0.95),
				2.0
			)

			var elite_bar_width := 30.0
			var elite_bar_height := 3.0
			var elite_ratio := clampf(
				float(enemy["hp"]) / maxf(float(enemy["max_hp"]), 1.0),
				0.0,
				1.0
			)
			var elite_bar_pos := pos + Vector2(
				-elite_bar_width * 0.5,
				-enemy_radius - 21.0
			)
			draw_rect(
				Rect2(
					elite_bar_pos,
					Vector2(elite_bar_width, elite_bar_height)
				),
				Color(0.08, 0.09, 0.11, 0.92)
			)
			draw_rect(
				Rect2(
					elite_bar_pos,
					Vector2(
						elite_bar_width * elite_ratio,
						elite_bar_height
					)
				),
				Color(1.0, 0.82, 0.34, 0.96)
			)
			draw_string(
				world_font,
				pos + Vector2(-18.0, -enemy_radius - 25.0),
				"ELITE",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				10,
				Color(1.0, 0.86, 0.45, 0.92)
			)

		if int(enemy.get("uid", -1)) == locked_target_uid:
			draw_arc(
				pos,
				enemy_radius + 4.0,
				0.0,
				TAU,
				24,
				Color(0.56, 0.94, 0.76, 0.62),
				1.0
			)

		if (
			not bool(enemy.get("priority", false))
			and _has_visible_priority_mechanic("shield")
		):
			draw_arc(
				pos,
				enemy_radius + 7.0,
				0.0,
				TAU,
				24,
				Color(0.40, 0.86, 0.94, 0.72),
				1.5
			)

		var statuses: Dictionary = enemy.get(
			"statuses",
			{}
		)
		if statuses.has("freeze"):
			draw_arc(
				pos,
				enemy_radius + 3.0,
				0.0,
				TAU,
				24,
				Color(0.40, 0.81, 1.0, 0.95),
				2.0
			)
		if statuses.has("shock"):
			draw_arc(
				pos,
				enemy_radius + 6.0,
				0.0,
				TAU,
				24,
				Color(1.0, 0.85, 0.30, 0.95),
				2.0
			)

		if bool(enemy.get("priority", false)):
			var command_lower := String(
				enemy.get("priority_word", "")
			).to_lower()
			var command := command_lower.to_upper()
			var matches_prefix := (
				priority_mode_active
				and (
					priority_typed_prefix.is_empty()
					or command_lower.begins_with(priority_typed_prefix)
				)
			)

			var ring_color := Color(0.72, 0.52, 1.0, 0.95)
			if bool(enemy.get("priority_casting", false)):
				ring_color = Color(0.78, 0.72, 1.0, 0.72)
			elif bool(enemy.get("priority_active", false)):
				ring_color = Color(0.62, 0.88, 1.0, 0.98)

			if priority_mode_active:
				ring_color = (
					Color(0.55, 0.95, 1.0, 1.0)
					if matches_prefix
					else Color(0.45, 0.38, 0.55, 0.38)
				)

			draw_arc(
				pos,
				enemy_radius + 10.0,
				0.0,
				TAU,
				32,
				ring_color,
				2.0
			)

			var word_pos := pos + Vector2(
				-enemy_radius - 16.0,
				-enemy_radius - 18.0
			)

			if matches_prefix and not priority_typed_prefix.is_empty():
				var done := command.substr(
					0,
					priority_typed_prefix.length()
				)
				var remaining := command.substr(
					priority_typed_prefix.length()
				)
				draw_string(
					world_font,
					word_pos,
					done,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					14,
					Color(0.42, 0.95, 0.72)
				)
				var done_width := world_font.get_string_size(
					done,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					14
				).x
				draw_string(
					world_font,
					word_pos + Vector2(done_width, 0.0),
					remaining,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					14,
					Color(0.94, 0.97, 1.0)
				)
			else:
				var word_color := (
					Color(0.78, 0.72, 1.0)
					if not priority_mode_active or matches_prefix
					else Color(0.48, 0.45, 0.54, 0.42)
				)
				draw_string(
					world_font,
					word_pos,
					command,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					14,
					word_color
				)

	for arc in lightning_arcs:
		var arc_color: Color = arc["color"]
		arc_color.a = clampf(float(arc["life"]) / 0.16, 0.0, 1.0)
		var start: Vector2 = arc["start"]
		var finish: Vector2 = arc["finish"]
		var tangent := (finish - start).orthogonal().normalized()
		var bolt := PackedVector2Array([start, start.lerp(finish, 0.33) + tangent * 7,
			start.lerp(finish, 0.66) - tangent * 6, finish])
		draw_polyline(bolt, Color(arc_color, arc_color.a * fx_intensity * 0.4), 6)
		draw_polyline(bolt, arc_color.lightened(0.55), 1.6)

	for bullet in bullets:
		var pos: Vector2 = bullet["position"]
		var direction := Vector2(
			bullet["velocity"]
		).normalized()
		var bullet_color: Color = bullet.get(
			"color",
			Color(1.0, 0.90, 0.50)
		)

		draw_line(
			pos - direction * 7.0,
			pos,
			bullet_color,
			3.0
		)
		draw_circle(
			pos,
			BULLET_RADIUS,
			bullet_color.lightened(0.18)
		)

	for wave in reaction_waves:
		var max_life_value := float(
			wave["max_life"]
		)
		var life_ratio := clampf(
			float(wave["life"])
			/ max_life_value,
			0.0,
			1.0
		)
		var progress := 1.0 - life_ratio
		var wave_color: Color = wave["color"]
		wave_color.a = life_ratio * fx_intensity

		var current_radius := lerpf(
			8.0,
			float(wave["radius"]),
			progress
		)
		var origin: Vector2 = wave.center
		match wave.get("style", ""):
			"shatter":
				for shard in 12:
					var ray := Vector2.RIGHT.rotated(TAU * shard / 12)
					draw_line(origin + ray * current_radius * 0.7, origin + ray * current_radius, wave_color, 2)
			"overload":
				draw_arc(origin, current_radius * 0.72, progress * TAU, progress * TAU + 5, 24, wave_color, 4)
			"impact_blast":
				draw_circle(origin, current_radius, Color(wave_color, wave_color.a * 0.16))
		draw_arc(
			Vector2(wave["center"]),
			current_radius,
			0.0,
			TAU,
			48,
			wave_color,
			3.0
		)

	for particle in particles:
		var life_ratio := clampf(
			float(particle["life"])
			/ float(particle["max_life"]),
			0.0,
			1.0
		)
		var color: Color = particle["color"]

		# XP remains bright for most of its trip so the eye can track it from
		# the kill location all the way to the top progression bar.
		if particle["kind"] == "xp":
			color.a = maxf(0.72, life_ratio)
		else:
			color.a = life_ratio

		var particle_pos := Vector2(particle["position"])
		var particle_size := float(particle["size"])
		if String(particle.get("shape", "dot")) == "square":
			draw_rect(
				Rect2(
					particle_pos - Vector2.ONE * particle_size * 0.5,
					Vector2.ONE * particle_size
				),
				color
			)
		else:
			draw_circle(
				particle_pos,
				particle_size,
				color
			)

	var default_font := ThemeDB.fallback_font

	for number in damage_numbers:
		var max_life_value := float(
			number.get("max_life", 0.42)
		)
		var color: Color = number.get(
			"color",
			Color(1.0, 0.91, 0.62)
		)
		color.a = clampf(
			float(number["life"])
			/ max_life_value,
			0.0,
			1.0
		)

		draw_string(
			default_font,
			Vector2(number["position"]),
			String(number["text"]),
			HORIZONTAL_ALIGNMENT_CENTER,
			-1,
			int(number.get("font_size", 13)),
			color
		)


func _get_enemy_draw_color(enemy: Dictionary) -> Color:
	var statuses: Dictionary = enemy.get(
		"statuses",
		{}
	)

	if statuses.has("shock"):
		return Color(1.0, 0.85, 0.30)
	if statuses.has("freeze"):
		return Color(0.40, 0.81, 1.0)
	if statuses.has("burn"):
		return Color(1.0, 0.45, 0.28)

	var base_color: Color = enemy.get(
		"base_color",
		Color(0.95, 0.33, 0.38)
	)
	return base_color
