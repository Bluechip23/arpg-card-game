class_name NewCardsH
extends RefCounted

## New cards, batch H (designer, 2026-12-02) — the Frost cards: Frozen
## Joints, Frost Armor, Frostbitten, Shatter and Sculpture. "Frost" is the
## game's Cold debuff. The shared files only carry one-line hooks into here:
##   Card._execute_card                    -> Frost Armor's armor (_execute_block); the rest `pass`
##   main._apply_card_world_effects_inner  -> world_effects()
##   main's tempo tick                     -> on_tempo()   (Frostbitten's clock, the sculptures' snowballs)
##   main._on_enemy_spawned_connect_debuffs -> on_enemy_action() on every enemy action
##   Enemy._cold_offense                   -> cold_bite()  (Frostbitten's +30%)
##   Enemy status row                      -> status_effects()
## docs/new_cards/H.md is the reference entry for each card, with the open
## questions. Tests: tests/test_new_cards_h.gd.

const CARD_IDS := ["frozen_joints", "frost_armor", "frostbitten", "shatter", "sculpture"]

# ---- Enemy metadata key ----
const BITTEN := "nch_frostbitten"        # int: tempo left on Frostbitten

# ---- Numbers off the designer's message ----
const JOINTS_WEAKEN := 5
const JOINTS_COLD := 5
const ARMOR_COLD := 15
const ARMOR_SLOW_TEMPO := 5
const BITTEN_TEMPO := 15                 # designer, 2026-12-02 (none was on the card)
const BITTEN_MULT := 1.30                # Cold's damage +30%
const SHATTER_SPREAD := 4                # squares round the target
const SHATTER_VULNERABLE := 4
const SCULPTURE_HP := 45
const SCULPTURE_REACH := 2               # summoned within 2 squares of you
const SNOWBALL_TEMPO := 5
const SNOWBALL_BASE := 5
const SNOWBALL_INT := 0.3                # 5 + 30% of the summoner's INT
const SNOWBALL_RANGE := 6                # tiles (none was given)
const CHILL_RADIUS := 2                  # an enemy acting within 2 squares...
const CHILL_COLD := 3                    # ...gains 3 Cold


static func _alive_enemy(e) -> bool:
	return e != null and is_instance_valid(e) and e is Enemy and not e.is_dead


# =====================================================================
# MAIN SIDE (main._apply_card_world_effects_inner)
# =====================================================================

## True when the card was one of these and is fully handled here.
static func world_effects(main, card: Card, target, mouse_pos: Vector3) -> bool:
	match card.card_id:
		"frozen_joints":
			if _alive_enemy(target):
				target.apply_debuff("weaken", JOINTS_WEAKEN)
				target.apply_debuff("cold", JOINTS_COLD)
				main.add_battle_log("Frozen Joints: %d Weaken and %d Cold on %s" % [JOINTS_WEAKEN, JOINTS_COLD, target.enemy_name], Color(0.5, 0.8, 1.0))
		"frost_armor":
			_frost_armor(main, target)
		"frostbitten":
			if _alive_enemy(target):
				var fb_new: bool = int(target.get_meta(BITTEN, 0)) <= 0
				target.set_meta(BITTEN, BITTEN_TEMPO)  # a recast restarts the 15
				target._update_status_indicators()
				main.add_battle_log("Frostbitten: %s takes 30%% more from Cold for %d tempo" % [target.enemy_name, BITTEN_TEMPO], Color(0.5, 0.8, 1.0))
				target.announce_debuff("frostbitten", BITTEN_TEMPO, fb_new)
		"shatter":
			_shatter(main, target)
		"sculpture":
			_sculpture(main, card, target, mouse_pos)
		_:
			return false
	return true


# ---- Frost Armor ----

## The armor was granted card-side (Card._execute_block, on the target's
## stats); the price lands here on the same hero.
static func _frost_armor(main, target) -> void:
	var hero = target if (target is Player and is_instance_valid(target)) else main.player
	var dm = hero.get_debuff_manager() if hero.has_method("get_debuff_manager") else null
	if dm == null:
		return
	dm.apply_debuff(Debuff.create(Debuff.DebuffType.COLD, ARMOR_COLD, -1))
	dm.apply_debuff(Debuff.create_timed(Debuff.DebuffType.SLOWED, ARMOR_SLOW_TEMPO, "Frost Armor"))
	main.add_battle_log("Frost Armor: %d Cold and Slowed %d tempo" % [ARMOR_COLD, ARMOR_SLOW_TEMPO], Color(0.5, 0.8, 1.0))


# ---- Frostbitten ----

## Enemy._cold_offense: Cold's bite on a Frostbitten enemy, raised 30%.
static func cold_bite(enemy, bite: int) -> int:
	if enemy == null or bite <= 0 or int(enemy.get_meta(BITTEN, 0)) <= 0:
		return bite
	return floori(bite * BITTEN_MULT)


## Enemy's status row: Frostbitten's badge, its tempo left as the count.
static func status_effects(enemy, effects: Array) -> void:
	var left: int = int(enemy.get_meta(BITTEN, 0))
	if left > 0:
		effects.append({"name": "Frostbitten", "color": Color(0.55, 0.85, 1.0), "stacks": left})


# ---- Shatter ----

static func _shatter(main, target) -> void:
	if not _alive_enemy(target):
		return
	var cold: int = int(target.cold_stacks)
	target.cold_stacks = 0
	if cold > 0:
		target.debuff_expired.emit(target, "cold")
		var stripped: int = mini(cold, int(target.current_armor))
		target.current_armor -= stripped
		# Each Cold removed goes, one at a time, to a random other enemy
		# within 4 squares of the target.
		var near: Array = []
		for e in main.enemy_spawner.get_living_enemies():
			if e != target and is_instance_valid(e) and target._get_cell_distance(e) <= SHATTER_SPREAD:
				near.append(e)
		var given := {}
		if not near.is_empty():
			for _i in range(cold):
				var to = near[randi() % near.size()]
				given[to] = int(given.get(to, 0)) + 1
			for e in given:
				e.apply_debuff("cold", int(given[e]))
		main.add_battle_log("Shatter: %d Cold broken off %s — %d armor stripped, the shards to %d enem%s" % [cold, target.enemy_name,
			stripped, given.size(), "y" if given.size() == 1 else "ies"], Color(0.6, 0.85, 1.0))
	else:
		main.add_battle_log("Shatter: %s had no Cold to break." % target.enemy_name, Color(0.6, 0.85, 1.0))
	target.apply_debuff("vulnerable", SHATTER_VULNERABLE)
	target._update_status_indicators()


# ---- Sculpture ----

static func _sculpture(main, card: Card, target, mouse_pos: Vector3) -> void:
	var gm = main.grid_manager
	var here: Vector2i = gm.world_to_grid(main.player.position)
	var aim: Vector2i = gm.world_to_grid(main._point_aim(target, mouse_pos))
	# The aimed tile when it is free and within 2; else the free tile nearest it.
	var cell = null
	if aim != here and maxi(absi(aim.x - here.x), absi(aim.y - here.y)) <= SCULPTURE_REACH and main._cell_is_empty_for_summon(aim):
		cell = aim
	else:
		var best_d := INF
		for c in main._free_cells_near(here, SCULPTURE_REACH):
			var d: float = Vector2(c - aim).length()
			if d < best_d:
				best_d = d
				cell = c
	if cell == null:
		main.add_battle_log("Sculpture: no free tile within %d squares." % SCULPTURE_REACH, Color(1.0, 0.6, 0.4))
		return
	var s = main.SkeletonScript.new()
	main.add_child(s)
	s.setup(gm, gm.grid_to_world(cell), SCULPTURE_HP, "ice_sculpture")
	s.summoner = main.player
	s.set_meta("nch_clock", 0)
	s.died.connect(func(dead): main._skeletons.erase(dead))
	main._skeletons.append(s)
	main.add_battle_log("An ice sculpture rises (%d health)." % SCULPTURE_HP, Color(0.6, 0.85, 1.0))


static func _sculptures(main) -> Array:
	return main._skeletons.filter(func(s): return is_instance_valid(s) and not s.is_dead and s.kind == "ice_sculpture")


## A sculpture's snowball: 5 + 30% of its summoner's INT.
static func snowball_damage(s) -> int:
	var who = s.summoner if (s.summoner != null and is_instance_valid(s.summoner)) else null
	var intel: int = int(who.get_stats().intelligence) if (who and who.has_method("get_stats") and who.get_stats()) else 0
	return SNOWBALL_BASE + floori(intel * SNOWBALL_INT)


## main's tempo tick: Frostbitten's clock on every enemy, and every 5 tempo
## each sculpture throws a snowball at the nearest enemy within 6 tiles.
static func on_tempo(main, amount: int) -> void:
	if amount <= 0 or main.enemy_spawner == null:
		return
	for e in main.enemy_spawner.get_living_enemies():
		if is_instance_valid(e) and e.has_meta(BITTEN):
			var left: int = int(e.get_meta(BITTEN)) - amount
			if left > 0:
				e.set_meta(BITTEN, left)
			else:
				e.remove_meta(BITTEN)
			e._update_status_indicators()
	var gm = main.grid_manager
	for s in _sculptures(main):
		var clock: int = int(s.get_meta("nch_clock", 0)) + amount
		while clock >= SNOWBALL_TEMPO:
			clock -= SNOWBALL_TEMPO
			var best = null
			var best_d := INF
			for e in main.enemy_spawner.get_living_enemies():
				if not is_instance_valid(e) or e.is_hidden():
					continue
				var d: float = Vector2(e.position.x - s.position.x, e.position.z - s.position.z).length() / gm.grid_size
				if d <= SNOWBALL_RANGE + 0.5 and d < best_d:
					best_d = d
					best = e
			if best == null:
				continue
			_throw_snowball(main, s, best)
			best.take_damage(snowball_damage(s), true, DamageTypes.Type.ICE)
		s.set_meta("nch_clock", clock)


## The Snow Wraith's snowball strip, flying from the sculpture to the enemy.
static func _throw_snowball(main, s, e) -> void:
	var sheet = load("res://assets/sprites/generated/sheets/snow_wraith/Snowball.png") as Texture2D
	if sheet == null or not main.is_inside_tree():
		return
	var ts := ThrownSprite.new()
	main.add_child(ts)
	ts.launch(sheet, 0.45 * main.grid_manager.grid_size / float(sheet.get_height()), 0, false,
		s.position, e.position, 0.0, 8.0, 10.0, 0.6)


## main: every enemy action. An enemy acting within 2 squares of a
## sculpture gains 3 Cold (from each sculpture that close).
static func on_enemy_action(enemy, _action_name: String, main) -> void:
	if not _alive_enemy(enemy):
		return
	var gm = main.grid_manager
	var at: Vector2i = gm.world_to_grid(enemy.position)
	for s in _sculptures(main):
		var sc: Vector2i = gm.world_to_grid(s.position)
		if maxi(absi(at.x - sc.x), absi(at.y - sc.y)) <= CHILL_RADIUS:
			enemy.apply_debuff("cold", CHILL_COLD)


# =====================================================================
# Fire Punch's copies (designer, 2026-12-14). Not a batch H card — it is the
# Belt of Scrolls' — but its copy rule lives here beside the other cards
# that write their own text.
# =====================================================================

const FIRE_PUNCH_FIRST_ERASE := 5
const FIRE_PUNCH_TEXT := "0 base damage (+STR scaling)."

## The Erase of the copy `card` puts in the hand: 5 from the first Fire
## Punch, then one lower each time (a copy's own Erase minus 1); 0: none.
static func fire_punch_next_erase(card: Card) -> int:
	if card == null or card.card_id != "fire_punch":
		return 0
	if card.erase_tempo <= 0:
		return FIRE_PUNCH_FIRST_ERASE
	return card.erase_tempo - 1

## A Fire Punch copy with Erase `erase`, its text saying what its own copy
## will be ("put a copy with Erase X in your hand"), or none at Erase 1.
static func fire_punch_copy(erase: int) -> Card:
	var c := Card.create_by_id("fire_punch")
	c.erase_tempo = erase
	c.erase_tempo_remaining = erase
	c.set_meta("fire_punch_copy", true)
	c.description = fire_punch_text(erase - 1) + " Erase %d." % erase
	return c

static func fire_punch_text(next_erase: int) -> String:
	if next_erase <= 0:
		return FIRE_PUNCH_TEXT
	return FIRE_PUNCH_TEXT + " Put a copy with Erase %d in your hand." % next_erase
