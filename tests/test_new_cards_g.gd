extends SceneTree

## The Burn cards (docs/new_cards/G.md; designer, 2026-12-01): Detonate
## Flames, Flame Thrower, Extinguish, Cauterize Wound, Ash to Riches,
## Wielded Flame of Anor, Phoenix Whelming, Rolling Flame (and Ember). Every
## card is played through the REAL play path in a booted main.tscn (the
## dojo): DeckManager.play_card charges the mana, TempoManager ticks the
## card's tempo, _resolve_queued_card runs main's world effects. Each check
## asserts what the card's text says.
## Run: godot --headless --path . --script tests/test_new_cards_g.gd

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
	print("=== New cards: batch G (the Burn cards) ===")
	TempoManager.preferred_swing_hold = 0  # resolve on the tick, no swing wait
	await _boot()
	if main == null:
		print("=== %d failure(s) ===" % failures)
		quit(1)
		return
	_test_taxonomy()
	_test_detonate()
	_test_flame_thrower()
	_test_extinguish()
	_test_cauterize()
	_test_ash_to_riches()
	_test_anor()
	_test_phoenix()
	_test_rolling_flame()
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

func _burn_me(n: int) -> void:
	dbm.apply_debuff(Debuff.create(Debuff.DebuffType.BURN, n, -1))

func _test_taxonomy() -> void:
	print("-- Shapes --")
	for cid in NewCardsG.CARD_IDS:
		var c := Card.create_by_id(cid)
		_check(c != null and Card.CARD_IDS.has(cid), "%s is in the catalogue" % cid)
		if cid == "ember":
			_check(c.is_offensive() and not c.is_attack() and c.school != Card.CardSchool.SPELL and CardUI.frame_for(c) == CardUI.FRAMES["offensive"],
				"ember: an Offensive card (neither attack nor spell), in the Offensive frame")
			continue
		_check(c.card_type == Card.CardType.UTILITY and not c.is_offensive() and c.school != Card.CardSchool.SPELL, "%s: a utility" % cid)
		if true:
			_check(SkillIconArt.CARD_PAINTINGS.has(cid) and ResourceLoader.exists(SkillIconArt.CARD_ART_DIR + cid + ".png"), "%s has its painting" % cid)
		_check(c.element == "red" and c.resolve_tick == 1, "%s: the Burn element, landing on the first tick" % cid)
	_check(Card.create_by_id("detonate_flames").get_effective_range() == 5, "Detonate Flames: range 5")
	_check(Card.create_by_id("extinguish").get_range_display() == "Ranged 3", "Extinguish: Ranged 3")
	_check(not Card.create_by_id("cauterize_wound").is_ranged, "Cauterize Wound: melee")

# ---------------------------------------------------------------- Detonate Flames

func _test_detonate() -> void:
	print("-- Detonate Flames --")
	_check(NewCardsG.burn_total(12) == (12 + 5) + (7 + 5) + (2 + 5), "12 Burn would deal 17 + 12 + 7 over its three ticks")
	_check(NewCardsG.burn_total(5) == 10 and NewCardsG.burn_total(0) == 0, "5 Burn: one tick of 10; none: nothing")
	_clean()
	var foes: Array = _field([Vector2i(5, 0)])
	foes[0].burn_stacks = 12
	var r := _play(Card.create_by_id("detonate_flames"), foes[0], null, _at(func(): return {"lost": _lost(foes[0]), "burn": foes[0].burn_stacks}))
	var t := _finish()
	_check(r["mana"] == 80 and t == 8, "80 mana and 8 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("lost") == 36, "12 Burn goes off for all 36 at once (%s)" % str(r["snap"].get("lost")))
	_check(r["snap"].get("burn") == 0 and _lost(foes[0]) == 36, "the Burn is gone: nothing more ticks (%d)" % _lost(foes[0]))
	_clean()
	foes = _field([Vector2i(5, 0)])
	_play(Card.create_by_id("detonate_flames"), foes[0])
	_finish()
	_check(_lost(foes[0]) == 0, "an enemy with no Burn takes nothing")

# ---------------------------------------------------------------- Flame Thrower

func _test_flame_thrower() -> void:
	print("-- Flame Thrower --")
	_clean()
	var foes: Array = _field([Vector2i(2, 0), Vector2i(0, 3), Vector2i(-2, 0), Vector2i(9, 0)])
	_burn_me(30)
	var r := _play(Card.create_by_id("flame_thrower"), main.player, null,
		_at(func(): return {"burn": [foes[0].burn_stacks, foes[1].burn_stacks, foes[2].burn_stacks, foes[3].burn_stacks], "mine": NewCardsG.burn_on_hero(main.player)}))
	var t := _finish()
	_check(r["played"] and r["mana"] == 150 and t == 5, "150 mana and 5 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick (%s)" % str(r["snap"].get("tick")))
	_check(r["snap"].get("mine") == 0, "your Burn is removed")
	var got: Array = r["snap"].get("burn", [])
	_check(got.slice(0, 3) == [10, 10, 10], "three enemies in reach: a third of your 30 Burn each (%s)" % str(got))
	_check(got[3] == 0, "an enemy out of reach gets none")
	# More than three in reach: the player chooses.
	_clean()
	foes = _field([Vector2i(2, 0), Vector2i(0, 3), Vector2i(-2, 0), Vector2i(0, -2), Vector2i(3, 1)])
	_burn_me(31)
	_play(Card.create_by_id("flame_thrower"), main.player)
	_finish()
	_check(not main._pending_enemy_pick.is_empty() and NewCardsG.burn_on_hero(main.player) == 0, "five in reach: it waits for the choice, your Burn already gone")
	for i in [4, 1, 3]:
		_check(foes[i] in main._pending_enemy_pick.get("allowed", []), "enemy %d may be chosen" % i)
		var pick: Dictionary = main._pending_enemy_pick
		main._pending_enemy_pick = {}
		pick["on_pick"].call(foes[i])
	_check(main._pending_enemy_pick.is_empty(), "three chosen: the choice is over")
	_check(foes[4].burn_stacks == 10 and foes[1].burn_stacks == 10 and foes[3].burn_stacks == 10, "each chosen enemy gains a third, rounded down (10 of 31)")
	_check(foes[0].burn_stacks == 0 and foes[2].burn_stacks == 0, "the two not chosen get none")
	# Not burning: nothing to throw.
	_clean()
	foes = _field([Vector2i(2, 0)])
	_play(Card.create_by_id("flame_thrower"), main.player)
	_finish()
	_check(foes[0].burn_stacks == 0, "with no Burn on you it throws nothing")

# ---------------------------------------------------------------- Extinguish

func _test_extinguish() -> void:
	print("-- Extinguish --")
	_clean()
	main._smoke_zones.clear()
	var foes: Array = _field([Vector2i(3, 0)])
	foes[0].burn_stacks = 47
	var r := _play(Card.create_by_id("extinguish"), foes[0], null,
		_at(func(): return {"burn": foes[0].burn_stacks, "zones": main._smoke_zones.duplicate(true)}))
	var t := _finish()
	_check(r["mana"] == 60 and t == 1, "60 mana and 1 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("burn") == 0 and _lost(foes[0]) == 0, "the enemy's Burn is put out, for no damage")
	var zones: Array = r["snap"].get("zones", [])
	_check(zones.size() == 1 and int(zones[0]["tempo"]) == 3, "47 Burn: a cloud of smoke for 3 tempo (%s)" % str(zones.map(func(z): return z["tempo"])))
	_check(zones.size() == 1 and gm.world_to_grid(zones[0]["position"]) == gm.world_to_grid(foes[0].position), "…around the enemy")
	_tempo(5)
	_check(main._smoke_zones.is_empty(), "the smoke clears when its tempo is up")
	# Standing in it: unseen, as in the Smoke Bomb's cloud.
	_clean()
	foes = _field([Vector2i(1, 0)])
	foes[0].burn_stacks = 60
	r = _play(Card.create_by_id("extinguish"), foes[0], null, _at(func(): return {"inv": bm.has_buff(Buff.BuffType.INVISIBLE), "crit": stats.aura_crit_bonus}))
	_finish()
	_check(r["snap"].get("inv") == true and r["snap"].get("crit") == 10.0, "an ally in the smoke is unseen and holds +10% crit")
	_tempo(6)
	# Under 15 Burn: no smoke.
	_clean()
	main._smoke_zones.clear()
	foes = _field([Vector2i(3, 0)])
	foes[0].burn_stacks = 14
	_play(Card.create_by_id("extinguish"), foes[0])
	_finish()
	_check(foes[0].burn_stacks == 0 and main._smoke_zones.is_empty(), "14 Burn: put out, but too little for smoke")
	foes = _field([Vector2i(4, 0)])
	_check(not main._is_target_in_card_range(Card.create_by_id("extinguish"), foes[0]), "an enemy 4 away is out of reach (range 3)")

# ---------------------------------------------------------------- Cauterize Wound

func _test_cauterize() -> void:
	print("-- Cauterize Wound --")
	_clean()
	main._delayed_effects.clear()
	var foes: Array = _field([Vector2i(1, 0)])
	foes[0].poison_stacks = 0
	foes[0].shock_stacks = 4
	foes[0].vulnerable_stacks = 2
	foes[0].weaken_stacks = 1
	var r := _play(Card.create_by_id("cauterize_wound"), foes[0], null,
		_at(func(): return {"lost": _lost(foes[0]), "s": foes[0].shock_stacks, "v": foes[0].vulnerable_stacks, "w": foes[0].weaken_stacks}))
	var t := _finish()
	_check(r["mana"] == 50 and t == 3, "50 mana and 3 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("tick") == 1, "it lands on the first tick (%s)" % str(r["snap"].get("tick")))
	_check(int(r["snap"].get("lost", 0)) >= 20, "20 damage to an enemy (%s)" % str(r["snap"].get("lost")))
	_check(r["snap"].get("s") == 0 and r["snap"].get("v") == 0 and r["snap"].get("w") == 1, "2 of its debuffs are removed, the third stays")
	var after: int = _lost(foes[0])
	_check(after == int(r["snap"].get("lost")) - 4, "3 tempo on: it has regained 4 (%d lost)" % after)
	_tempo(12)
	_check(_lost(foes[0]) == int(r["snap"].get("lost")) - 20, "15 tempo on: all 20 regained (%d lost)" % _lost(foes[0]))
	_tempo(6)
	_check(_lost(foes[0]) == int(r["snap"].get("lost")) - 20, "…and no more after that")
	# On yourself.
	_clean()
	main._delayed_effects.clear()
	_field([])
	var back: int = _heal_of(4)  # a heal of 4 as this hero receives it (healing bonuses apply)
	stats.current_health = 300
	# (Three that neither tick nor raise the damage taken.)
	dbm.apply_debuff(Debuff.create(Debuff.DebuffType.BLEED, 2, -1))
	dbm.apply_debuff(Debuff.create(Debuff.DebuffType.STAGGERED, 2, -1))
	dbm.apply_debuff(Debuff.create(Debuff.DebuffType.CLUMSY, 2, -1))
	r = _play(Card.create_by_id("cauterize_wound"), main.player, null, _at(func(): return {"hp": stats.current_health, "n": dbm.debuffs.size()}))
	_finish()
	_check(r["played"] and r["snap"].get("hp") == 280, "on yourself: 20 damage (%s)" % str(r["snap"].get("hp")))
	_check(r["snap"].get("n") == 1, "2 of your debuffs are removed (%s left)" % str(r["snap"].get("n")))
	dbm.clear_all_debuffs()
	_tempo(12)
	_check(stats.current_health == 280 + 5 * back, "15 tempo on: five heals of 4 have come back (%d)" % stats.current_health)

# ---------------------------------------------------------------- Ash to Riches

func _answer_picker(count: int) -> bool:
	var picker = main.get_node("UI").find_child("HandMultiPicker", true, false)
	if picker == null:
		return false
	var toggles: Array = picker.find_children("*", "Button", true, false).filter(func(b): return b.toggle_mode)
	for i in range(mini(count, toggles.size())):
		toggles[i].button_pressed = true
	picker.name = "AnsweredPicker"
	for b in picker.find_children("*", "Button", true, false):
		if b.text == "Done":
			b.pressed.emit()
	return true

func _test_ash_to_riches() -> void:
	print("-- Ash to Riches --")
	_clean()
	_field([])
	var held: Array = [Card.create_by_id("slash"), Card.create_by_id("block"), Card.create_by_id("heal")]
	for c in held:
		dm.hand.append(c)
	var fresh: Array = [Card.create_by_id("slash"), Card.create_by_id("slash"), Card.create_by_id("slash")]
	for c in fresh:
		dm.draw_pile.append(c)
	var ash := Card.create_by_id("ash_to_riches")
	var r := _play(ash, main.player)
	_check(r["played"] and r["mana"] == 90, "90 mana (%d)" % r["mana"])
	_check(_answer_picker(2), "it asks which cards to jail")
	var t := _finish()
	_check(t == 1, "1 tempo (%d)" % t)
	var jailed: Array = dm.jail_pile.filter(func(c): return c in held)
	_check(jailed.size() == 2 and jailed.all(func(c): return c.jail_time_remaining > 25 and c.jail_time_remaining <= 30), "2 chosen cards are jailed for 30 tempo")
	_check(dm.hand.filter(func(c): return c in fresh).size() == 2 and dm.draw_pile.size() == 1, "…and 2 cards are drawn")
	_check(dm.hand.filter(func(c): return c in held).size() == 1 and not (ash in dm.hand), "the card not chosen stays in hand")
	# Choosing none.
	_clean()
	dm.hand.append(Card.create_by_id("slash"))
	dm.draw_pile.append(Card.create_by_id("block"))
	_play(Card.create_by_id("ash_to_riches"), main.player)
	_answer_picker(0)
	_finish()
	_check(dm.jail_pile.is_empty() and dm.draw_pile.size() == 1, "none chosen: none jailed, none drawn")

# ---------------------------------------------------------------- Wielded Flame of Anor

func _badge(key: String) -> Buff:
	bm.sync_flag_buffs()
	return bm._get_generic(key)

func _test_anor() -> void:
	print("-- Wielded Flame of Anor --")
	_clean()
	NewCardsG.clear_stats(stats)
	var foes: Array = _field([Vector2i(1, 0)])
	var r := _play(Card.create_by_id("wielded_flame_of_anor"), main.player)
	var t := _finish()
	_check(r["played"] and r["mana"] == 10 and t == 1, "10 mana and 1 tempo, paid in mana itself (%d mana, %d tempo)" % [r["mana"], t])
	_check(int(stats.get_meta(NewCardsG.ANOR, 0)) == 5 and _badge("wielded_flame_of_anor") != null, "your next 5 cards are marked, with a badge")
	# A 50-mana card: 10 Burn, no mana.
	var gen := Card.create_by_id("generator")  # 30 mana
	r = _play(gen, foes[0], null, _at(func(): return {"burn": NewCardsG.burn_on_hero(main.player)}))
	_finish()
	_check(r["played"] and r["mana"] == 0, "the next card costs no mana (%d)" % r["mana"])
	_check(r["snap"].get("burn") == 6, "its 30 mana is 6 Burn on you (%s)" % str(r["snap"].get("burn")))
	_check(int(stats.get_meta(NewCardsG.ANOR, 0)) == 4, "4 cards left")
	# Rounded up; playable with no mana at all.
	dbm.clear_all_debuffs()
	stats.current_mana = 0
	var ex := Card.create_by_id("generator")  # lands on its first tick, before any Burn ticks
	ex.mana_cost = 52
	r = _play(ex, foes[0], null, _at(func(): return {"burn": NewCardsG.burn_on_hero(main.player)}))
	_finish()
	_check(r["played"] and r["snap"].get("burn") == 11, "with no mana at all a 52-mana card is played for 11 Burn (%s)" % str(r["snap"].get("burn")))
	stats.current_mana = 1000
	# Not a Maintain card: it pays mana and uses none of the five.
	dbm.clear_all_debuffs()
	var halo := Card.create_by_id("halo")
	var left: int = int(stats.get_meta(NewCardsG.ANOR, 0))
	r = _play(halo, main.player)
	_finish()
	_check(halo.maintain_cost > 0 and r["mana"] > 0 and NewCardsG.burn_on_hero(main.player) == 0, "a Maintain card pays its mana, no Burn (%d mana)" % r["mana"])
	_check(int(stats.get_meta(NewCardsG.ANOR, 0)) == left, "…and uses none of the five")
	for mc in dm.maintained_cards.duplicate():
		dm.maintained_cards.erase(mc)
	stats.maintained_mana = 0
	# The rest of the five, then mana again.
	for i in range(left):
		dbm.clear_all_debuffs()
		_play(Card.create_by_id("generator"), foes[0])
		_finish()
	_check(not stats.has_meta(NewCardsG.ANOR) and _badge("wielded_flame_of_anor") == null, "after 5 cards the Flame is spent")
	dbm.clear_all_debuffs()
	r = _play(Card.create_by_id("generator"), foes[0])
	_finish()
	_check(r["mana"] == 30 and NewCardsG.burn_on_hero(main.player) == 0, "the sixth card pays mana again")

# ---------------------------------------------------------------- Phoenix Whelming

func _test_phoenix() -> void:
	print("-- Phoenix Whelming --")
	_clean()
	_field([])
	dm.set_meta(NewCardsG.ERASED, [])
	var old := Card.create_by_id("slash")
	var recent := Card.create_by_id("block")
	var curse := Card.create_by_id("paralysis")
	dm.note_erased(old)
	_tempo(26)
	dm.note_erased(recent)
	dm.note_erased(curse)
	# One erased by its own fuse, out of the hand.
	var fused := Card.create_by_id("ember")
	dm.hand.append(fused)
	_tempo(5)
	_check(not dm.holds_card(fused), "(an Ember left in the hand burns away on its fuse)")
	var r := _play(Card.create_by_id("phoenix_whelming"), main.player)
	var t := _finish()
	_check(r["played"] and r["mana"] == 180 and t == 0, "180 mana and no tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(recent in dm.draw_pile and fused in dm.draw_pile, "cards erased in the last 25 tempo return to the draw pile")
	_check(fused.erase_tempo_remaining == 5, "a returned card's Erase fuse is whole again")
	_check(not dm.holds_card(old), "one erased longer ago stays gone")
	_check(not dm.holds_card(curse), "a card an enemy forced on you (Webbed) stays gone")
	dm.draw_pile.clear()
	_play(Card.create_by_id("phoenix_whelming"), main.player)
	_finish()
	_check(dm.draw_pile.is_empty(), "nothing returns twice")

# ---------------------------------------------------------------- Rolling Flame

func _embers() -> int:
	return dm.hand.filter(func(c): return c.card_id == "ember").size()

func _test_rolling_flame() -> void:
	print("-- Rolling Flame --")
	_clean()
	NewCardsG.clear_stats(stats)
	var foes: Array = _field([Vector2i(3, 0)])
	var r := _play(Card.create_by_id("rolling_flame"), main.player)
	var t := _finish()
	_check(r["played"] and r["mana"] == 80 and t == 0, "80 mana and no tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(_embers() == 0, "its own trip to the discard pile makes no Ember")
	_check(int(stats.get_meta(NewCardsG.ROLLING, 0)) == 25 and _badge("rolling_flame") != null, "25 tempo, with a badge")
	# A played card goes to the discard pile: an Ember.
	_play(Card.create_by_id("wet_metal"), foes[0])
	_check(_embers() == 1, "a played card reaches the discard pile: an Ember in hand (%d)" % _embers())
	_finish()
	# A discarded card too.
	# (The first Ember may have burned away on its fuse by now: count from here.)
	var had: int = _embers()
	var junk := Card.create_by_id("block")
	dm.hand.append(junk)
	dm.discard_card_from_hand(junk)
	_check(_embers() == had + 1, "a discarded card: another Ember (%d)" % _embers())
	# The Ember itself.
	var em: Card = dm.hand.filter(func(c): return c.card_id == "ember")[0]
	_check(em.is_offensive() and em.erase_tempo == 5 and em.get_rarity() == Card.Rarity.BASIC, "Ember: an Offensive token with Erase 5")
	_check(int(main.get_card_vacuum_values(em).get("damage", 0)) == _spell(5), "Ember's face shows its 5 scaled with INT")
	foes[0].current_health = foes[0].max_health
	r = _play(em, foes[0], null, _at(func(): return {"lost": _lost(foes[0])}))
	t = _finish()
	_check(r["mana"] == 25 and t == 1, "Ember: 25 mana and 1 tempo (%d mana, %d tempo)" % [r["mana"], t])
	_check(r["snap"].get("lost") == _spell(5) and _spell(5) > 5, "Ember: 5 damage, scaled with INT (%s)" % str(r["snap"].get("lost")))
	_check(not dm.holds_card(em), "Ember is erased on play: in no pile")
	_check(_embers() == 0 or not dm.hand.has(em), "…and, not reaching the discard pile, it makes no new Ember")
	stats.intelligence += 7
	var em2 := Card.create_by_id("ember")
	foes[0].current_health = foes[0].max_health
	r = _play(em2, foes[0], null, _at(func(): return {"lost": _lost(foes[0])}))
	_finish()
	_check(r["snap"].get("lost") == _spell(5), "…more INT, more damage (%s)" % str(r["snap"].get("lost")))
	stats.intelligence -= 7
	# Erase 5 is 5 tempo, to the tempo.
	dm.hand.clear()
	var fuse := Card.create_by_id("ember")
	dm.hand.append(fuse)
	_tempo(4)
	_check(fuse in dm.hand and fuse.erase_tempo_remaining == 1, "Erase 5: still in hand after 4 tempo (%d left)" % fuse.erase_tempo_remaining)
	_tempo(1)
	_check(not dm.holds_card(fuse), "…and erased on the 5th")
	# A full hand takes no Ember.
	dm.hand.clear()
	for i in range(dm.get_hand_cap()):
		dm.hand.append(Card.create_by_id("heal"))
	dm.discard_pile.append(Card.create_by_id("block"))
	dm.card_discarded.emit(dm.discard_pile[-1])
	_check(_embers() == 0, "a full hand has no room for the Ember")
	dm.hand.clear()
	# After 25 tempo it stops.
	_tempo(26)
	_check(not stats.has_meta(NewCardsG.ROLLING) and _badge("rolling_flame") == null, "after 25 tempo Rolling Flame is over")
	junk = Card.create_by_id("block")
	dm.hand.append(junk)
	dm.discard_card_from_hand(junk)
	_check(_embers() == 0, "…and discards make no more Embers")
