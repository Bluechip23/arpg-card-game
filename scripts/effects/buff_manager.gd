class_name BuffManager
extends Node

## Manages buffs on a character (player or enemy)

signal buff_applied(buff: Buff)
signal buffs_changed
## Fired when the owner goes from visible to invisible (a refresh while
## already invisible is not "entering"). Main offers the player the
## invisibility draw on it.
signal invisibility_entered
## Fired when timed buffs tick (their remaining tempo changed, nothing came
## or went): the badges refresh their countdown without rebuilding.
signal buffs_ticked

var buffs: Array[Buff] = []
var owner_stats = null  # PlayerStats - untyped to avoid circular dependency
var owner_node: Node3D
var debuff_manager = null  # DebuffManager - untyped to avoid circular dependency
var approach_armor_per_move: int = 0
var approach_tempo_remaining: int = 0
var understanding_tempo: int = 0  # Delayed crit: when reaches 0, apply a guaranteed Keen roll
var enchanted_quiver_charges: int = 0  # Next N ranged attacks create a free arrow card
var tighten_string_charges: int = 0  # Next N ranged attacks: +3 tempo, +6 dmg, +6 range, +20% crit
var last_crit_hit: bool = false      # Set true when roll_crit succeeds, cleared after checking
var crit_hits: int = 0               # Crits rolled since main last zeroed it (a card's hits each count — Eye Scrape)
var strengthened_hits: int = 0       # Hits that drew a Strengthen bonus, ever (Cyclops Ring reads the change per hit)

func initialize(stats = null, owner: Node3D = null) -> void:
	owner_stats = stats
	owner_node = owner
	buffs.clear()
	# Let the stats find their own buffs on hits that arrive without a buff
	# manager (DoT ticks): Shield of Growth reads it.
	if stats != null and "own_buff_manager" in stats:
		stats.own_buff_manager = self

func connect_debuff_manager(dm) -> void:
	debuff_manager = dm

# ============================================
# ADDING/REMOVING BUFFS
# ============================================

func apply_buff(buff: Buff) -> void:
	# Sphere-grid buff amps: buffs YOU gain arrive stronger (playstyle
	# amplification nodes). Runs before Cleanse so its amp counts too.
	_amp_incoming_buff(buff)

	# Handle Cleanse immediately
	if buff.buff_type == Buff.BuffType.CLEANSE:
		_execute_cleanse(buff.value)
		return

	# Fortify's number is the Regen you had when it began (Living Armor tops
	# Regen back up to it).
	if buff.buff_type == Buff.BuffType.FORTIFY and buff.value <= 0:
		var fort_regen = get_buff(Buff.BuffType.REGEN)
		buff.value = fort_regen.value if fort_regen else 0
		buff._set_name_and_description()

	# Keen by the roll (the old Enlightened) never merges: every application
	# is its own instance with its own % and charges, and the highest % pays
	# out first (see _top_keen_rolls). Merging used to keep the best of both —
	# a 100%x1 on a 30%x5 became five guaranteed crits. Keen on the clock
	# stacks with other timed Keen below.
	if buff.buff_type == Buff.BuffType.KEEN and buff.is_charge_based():
		buffs.append(buff)
		print("[BUFF] Applied: %s %d%% for %s" % [buff.buff_name, buff.value, buff.get_duration_display()])
		buff_applied.emit(buff)
		buffs_changed.emit()
		return

	# Resilient merges only with an instance guarding the same damage type: a
	# typed one and an untyped one (or two different types) live side by side,
	# so a stronger all-damage Resilient never inherits Harden's physical gate.
	# A clock-extending Resilient (Endured Tolerance) is its own instance too:
	# it merges only with its own copies, so it never lends its growing clock
	# to another source's stronger % (Succumb's 20%) nor takes that % over.
	if buff.buff_type == Buff.BuffType.RESILIENT:
		var same_type = _resilient_merge_partner(buff)
		if same_type and buff.extends_on_reapply:
			# Another copy: more time; the % follows the card's current rank.
			same_type.value = maxi(same_type.value, buff.value)
			same_type.duration += buff.duration
			same_type._set_name_and_description()
			print("[BUFF] %s extended (%d tempo)" % [buff.source_name, same_type.duration])
		elif same_type:
			# A stronger resistance replaces a weaker one (a 2% Smithed
			# Excellence must not cap Stone Hide's 10%); the longer clock stays.
			same_type.value = maxi(same_type.value, buff.value)
			same_type.duration = maxi(same_type.duration, buff.duration)
			same_type._set_name_and_description()
			print("[BUFF] %s refreshed (value: %d)" % [buff.buff_name, same_type.value])
		else:
			buffs.append(buff)
			print("[BUFF] Applied: %s for %s" % [buff.buff_name, buff.get_duration_display()])
		buff_applied.emit(buff)
		buffs_changed.emit()
		return

	# Check if buff already exists (refresh or stack). An offensive-reach
	# Strengthen (Circle of Life) and an attacks-only one live side by side.
	var existing = get_buff(buff.buff_type)
	if buff.buff_type == Buff.BuffType.KEEN:
		existing = _timed_keen()
	if buff.buff_type == Buff.BuffType.STRENGTHEN:
		existing = null
		for sb in get_buffs(Buff.BuffType.STRENGTHEN):
			# The Wolf's Howl's aura instance never takes a merge (NewCardsA).
			if sb.offensive_reach == buff.offensive_reach and not sb.has_meta(NewCardsA.HOWL_META):
				existing = sb
				break
	if buff.buff_type == Buff.BuffType.INVISIBLE and existing == null:
		# Deferred so the buff is in place when the handler looks.
		print("[BUFF] Entering invisibility (%s)" % buff.source_name)
		emit_signal.call_deferred("invisibility_entered")
	
	# Timed and per-attack Strengthen meet: the damage stacks and the clock
	# wins (every attack gets it until the timer ends).
	if existing and buff.buff_type == Buff.BuffType.STRENGTHEN \
			and existing.is_charge_based() != buff.is_charge_based():
		existing.value += buff.value
		existing.stacks += 1
		existing.duration = maxi(buff.duration if not buff.is_charge_based() else 0,
			existing.duration if not existing.is_charge_based() else 0)
		existing.charges = -1
		existing._set_name_and_description()
		_recompute_might()
		buff_applied.emit(buff)
		buffs_changed.emit()
		return

	if existing and buff.buff_type == Buff.BuffType.THORNS:
		# Vined Encasing's thorns keep their own shedding rule when they meet
		# ordinary thorns: track the Vined share inside the one buff.
		if existing.decay_by_damage and existing.vined_value <= 0:
			existing.vined_value = existing.value
		if buff.decay_by_damage:
			existing.vined_value += buff.value
			existing.decay_by_damage = true

	if existing:
		# Refresh duration/charges to higher value
		if buff.is_charge_based():
			existing.charges = max(existing.charges, buff.charges)
		else:
			existing.duration = max(existing.duration, buff.duration)
		
		# Stack value for stackable buffs
		if _is_stackable(buff.buff_type):
			existing.stacks += 1
			existing.value += buff.value
			existing._set_name_and_description()

		print("[BUFF] %s refreshed/stacked (value: %d)" % [buff.buff_name, existing.value])
	else:
		buffs.append(buff)
		print("[BUFF] Applied: %s for %s" % [buff.buff_name, buff.get_duration_display()])
	
	_recompute_might()
	buff_applied.emit(buff)
	buffs_changed.emit()

## Sphere-grid amp nodes strengthen matching buffs at application time, so the
## badge, description, and mechanics all agree. Keen's crit amp lives in
## get_keen_crit_chance instead (a value of 100 is the auto-crit flag).
func _amp_incoming_buff(buff: Buff) -> void:
	if owner_stats == null:
		return
	match buff.buff_type:
		Buff.BuffType.HASTE:
			if "sphere_haste_amp" in owner_stats and owner_stats.sphere_haste_amp > 0:
				buff.charges += owner_stats.sphere_haste_amp
				buff._set_name_and_description()
		Buff.BuffType.BLESSED:
			var changed := false
			if "sphere_blessed_draw_amp" in owner_stats and owner_stats.sphere_blessed_draw_amp > 0:
				buff.value += owner_stats.sphere_blessed_draw_amp
				changed = true
			if "sphere_blessed_amp" in owner_stats and owner_stats.sphere_blessed_amp > 0:
				buff.charges += owner_stats.sphere_blessed_amp
				changed = true
			if changed:
				buff._set_name_and_description()
		Buff.BuffType.BRACE:
			if "sphere_brace_amp" in owner_stats and owner_stats.sphere_brace_amp > 0:
				buff.value += owner_stats.sphere_brace_amp
				buff._set_name_and_description()
		Buff.BuffType.STRENGTHEN:
			if "sphere_strengthen_amp" in owner_stats and owner_stats.sphere_strengthen_amp > 0:
				buff.value += owner_stats.sphere_strengthen_amp
				buff._set_name_and_description()
		Buff.BuffType.BOLSTER:
			if "sphere_bolster_amp" in owner_stats and owner_stats.sphere_bolster_amp > 0:
				buff.value += owner_stats.sphere_bolster_amp
				buff._set_name_and_description()
		Buff.BuffType.CLEANSE:
			if "sphere_cleanse_amp" in owner_stats and owner_stats.sphere_cleanse_amp > 0:
				buff.value += owner_stats.sphere_cleanse_amp
		Buff.BuffType.RESILIENT:
			if "sphere_resilient_amp" in owner_stats and owner_stats.sphere_resilient_amp > 0:
				buff.value += owner_stats.sphere_resilient_amp
				buff._set_name_and_description()

func _is_stackable(type: Buff.BuffType) -> bool:
	match type:
		Buff.BuffType.THORNS, Buff.BuffType.REGEN, Buff.BuffType.STRENGTHEN, Buff.BuffType.BOLSTER, \
		Buff.BuffType.KEEN, Buff.BuffType.MIGHT, Buff.BuffType.ATTUNE:
			return true
	return false

## Might (Ragnarok): mirror the summed MIGHT value onto the owner's
## temp_strength_bonus so STR-derived damage picks it up. Called whenever the
## buff list changes.
func _recompute_might() -> void:
	if not owner_stats or not "temp_strength_bonus" in owner_stats:
		return
	var total := 0
	for buff in buffs:
		if buff.buff_type == Buff.BuffType.MIGHT:
			total += buff.value
	owner_stats.temp_strength_bonus = total

## Removes every instance of the type — Keen and Resilient can hold
## several at once, and "lose the buff" means all of them. To drop one spent
## instance use remove_buff_instance.
func remove_buff(type: Buff.BuffType) -> void:
	var removed_any := false
	for i in range(buffs.size() - 1, -1, -1):
		if buffs[i].buff_type == type:
			var removed = buffs[i]
			buffs.remove_at(i)
			removed_any = true
			print("[BUFF] Removed: %s" % removed.buff_name)
	if removed_any:
		_recompute_might()
		buffs_changed.emit()

func remove_buff_instance(buff: Buff) -> void:
	if not buffs.has(buff):
		return
	buffs.erase(buff)
	_recompute_might()
	buffs_changed.emit()
	print("[BUFF] Removed: %s" % buff.buff_name)

## The single buff of a type. For Keen, which keeps separate by-the-roll
## instances, it is the one in charge (_top_keen_rolls) — the one that pays
## out and spends its charges — or, with none, the timed Keen. Resilient
## instances are read by type through get_resilient_percent / get_buffs.
func get_buff(type: Buff.BuffType) -> Buff:
	if type == Buff.BuffType.KEEN:
		var top_keen := _top_keen_rolls()
		return top_keen if top_keen else _timed_keen()
	for buff in buffs:
		if buff.buff_type == type:
			return buff
	return null

## Every live instance of a type, in the order they were applied.
func get_buffs(type: Buff.BuffType) -> Array[Buff]:
	var out: Array[Buff] = []
	for buff in buffs:
		if buff.buff_type == type:
			out.append(buff)
	return out

## The by-the-roll Keen instance with the highest crit %; on a tie, the one
## with fewer charges left, so the stack about to run out is used up first.
func _top_keen_rolls() -> Buff:
	var top: Buff = null
	for buff in buffs:
		if buff.buff_type != Buff.BuffType.KEEN or not buff.is_charge_based():
			continue
		if top == null or buff.value > top.value \
				or (buff.value == top.value and buff.charges < top.charges):
			top = buff
	return top

## The Keen on the clock (timed applications stack into one).
func _timed_keen() -> Buff:
	for buff in buffs:
		if buff.buff_type == Buff.BuffType.KEEN and not buff.is_charge_based():
			return buff
	return null

## The Resilient instance guarding exactly this damage type (-1 = all types).
## Clock-extending instances (Endured Tolerance) are skipped: they stand apart.
func _resilient_of_type(damage_type: int) -> Buff:
	for buff in buffs:
		if buff.buff_type == Buff.BuffType.RESILIENT and buff.damage_type == damage_type \
				and not buff.extends_on_reapply:
			return buff
	return null

## The live Resilient an incoming one folds into, or null when it stands on
## its own. Ordinary ones pair by damage type; a clock-extending one pairs
## only with a clock-extending one from the same source and of the same type.
func _resilient_merge_partner(incoming: Buff) -> Buff:
	if not incoming.extends_on_reapply:
		return _resilient_of_type(incoming.damage_type)
	for buff in buffs:
		if buff.buff_type == Buff.BuffType.RESILIENT and buff.extends_on_reapply \
				and buff.damage_type == incoming.damage_type \
				and buff.source_name == incoming.source_name:
			return buff
	return null

func has_buff(type: Buff.BuffType) -> bool:
	return get_buff(type) != null

# ============================================
# TURN PROCESSING
# ============================================

func process_turn_start() -> Dictionary:
	var result = {
		"health_gained": 0,
		"mana_gained": 0,
		"armor_gained": 0,
		"extra_draws": 0
	}
	
	var depleted: Array[Buff] = []
	for buff in buffs:
		match buff.buff_type:
			Buff.BuffType.REGEN:
				result["health_gained"] += buff.value
				print("[BUFF] Regen heals %d" % buff.value)

			Buff.BuffType.FOCUSED:
				result["mana_gained"] += 10
				print("[BUFF] Focused grants +10 mana")

			Buff.BuffType.BLESSED:
				# Charge-based: the cycle's extra draws burn one charge.
				result["extra_draws"] += buff.value
				print("[BUFF] Blessed grants %d extra draw(s)" % buff.value)
				if buff.use_charge():
					depleted.append(buff)

			Buff.BuffType.SMITH:
				result["armor_gained"] += buff.value
				print("[BUFF] Smith grants %d armor" % buff.value)
	for buff in depleted:
		remove_buff_instance(buff)
	
	# Apply effects
	if owner_stats:
		if result["health_gained"] > 0:
			# Regen ticks are not "actual heals" — ring heal counters skip them.
			owner_stats._passive_heal = true
			owner_stats.heal(result["health_gained"])
			owner_stats._passive_heal = false
		if result["mana_gained"] > 0:
			owner_stats.gain_mana(result["mana_gained"])
		if result["armor_gained"] > 0:
			owner_stats.add_armor(result["armor_gained"])
	
	return result

## Advance timed buff durations by raw tempo. Called on every tempo advance
## (any amount), so durations not divisible by 5 work.
func advance_time(amount: int) -> void:
	if amount <= 0:
		return
	# Tick approach armor-on-move
	if approach_tempo_remaining > 0:
		approach_tempo_remaining -= amount
		if approach_tempo_remaining <= 0:
			approach_tempo_remaining = 0
			approach_armor_per_move = 0
			print("[BUFF] Approach expired")

	# Tick understanding delayed crit
	if understanding_tempo > 0:
		understanding_tempo -= amount
		if understanding_tempo <= 0:
			understanding_tempo = 0
			apply_buff(Buff.create_keen_rolls(100, 1, "Understanding"))
			print("[BUFF] Understanding ready! Next attack will auto-crit")

	var expired: Array[Buff] = []
	for buff in buffs:
		if not buff.is_charge_based():
			# Flag-driven display wrappers (Elixir / GENERIC) have their
			# lifecycle driven by sync_flag_buffs(), not the duration tick.
			if buff.buff_type == Buff.BuffType.ELIXIR or buff.buff_type == Buff.BuffType.GENERIC:
				continue
			if buff.advance_time(amount):
				expired.append(buff)

	for buff in expired:
		# Morphine penalty on expiry: take 2 damage. The temp HP itself lives in
		# the PlayerStats temp-health pool and expires on its own matching timer.
		if buff.buff_type == Buff.BuffType.MORPHINE and owner_stats:
			owner_stats.take_damage(2)
			print("[BUFF] Morphine expired! Took 2 damage")

		# Shield Ready's delayed payload: the promised armor lands when the
		# countdown runs out.
		if buff.buff_type == Buff.BuffType.SHIELD_READY and owner_stats:
			owner_stats.add_armor(buff.value)
			print("[BUFF] Shield Ready! +%d armor lands" % buff.value)

		buffs.erase(buff)
		print("[BUFF] Expired: %s" % buff.buff_name)

	if expired.size() > 0:
		_recompute_might()
		buffs_changed.emit()
	elif not buffs.is_empty() or understanding_tempo > 0:
		buffs_ticked.emit()

func process_turn_end() -> void:
	# Regen and Smith: lose 1 value at end of turn (Smith is "Regen for armor").
	for decay_type in [Buff.BuffType.REGEN, Buff.BuffType.SMITH]:
		var decaying = get_buff(decay_type)
		if decaying:
			decaying.value -= 1
			decaying._set_name_and_description()
			if decaying.value <= 0:
				remove_buff(decay_type)
				print("[BUFF] %s expired (0 stacks remaining)" % decaying.buff_name)
			else:
				print("[BUFF] %s decayed to %d" % [decaying.buff_name, decaying.value])
				buffs_changed.emit()

	# Timed durations no longer tick here — advance_time (above) runs on every
	# raw tempo advance so durations like "3 tempo" work.

	# Keep the flag-driven display buffs in sync with their source state and
	# refresh their shown duration/count.
	sync_flag_buffs()

func sync_flag_buffs() -> void:
	## Surfaces effects that are tracked as raw flags (not real Buffs) as visible
	## badges. Safe to call any time — it adds/updates/removes to match state.
	# Elixir — stack state lives on owner_stats (one stack per poison tick healed).
	var elixir_on: bool = owner_stats != null and "elixir_stacks" in owner_stats and owner_stats.elixir_stacks > 0
	var elixir_window: int = int(owner_stats.elixir_tempo) if owner_stats != null and "elixir_tempo" in owner_stats else 0
	if elixir_window > 0:
		var exw = get_buff(Buff.BuffType.ELIXIR)
		if exw == null:
			exw = Buff.create_elixir(0, "Elixir")
			apply_buff(exw)
		exw.stacks = elixir_window
		exw.description = "Your poison cards heal instead (%d tempo left)" % elixir_window
	elif elixir_on:
		var ex = get_buff(Buff.BuffType.ELIXIR)
		if ex == null:
			ex = Buff.create_elixir(owner_stats.elixir_stacks, "Elixir")
			apply_buff(ex)
		ex.stacks = owner_stats.elixir_stacks
		ex.description = "Your next %d poison ticks heal you instead of dealing damage" % ex.stacks
	elif has_buff(Buff.BuffType.ELIXIR):
		remove_buff(Buff.BuffType.ELIXIR)

	# --- Generic flag effects (raw flags elsewhere, surfaced as display badges) ---
	var has_stats: bool = owner_stats != null

	# Raged Circulation — +30% healing (owner_stats).
	var raged_on: bool = has_stats and "healing_boost_percent" in owner_stats and owner_stats.healing_boost_percent > 0.0
	_sync_generic("raged_circulation", raged_on, "Raged Circulation",
		"Healing and regen are +%d%% effective" % (int(owner_stats.healing_boost_percent * 100) if has_stats else 30),
		Color(0.75, 0.18, 0.20), (owner_stats.healing_boost_tempo if has_stats else 0), 1)

	# Understanding — pending auto-crit countdown (this manager).
	_sync_generic("understanding", understanding_tempo > 0, "Understanding",
		"Your next attack will critically strike", Color(0.25, 0.66, 0.96), understanding_tempo, 1)

	# Approach — armor gained per tile moved (this manager).
	var approach_on: bool = approach_armor_per_move > 0 and approach_tempo_remaining > 0
	_sync_generic("approach", approach_on, "Approach",
		"+%d armor for every tile you move" % approach_armor_per_move,
		Color(0.5, 0.55, 0.6), approach_tempo_remaining, 1)

	# Enchanted Quiver — next N ranged attacks spawn a free arrow (charge-based).
	_sync_generic("enchanted_quiver", enchanted_quiver_charges > 0, "Enchanted Quiver",
		"Next %d ranged attacks create a free arrow card" % enchanted_quiver_charges,
		Color(0.15, 0.68, 0.38), -1, enchanted_quiver_charges)

	# Tighten String — next N ranged attacks buffed (charge-based).
	_sync_generic("tighten_string", tighten_string_charges > 0, "Tighten String",
		"Next %d ranged attacks: +3 tempo, +6 dmg, +6 range, +20%% crit" % tighten_string_charges,
		Color(0.95, 0.77, 0.09), -1, tighten_string_charges)

	# Loaded Die / House Money — next RNG roll boosted (owner_stats).
	var odds_on: bool = has_stats and "next_odds_boost" in owner_stats and owner_stats.next_odds_boost > 0.0
	_sync_generic("loaded_die", odds_on, "Loaded Die",
		"Your next chance roll is +%d%%" % (int(owner_stats.next_odds_boost) if has_stats else 0),
		Color(0.61, 0.35, 0.71), -1, 1)

	# New sheet cards, batch E (Ward of Hallow Glass, The Ledger, the Candle, Stoked Pride).
	NewCardsE.sync_badges(self)
	NewCardsF.sync_badges(self)  # Shock Absorber's balls of lightning
	NewCardsG.sync_badges(self)  # Wielded Flame of Anor's charges, Rolling Flame's clock
	FeverfangCards.sync_badge(self)

func _get_generic(key: String) -> Buff:
	for b in buffs:
		if b.buff_type == Buff.BuffType.GENERIC and b.custom_icon_key == key:
			return b
	return null

func _sync_generic(key: String, present: bool, display_name: String, desc: String, color: Color, tempo: int, count: int) -> void:
	var existing = _get_generic(key)
	if present:
		if existing:
			var ticked: bool = existing.duration != tempo or existing.stacks != max(count, 1)
			existing.duration = tempo
			existing.description = desc
			existing.stacks = max(count, 1)
			if ticked:
				buffs_ticked.emit()
		else:
			# Append directly — apply_buff() matches by buff_type only and would
			# wrongly merge distinct GENERIC badges.
			var buff = Buff.create_generic(key, display_name, desc, color, tempo, count)
			buffs.append(buff)
			buff_applied.emit(buff)
			buffs_changed.emit()
	elif existing:
		buffs.erase(existing)
		buffs_changed.emit()

# ============================================
# COMBAT QUERIES
# ============================================

func get_thorns_damage() -> int:
	var thorns = get_buff(Buff.BuffType.THORNS)
	var fixed: int = 0
	if owner_stats and "maintained_thorns" in owner_stats:
		fixed = owner_stats.maintained_thorns
	return (thorns.value if thorns else 0) + fixed

func on_attacked(attacker) -> void:
	# Sphere grid passive thorns (permanent, doesn't decay)
	var sphere_thorns = 0
	if owner_stats and "sphere_bonus_thorns" in owner_stats:
		sphere_thorns = owner_stats.sphere_bonus_thorns
	if sphere_thorns > 0 and attacker and attacker.has_method("take_damage"):
		attacker.take_damage(sphere_thorns)
		print("[BUFF] Sphere Grid thorns deals %d damage to attacker!" % sphere_thorns)
	# Barbed Exterior (maintained): fixed thorns that never wear down.
	var fixed_thorns = 0
	if owner_stats and "maintained_thorns" in owner_stats:
		fixed_thorns = owner_stats.maintained_thorns
	if fixed_thorns > 0 and attacker and attacker.has_method("take_damage"):
		attacker.take_damage(fixed_thorns)
		print("[BUFF] Barbed Exterior thorns deals %d damage to attacker!" % fixed_thorns)

	# Buff-based thorns (temporary, decays per hit)
	var thorns = get_buff(Buff.BuffType.THORNS)
	if thorns and thorns.value > 0 and attacker and attacker.has_method("take_damage"):
		attacker.take_damage(thorns.value)
		print("[BUFF] Thorns deals %d damage to attacker!" % thorns.value)
		# Lose 1 thorn after each hit. Vined Encasing thorns skip this — they
		# shed via decay_thorns_by_damage instead.
		if thorns.value > _vined_share(thorns):
			thorns.value -= 1
			thorns._set_name_and_description()
			if thorns.value <= 0:
				remove_buff(Buff.BuffType.THORNS)
				print("[BUFF] Thorns expired (0 stacks remaining)")
			else:
				buffs_changed.emit()

## Vined Encasing (Briarhide Plate): "lose X thorns when you receive X damage".
## Called from PlayerStats.take_damage with the post-mitigation damage amount.
func decay_thorns_by_damage(amount: int) -> void:
	if amount <= 0:
		return
	var thorns = get_buff(Buff.BuffType.THORNS)
	if thorns == null or not thorns.decay_by_damage:
		return
	var shed: int = mini(amount, _vined_share(thorns))
	thorns.vined_value = _vined_share(thorns) - shed
	thorns.value -= shed
	if thorns.vined_value <= 0:
		thorns.decay_by_damage = false  # only ordinary thorns are left
	thorns._set_name_and_description()
	if thorns.value <= 0:
		remove_buff(Buff.BuffType.THORNS)
		print("[BUFF] Vined Encasing thorns shredded away")
	else:
		buffs_changed.emit()
		print("[BUFF] Vined Encasing: -%d thorns (%d left)" % [amount, thorns.value])

## The part of a Thorns buff that sheds by damage (Vined Encasing). A Vined
## buff that never met ordinary thorns is all Vined.
func _vined_share(thorns: Buff) -> int:
	if not thorns.decay_by_damage:
		return 0
	return thorns.value if thorns.vined_value <= 0 else mini(thorns.vined_value, thorns.value)

func has_wear_down() -> bool:
	return has_buff(Buff.BuffType.WEAR_DOWN)

func has_armor_break() -> bool:
	return has_buff(Buff.BuffType.ARMOR_BREAK)

func consume_armor_break() -> bool:
	var ab = get_buff(Buff.BuffType.ARMOR_BREAK)
	if ab:
		if ab.use_charge():
			remove_buff(Buff.BuffType.ARMOR_BREAK)
		return true
	return false

func is_invisible() -> bool:
	return has_buff(Buff.BuffType.INVISIBLE)

func has_life_steal() -> bool:
	return has_buff(Buff.BuffType.LIFE_STEAL)

func consume_life_steal(damage_dealt: int) -> int:
	var life_steal = get_buff(Buff.BuffType.LIFE_STEAL)
	if life_steal:
		# value 0 = legacy full-damage heal; value > 0 = percentage of damage
		# (Resourceful Replenish's 5% / 8%).
		var stolen = damage_dealt
		if life_steal.value > 0:
			stolen = max(1, floori(damage_dealt * life_steal.value / 100.0))
		if life_steal.use_charge():
			remove_buff(Buff.BuffType.LIFE_STEAL)
		if owner_stats:
			# Player stats funnel life steal through apply_life_steal (Sanguine
			# Barrier keystone may convert it to temp HP); enemies just heal.
			if owner_stats.has_method("apply_life_steal"):
				owner_stats.apply_life_steal(stolen)
			else:
				owner_stats.heal(stolen)
			print("[BUFF] Life Steal recovered %d!" % stolen)
		return stolen
	return 0

func get_strengthen_bonus() -> int:
	var total := 0
	for st in get_buffs(Buff.BuffType.STRENGTHEN):
		total += st.value
	return total

func consume_strengthen() -> int:
	# Returns the bonus and uses a charge of each Strengthen that applies.
	# Strengthen is "+X on your next attacks" (designer, 2026-10-30): a spell
	# neither gains nor spends it — except Circle of Life's, which is for
	# offensive cards (offensive_reach). A card that is not offensive at all
	# (a damaging utility without the rider) touches none.
	var armed: bool = owner_stats and "st_pre_attack_armed" in owner_stats and owner_stats.st_pre_attack_armed
	if armed and not owner_stats.st_pre_attack_is_offensive:
		return 0
	var attack_ok: bool = not armed or owner_stats.st_pre_attack_is_attack
	var bonus := 0
	for strengthen in get_buffs(Buff.BuffType.STRENGTHEN):
		if not attack_ok and not strengthen.offensive_reach:
			continue
		bonus += strengthen.value
		if strengthen.use_charge():
			remove_buff_instance(strengthen)
	if bonus > 0:
		strengthened_hits += 1
	return bonus

func get_attune_bonus() -> int:
	var attune = get_buff(Buff.BuffType.ATTUNE)
	return attune.value if attune else 0

## Attune: "+X damage on your next N offensive spells". Called once when an
## offensive spell card starts resolving (Card._execute_card); returns the
## bonus for that whole play and spends a charge.
func consume_attune() -> int:
	var attune = get_buff(Buff.BuffType.ATTUNE)
	if attune == null:
		return 0
	var bonus: int = attune.value
	if attune.use_charge():
		remove_buff_instance(attune)
	else:
		attune._set_name_and_description()
		buffs_changed.emit()
	return bonus

func get_keen_crit_chance() -> int:
	# Keen's whole crit %: the timed Keen (stacked) plus the highest live
	# by-the-roll instance (most sources grant 10; rank-scaled ones pass their
	# own). By-the-roll instances never add up — a weaker one waits its turn
	# until the stronger one's charges are spent.
	var timed = _timed_keen()
	var rolls = _top_keen_rolls()
	if timed == null and rolls == null:
		return 0
	# Understanding's delayed auto-crit stores value 100 — a guaranteed crit
	# source stays guaranteed; everything else is the buff's % plus the
	# sphere-grid Keen Amp (once, however many Keen are up).
	if rolls and rolls.value >= 100:
		return 100
	var amp := 0
	if owner_stats and "sphere_keen_amp" in owner_stats:
		amp = int(owner_stats.sphere_keen_amp)
	var total := amp
	if timed:
		total += timed.value
	if rolls:
		total += maxi(1, rolls.value)
	return total

## The whole crit chance (percent) for the next roll. `as_attack` /
## `as_offensive`: -1 reads the armed pre-attack flags, 0/1 overrides them.
func crit_chance(base_crit_chance: int = 0, as_attack: int = -1, as_offensive: int = -1) -> float:
	# Include the character's innate base crit chance (default 5%)
	var innate_crit = 0
	if owner_stats and "base_crit_chance" in owner_stats:
		innate_crit = owner_stats.base_crit_chance
	var sphere_crit = 0.0
	if owner_stats and "sphere_bonus_crit" in owner_stats:
		sphere_crit = owner_stats.sphere_bonus_crit
	if owner_stats and "equipment_crit_bonus" in owner_stats:
		sphere_crit += owner_stats.equipment_crit_bonus
	# Quest choices (the burned shrine) add permanent crit.
	if owner_stats and "quest_crit_bonus" in owner_stats:
		sphere_crit += owner_stats.quest_crit_bonus
	# One-shot on-self crit (Monocle: offensive ranged slotted card)
	if owner_stats and "temp_on_self_crit_bonus" in owner_stats:
		sphere_crit += owner_stats.temp_on_self_crit_bonus
	# Smoke bomb zone: crit while standing in the cloud
	if owner_stats and "aura_crit_bonus" in owner_stats:
		sphere_crit += owner_stats.aura_crit_bonus
	# Exposed Blind Spot: one-time crit bonus from being struck — spent on the
	# next ATTACK roll only (a spell's roll neither gains nor spends it).
	var ebs_crit: float = 0.0
	if owner_stats and "st_exposed_blind_spot_crit" in owner_stats and (owner_stats.st_pre_attack_is_attack if as_attack < 0 else as_attack == 1):
		ebs_crit = float(owner_stats.st_exposed_blind_spot_crit)
	# Redemption (Brad): armed by a heal he performed, spent on this roll —
	# its own number on top of any Keen, never merged into it.
	var rd_crit = 0
	if owner_stats and "st_redemption_crit" in owner_stats and (owner_stats.st_pre_attack_is_offensive if as_offensive < 0 else as_offensive == 1):
		rd_crit = owner_stats.st_redemption_crit
	# Tactician's Eye (WIS keystone): crit chance scaling with cards in hand.
	var hand_crit = 0
	if owner_stats and owner_stats.has_method("get_hand_size_crit_bonus"):
		hand_crit = owner_stats.get_hand_size_crit_bonus()
	var total_chance: float = float(innate_crit + base_crit_chance + get_keen_crit_chance() + int(sphere_crit) + rd_crit + hand_crit) + ebs_crit
	# Scouted (Stephen): the scouted ATTACK auto-crits (armed for attacks only).
	if owner_stats and "st_scouted_crit_active" in owner_stats and owner_stats.st_scouted_crit_active:
		total_chance += 100.0
	return total_chance

## The next crit roll (0..100), drawn ahead of the hit so the damage preview
## can say whether the coming hit crits (the d20 over the enemy). -1 = not
## drawn yet. roll_crit spends it, so the preview and the hit always agree.
var _next_crit_roll: float = -1.0

func peek_crit_roll() -> float:
	if _next_crit_roll < 0.0:
		_next_crit_roll = randf() * 100.0
	return _next_crit_roll

## Whether the next roll_crit would crit for a card of this shape, spending
## nothing. `is_attack` / `is_offensive` stand in for the pre-attack flags a
## played card arms (Exposed Blind Spot, Redemption) before it rolls.
func will_crit(base_crit_chance: int = 0, is_attack: bool = true, is_offensive: bool = true) -> bool:
	var chance := crit_chance(base_crit_chance, 1 if is_attack else 0, 1 if is_offensive else 0)
	return chance > 0.0 and peek_crit_roll() < chance

func roll_crit(base_crit_chance: int = 0) -> bool:
	var total_chance: float = crit_chance(base_crit_chance)
	var ebs_crit: float = 0.0
	if owner_stats and "st_exposed_blind_spot_crit" in owner_stats and owner_stats.st_pre_attack_is_attack:
		ebs_crit = float(owner_stats.st_exposed_blind_spot_crit)
	var rd_crit = 0
	if owner_stats and "st_redemption_crit" in owner_stats and owner_stats.st_pre_attack_is_offensive:
		rd_crit = owner_stats.st_redemption_crit
	if total_chance <= 0.0:
		return false

	# A continuous roll so fractional sources (Exposed Blind Spot's 1.25%/card)
	# count exactly as written.
	var roll: float = peek_crit_roll()
	_next_crit_roll = -1.0
	var is_crit = roll < total_chance

	# Consume Exposed Blind Spot bonus after an attack's roll (win or lose)
	if ebs_crit > 0.0 and owner_stats:
		owner_stats.st_exposed_blind_spot_crit = 0.0
	if rd_crit > 0 and owner_stats:
		owner_stats.st_redemption_crit = 0

	# Keen by the roll is "+X% crit for the next Y rolls": every crit roll
	# spends a charge, crit or not. (Consuming only on successful crits let
	# the buff outlast its stated count ~3x.) Only the instance that paid out
	# — the highest % — spends; the others keep their charges for later, and
	# Keen on the clock spends nothing.
	var keen_rolls = _top_keen_rolls()
	if keen_rolls:
		if keen_rolls.use_charge():
			remove_buff_instance(keen_rolls)
		else:
			keen_rolls._set_name_and_description()
			buffs_changed.emit()

	if is_crit:
		print("[BUFF] CRITICAL HIT! (rolled %.1f < %.2f)" % [roll, total_chance])
		last_crit_hit = true
		crit_hits += 1

	return is_crit

func get_bolster_bonus() -> int:
	var bolster = get_buff(Buff.BuffType.BOLSTER)
	return bolster.value if bolster else 0

func consume_bolster() -> int:
	# Called when gaining armor - returns bonus and uses a charge
	var bolster = get_buff(Buff.BuffType.BOLSTER)
	if bolster:
		var bonus = bolster.value
		if bolster.use_charge():
			remove_buff(Buff.BuffType.BOLSTER)
		return bonus
	return 0

# ============================================
# MOVEMENT QUERIES
# ============================================

func get_haste_bonus() -> int:
	var haste = get_buff(Buff.BuffType.HASTE)
	return haste.value if haste else 0

func consume_haste() -> void:
	# One charge per move action, Flash moves included.
	var haste = get_buff(Buff.BuffType.HASTE)
	if haste == null:
		return
	if haste.use_charge():
		remove_buff_instance(haste)
	else:
		haste._set_name_and_description()
		buffs_changed.emit()

# ============================================
# POISONED BLOOD (heal cards deal damage; one charge per converted heal)
# ============================================

func has_poisoned_blood() -> bool:
	return has_buff(Buff.BuffType.POISONED_BLOOD)

func consume_poisoned_blood() -> void:
	var pb = get_buff(Buff.BuffType.POISONED_BLOOD)
	if pb and pb.use_charge():
		remove_buff(Buff.BuffType.POISONED_BLOOD)

func on_movement(tiles: int) -> int:
	var armor_gained = 0
	if approach_armor_per_move > 0 and approach_tempo_remaining > 0:
		armor_gained = approach_armor_per_move * tiles
		if owner_stats:
			owner_stats.add_armor(armor_gained)
			print("[BUFF] Approach grants %d armor from movement" % armor_gained)
	return armor_gained

# ============================================
# ARMOR QUERIES
# ============================================

func should_ignore_armor_decay() -> bool:
	return has_buff(Buff.BuffType.FORTIFY)

# ============================================
# DRAW QUERIES
# ============================================

# ============================================
# CLEANSE
# ============================================

func _execute_cleanse(count: int) -> void:
	if not debuff_manager:
		print("[BUFF] Cleanse failed - no debuff manager connected")
		return
	
	var removed = 0
	var debuffs_to_remove = debuff_manager.debuffs.duplicate()
	debuffs_to_remove.shuffle()  # Random order
	
	for i in range(min(count, debuffs_to_remove.size())):
		var debuff = debuffs_to_remove[i]
		debuff_manager.remove_debuff(debuff.debuff_type)
		removed += 1
	
	print("[BUFF] Cleanse removed %d debuff(s)" % removed)

# ============================================
# DISPLAY
# ============================================

# ============================================
# DAMAGE REDUCTION QUERIES (Brace, Resilient)
# ============================================

func consume_brace(damage_type: int = -1) -> int:
	# Returns percent damage reduction and uses charge. A typed Brace (Parry =
	# Physical) waits for a hit of its type.
	var brace = get_buff(Buff.BuffType.BRACE)
	if brace and brace.damage_type != -1 and damage_type != -1 and brace.damage_type != damage_type:
		return 0
	if brace:
		var percent = brace.value
		if brace.use_charge():
			remove_buff(Buff.BuffType.BRACE)
		return percent
	return 0

func get_resilient_percent(damage_type: int = -1) -> int:
	# The best live instance that covers this hit: an untyped Resilient covers
	# everything, a typed one (Harden = Physical) only its own type. A hit of
	# unknown type is met by any instance, as before. Instances never add up.
	var best := 0
	for resilient in buffs:
		if resilient.buff_type != Buff.BuffType.RESILIENT:
			continue
		if resilient.damage_type != -1 and damage_type != -1 and resilient.damage_type != damage_type:
			continue
		best = maxi(best, resilient.value)
	return best

func calculate_damage_reduction(incoming_damage: int, damage_type: int = -1) -> int:
	# Calculate total damage after Resilient and Brace
	var damage = incoming_damage

	# Resilient: percentage reduction first (turn-based, always active while buff exists)
	var resilient_percent = get_resilient_percent(damage_type)
	if resilient_percent > 0:
		var reduction = floori(damage * resilient_percent / 100.0)
		damage -= reduction
		print("[BUFF] Resilient reduces damage by %d%% (%d)" % [resilient_percent, reduction])

	# Brace: percentage reduction second (charge-based, consumes a charge)
	var brace_percent = consume_brace(damage_type)
	if brace_percent > 0:
		var reduction = floori(damage * brace_percent / 100.0)
		damage -= reduction
		print("[BUFF] Brace reduces damage by %d%% (%d)" % [brace_percent, reduction])

	return max(0, damage)
	
# ============================================
# TEMPO QUERIES (Steady)
# ============================================

func consume_steady() -> bool:
	# Returns true if Steady was active and consumed
	var steady = get_buff(Buff.BuffType.STEADY)
	if steady:
		if steady.use_charge():
			remove_buff(Buff.BuffType.STEADY)
		return true
	return false

# ============================================
# DEMONIC RAGE (mana costs use health instead)
# ============================================

func has_demonic_rage() -> bool:
	return has_buff(Buff.BuffType.DEMONIC_RAGE)

func consume_demonic_rage() -> bool:
	# Consume one charge. Returns true if buff was active.
	var dr = get_buff(Buff.BuffType.DEMONIC_RAGE)
	if dr:
		if dr.use_charge():
			remove_buff(Buff.BuffType.DEMONIC_RAGE)
		return true
	return false
