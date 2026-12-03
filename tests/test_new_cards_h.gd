extends SceneTree

## The Frost cards (docs/new_cards/H.md; designer, 2026-12-02): Frozen
## Joints, Frost Armor, Frostbitten, Shatter, Sculpture. Every card is
## played through the REAL play path in a booted main.tscn (the dojo).
## Run: godot --headless --path . --script tests/test_new_cards_h.gd

var failures := 0
var main = null
var stats: PlayerStats
var dm: DeckManager
var tm: TempoManager
var gm
var bm: BuffManager
var dbm: DebuffManager
var _t0 := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _initialize() -> void:
	_run()

func _settle(frames: int = 6) -> void:
	for _i in range(frames):
		await process_frame

func _run() -> void:
	print("=== New cards: batch H (the Frost cards) ===")
	TempoManager.preferred_swing_hold = 0
	await _boot()
	if main == null:
		print("=== %d failure(s) ===" % failures)
		quit(1)
		return
	_test_taxonomy()
	_test_frozen_joints()
	_test_frost_armor()
	_test_frostbitten()
	_test_shatter()
	_test_sculpture()
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)

# ---------------------------------------------------------------- harness

func _boot() -> void:
	main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_interior_id", "dojo")
	get_root().add_child(main)
	await _settle()
	var guard := 0
	while main.olorin and main.olorin.is_busy() and guard < 10:
		main.olorin._close()
		guard += 1
		await process_frame
	if main.player == null:
		_check(false, "the dojo is up")
		main = null
		return
	stats = main.player.get_stats()
	dm = main.deck_manager
	tm = main.tempo_manager
	gm = main.grid_manager
	bm = main.player.get_buff_manager()
	dbm = main.player.get_debuff_manager()
	tm.card_resolved.connect(_on_resolved)  # after main's own handler

func _pc() -> Vector2i:
	return gm.world_to_grid(main.player.position)

## Clear the field and stand fresh dummies at these offsets from the player.
func _field(offsets: Array) -> Array:
	var old: Array = main.enemy_spawner.enemies.duplicate()
	var out: Array = []
	for off in offsets:
		out.append(main.enemy_spawner.spawn_enemy(Enemy.EnemyType.DUMMY, main._ground_pos(_pc() + off)))
	for e in old:
		main.enemy_spawner.despawn_enemy(e)
	return out

func _lost(e) -> int:
	return e.max_health - e.current_health

## A clean slate: no queued ticks, empty piles (no draws), no statuses,
## plenty of health and mana, the DEX proc unarmed.
func _fresh() -> void:
	_drain()
	main._pending_resolve_queue.clear()
	main.glut_tempo_remaining = 0
	main.draw_timer.tempo_until_draw = 1e9  # no timed draws mid-check
	# Summons and arrows left by an earlier check would hit this one's dummies.
	for s in main._skeletons.duplicate():
		if is_instance_valid(s) and not s.is_dead:
			s.die()
	main._skeletons.clear()
	main._clear_summoned_worms()
	main._clear_spirit_bows()
	main.pending_sky_falls.clear()
	dm.hand.clear()
	dm.draw_pile.clear()
	dm.discard_pile.clear()
	dm.jail_pile.clear()
	for mc in dm.maintained_cards.duplicate():
		dm.maintained_cards.erase(mc)
	stats.maintained_mana = 0
	dm.next_attack_half_tempo = false
	dm.next_attack_mana_discount = 0
	bm.buffs.clear()
	bm.tighten_string_charges = 0
	bm.understanding_tempo = 0
	dbm.clear_all_debuffs()
	stats.max_health = 500
	stats.current_health = 500
	stats.current_temp_health = 0
	stats.current_armor = 0
	stats.max_mana = 2000
	stats.current_mana = 1000

func _drain() -> void:
	var guard := 0
	while tm._pending_ticks > 0 and guard < 200:
		tm._process_one_tick()
		guard += 1

func _queued(card: Card) -> bool:
	for e in main._pending_resolve_queue:
		if e["card"] == card:
			return true
	return false

var _probe: Callable = Callable()
var _snap: Dictionary = {}

## Runs right after main resolved the card, BEFORE that tick's tempo reaches
## the timers — so a "5 tempo" status reads 5, not 4.
func _on_resolved(_card: Card) -> void:
	if _probe.is_valid():
		_snap = _probe.call()
		_probe = Callable()

## Play `card` through main.play_selected_card and tick until it RESOLVES
## (the remaining wind-down ticks wait for _finish). `aim` is a grid offset
## from the player for point-aimed cards (the mouse is pointed there).
## `probe` (returns a Dictionary) is read the moment the card resolves.
func _play(card: Card, target, aim = null, probe: Callable = Callable()) -> Dictionary:
	if not (card in dm.hand):
		dm.hand.append(card)
	main.selected_card_index = dm.hand.find(card)
	main._card_play_confirmed = true
	if aim != null:
		var aim_w: Vector3 = main._ground_pos(_pc() + aim)
		main.mouse_override = main.get_world_camera().unproject_position(aim_w)
	var m0: float = stats.current_mana
	var h0: int = stats.current_health
	_t0 = tm.global_tempo
	_snap = {}
	_probe = probe
	main.play_selected_card(target)
	var spent := int(round(m0 - stats.current_mana))
	var hp_spent := h0 - stats.current_health
	var played: bool = not (card in dm.hand)
	if _probe.is_valid() and played and not _queued(card):
		_on_resolved(card)  # a 0-tempo card resolved inside the play
	var guard := 0
	while _queued(card) and tm._pending_ticks > 0 and guard < 50:
		tm._process_one_tick()
		guard += 1
	_probe = Callable()
	return {"played": played, "mana": spent, "health": hp_spent, "snap": _snap}

## Tick out the rest of the play; the tempo the whole play cost.
func _finish() -> int:
	_drain()
	main.mouse_override = Vector2(-1, -1)
	return tm.global_tempo - _t0

func _tempo(n: int) -> void:
	for _i in range(n):
		tm.add_tempo(1)

## A hit is the stat-scaled number, or its crit (5% innate crit stays on).
func _hit(dealt: int, expect: int, e = null) -> bool:
	return dealt == expect or dealt == Card.crit_multiply(expect, stats, e)

## What a heal of `amount` actually restores (the player's healing bonuses apply).
func _heal_of(amount: int) -> int:
	stats.current_health = 300
	stats.heal(amount)
	var got := stats.current_health - 300
	stats.current_health = 500
	return got

func _phys(base: int) -> int:
	return stats.get_effective_physical_damage(base)

func _spell(base: int) -> int:
	return stats.get_effective_spell_damage(base)


## _fresh, with crits off (the 5% innate roll would blur the sums) and the
## DEX counter full.
func _clean() -> void:
	_fresh()
	stats.equipment_crit_bonus = -1000.0
	stats.current_attack_counter = stats.get_attack_speed_threshold()

## A killable enemy that does nothing, `hp` from death.
func _mob(off: Vector2i, hp: int) -> Enemy:
	var e: Enemy = main.enemy_spawner.spawn_enemy(Enemy.EnemyType.MINION, main._ground_pos(_pc() + off))
	e.chosen_action = {}
	e.current_armor = 0
	e.current_health = hp
	return e

## The tempo into the play at which the card resolved, with whatever else
## the check wants read at that moment.
func _at(extra: Callable) -> Callable:
	return func():
		var d: Dictionary = extra.call()
		d["tick"] = tm.global_tempo - _t0
		return d

## The tempo into the play at which the card resolved, with whatever else
## the check wants read at that moment.
# ---------------------------------------------------------------- taxonomy

func _test_taxonomy() -> void:
	print("-- Shapes --")
	for cid in NewCardsH.CARD_IDS:
		var c := Card.create_by_id(cid)
		_check(c != null and Card.CARD_IDS.has(cid), "%s is in the catalogue" % cid)
		_check(not c.is_offensive() and c.school != Card.CardSchool.SPELL and c.element == "blue", "%s: not offensive, the Cold element" % cid)
		_check(SkillIconArt.CARD_PAINTINGS.has(cid) and ResourceLoader.exists(SkillIconArt.CARD_ART_DIR + cid + ".png"), "%s has its painting" % cid)
	_check(Card.create_by_id("frost_armor").card_type == Card.CardType.DEFENSE, "Frost Armor: a Defense card")
	_check(Card.create_by_id("frozen_joints").get_range_display() == "Ranged 7", "Frozen Joints: Ranged 7")
	_check(Card.create_by_id("frost_armor").get_range_display() == "Ranged 6", "Frost Armor: Ranged 6")
	_check(Card.create_by_id("frostbitten").get_effective_range() == 5 and Card.create_by_id("shatter").get_effective_range() == 5, "Frostbitten and Shatter: range 5")

# ---------------------------------------------------------------- Frozen Joints

func _test_frozen_joints() -> void:
	print("-- Frozen Joints --")
	_clean()
	var foes: Array = _field([Vector2i(7, 0)])
	_check(main._is_target_in_card_range(Card.create_by_id("frozen_joints"), foes[0]), "reaches 7")
	var r := _play(Card.create_by_id("frozen_joints"), foes[0], null, _at(func(): return {"w": foes[0].weaken_stacks, "c": foes[0].cold_stacks}))
	var t := _finish()
	_check(r["mana"] == 75 and t == 5, "75 mana and 5 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick")
	_check(r["snap"].get("w") == 5 and r["snap"].get("c") == 5, "5 Weaken and 5 Cold (%s / %s)" % [str(r["snap"].get("w")), str(r["snap"].get("c"))])

# ---------------------------------------------------------------- Frost Armor

func _test_frost_armor() -> void:
	print("-- Frost Armor --")
	_clean()
	_field([])
	var r := _play(Card.create_by_id("frost_armor"), main.player, null, _at(func(): return {"armor": stats.current_armor,
		"cold": dbm.get_debuff(Debuff.DebuffType.COLD).value if dbm.get_debuff(Debuff.DebuffType.COLD) else 0,
		"slow": dbm.has_debuff(Debuff.DebuffType.SLOWED)}))
	var t := _finish()
	_check(r["played"] and r["mana"] == 15 and t == 2, "15 mana and 2 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick")
	_check(int(r["snap"].get("armor", 0)) >= 15, "15 armor (%s)" % str(r["snap"].get("armor")))
	_check(r["snap"].get("cold") == 15, "15 Cold on you (%s)" % str(r["snap"].get("cold")))
	_check(r["snap"].get("slow") == true, "and Slowed")
	_tempo(6)
	_check(not dbm.has_debuff(Debuff.DebuffType.SLOWED), "the Slow is gone after 5 tempo")

# ---------------------------------------------------------------- Frostbitten

func _test_frostbitten() -> void:
	print("-- Frostbitten --")
	_clean()
	var foes: Array = _field([Vector2i(5, 0)])
	var r := _play(Card.create_by_id("frostbitten"), foes[0], null, _at(func(): return {"left": int(foes[0].get_meta(NewCardsH.BITTEN, 0))}))
	var t := _finish()
	_check(r["mana"] == 60 and t == 2, "60 mana and 2 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 2, "it lands on the second tick")
	_check(r["snap"].get("left") == 15, "15 tempo of Frostbitten (%s)" % str(r["snap"].get("left")))
	var found := false
	for fx in foes[0].get_active_effects():
		if fx.get("name") == "Frostbitten":
			found = true
	_check(found, "it shows on the enemy's status row")
	# Cold's bite: +30%.
	foes[0].current_health = foes[0].max_health
	foes[0].current_armor = 0
	foes[0].cold_stacks = 40
	foes[0]._cold_offense()
	_check(_lost(foes[0]) == floori(20 * 1.3), "40 Cold bites for 20, Frostbitten 26 (%d)" % _lost(foes[0]))
	_tempo(15)
	_check(not foes[0].has_meta(NewCardsH.BITTEN), "after 15 tempo it ends")
	foes[0].current_health = foes[0].max_health
	foes[0].cold_stacks = 40
	foes[0]._cold_offense()
	_check(_lost(foes[0]) == 20, "…and Cold bites for its plain 20 again (%d)" % _lost(foes[0]))

# ---------------------------------------------------------------- Shatter

func _test_shatter() -> void:
	print("-- Shatter --")
	_clean()
	var foes: Array = _field([Vector2i(4, 0), Vector2i(4, 3), Vector2i(4, -2), Vector2i(-4, 0)])
	foes[0].cold_stacks = 12
	foes[0].current_armor = 8
	var r := _play(Card.create_by_id("shatter"), foes[0], null, _at(func(): return {"c": foes[0].cold_stacks, "a": foes[0].current_armor,
		"v": foes[0].vulnerable_stacks, "spread": [foes[1].cold_stacks, foes[2].cold_stacks, foes[3].cold_stacks]}))
	var t := _finish()
	_check(r["mana"] == 100 and t == 5, "100 mana and 5 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 3, "it lands on the third tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("c") == 0, "the target's Cold is all removed")
	_check(r["snap"].get("a") == 0, "12 Cold strips 12 armor: all 8 gone (%s)" % str(r["snap"].get("a")))
	_check(r["snap"].get("v") == 4, "4 Vulnerable on the target (%s)" % str(r["snap"].get("v")))
	var spread: Array = r["snap"].get("spread", [0, 0, 0])
	_check(spread[0] + spread[1] == 12, "the 12 Cold go to the enemies within 4 squares (%s)" % str(spread))
	_check(spread[2] == 0, "an enemy 8 away gets none")
	# Armor strip: 1 per Cold.
	_clean()
	foes = _field([Vector2i(4, 0)])
	foes[0].cold_stacks = 3
	foes[0].current_armor = 10
	r = _play(Card.create_by_id("shatter"), foes[0], null, _at(func(): return {"a": foes[0].current_armor}))
	_finish()
	_check(r["snap"].get("a") == 7, "3 Cold strips 3 armor (%s)" % str(r["snap"].get("a")))

# ---------------------------------------------------------------- Sculpture

func _sculptures() -> Array:
	return NewCardsH._sculptures(main)

func _test_sculpture() -> void:
	print("-- Sculpture --")
	_clean()
	var foes: Array = _field([Vector2i(5, 0), Vector2i(9, 0)])
	foes[0].chosen_action = {}
	var r := _play(Card.create_by_id("sculpture"), main.player, Vector2i(2, 0), _at(func(): return {"n": _sculptures().size()}))
	var t := _finish()
	_check(r["played"] and r["mana"] == 140 and t == 7, "140 mana and 7 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1 and r["snap"].get("n") == 1, "the sculpture rises on the first tick")
	var s = _sculptures()[0] if not _sculptures().is_empty() else null
	_check(s != null and s.max_health == 45 and s.health == 45, "45 health")
	if s == null:
		return
	_check(gm.world_to_grid(s.position) == _pc() + Vector2i(2, 0), "on the aimed tile, 2 squares away")
	var at: Vector2i = gm.world_to_grid(s.position)
	# It never moves.
	_tempo(4)
	_check(gm.world_to_grid(s.position) == at, "it stays where it stands")
	# Snowballs: every 5 tempo, 5 + 30% INT, at the nearest enemy within 6.
	s.set_meta("nch_clock", 0)
	for e in foes:
		e.current_health = e.max_health
		e.current_armor = 0
	var want: int = 5 + floori(stats.intelligence * 0.3)
	_check(NewCardsH.snowball_damage(s) == want, "a snowball is 5 + 30%% INT (%d)" % want)
	_tempo(4)
	_check(_lost(foes[0]) == 0, "nothing before 5 tempo")
	_tempo(1)
	_check(_lost(foes[0]) > 0 and _lost(foes[1]) == 0, "at 5 tempo a snowball hits the enemy 3 away, not the one 7 away (%d)" % _lost(foes[0]))
	# The chill: an enemy acting within 2 squares gains 3 Cold.
	foes[0].cold_stacks = 0
	foes[1].cold_stacks = 0
	foes[0].position = main._ground_pos(at + Vector2i(2, 1))
	foes[0].action_fired.emit(foes[0], "move")
	foes[1].action_fired.emit(foes[1], "move")
	_check(foes[0].cold_stacks == 3, "an enemy acting within 2 squares gains 3 Cold (%d)" % foes[0].cold_stacks)
	_check(foes[1].cold_stacks == 0, "one acting further away gains none")
	# It can be destroyed.
	s.take_damage(100)
	await_frames()
	_check(_sculptures().is_empty(), "45 damage and it is gone")

func await_frames() -> void:
	pass
