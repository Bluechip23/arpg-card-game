class_name NewCardsF
extends RefCounted

## New cards, batch F (designer, 2026-12-01) — the Shock cards: Generator,
## Energizer, Blue Lightning, Wet Metal and Shocked Attraction. Shock is "an
## amplifier for the other cards in your hand"; these are the cards that
## feed it and feed on it. The shared files only carry one-line hooks into
## here:
##   Card._execute_card                  -> execute()        (the hits, the Shock)
##   DeckManager.compute_play_cost       -> mana_cut()       (Energizer)
##   main.play_selected_card             -> tempo_cut()      (Generator)
##   main._is_target_in_card_range       -> range_bonus()    (Shocked Attraction)
##   main._apply_card_world_effects_inner -> world_effects() (Shocked Attraction's blink)
## docs/new_cards/F.md is the reference entry for each card, with the open
## questions. Tests: tests/test_new_cards_f.gd.

const CARD_IDS := ["generator", "energizer", "blue_lightning", "wet_metal", "shocked_attraction"]

# ---- Numbers off the designer's message ----
const GENERATOR_SHOCK_PER_TEMPO := 5     # 1 less tempo for every 5 Shock on the target
const ENERGIZER_HITS := 2
const ENERGIZER_SHOCK := 5               # with each hit
const ENERGIZER_MANA_PER_SHOCK := 1      # 1 less mana per Shock on the target
const BLUE_SHOCK := 5
const BLUE_BURN := 5
const WET_CRIT_PER_SHOCK := 0.02         # +2% crit damage per Shock on the target
const WET_SHOCK := 8
const ATTRACTION_SHOCK := 7
const ATTRACTION_SHOCK_PER_RANGE := 5    # +1 range for every 5 Shock on the enemy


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

## main.play_selected_card: Generator costs 1 less tempo for every 5 Shock on
## the enemy it is aimed at (rounded down), read as the card is played.
static func tempo_cut(card: Card, target) -> int:
	if card == null or card.card_id != "generator":
		return 0
	return shock_on(target) / GENERATOR_SHOCK_PER_TEMPO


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
		"shocked_attraction":
			pass  # the blink needs the board: world_effects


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
static func world_effects(main, card: Card, target) -> bool:
	if card.card_id != "shocked_attraction":
		return false
	if not (target is Enemy) or not is_instance_valid(target) or target.is_dead:
		return true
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
	return true
