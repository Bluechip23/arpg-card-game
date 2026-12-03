extends SceneTree

## Budding (Cory's Druid passive) and temp health on the HUD (designer,
## 2026-12-03): an offensive card, a defense and a utility, none back to
## back, heal and give the same temp health for 15 tempo; the health bar
## shows the temp health as a light-pink part past the health.
## Run: godot --headless --path . --script tests/test_budding_temp_hp.gd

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
	print("=== Budding and temp health ===")
	TempoManager.preferred_swing_hold = 0
	await _boot()
	if main == null:
		print("=== %d failure(s) ===" % failures)
		quit(1)
		return
	_test_budding()
	_test_bar()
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
func _only(id: String, rank: int) -> void:
	stats.skill_tree_passives.clear()
	stats.passive_levels.clear()
	stats.add_skill_tree_passive(id)
	stats.passive_levels[id] = rank

func _test_budding() -> void:
	print("-- Budding --")
	_clean()
	var foes: Array = _field([Vector2i(1, 0)])
	_only("budding", 1)
	stats.st_budding_types.clear()
	stats.st_budding_last_type = ""
	stats.current_health = 300
	_play(Card.create_by_id("slash"), foes[0])
	_finish()
	_play(Card.create_by_id("block"), main.player)
	_finish()
	_check(stats.current_temp_health == 0, "two of the three: nothing yet")
	var hp0: int = stats.current_health
	_play(Card.create_by_id("draw"), main.player)
	_finish()
	_check(stats.current_temp_health == 5, "an offensive card, a defense and a utility: 5 temp health at rank 1 (%d)" % stats.current_temp_health)
	_check(stats.current_health > hp0, "…and a heal (%d -> %d)" % [hp0, stats.current_health])
	# Back to back breaks the set.
	stats.current_temp_health = 0
	_play(Card.create_by_id("slash"), foes[0])
	_finish()
	_play(Card.create_by_id("slash"), foes[0])
	_finish()
	_play(Card.create_by_id("block"), main.player)
	_finish()
	_check(stats.current_temp_health == 0, "offensive, offensive, defense: not yet (the repeat restarted the set)")
	_play(Card.create_by_id("draw"), main.player)
	_finish()
	_check(stats.current_temp_health == 5, "…the utility completes it (%d)" % stats.current_temp_health)

func _test_bar() -> void:
	print("-- Temp health on the health bar --")
	_clean()
	stats.max_health = 100
	stats.current_health = 60
	stats.current_temp_health = 0
	stats.health_changed.emit(60, 100)
	var pink = main._temp_hp_bar
	_check(pink != null, "the bar has a temp-health layer")
	_check(not pink.visible, "no temp health: the pink part is hidden")
	stats.add_temp_health(20, 15)
	_check(pink.visible and int(pink.value) == 80 and int(main._hp_bar.value) == 60 and int(main._hp_bar.max_value) == 100,
		"20 temp at 60/100: health fills to 60, pink on to 80")
	_check(main._hp_bar_label.text.contains("+20"), "the label shows the +20 (%s)" % main._hp_bar_label.text)
	stats.add_temp_health(40, 15)
	_check(int(main._hp_bar.max_value) == 120 and int(pink.value) == 120, "more than max: the bar is scaled to health + temp (%d)" % int(main._hp_bar.max_value))
	stats.take_damage(30)
	_check(stats.current_temp_health == 30 and int(pink.value) == 90, "damage eats the temp first and the pink shrinks (%d)" % int(pink.value))
	stats.take_damage(40)
	_check(stats.current_temp_health == 0 and not pink.visible and int(main._hp_bar.value) == 50, "temp broken: the pink is gone, health 50")
	var c: Color = pink.texture_progress.get_image().get_pixel(pink.texture_progress.get_width() / 2, pink.texture_progress.get_height() / 2)
	_check(c.r >= 0.75 and c.g >= 0.5 and c.b >= 0.6 and c.r > c.g, "the pink is a light pink (%s)" % str(c))
