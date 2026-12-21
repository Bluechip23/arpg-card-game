extends SceneTree

## Designer's list, 2026-12-11:
##  - Soul Mourning: dying holds back 10% of the current level's XP, 1 hand
##    size and 10% of max mana; Shift on the tile where you fell reclaims it
##    all. They stack, and they save.
##  - a refused card play says why in the log (Heavy Swing with a non-
##    offensive card in hand)
##  - the character panel's crit counts gear crit
##  - the Enemies / Allies / Log toggles carry no "_" / "+" marks, and the
##    log takes the mouse wheel
##  - a vanilla slot's On Self says only "On Self: vanilla slot"
## Run: godot --headless --path . --script tests/test_soul_mourning_1211.gd

var failures := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _settle(n := 8) -> void:
	for _i in range(n):
		await process_frame

func _initialize() -> void:
	print("=== Soul Mourning / log reasons / HUD trims ===")
	_test_stats()
	await _test_in_world()
	_test_source_text()
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)

func _fresh_stats() -> PlayerStats:
	var s := PlayerStats.new()
	s.initialize(CharacterData.create_brad())
	return s

func _test_stats() -> void:
	var s := _fresh_stats()
	# A level's bar is level x PlayerStats.xp_per_level_step() (10 x the
	# world's scale): the numbers below are in tenths of level 3's bar.
	var tenth: int = 3 * PlayerStats.xp_per_level_step() / 10
	s.current_level = 3
	s.current_xp = 20
	s.total_xp = 50
	var hand0 := s.hand_size
	var avail0 := s.get_available_max_mana()
	var e := s.add_soul_mourning(2, "", Vector2i(5, 7), "World 2")
	_check(int(e["xp"]) == tenth and s.current_xp == 20 - tenth, "a death holds back 10%% of the level's XP bar (lost %d, now %d)" % [int(e["xp"]), s.current_xp])
	_check(s.hand_size == hand0 - 1, "…1 hand size (%d -> %d)" % [hand0, s.hand_size])
	_check(s.get_available_max_mana() == avail0 - 5, "…and 10%% of 50 max mana (%d -> %d)" % [avail0, s.get_available_max_mana()])
	_check(s.current_mana <= s.get_available_max_mana(), "current mana sits under the lowered ceiling")
	s.gain_mana(1000)
	_check(int(s.current_mana) == s.get_available_max_mana(), "mana gains stop at the held-back ceiling")

	s.add_soul_mourning(2, "cave_1", Vector2i(1, 1), "World 2 — Cave")
	_check(s.get_soul_mourning_count() == 2 and s.hand_size == hand0 - 2, "a second death stacks (hand %d)" % s.hand_size)
	_check(s.get_soul_mourning_mana_lock() == 10, "…20% of mana held back")

	var snap := s.save_progression()
	var s2 := _fresh_stats()
	s2.restore_progression(snap.duplicate(true))
	_check(s2.get_soul_mourning_count() == 2 and s2.hand_size == hand0 - 2, "Soul Mournings survive a save")
	_check(s2.get_soul_mourning_xp() == 2 * tenth, "…with the XP they hold (%d)" % s2.get_soul_mourning_xp())
	_check(s2.soul_mournings_at(2, "cave_1", Vector2i(1, 1)).size() == 1, "…each at its own spot")

	var miss := s.reclaim_soul_mournings_at(2, "", Vector2i(5, 8))
	_check(int(miss["count"]) == 0 and s.get_soul_mourning_count() == 2, "a neighbouring tile reclaims nothing")
	var wrong_place := s.reclaim_soul_mournings_at(3, "", Vector2i(5, 7))
	_check(int(wrong_place["count"]) == 0, "the same tile in another world reclaims nothing")
	var got := s.reclaim_soul_mournings_at(2, "", Vector2i(5, 7))
	_check(int(got["count"]) == 1 and int(got["xp"]) == tenth and s.current_xp == 20 - tenth, "standing on it reclaims its XP (%d -> %d)" % [20 - 2 * tenth, s.current_xp])
	_check(s.hand_size == hand0 - 1 and s.get_soul_mourning_mana_lock() == 5, "…and that one's hand size and mana")
	s.reclaim_soul_mournings_at(2, "cave_1", Vector2i(1, 1))
	_check(s.current_xp == 20 and s.hand_size == hand0 and s.get_soul_mourning_mana_lock() == 0, "reclaiming both restores everything (xp %d)" % s.current_xp)

	# A fresh level: there is no XP in the bar to lose, and a death never
	# costs a level.
	var t := _fresh_stats()
	t.current_level = 4
	t.current_xp = 1
	t.add_soul_mourning(1, "", Vector2i.ZERO)
	_check(t.current_level == 4 and t.current_xp == 0, "only what is in the bar is lost (level %d, xp %d)" % [t.current_level, t.current_xp])
	# Reclaimed XP can carry the hero over a level.
	t.current_xp = t.get_xp_to_next_level() - 1
	t.reclaim_soul_mournings_at(1, "", Vector2i.ZERO)
	_check(t.current_level == 5, "reclaimed XP that fills the bar levels up")

	# The character panel's crit counts gear and quest crit.
	var c := _fresh_stats()
	c.equipment_crit_bonus = 10.0
	c.quest_crit_bonus = 3.0
	_check(c.get_standing_crit_chance() == PlayerStats.base_crit_chance + 13, "standing crit counts gear and quest crit (%d)" % c.get_standing_crit_chance())

func _test_in_world() -> void:
	var main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	get_root().add_child(main)
	await _settle()
	if main.olorin and main.olorin.is_busy():
		main.olorin._close()
	var dm = main.dungeon_manager
	_check(dm != null, "the world boots")
	if dm == null:
		return
	var stats: PlayerStats = main.player.get_stats()
	var logged: Array = []
	main.battle_logged.connect(func(m): logged.append(m))

	# HUD toggles: plain names.
	_check(main._battle_log_toggle_btn.text == "Log", "the log toggle reads \"Log\" (%s)" % main._battle_log_toggle_btn.text)
	main._on_battle_log_toggle()
	_check(main._battle_log_toggle_btn.text == "Log", "…collapsed too")
	main._on_battle_log_toggle()
	var ut = main.unit_tracker
	ut._update_toggle_text(3)
	_check(ut._toggle_btn.text == "Enemies (3)", "the enemies toggle reads \"Enemies (3)\" (%s)" % ut._toggle_btn.text)
	_check(main.battle_log_label.mouse_filter == Control.MOUSE_FILTER_STOP and main.battle_log_label.scroll_active,
		"the log takes the mouse, so the wheel scrolls it")
	for i in range(main.BATTLE_LOG_MAX_LINES + 20):
		main.add_battle_log("line %d" % i)
	_check(main.battle_log_label.get_paragraph_count() <= main.BATTLE_LOG_MAX_LINES + 1,
		"the log keeps its last %d lines (%d)" % [main.BATTLE_LOG_MAX_LINES, main.battle_log_label.get_paragraph_count()])

	# Heavy Swing refused: the log says why.
	var dkm = main.deck_manager
	var heavy := Card.create_by_id("heavy_swing")
	var guard := Card.create_by_id("harden")
	dkm.hand.clear()
	dkm.hand.append(heavy)
	dkm.hand.append(guard)
	stats.current_mana = stats.max_mana
	var res: Dictionary = dkm.play_card(0, null, main.player, true)
	_check(not res["played"] and str(res.get("reason", "")).contains("Heavy Swing"), "Heavy Swing refused with a reason: %s" % res.get("reason", ""))
	main.selected_card_index = 0
	logged.clear()
	main.play_selected_card(main.player)
	var said := logged.any(func(m): return str(m).contains("Heavy Swing") and str(m).contains("Offensive"))
	_check(said, "…and the log shows it (%s)" % [logged])
	dkm.hand.clear()

	# Death leaves a Soul Mourning where you fell.
	stats.current_level = 2
	stats.current_xp = 15
	var hand0 := stats.hand_size
	var start: Vector3 = dm.get_player_start_world()
	var fell_cell: Vector2i = main.grid_manager.world_to_grid(start) + Vector2i(3, 1)
	main.player.position = main._ground_pos(fell_cell)
	main.player.target_position = main.player.position
	stats.take_direct_damage(stats.current_health + 50)
	await _settle(2)
	_check(main._solo_fallen, "solo death is caught")
	_check(stats.get_soul_mourning_count() == 1, "a Soul Mourning is left")
	var held: int = 2 * PlayerStats.xp_per_level_step() / 10   # a tenth of level 2's bar
	_check(stats.current_xp == 15 - held and stats.hand_size == hand0 - 1, "…holding %d XP and 1 hand size (xp %d, hand %d)" % [held, stats.current_xp, stats.hand_size])
	_check(main._soul_mourning_markers.has(fell_cell), "a headstone marks the spot")
	_check(main.soul_mourning_icon != null and main.soul_mourning_icon.visible, "the HUD badge shows")
	main._respawn_at_level_start()
	_check(stats.get_soul_mourning_count() == 1, "rising does not clear it")
	_check(not main._try_reclaim_soul_mourning(), "Shift away from the spot reclaims nothing")

	main.player.position = main._ground_pos(fell_cell)
	logged.clear()
	_check(main._try_reclaim_soul_mourning(), "Shift on the spot reclaims it")
	_check(stats.get_soul_mourning_count() == 0 and stats.current_xp == 15 and stats.hand_size == hand0,
		"…everything back (xp %d, hand %d)" % [stats.current_xp, stats.hand_size])
	_check(not main._soul_mourning_markers.has(fell_cell), "…the headstone is gone")
	_check(not main.soul_mourning_icon.visible, "…and so is the badge")
	_check(logged.any(func(m): return str(m).contains("Soul reclaimed")), "the log says so")
	main.queue_free()
	await _settle(2)

func _test_source_text() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/core/main.gd")
	_check(not src.contains("holds the card only"), "the vanilla slot no longer explains itself")
	_check(src.contains("\": vanilla slot\""), "…its header reads \"On Self: vanilla slot\"")
