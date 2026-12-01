class_name NewCardsG
extends RefCounted

## New cards, batch G (designer, 2026-12-01) — the Burn cards: Detonate
## Flames, Flame Thrower, Extinguish, Cauterize Wound and Ash to Riches.
## All five resolve on the board, so the shared files only carry:
##   Card._execute_card                    -> a `pass` (nothing card-side)
##   main._apply_card_world_effects_inner  -> world_effects()
##   main's click handler                  -> the enemy pick (Flame Thrower's
##                                            targets) and Cauterize Wound's
##                                            melee reach on an ally
## docs/new_cards/G.md is the reference entry for each card, with the open
## questions. Tests: tests/test_new_cards_g.gd.

const CARD_IDS := ["detonate_flames", "flame_thrower", "extinguish", "cauterize_wound", "ash_to_riches"]

# ---- Numbers off the designer's messages ----
const FLAME_TARGETS := 3                 # choose 3 targets; each gets 1/3 of your Burn
const FLAME_RANGE := 5                   # tiles (none was given)
const EXTINGUISH_BURN_PER_TEMPO := 15    # 1 tempo of smoke per 15 Burn
const SMOKE_RADIUS := 2                  # the Smoke Bomb's cloud
const CAUTERIZE_DAMAGE := 20
const CAUTERIZE_DEBUFFS := 2
const CAUTERIZE_PARTS := 5               # 1/5 of the damage back...
const CAUTERIZE_STEP := 3                # ...every 3 tempo, over 15 tempo
const ASH_JAIL := 30                     # designer, 2026-12-01


static func _alive_enemy(e) -> bool:
	return e != null and is_instance_valid(e) and e is Enemy and not e.is_dead


## Everything `stacks` of Burn would deal if left to burn out: a tick is
## the Burn + 3, and 2 to armor, then 5 Burn is used up (Debuff's Burn rule).
static func burn_total(stacks: int) -> int:
	var total := 0
	var left: int = stacks
	while left > 0:
		total += Debuff.burn_tick_damage(left)
		left -= Debuff.BURN_STACKS_PER_TICK
	return total


## The Burn a hero carries.
static func burn_on_hero(p) -> int:
	if p == null or not is_instance_valid(p) or not p.has_method("get_debuff_manager") or p.get_debuff_manager() == null:
		return 0
	var b = p.get_debuff_manager().get_debuff(Debuff.DebuffType.BURN)
	return int(b.value) if b else 0


static func _clear_enemy_burn(e) -> void:
	e.burn_stacks = 0
	e.debuff_expired.emit(e, "burn")
	e._update_status_indicators()


# =====================================================================
# MAIN SIDE (main._apply_card_world_effects_inner)
# =====================================================================

## True when the card was one of these and is fully handled here.
static func world_effects(main, card: Card, target) -> bool:
	match card.card_id:
		"detonate_flames":
			_detonate(main, target)
		"flame_thrower":
			_flame_thrower(main)
		"extinguish":
			_extinguish(main, target)
		"cauterize_wound":
			_cauterize(main, target)
		"ash_to_riches":
			_ash_to_riches(main, card)
		_:
			return false
	return true


# ---- Detonate Flames ----

static func _detonate(main, target) -> void:
	if not _alive_enemy(target):
		return
	var burn: int = int(target.burn_stacks)
	if burn <= 0:
		main.add_battle_log("Detonate Flames: %s is not burning." % target.enemy_name, Color(1.0, 0.6, 0.4))
		return
	var total: int = burn_total(burn)
	FireTileSprite.burst(main, target.position + Vector3(0, target.BURN_FLAME_Y, 0))
	_clear_enemy_burn(target)
	# Burn's own damage, all at once (a DoT hit: armor soaks it as it does a tick).
	target._dot_hit("Detonate Flames", total, "%d Burn at once" % burn)
	main.add_battle_log("Detonate Flames: %d Burn goes off — %d damage to %s" % [burn, total, target.enemy_name], Color(1.0, 0.5, 0.2))


# ---- Flame Thrower ----

## The enemies Flame Thrower may be turned on: living, seen, within 5 tiles.
static func flame_candidates(main) -> Array:
	var out: Array = []
	for e in main.enemy_spawner.get_living_enemies():
		if is_instance_valid(e) and not e.is_hidden() \
				and main.grid_manager.get_distance_in_cells(main.player.position, e.position) <= FLAME_RANGE:
			out.append(e)
	return out


static func _flame_thrower(main) -> void:
	var p = main.player
	var burn: int = burn_on_hero(p)
	if burn <= 0:
		main.add_battle_log("Flame Thrower: you are not burning — nothing to throw.", Color(1.0, 0.6, 0.4))
		return
	p.get_debuff_manager().remove_debuff(Debuff.DebuffType.BURN)
	var share: int = burn / FLAME_TARGETS
	var pool: Array = flame_candidates(main)
	if share <= 0 or pool.is_empty():
		main.add_battle_log("Flame Thrower: your %d Burn is gone%s." % [burn,
			"" if share > 0 else " (too little to share)"], Color(1.0, 0.5, 0.2))
		return
	if pool.size() <= FLAME_TARGETS:
		for e in pool:
			flame_hit(main, e, share)
		return
	# More than three in reach: the player chooses them, one click each.
	_flame_ask(main, share, FLAME_TARGETS, pool)


static func _flame_ask(main, share: int, left: int, pool: Array) -> void:
	main._pending_enemy_pick = {"what": "Flame Thrower", "allowed": pool,
		"hint": "Flame Thrower: click an enemy within %d tiles (%d to choose)." % [FLAME_RANGE, left],
		"on_pick": func(e): flame_picked(main, e, share, left, pool)}
	main.add_battle_log("Flame Thrower: choose %d more enem%s for %d Burn each." % [left, "y" if left == 1 else "ies", share], Color(1.0, 0.7, 0.3))


## One chosen enemy burns; the rest of the choice follows.
static func flame_picked(main, e, share: int, left: int, pool: Array) -> void:
	flame_hit(main, e, share)
	var rest: Array = pool.filter(func(o): return o != e and _alive_enemy(o))
	if left - 1 > 0 and not rest.is_empty():
		_flame_ask(main, share, left - 1, rest)


static func flame_hit(main, e, share: int) -> void:
	if not _alive_enemy(e):
		return
	FireTileSprite.burst(main, e.position + Vector3(0, e.BURN_FLAME_Y, 0))
	e.apply_debuff("burn", share)
	main.add_battle_log("Flame Thrower: %d Burn on %s" % [share, e.enemy_name], Color(1.0, 0.5, 0.2))


# ---- Extinguish ----

static func _extinguish(main, target) -> void:
	if not _alive_enemy(target):
		return
	var burn: int = int(target.burn_stacks)
	if burn <= 0:
		main.add_battle_log("Extinguish: %s is not burning." % target.enemy_name, Color(1.0, 0.6, 0.4))
		return
	_clear_enemy_burn(target)
	var tempo: int = burn / EXTINGUISH_BURN_PER_TEMPO
	if tempo <= 0:
		main.add_battle_log("Extinguish: %d Burn put out — too little for smoke." % burn, Color(0.75, 0.75, 0.75))
		return
	# The Smoke Bomb's cloud (allies inside go unseen and hold +10% crit),
	# round the enemy, for as long as its Burn bought.
	var gm = main.grid_manager
	var at: Vector3 = gm.snap_to_grid(target.position)
	var center: Vector2i = gm.world_to_grid(at)
	var nodes: Array = []
	for dz in range(-SMOKE_RADIUS, SMOKE_RADIUS + 1):
		for dx in range(-SMOKE_RADIUS, SMOKE_RADIUS + 1):
			if absi(dx) + absi(dz) > SMOKE_RADIUS:
				continue
			# No smoke art in the packs (docs/new_cards/E.md): the Territorial
			# Mark's ground-smoke disc, greyed, as the fog of Thickened Nature.
			var n: Node3D = main._make_mark_smoke_visual(gm.grid_to_world(center + Vector2i(dx, dz)))
			var mat := n.material_override as StandardMaterial3D
			if mat:
				mat.albedo_color = Color(0.55, 0.55, 0.57, 0.55)
				mat.emission = Color(0.45, 0.45, 0.47)
				mat.emission_energy_multiplier = 0.25
			main.add_child(n)
			nodes.append(n)
	main._smoke_zones.append({"position": at, "tempo": tempo, "nodes": nodes})
	main._update_smoke_zones(0)  # whoever already stands in it is covered at once
	main.add_battle_log("Extinguish: %d Burn put out — smoke for %d tempo" % [burn, tempo], Color(0.75, 0.75, 0.75))


# ---- Cauterize Wound ----

static func _cauterize(main, target) -> void:
	var part: int = CAUTERIZE_DAMAGE / CAUTERIZE_PARTS
	if target is Enemy:
		if not _alive_enemy(target):
			return
		target.take_damage(CAUTERIZE_DAMAGE, true, DamageTypes.Type.FIRE)
		if target.is_dead:
			return
		var gone: Array = []
		for rt in main.RELEASE_TENSION_DEBUFFS:
			if gone.size() >= CAUTERIZE_DEBUFFS:
				break
			var v = target.get(rt[1])
			if v == null or int(v) <= 0:
				continue
			target.set(rt[1], 0)
			if rt[2] != "":
				target.set(rt[2], false)
			if rt[1] == "narashimha_tempo":
				target.set("narashimha_heal_cap", -1)
			gone.append(rt[0])
		target._update_status_indicators()
		for i in range(CAUTERIZE_PARTS):
			main.schedule_delayed_effect(CAUTERIZE_STEP * (i + 1), func():
				if _alive_enemy(target):
					target._regenerate(part), "cauterize_wound")
		main.add_battle_log("Cauterize Wound: %d damage to %s%s; it regains %d every %d tempo" % [CAUTERIZE_DAMAGE, target.enemy_name,
			", %s removed" % " and ".join(gone) if not gone.is_empty() else "", part, CAUTERIZE_STEP], Color(1.0, 0.55, 0.3))
		return
	# A hero: yourself or an ally.
	var hero = target if (target is Player and is_instance_valid(target)) else main.player
	var st = hero.get_stats()
	if st == null:
		return
	st.take_damage(CAUTERIZE_DAMAGE, hero.get_debuff_manager(), hero.get_buff_manager(), DamageTypes.Type.FIRE)
	var dm = hero.get_debuff_manager()
	var names: Array = []
	if dm:
		for d in dm.debuffs.slice(0, CAUTERIZE_DEBUFFS):
			names.append(d.debuff_name)
			dm.remove_debuff(d.debuff_type)
	for i in range(CAUTERIZE_PARTS):
		main.schedule_delayed_effect(CAUTERIZE_STEP * (i + 1), func():
			if is_instance_valid(hero) and hero.get_stats() and hero.get_stats().current_health > 0:
				hero.get_stats().heal(part), "cauterize_wound")
	main.add_battle_log("Cauterize Wound: %d damage%s; %d back every %d tempo" % [CAUTERIZE_DAMAGE,
		", %s removed" % " and ".join(names) if not names.is_empty() else "", part, CAUTERIZE_STEP], Color(1.0, 0.55, 0.3))


# ---- Ash to Riches ----

static func _ash_to_riches(main, card: Card) -> void:
	var deck = main.deck_manager
	main.show_hand_multi_picker("Ash to Riches — jail any number of cards (%d tempo), then draw as many" % ASH_JAIL, func(picked: Array):
		ash_settle(main, deck, card, picked))


## Jail the chosen cards, then draw one for each.
static func ash_settle(main, deck, card: Card, picked: Array) -> void:
	var jailed := 0
	for c in picked:
		if c == card or not (c in deck.hand):
			continue
		deck.hand.erase(c)
		c.clear_temp_mods()
		NewCardsB.jail_card(deck, c, ASH_JAIL)
		jailed += 1
	deck.hand_updated.emit()
	for _i in range(jailed):
		deck.draw_card()
	deck.hand_updated.emit()
	main.add_battle_log("Ash to Riches: %d card%s jailed for %d tempo, %d drawn" % [jailed, "" if jailed == 1 else "s", ASH_JAIL, jailed], Color(1.0, 0.7, 0.3))
