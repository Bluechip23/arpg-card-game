extends SceneTree

## The Shock cards (docs/new_cards/F.md; designer, 2026-12-01): Generator,
## Energizer, Blue Lightning, Wet Metal, Shocked Attraction. Every card is
## played through the REAL play path in a booted main.tscn (the dojo):
## DeckManager.play_card charges the mana, TempoManager ticks the card's
## tempo, _resolve_queued_card runs the executor and main's world effects.
## Each check asserts what the card's text says.
## Run: godot --headless --path . --script tests/test_new_cards_f.gd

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
	print("=== New cards: batch F (the Shock cards) ===")
	TempoManager.preferred_swing_hold = 0  # resolve on the tick, no swing wait
	await _boot()
	if main == null:
		print("=== %d failure(s) ===" % failures)
		quit(1)
		return
	_test_taxonomy()
	_test_generator()
	_test_energizer()
	_test_blue_lightning()
	_test_wet_metal()
	_test_shocked_attraction()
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

# ---------------------------------------------------------------- taxonomy

func _test_taxonomy() -> void:
	print("-- Shapes --")
	for cid in ["generator", "energizer", "blue_lightning", "wet_metal"]:
		var c := Card.create_by_id(cid)
		_check(c.school == Card.CardSchool.SPELL and c.is_offensive() and not c.is_attack() and not c.is_mixed_offensive(),
			"%s: an offensive spell, not an attack" % cid)
		_check(CardUI.frame_for(c) == CardUI.FRAMES["spell"], "%s wears the Spell frame" % cid)
		_check(c.damage_type == DamageTypes.Type.LIGHTNING and c.element == "yellow", "%s: lightning, the Shock element" % cid)
		_check(SkillIconArt.CARD_PAINTINGS.has(cid) and ResourceLoader.exists(SkillIconArt.CARD_ART_DIR + cid + ".png"), "%s has its painting" % cid)
	var g := Card.create_by_id("generator")
	_check(g.get_effective_range() == 3 and g.get_range_display() == "Ranged 3", "Generator: Ranged 3")
	_check(Card.create_by_id("blue_lightning").get_effective_range() == 5, "Blue Lightning: range 5")
	var sa := Card.create_by_id("shocked_attraction")
	_check(sa.card_type == Card.CardType.UTILITY and not sa.is_offensive() and sa.school != Card.CardSchool.SPELL, "Shocked Attraction: a utility")
	_check(sa.get_effective_range() == 3 and sa.get_range_display() == "Ranged 3", "Shocked Attraction: Ranged 3")
	_check(SkillIconArt.CARD_PAINTINGS.has("shocked_attraction"), "Shocked Attraction has its painting")
	for cid in NewCardsF.CARD_IDS:
		_check(Card.CARD_IDS.has(cid) and Card.create_by_id(cid) != null, "%s is in the catalogue" % cid)

# ---------------------------------------------------------------- Generator

func _test_generator() -> void:
	print("-- Generator --")
	_clean()
	var foes: Array = _field([Vector2i(3, 0)])
	var r := _play(Card.create_by_id("generator"), foes[0], null, _at(func(): return {"lost": _lost(foes[0])}))
	var t := _finish()
	_check(r["mana"] == 30 and t == 8, "no Shock: 30 mana and 8 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("lost") == _spell(14), "14 spell damage (%s)" % str(r["snap"].get("lost")))
	_check(foes[0].shock_stacks == 0, "it applies no Shock of its own")
	# 12 Shock: 2 tempo off (rounded down).
	_clean()
	foes = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 12
	r = _play(Card.create_by_id("generator"), foes[0])
	t = _finish()
	_check(t == 6, "12 Shock on the target: 6 tempo (%d)" % t)
	_clean()
	foes = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 4
	_play(Card.create_by_id("generator"), foes[0])
	t = _finish()
	_check(t == 8, "4 Shock: no cut yet (%d)" % t)
	# The cut never goes below nothing.
	_clean()
	foes = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 60
	r = _play(Card.create_by_id("generator"), foes[0], null, _at(func(): return {"lost": _lost(foes[0])}))
	t = _finish()
	_check(t == 0 and r["snap"].get("lost") == _spell(14), "60 Shock: free of tempo, and it still hits (%d tempo)" % t)
	# Out of reach at 4.
	_clean()
	foes = _field([Vector2i(4, 0)])
	_check(not main._is_target_in_card_range(Card.create_by_id("generator"), foes[0]), "an enemy 4 away is out of reach")

# ---------------------------------------------------------------- Energizer

func _test_energizer() -> void:
	print("-- Energizer --")
	_clean()
	var foes: Array = _field([Vector2i(3, 0)])
	var r := _play(Card.create_by_id("energizer"), foes[0], null, _at(func(): return {"lost": _lost(foes[0]), "shock": foes[0].shock_stacks}))
	var t := _finish()
	_check(r["mana"] == 50 and t == 5, "no Shock: 50 mana and 5 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 3, "it lands on the third tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("lost") == 2 * _spell(2), "2 damage twice (%s)" % str(r["snap"].get("lost")))
	_check(r["snap"].get("shock") == 10, "5 Shock with each hit (%s)" % str(r["snap"].get("shock")))
	# 1 less mana per Shock on the target.
	_clean()
	foes = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 20
	r = _play(Card.create_by_id("energizer"), foes[0])
	_finish()
	_check(r["mana"] == 30, "20 Shock on the target: 30 mana (%d)" % r["mana"])
	_clean()
	foes = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 80
	r = _play(Card.create_by_id("energizer"), foes[0])
	_finish()
	_check(r["played"] and r["mana"] == 0, "80 Shock: free, never below nothing (%d)" % r["mana"])
	# The first hit kills: no second hit.
	_clean()
	foes = _field([])
	var mob := _mob(Vector2i(3, 0), 1)
	var e := Card.create_by_id("energizer")
	_play(e, mob)
	_finish()
	_check(e.last_damage_dealt == _spell(2), "a target the first hit kills takes no second (%d)" % e.last_damage_dealt)

# ---------------------------------------------------------------- Blue Lightning

func _test_blue_lightning() -> void:
	print("-- Blue Lightning --")
	_clean()
	var foes: Array = _field([Vector2i(5, 0)])
	_check(main._is_target_in_card_range(Card.create_by_id("blue_lightning"), foes[0]), "reaches 5")
	var r := _play(Card.create_by_id("blue_lightning"), foes[0], null,
		_at(func(): return {"lost": _lost(foes[0]), "shock": foes[0].shock_stacks, "burn": foes[0].burn_stacks}))
	var t := _finish()
	_check(r["mana"] == 60 and t == 3, "60 mana and 3 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 3, "it lands on the third tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("lost") == _spell(12), "12 spell damage (%s)" % str(r["snap"].get("lost")))
	_check(r["snap"].get("shock") == 5 and r["snap"].get("burn") == 5, "5 Shock and 5 Burn (%s / %s)" % [str(r["snap"].get("shock")), str(r["snap"].get("burn"))])

# ---------------------------------------------------------------- Wet Metal

func _test_wet_metal() -> void:
	print("-- Wet Metal --")
	_clean()
	var foes: Array = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 10
	var r := _play(Card.create_by_id("wet_metal"), foes[0], null, _at(func(): return {"lost": _lost(foes[0]), "shock": foes[0].shock_stacks}))
	var t := _finish()
	_check(r["mana"] == 100 and t == 2, "100 mana and 2 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("lost") == _spell(8), "no crit: 8 spell damage, whatever the Shock (%s)" % str(r["snap"].get("lost")))
	_check(r["snap"].get("shock") == 18, "8 Shock on top (%s)" % str(r["snap"].get("shock")))
	# A crit: +2% crit damage per Shock the target already carried.
	_clean()
	stats.equipment_crit_bonus = 1000.0  # every roll crits
	foes = _field([Vector2i(3, 0)])
	r = _play(Card.create_by_id("wet_metal"), foes[0], null, _at(func(): return {"lost": _lost(foes[0])}))
	_finish()
	var mult: float = stats.get_crit_damage_multiplier()
	_check(r["snap"].get("lost") == floori(_spell(8) * mult), "a crit on a target with no Shock is a plain crit (%s)" % str(r["snap"].get("lost")))
	foes = _field([Vector2i(3, 0)])
	foes[0].shock_stacks = 10
	r = _play(Card.create_by_id("wet_metal"), foes[0], null, _at(func(): return {"lost": _lost(foes[0])}))
	_finish()
	_check(r["snap"].get("lost") == floori(_spell(8) * (mult + 0.20)), "a crit on 10 Shock: +20%% crit damage (%s, plain crit %d)" % [str(r["snap"].get("lost")), floori(_spell(8) * mult)])
	_check(is_equal_approx(stats.temp_crit_damage_bonus, 0.0), "the bonus ends with the hit")
	stats.equipment_crit_bonus = -1000.0

# ---------------------------------------------------------------- Shocked Attraction

func _test_shocked_attraction() -> void:
	print("-- Shocked Attraction --")
	_clean()
	var foes: Array = _field([Vector2i(4, 0)])
	var sa := Card.create_by_id("shocked_attraction")
	_check(not main._is_target_in_card_range(sa, foes[0]), "no Shock: an enemy 4 away is out of reach (range 3)")
	foes[0].shock_stacks = 4
	_check(not main._is_target_in_card_range(sa, foes[0]), "4 Shock: still 3")
	foes[0].shock_stacks = 5
	_check(main._is_target_in_card_range(sa, foes[0]), "5 Shock: reach 4")
	foes = _field([Vector2i(6, 0)])
	foes[0].shock_stacks = 14
	_check(not main._is_target_in_card_range(sa, foes[0]), "14 Shock: reach 5, an enemy 6 away is out")
	foes[0].shock_stacks = 15
	_check(main._is_target_in_card_range(sa, foes[0]), "15 Shock: reach 6")
	var start: Vector2i = _pc()
	var foe_cell: Vector2i = gm.world_to_grid(foes[0].position)
	var r := _play(sa, foes[0], null, _at(func(): return {"shock": foes[0].shock_stacks, "cell": _pc()}))
	var t := _finish()
	_check(r["mana"] == 60 and t == 4, "60 mana and 4 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 3, "the blink comes on the third tick (%s)" % str(r["snap"].get("tick")))
	var landed: Vector2i = r["snap"].get("cell", start)
	_check(landed != start and maxi(absi(landed.x - foe_cell.x), absi(landed.y - foe_cell.y)) == 1, "the caster lands beside the enemy (%s, enemy at %s)" % [str(landed), str(foe_cell)])
	_check(r["snap"].get("shock") == 22, "7 Shock applied (%s)" % str(r["snap"].get("shock")))
	_check(_lost(foes[0]) == 0, "it deals no damage")
	# Already beside the enemy: no move, the Shock still lands.
	_clean()
	foes = _field([Vector2i(1, 0)])
	start = _pc()
	r = _play(Card.create_by_id("shocked_attraction"), foes[0], null, _at(func(): return {"shock": foes[0].shock_stacks, "cell": _pc()}))
	_finish()
	_check(r["snap"].get("cell") == start and r["snap"].get("shock") == 7, "already beside it: stays put, 7 Shock")
