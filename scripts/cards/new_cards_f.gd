class_name NewCardsF
extends RefCounted

## New cards, batch F (designer, 2026-12-01) — the Shock cards: Generator,
## Energizer, Blue Lightning, Wet Metal, Shocked Attraction, Polarization,
## Shared Current, Paralysis, Overload and Shock Absorber. Shock is "an
## amplifier for the other cards in your hand"; these are the cards that
## feed it and feed on it. The shared files only carry one-line hooks into
## here:
##   Card._execute_card                  -> execute()        (the hits, the Shock)
##   DeckManager.compute_play_cost       -> mana_cut()       (Energizer)
##   main.play_selected_card             -> tempo_delta()    (Generator, Overload)
##   main._is_target_in_card_range       -> range_bonus()    (Shocked Attraction)
##   main._apply_card_world_effects_inner -> world_effects() (the blink, the repel,
##                                          the bounce, the stun, the balls)
##   main's tempo tick                   -> on_tempo()       (the balls)
##   main._update_shock_aim              -> aim_target       (the face of a card that reads
##                                          the aimed enemy's Shock: CardUI.set_aim_delta)
##   BuffManager.sync_flag_buffs         -> sync_badges()    (the balls' badge)
## docs/new_cards/F.md is the reference entry for each card, with the open
## questions. Tests: tests/test_new_cards_f.gd.

const CARD_IDS := ["generator", "energizer", "blue_lightning", "wet_metal", "shocked_attraction",
	"polarization", "shared_current", "shock_paralysis", "overload", "shock_absorber", "speed_force"]

# ---- PlayerStats metadata keys (a hero's standing effect) ----
const BALLS := "ncf_balls"               # int: balls of lightning circling the hero
const BALL_CLOCK := "ncf_ball_clock"     # int: tempo since they last struck
const BALL_LEFT := "ncf_ball_left"       # int: tempo before they go out
const GLUT_IGNORE := "ncf_glut_ignore"   # int: Speed Force — tempo the next Glut is cut by

# ---- Numbers off the designer's message ----
const GENERATOR_SHOCK_PER_TEMPO := 2     # 1 less tempo for every 2 Shock on the target (designer, 2026-12-14; was 5)
const ENERGIZER_HITS := 2
const ENERGIZER_SHOCK := 5               # with each hit
const ENERGIZER_MANA_PER_SHOCK := 1      # 1 less mana per Shock on the target
const BLUE_SHOCK := 5
const BLUE_BURN := 5
const WET_CRIT_PER_SHOCK := 0.02         # +2% crit damage per Shock on the target
const WET_SHOCK := 8
const ATTRACTION_SHOCK := 7
const ATTRACTION_SHOCK_PER_RANGE := 5    # +1 range for every 5 Shock on the enemy
const POLAR_PAIR_RANGE := 2              # the two must be within 2 tiles of each other
const POLAR_PUSH := 3                    # each is thrown 3 tiles from the other
const CURRENT_SHOCK := 7
const PARALYSIS_OVER := 20               # "over 20 Shock"
const PARALYSIS_STUN := 10
const OVERLOAD_SHOCK_PER_STEP := 5       # for every 5 Shock on the target...
const OVERLOAD_DAMAGE_PER_STEP := 3      # ...+3 damage
const OVERLOAD_TEMPO_PER_STEP := 1       # ...and +1 tempo, after it lands
const ABSORBER_SHOCK_PER_BALL := 10
const ABSORBER_MAX_BALLS := 3
const ABSORBER_RANGE := 5                # tiles: the Shock counted, and the balls' reach
const BALL_DAMAGE := 5
const BALL_TEMPO := 5
const BALL_LIFE := 40                    # the balls last 40 tempo
const SPEED_SHOCK_PER_GLUT := 3          # ignore 1 Glut per 3 Shock absorbed


## The Shock an enemy carries right now (0 for anything that is not one).
static func shock_on(target) -> int:
	if target == null or not (target is Object) or not is_instance_valid(target) or not ("shock_stacks" in target):
		return 0
	return maxi(0, int(target.shock_stacks))


static func _alive(target) -> bool:
	return target != null and is_instance_valid(target) and target.has_method("take_damage") \
		and target.get("is_dead") != true


static func _shock(target, amount: int) -> void:
	if _alive(target) and target.has_method("apply_debuff"):
		target.apply_debuff("shock", amount)


# =====================================================================
# Costs and reach that read the TARGET's Shock
# =====================================================================

## The enemy the selected card is being aimed at right now (main keeps it:
## _update_shock_aim), so a card whose numbers read its target's Shock shows
## them on its face as the cursor moves from enemy to enemy.
static var aim_target = null

## Cards whose face follows the aimed enemy: Overload's damage and tempo,
## Generator's tempo, Energizer's mana.
static func reads_target(card: Card) -> bool:
	return card != null and card.card_id in ["overload", "generator", "energizer"]

## Overload's extra damage against `target` (+3 for every 5 Shock on it).
static func overload_bonus(target) -> int:
	return (shock_on(target) / OVERLOAD_SHOCK_PER_STEP) * OVERLOAD_DAMAGE_PER_STEP

## main.get_card_vacuum_values: what the aimed enemy adds to the face's damage.
static func aim_damage_bonus(card: Card) -> int:
	if card == null or card.card_id != "overload":
		return 0
	return overload_bonus(aim_target)

## main.play_selected_card: the tempo the target's Shock takes off or puts
## on the card, read as it is played. Generator costs 1 less for every 2
## Shock (rounded down); Overload 1 more — added after its resolve tick was
## set, so the extra tempo all follows the hit.
static func tempo_delta(card: Card, target) -> int:
	if card == null:
		return 0
	match card.card_id:
		"generator":
			return -(shock_on(target) / GENERATOR_SHOCK_PER_TEMPO)
		"overload":
			return (shock_on(target) / OVERLOAD_SHOCK_PER_STEP) * OVERLOAD_TEMPO_PER_STEP
	return 0


## DeckManager.compute_play_cost: Energizer costs 1 less mana for each Shock
## on the enemy it is aimed at, read as the card is played.
static func mana_cut(card: Card, target) -> int:
	if card == null or card.card_id != "energizer":
		return 0
	return shock_on(target) * ENERGIZER_MANA_PER_SHOCK


## main._is_target_in_card_range: Shocked Attraction reaches 1 further for
## every 5 Shock on the enemy clicked.
static func range_bonus(card: Card, target) -> int:
	if card == null or card.card_id != "shocked_attraction":
		return 0
	return shock_on(target) / ATTRACTION_SHOCK_PER_RANGE


# =====================================================================
# CARD SIDE (Card._execute_card)
# =====================================================================

static func execute(card: Card, target, stats: PlayerStats, buff_mgr: BuffManager,
		damage_reduction_pct: float, self_damage_percent: float) -> void:
	match card.card_id:
		"generator":
			# The Shock it feeds on was paid out in tempo at the play; the
			# hit itself is a plain spell hit.
			if _alive(target):
				NewCardsD._hit(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
		"energizer":
			_energizer(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
		"blue_lightning":
			if _alive(target):
				NewCardsD._hit(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
				_shock(target, BLUE_SHOCK)
				if _alive(target) and target.has_method("apply_debuff"):
					target.apply_debuff("burn", BLUE_BURN)
		"wet_metal":
			_wet_metal(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
		"overload":
			# +3 damage for every 5 Shock on the target, on this hit only.
			if _alive(target):
				var extra: int = overload_bonus(target)
				card.bonus_damage += extra
				NewCardsD._hit(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
				card.bonus_damage -= extra
		"shared_current":
			# One roll (INT, its own crit) for every enemy the current finds;
			# main lands it on them (world_effects).
			card._compute_attack_damage(stats, true, buff_mgr)
		"shocked_attraction", "polarization", "shock_paralysis", "shock_absorber", "speed_force":
			pass  # these need the board: world_effects


## Energizer: two hits on the same target, each its own roll (its own crit),
## each leaving 5 Shock. A target the first hit kills takes no second.
static func _energizer(card: Card, target, stats: PlayerStats, buff_mgr: BuffManager,
		damage_reduction_pct: float, self_damage_percent: float) -> void:
	var total := 0
	for i in range(ENERGIZER_HITS):
		if not _alive(target):
			break
		NewCardsD._hit(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
		total += card.last_damage_dealt
		_shock(target, ENERGIZER_SHOCK)
	card.last_damage_dealt = total


## Wet Metal: the hit's crit damage is raised 2% for each Shock already on
## the target (read before its own 8 land), for this roll only.
static func _wet_metal(card: Card, target, stats: PlayerStats, buff_mgr: BuffManager,
		damage_reduction_pct: float, self_damage_percent: float) -> void:
	if not _alive(target):
		return
	var bonus: float = shock_on(target) * WET_CRIT_PER_SHOCK
	if stats:
		stats.temp_crit_damage_bonus += bonus
	NewCardsD._hit(card, target, stats, buff_mgr, damage_reduction_pct, self_damage_percent)
	if stats:
		stats.temp_crit_damage_bonus = maxf(0.0, stats.temp_crit_damage_bonus - bonus)
	_shock(target, WET_SHOCK)


# =====================================================================
# MAIN SIDE (main._apply_card_world_effects_inner)
# =====================================================================

## True when the card was one of these and is fully handled here.
static func world_effects(main, card: Card, target, mouse_pos: Vector3) -> bool:
	match card.card_id:
		"shocked_attraction":
			_attraction(main, target)
		"polarization":
			_polarization(main, target)
		"shared_current":
			_shared_current(main, card, target, mouse_pos)
		"shock_paralysis":
			_paralysis(main, target)
		"shock_absorber":
			_absorber(main)
		"speed_force":
			_speed_force(main, target)
		_:
			return false
	return true


static func _attraction(main, target) -> void:
	if not (target is Enemy) or not is_instance_valid(target) or target.is_dead:
		return
	# The free tile beside the enemy nearest the caster (Acro-medic's
	# landing rule: the caster's own tile when already beside it).
	var p = main.player
	var landing = NewCardsC.acro_medic_landing_cell(main, p, target)
	if landing == null:
		main.add_battle_log("Shocked Attraction: nowhere to land beside %s." % target.enemy_name, Color(1.0, 0.6, 0.4))
	elif landing != main.grid_manager.world_to_grid(p.position):
		p.blink_to(main._ground_pos(landing))
		main.progression_triggers._trigger_skill_tree_on_displacement()  # a blink is a displacement (Blink, Swap)
	target.apply_debuff("shock", ATTRACTION_SHOCK)
	main.add_battle_log("Shocked Attraction: %d Shock on %s" % [ATTRACTION_SHOCK, target.enemy_name], Color(1.0, 1.0, 0.3))


## Polarization: the clicked enemy and the nearest other enemy within 2
## tiles of it, both carrying Shock, are thrown 3 tiles apart (Enemy.knockback:
## a wall or a unit in the way stops the throw short).
static func polar_partner(main, target):
	if not (target is Enemy) or not is_instance_valid(target) or target.is_dead or shock_on(target) <= 0:
		return null
	var best = null
	var best_d: int = POLAR_PAIR_RANGE + 1
	for e in main.enemy_spawner.get_living_enemies():
		if e == target or not is_instance_valid(e) or shock_on(e) <= 0:
			continue
		var d: int = target._get_cell_distance(e)
		if d < best_d:
			best_d = d
			best = e
	return best


static func _polarization(main, target) -> void:
	var other = polar_partner(main, target)
	if other == null:
		main.add_battle_log("Polarization: it needs two Shocked enemies within %d tiles of each other." % POLAR_PAIR_RANGE, Color(1.0, 0.6, 0.4))
		return
	var a_pos: Vector3 = target.position
	var b_pos: Vector3 = other.position
	LightningFX.arc(main, a_pos, b_pos)
	target.knockback(b_pos, POLAR_PUSH)
	other.knockback(a_pos, POLAR_PUSH)
	main.add_battle_log("Polarization: %s and %s are thrown apart" % [target.enemy_name, other.enemy_name], Color(1.0, 1.0, 0.3))


## Shared Current: the bolt strikes the aimed point and bounces to every
## enemy near it that already carries Shock.
static func _shared_current(main, card: Card, target, mouse_pos: Vector3) -> void:
	var center: Vector3 = main._point_aim(target, mouse_pos)
	LightningFX.thunder(main, center)
	var hit: Array = []
	for e in main.enemy_spawner.get_enemies_in_radius(center, card.aoe_range if card.aoe_range > 0 else 2.0):
		if shock_on(e) > 0:
			hit.append(e)
	for e in hit:
		LightningFX.arc(main, center, e.position)
		e.take_damage(card.last_damage_dealt, true, card.damage_type)
		_shock(e, CURRENT_SHOCK)
	main._apply_misery_spread(hit)
	main.add_battle_log("Shared Current: %d damage and %d Shock to %d Shocked enem%s" % [card.last_damage_dealt, CURRENT_SHOCK,
		hit.size(), "y" if hit.size() == 1 else "ies"], Color(1.0, 1.0, 0.3))


static func _paralysis(main, target) -> void:
	if not (target is Enemy) or not is_instance_valid(target) or target.is_dead:
		return
	if shock_on(target) <= PARALYSIS_OVER:
		main.add_battle_log("Paralysis: %s has %d Shock — it needs more than %d." % [target.enemy_name, shock_on(target), PARALYSIS_OVER], Color(1.0, 0.6, 0.4))
		return
	LightningFX.crackle(main, target.position)
	target.apply_debuff("stun", PARALYSIS_STUN)
	main.add_battle_log("Paralysis: %s is Stunned for %d tempo" % [target.enemy_name, PARALYSIS_STUN], Color(1.0, 1.0, 0.3))


# ---- Shock Absorber ----

static func _sync(p) -> void:
	if p and is_instance_valid(p) and p.has_method("get_buff_manager") and p.get_buff_manager():
		p.get_buff_manager().sync_flag_buffs()


## The enemies a hero's balls can reach, and whose Shock the card counts.
static func _enemies_near(main, p) -> Array:
	var out: Array = []
	for e in main.enemy_spawner.get_living_enemies():
		if is_instance_valid(e) and main.grid_manager.get_distance_in_cells(p.position, e.position) <= ABSORBER_RANGE:
			out.append(e)
	return out


static func _absorber(main) -> void:
	var p = main.player
	var st = p.get_stats()
	# The Shock on every enemy within 5 tiles is absorbed: counted, and gone.
	var total := 0
	for e in _enemies_near(main, p):
		var s: int = shock_on(e)
		if s <= 0:
			continue
		total += s
		LightningFX.arc(main, e.position, p.position)
		e.shock_stacks = 0
		e.debuff_expired.emit(e, "shock")
		e._update_status_indicators()
	var had: int = int(st.get_meta(BALLS, 0))
	var gained: int = total / ABSORBER_SHOCK_PER_BALL
	var now: int = mini(ABSORBER_MAX_BALLS, had + gained)
	if gained > 0:
		st.set_meta(BALLS, now)
		st.set_meta(BALL_LEFT, BALL_LIFE)  # a recast that gains a ball starts the 40 again
		if had == 0:
			st.set_meta(BALL_CLOCK, 0)
		_sync(p)
	main.add_battle_log("Shock Absorber: %d Shock absorbed — %d ball%s of lightning" % [total, now, "" if now == 1 else "s"], Color(1.0, 1.0, 0.3))


## main's tempo tick: every 5 tempo each ball strikes a random enemy within
## 5; after 40 tempo the balls go out.
static func on_tempo(main, amount: int) -> void:
	if amount <= 0:
		return
	for p in main._all_players():
		if not is_instance_valid(p) or not p.has_method("get_stats") or p.get_stats() == null:
			continue
		var st = p.get_stats()
		var balls: int = int(st.get_meta(BALLS, 0))
		if balls <= 0:
			continue
		var clock: int = int(st.get_meta(BALL_CLOCK, 0))
		var left: int = int(st.get_meta(BALL_LEFT, BALL_LIFE))
		for _t in range(amount):
			clock += 1
			left -= 1
			if clock >= BALL_TEMPO:
				clock = 0
				for _i in range(balls):
					var near: Array = _enemies_near(main, p).filter(func(e): return not e.is_hidden())
					if near.is_empty():
						break
					var e = near[randi() % near.size()]
					LightningFX.arc(main, p.position, e.position)
					e.take_damage(BALL_DAMAGE, true, DamageTypes.Type.LIGHTNING)
			if left <= 0:
				break
		if left <= 0:
			clear_stats(st)
		else:
			st.set_meta(BALL_CLOCK, clock)
			st.set_meta(BALL_LEFT, left)
		_sync(p)


static func clear_stats(stats) -> void:
	if stats == null:
		return
	for k in [BALLS, BALL_CLOCK, BALL_LEFT, GLUT_IGNORE]:
		if stats.has_meta(k):
			stats.remove_meta(k)


# ---- Speed Force ----

## All the Shock on the enemy is absorbed; every 3 of it is 1 tempo off the
## caster's next Glut. It waits on the caster (a badge) until a Glut comes.
static func _speed_force(main, target) -> void:
	if not (target is Enemy) or not is_instance_valid(target) or target.is_dead:
		return
	var s: int = shock_on(target)
	if s <= 0:
		main.add_battle_log("Speed Force: %s carries no Shock." % target.enemy_name, Color(1.0, 0.6, 0.4))
		return
	var p = main.player
	LightningFX.arc(main, target.position, p.position)
	target.shock_stacks = 0
	target.debuff_expired.emit(target, "shock")
	target._update_status_indicators()
	var gained: int = s / SPEED_SHOCK_PER_GLUT
	var st = p.get_stats()
	if gained > 0:
		st.set_meta(GLUT_IGNORE, int(st.get_meta(GLUT_IGNORE, 0)) + gained)
		_sync(p)
	main.add_battle_log("Speed Force: %d Shock absorbed — your next Glut is cut by %d tempo" % [s, int(st.get_meta(GLUT_IGNORE, 0))], Color(1.0, 1.0, 0.3))


## main, as a card's Glut is applied: the tempo Speed Force takes off it.
## The whole of what was absorbed goes on this one Glut ("your next Glut"),
## used or not.
static func spend_glut_ignore(p, glut: int) -> int:
	if p == null or not is_instance_valid(p) or p.get_stats() == null or glut <= 0:
		return 0
	var st = p.get_stats()
	var have: int = int(st.get_meta(GLUT_IGNORE, 0))
	if have <= 0:
		return 0
	st.remove_meta(GLUT_IGNORE)
	_sync(p)
	return mini(have, glut)


## BuffManager.sync_flag_buffs: the badge.
static func sync_badges(bm) -> void:
	var st = bm.owner_stats
	var balls: int = int(st.get_meta(BALLS, 0)) if st != null else 0
	var left: int = int(st.get_meta(BALL_LEFT, 0)) if st != null else 0
	bm._sync_generic("shock_absorber", balls > 0, "Shock Absorber",
		"%d ball%s of lightning: every %d tempo each deals %d damage to a random enemy within %d tiles (%d tempo left)" % [balls,
			"" if balls == 1 else "s", BALL_TEMPO, BALL_DAMAGE, ABSORBER_RANGE, left],
		Color(1.0, 0.9, 0.3), left, balls)
	var cut: int = int(st.get_meta(GLUT_IGNORE, 0)) if st != null else 0
	bm._sync_generic("speed_force", cut > 0, "Speed Force",
		"Your next Glut is cut by %d tempo" % cut, Color(1.0, 0.95, 0.4), -1, cut)
