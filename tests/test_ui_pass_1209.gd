extends SceneTree

## Designer's UI pass, 2026-12-09:
##  - the draw pile's tempo number follows every tempo step, and a yellow
##    number bottom-left of the deck counts the cards in it;
##  - counting cards say what they have counted: "(N)" on Exacerbate Wounds,
##    whose 3 per card now follows the player's stats;
##  - the card shown up close (right-click) and the pile / inventory popups
##    carry the keywords, Slots Into included, with no box round the card;
##  - a slotted card's badge shows the inventory's own icon for the item, a
##    mythic its own picture;
##  - the enemy list shows no moves; the side window does;
##  - right-clicking an enemy on the map opens its side window;
##  - the damage number shows for every card that hits the enemy (single
##    target, area, effect damage, the basic attack), and matches the hit;
##    a killing hit adds the skull and a slow red blink, a crit (pre-rolled)
##    the d20 and a slow yellow blink.
## Run: godot --headless --path . --script tests/test_ui_pass_1209.gd

var failures := 0
var main = null
var stats
var dm
var tm
var bm

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		print("  FAIL: %s" % msg)

func _settle(frames: int = 6) -> void:
	for _i in range(frames):
		await process_frame

func _initialize() -> void:
	_run()

func _run() -> void:
	TempoManager.preferred_swing_hold = 0
	main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_interior_id", "dojo")
	get_root().add_child(main)
	await _settle(8)
	var guard := 0
	while main.olorin and main.olorin.is_busy() and guard < 10:
		main.olorin._close()
		guard += 1
		await process_frame
	if main.player == null or main.enemy_spawner.get_living_enemies().is_empty():
		_check(false, "the dojo is up with a target")
		_finish()
		return
	stats = main.player.get_stats()
	dm = main.deck_manager
	tm = main.tempo_manager
	bm = main.player.get_buff_manager()
	_draw_pile()
	_live_counts()
	await _closeup_and_popups()
	_slot_badge()
	_tracker_and_inspect()
	await _preview_coverage()
	await _preview_matches_hits()
	await _lethal_and_crit()
	_crit_preroll()
	_finish()

# ------------------------------------------------------------------ helpers

func _drain() -> void:
	var g := 0
	while tm._pending_ticks > 0 and g < 300:
		tm._process_one_tick()
		g += 1

func _fresh() -> void:
	_drain()
	main._pending_resolve_queue.clear()
	main.draw_timer.tempo_until_draw = 1e9
	main.glut_tempo_remaining = 0
	main.selected_card_index = -1
	main._set_basic_attack_pending(false)
	dm.hand.clear()
	dm.discard_pile.clear()
	dm.draw_pile.clear()
	bm.buffs.clear()
	main.player.get_debuff_manager().clear_all_debuffs()
	stats.max_mana = 3000
	stats.current_mana = 1000
	stats.max_health = 500
	stats.current_health = 500
	stats.current_armor = 0
	stats.equipment_crit_bonus = -5.0   # cancels the innate 5%: no stray crits
	bm._next_crit_roll = -1.0
	dm.true_discards_this_cycle = 0

## A fresh 1000-HP dummy beside the player, everything else cleared away.
func _foe(off: Vector2i = Vector2i(1, 0)) -> Enemy:
	var old: Array = main.enemy_spawner.enemies.duplicate()
	var pc: Vector2i = main.grid_manager.world_to_grid(main.player.position)
	var e: Enemy = main.enemy_spawner.spawn_enemy(Enemy.EnemyType.DUMMY, main._ground_pos(pc + off))
	for o in old:
		main.enemy_spawner.despawn_enemy(o)
	e.chosen_action = {}
	e.max_health = 1000
	e.current_health = 1000
	e.current_armor = 0
	return e

## Arm `card` (in hand) and point the hover at `e` the way the enemy list does.
func _aim(card: Card, e: Enemy) -> void:
	if not (card in dm.hand):
		dm.hand.append(card)
	main.selected_card_index = dm.hand.find(card)
	main._sidebar_hover_active = true
	main._prev_battlefield_hover = e

func _play(card: Card, e: Enemy) -> int:
	var hp0 := e.current_health
	main.selected_card_index = dm.hand.find(card)
	main._card_play_confirmed = true
	main.play_selected_card(e)
	_drain()
	return hp0 - e.current_health

# ------------------------------------------------------------------ tests

func _draw_pile() -> void:
	print("--- draw pile ---")
	_fresh()
	for id in ["slash", "slash", "block"]:
		dm.draw_pile.append(Card.create_by_id(id))
	main._update_draw_label()
	var lbl: Label = main._draw_count_label
	_check(lbl != null and lbl.get_parent() == main._draw_pile_btn, "the deck button carries a card count")
	if lbl == null:
		return
	_check(lbl.text == "3", "it reads the cards in the draw pile (%s)" % lbl.text)
	var col: Color = lbl.get_theme_color("font_color")
	_check(col.r > 0.9 and col.g > 0.7 and col.b < 0.4, "in yellow")
	_check(lbl.position.x < 20 and lbl.position.y > 20, "bottom-left of the deck")
	dm.draw_pile.pop_back()
	main.draw_timer.tempo_until_draw = 12
	main._on_tempo_advanced(tm.global_tempo, 1)
	_check(lbl.text == "2", "a tempo step brings the count up to date (%s)" % lbl.text)
	_check(main.draw_label.text == str(int(main.draw_timer.get_tempo_until_draw())),
		"and the green tempo number with it (%s)" % main.draw_label.text)

func _live_counts() -> void:
	print("--- counting cards ---")
	_fresh()
	var ew := Card.create_by_id("exacerbate_wounds")
	dm.hand.append(ew)
	dm.true_discards_this_cycle = 2
	var text: String = ew.get_display_description(main.get_card_vacuum_values(ew))
	_check("(2)" in text, "Exacerbate Wounds says how many it counted: %s" % text)
	var per: int = Card.exacerbate_per_card(stats)
	_check(per == stats.get_effective_physical_damage(3), "its 3 per card follows the stats (%d)" % per)
	_check(per > 3, "Brad's strength lifts it above the printed 3 (%d)" % per)

func _closeup_and_popups() -> void:
	print("--- close-up and popups ---")
	_fresh()
	var kw: Control = KeywordWindow.for_card(Card.create_by_id("slash"))
	_check(kw.find_child("SlotsInto", true, false) != null, "the keyword list names the item slots")
	kw.free()
	var pp = main._pile_popup
	dm.discard_pile.append(Card.create_by_id("slash"))
	pp.toggle("discard")
	await _settle(2)
	pp._on_entry_hovered(dm.discard_pile[0], Button.new())
	await _settle(2)
	var win: PanelContainer = pp._card_preview.find_child("CardWindow", true, false)
	_check(win != null and win.get_theme_stylebox("panel") is StyleBoxEmpty, "the pile popup has no box round the card")
	var pkw: Node = pp._card_preview.find_child("SlotsInto", true, false)
	_check(pkw != null, "and its keywords name the item slots")
	pp.close()
	# The right-click close-up carries the keywords beside the card.
	var c := Card.create_by_id("slash")
	dm.hand.append(c)
	main._on_hand_updated()
	await _settle(3)
	main._closeup_pick = c
	main._update_card_closeup()
	await _settle(2)
	var ck: Node = main.find_child("CloseupKeywords", true, false)
	_check(ck != null and ck.find_child("SlotsInto", true, false) != null, "the right-click close-up shows the keywords, Slots Into too")
	main._closeup_pick = null
	main._update_card_closeup()

func _slot_badge() -> void:
	print("--- slotted-card badge ---")
	var ring := ItemData.create("gold_band")
	var tex: Texture2D = CardUI.slot_badge_texture(ring)
	_check(tex != null and tex == ItemSilhouette.icon_for(ring.item_type), "a ring shows the inventory's ring icon")
	var myth := ItemData.create("draupnir")
	if myth and myth.has_appearance_art():
		_check(CardUI.slot_badge_texture(myth) == myth.get_appearance_texture(), "a mythic shows its own picture")
	else:
		_check(false, "Draupnir has its own art")

func _tracker_and_inspect() -> void:
	print("--- enemy list and side window ---")
	_fresh()
	var e := _foe()
	main._refresh_unit_tracker()
	var col: VBoxContainer = main.unit_tracker._create_info_column(e, 11)
	var texts: Array = []
	for c in col.get_children():
		if c is Label:
			texts.append(c.text)
	col.free()
	var shown: Dictionary = e.get_display_action()
	var move_text: String = "Idle" if shown.is_empty() else str(shown.get("label", "?"))
	var has_move := false
	for t in texts:
		if move_text in t or "Idle" in t:
			has_move = true
	_check(not has_move, "the enemy list shows no move line (%s)" % str(texts))
	# Right-click on the enemy's portrait in the list opens the side window.
	var got := [null]
	var cb := func(en): got[0] = en
	main.unit_tracker.enemy_clicked.connect(cb)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	main.unit_tracker._on_portrait_gui_input(ev, e)
	main.unit_tracker.enemy_clicked.disconnect(cb)
	_check(got[0] == e, "a right-click on its portrait opens it too")
	main.enemy_inspect_ui.hide_panel()
	# Right-click on the map, with the enemy under the cursor.
	e.position = main.grid_manager.snap_to_grid(main.get_mouse_world_position())
	_check(main.enemy_under_mouse() == e, "the enemy stands under the cursor")
	_check(main._inspect_enemy_under_mouse(), "a right-click on it is taken as a look, not a move")
	_check(main.enemy_inspect_ui.visible and main.enemy_inspect_ui._enemy == e, "its side window is open")
	main.enemy_inspect_ui.hide_panel()

func _preview_coverage() -> void:
	print("--- the number shows for every card that hits ---")
	_fresh()
	var e := _foe()
	stats.current_armor = 9
	dm.true_discards_this_cycle = 2
	for id in ["slash", "exacerbate_wounds", "blade_barrage", "huck", "parry", "fireball",
			"rain_of_arrows", "crash_from_the_sea", "exposed_artery", "lead_arrow", "chain_lightning"]:
		var c := Card.create_by_id(id)
		dm.hand.clear()
		dm.hand.append(c)
		dm.hand.append(Card.create_by_id("slash"))
		e.current_health = 600 if id == "exposed_artery" else 1000
		var p: Dictionary = main.preview_card_on_enemy(c, e)
		_check(int(p.get("health", 0)) > 0, "%s previews %d" % [id, int(p.get("health", 0))])
	# On the field: the hand card aimed at the enemy puts the number up.
	dm.hand.clear()
	var ew := Card.create_by_id("exacerbate_wounds")
	_aim(ew, e)
	main._update_damage_preview()
	_check(e.get_damage_preview_state()["visible"], "a 0-base card (Exacerbate Wounds) shows its number over the enemy")
	# The basic attack previews too.
	main.selected_card_index = -1
	main._set_basic_attack_pending(true)
	main._update_damage_preview()
	_check(e.get_damage_preview_state()["visible"], "the basic attack shows its number")
	main._set_basic_attack_pending(false)
	main._update_damage_preview()
	_check(not e.get_damage_preview_state()["visible"], "and it goes when nothing is armed")
	main._sidebar_hover_active = false

func _preview_matches_hits() -> void:
	print("--- the number is the hit ---")
	for id in ["slash", "exacerbate_wounds", "crash_from_the_sea", "lead_arrow", "bouncing_shield",
			"chain_lightning", "blade_barrage", "huck", "bastion_battle", "worms_armageddon"]:
		_fresh()
		var e := _foe()
		stats.current_armor = 12
		dm.true_discards_this_cycle = 2
		var c := Card.create_by_id(id)
		dm.hand.append(c)
		dm.hand.append(Card.create_by_id("slash"))
		var p: Dictionary = main.preview_card_on_enemy(c, e)
		var dealt := _play(c, e)
		await process_frame
		_check(int(p.get("health", 0)) == dealt, "%s: preview %d, hit %d" % [id, int(p.get("health", 0)), dealt])

func _lethal_and_crit() -> void:
	print("--- skull and d20 ---")
	_fresh()
	var e := _foe()
	var slash := Card.create_by_id("slash")
	_aim(slash, e)
	var dmg: int = main.calculate_damage_preview(slash, e)
	e.current_health = dmg
	main._update_damage_preview()
	var st: Dictionary = e.get_damage_preview_state()
	_check(st["visible"] and st["lethal"] and not st["crit"], "a killing hit is marked lethal")
	_check(e.get_damage_preview_icons() == [Enemy.PREVIEW_SKULL], "with the skull beside the number")
	_check(e._enemy_figure.get_warn_blink() == SpriteEnemyFigure.WARN_LETHAL, "and the enemy blinks red")
	e.current_health = dmg + 1
	main._update_damage_preview()
	_check(not e.get_damage_preview_state()["lethal"], "one more health and it is not")
	_check(e._enemy_figure.get_warn_blink().a == 0.0, "no blink then")
	e.current_health = 1000
	stats.equipment_crit_bonus = 500.0
	bm._next_crit_roll = -1.0
	main._update_damage_preview()
	st = e.get_damage_preview_state()
	_check(st["crit"] and int(st["text"]) > dmg, "a coming crit shows the crit number (%s > %d)" % [st["text"], dmg])
	_check(e.get_damage_preview_icons() == [Enemy.PREVIEW_D20], "with the d20 beside it")
	_check(e._enemy_figure.get_warn_blink() == SpriteEnemyFigure.WARN_CRIT, "and the enemy blinks yellow")
	e.current_health = 5
	main._update_damage_preview()
	_check(e.get_damage_preview_icons() == [Enemy.PREVIEW_SKULL, Enemy.PREVIEW_D20], "both: skull then d20")
	_check(e._enemy_figure.get_warn_blink() == SpriteEnemyFigure.WARN_LETHAL, "red wins the blink")
	main.selected_card_index = -1
	main._update_damage_preview()
	_check(e._enemy_figure.get_warn_blink().a == 0.0 and e.get_damage_preview_icons().is_empty(),
		"put the card down and it all clears")
	main._sidebar_hover_active = false

func _crit_preroll() -> void:
	print("--- the d20 never lies ---")
	_fresh()
	stats.equipment_crit_bonus = 45.0   # 50% with the innate 5
	var agree := 0
	var crits := 0
	for i in 40:
		var said: bool = bm.will_crit()
		var did: bool = bm.roll_crit()
		if said == did:
			agree += 1
		if did:
			crits += 1
	_check(agree == 40, "the preview's crit call matched the roll 40 / 40 (%d)" % agree)
	_check(crits > 5 and crits < 35, "and the rolls still vary (%d crits)" % crits)

func _finish() -> void:
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
