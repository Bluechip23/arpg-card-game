class_name ProgressionTriggers
extends Node

## Handles all sphere grid node unlocks, skill tree passive triggers,
## and constellation/sphere passive effects.
## Extracted from main.gd to reduce god-object complexity.

var main  # Reference to the Main scene node

## Blood Hunter (sphere constellation): Bleed stacks per proc (the 4 its
## old Poison stand-in applied).
const BLOOD_HUNTER_BLEED := 4

func init(main_ref) -> void:
	main = main_ref

func _hero() -> Player:
	## The hero the progression screen is showing: sphere nodes, constellations
	## and stat allocations land on them (Player 2 in co-op when their tab is
	## up), not on whoever holds the controls.
	if main.has_method("progression_player"):
		return main.progression_player()
	return main.player

func _on_sphere_grid_node_unlocked(node_id: int) -> void:
	## Called when the player unlocks a node on the sphere grid.
	## Applies the node's effect to the character immediately.
	var grid = main.sphere_grid_ui.sphere_grid
	var node = grid.get_node_by_id(node_id)
	if not node:
		return
	_apply_sphere_grid_node(node)

func _apply_sphere_grid_node(node) -> void:
	## Applies a single sphere grid node's effect to the character.
	var stats = _hero().get_stats()
	if not stats:
		return

	match node.node_type:
		SphereGrid.NodeType.NULL_NODE:
			pass  # Connective tissue: the path itself is the purchase.

		SphereGrid.NodeType.KEYSTONE:
			match node.keystone_id:
				"det_vitality":
					stats.keystone_det_vitality = true
					stats.refresh_det_vitality()
					main.add_battle_log("Keystone: Bulwark Soul — +2 max HP per DET", Color(1.0, 0.85, 0.4))
				"dex_ranged":
					stats.keystone_dex_ranged = true
					main.add_battle_log("Keystone: Deadeye Form — ranged damage scales with DEX", Color(1.0, 0.85, 0.4))
				"det_floor":
					stats.keystone_det_floor = true
					stats.recalculate_derived_stats()
					main.add_battle_log("Keystone: Unbroken Will — low health can't drop your stats below half", Color(1.0, 0.85, 0.4))
				"det_amplify":
					stats.keystone_det_amplify = true
					stats.recalculate_derived_stats()
					main.add_battle_log("Keystone: Wild Abandon — Determination's swings are amplified", Color(1.0, 0.85, 0.4))
				"dex_twin_strike":
					stats.keystone_dex_twin_strike = true
					main.add_battle_log("Keystone: Flurry Form — Dexterity procs strike twice, attacks hit lighter", Color(1.0, 0.85, 0.4))
				"dex_flat_damage":
					stats.keystone_dex_flat_damage = true
					main.add_battle_log("Keystone: Killing Rhythm — Dexterity procs become bonus attack damage", Color(1.0, 0.85, 0.4))
				"flash_strike":
					stats.keystone_flash_strike = true
					main._update_flash_button()
					main.add_battle_log("Keystone: Flash Cut — Sidestep now strikes instead of blocks", Color(1.0, 0.85, 0.4))
				"str_weight_basic":
					stats.keystone_str_weight_basic = true
					main.add_battle_log("Keystone: Weighted Strikes — one-handed weapon heft feeds basic attacks", Color(1.0, 0.85, 0.4))
				"str_light_slot":
					stats.keystone_str_light_slot = true
					if stats.str_light_slot_type < 0:
						stats.set_str_light_slot(ItemData.ItemType.CHEST)
					main.add_battle_log("Keystone: Balanced Load — a chosen slot weighs 10% less", Color(1.0, 0.85, 0.4))
				"wis_empty_draw":
					stats.keystone_wis_empty_draw = true
					main.add_battle_log("Keystone: Quick Study — auto-draw a card when your hand empties", Color(1.0, 0.85, 0.4))
				"wis_hand_crit":
					stats.keystone_wis_hand_crit = true
					main.add_battle_log("Keystone: Tactician's Eye — crit chance rises with cards in hand", Color(1.0, 0.85, 0.4))
				"int_regen_armor":
					stats.keystone_int_regen_armor = true
					main.add_battle_log("Keystone: Arcane Ward — mana regen grants armor equal to half your INT", Color(1.0, 0.85, 0.4))
				"int_spell_proc":
					stats.keystone_int_spell_proc = true
					main.add_battle_log("Keystone: Arcane Echo — spells may echo bonus damage to a random enemy", Color(1.0, 0.85, 0.4))
				"lifesteal_temp_hp":
					stats.keystone_lifesteal_temp_hp = true
					main.add_battle_log("Keystone: Sanguine Barrier — life steal grants temp HP instead of healing", Color(1.0, 0.85, 0.4))
				"armor_temp_hp":
					stats.keystone_armor_temp_hp = true
					main.add_battle_log("Keystone: Living Bulwark — armor gains become temp HP", Color(1.0, 0.85, 0.4))
				"mana_blood":
					stats.keystone_mana_blood = true
					main.add_battle_log("Keystone: Arcane Blood — damage is shared between health and mana", Color(1.0, 0.85, 0.4))
				"det_mana":
					stats.keystone_det_mana = true
					stats.recalculate_derived_stats()
					main.add_battle_log("Keystone: Willspring — Determination now swings with your mana, not your health", Color(1.0, 0.85, 0.4))
				_:
					print("[SPHERE] Unknown keystone id: %s" % node.keystone_id)

		SphereGrid.NodeType.STAT_BONUS:
			var parsed = _parse_stat_label(node.label)
			if parsed.size() > 0:
				stats.apply_sphere_grid_stat(parsed["stat"], parsed["value"])
				main.add_battle_log("Sphere Grid: %s" % node.label, Color(0.4, 0.6, 1.0))

		SphereGrid.NodeType.HEALTH:
			var amount = _parse_numeric_value(node.label)
			if amount > 0:
				stats.apply_sphere_grid_health(amount)
				main.add_battle_log("Sphere Grid: Max HP +%d" % amount, Color(0.9, 0.2, 0.2))

		SphereGrid.NodeType.MANA:
			var amount = _parse_numeric_value(node.label)
			if amount > 0:
				stats.apply_sphere_grid_mana(amount)
				main.add_battle_log("Sphere Grid: Max Mana +%d" % amount, Color(0.2, 0.5, 1.0))

		SphereGrid.NodeType.FREE_STAT:
			# Banks freely-allocatable stat points, exactly like a level-up. The
			# player spends them on the stat screen. Amount is read from the label
			# ("+3 Stats"), defaulting to 3.
			var amount = _parse_numeric_value(node.label)
			if amount <= 0:
				amount = 3
			stats.grant_stat_points(amount)
			main.add_battle_log("Sphere Grid: +%d stat points to allocate" % amount, Color(0.75, 0.6, 1.0))
			if main.has_method("_refresh_hud_notifications"):
				main._refresh_hud_notifications()

		SphereGrid.NodeType.COMBAT_BONUS:
			stats.apply_sphere_grid_combat_bonus(node.label, node.description)
			main.add_battle_log("Sphere Grid: %s" % node.label, Color(0.9, 0.7, 0.2))

		SphereGrid.NodeType.PASSIVE:
			var passive = _parse_passive_description(node.description, node.id)
			if passive.size() > 0:
				stats.add_sphere_grid_passive(passive)
				main.add_battle_log("Sphere Grid: %s" % node.description, Color(0.9, 0.5, 0.2))

		SphereGrid.NodeType.CULLING_STONE:
			var inventory = _hero().get_inventory()
			if inventory:
				inventory.culling_stones += 1
				main.add_battle_log("Sphere Grid: Obtained Culling Stone!", Color(0.8, 0.5, 1.0))

		SphereGrid.NodeType.FEATHER:
			# Retired node type (old saves): pays out as a Culling Stone.
			var inventory = _hero().get_inventory()
			if inventory:
				inventory.culling_stones += 1
				main.add_battle_log("Sphere Grid: Obtained Culling Stone!", Color(0.8, 0.5, 1.0))

	print("[MAIN] Sphere grid node %d applied: [%s] %s" % [node.id, SphereGrid.NodeType.keys()[node.node_type], node.label])

func _apply_all_unlocked_sphere_nodes() -> void:
	## Applies all already-unlocked sphere grid nodes to the character.
	## Called after character selection to sync grid state.
	var grid = main.sphere_grid_ui.sphere_grid
	if not grid:
		return
	for node in grid.get_all_nodes():
		if node.unlocked and node.node_type != SphereGrid.NodeType.START:
			_apply_sphere_grid_node(node)

func _parse_stat_label(label: String) -> Dictionary:
	## Parses labels like "STR +3" → { "stat": "strength", "value": 3 }
	var stat_map = {
		"STR": "strength",
		"DEX": "dexterity",
		"INT": "intelligence",
		"WIS": "wisdom",
		"AGI": "agility",
		"DET": "determination",
	}
	for abbr in stat_map:
		if label.begins_with(abbr):
			var value = _parse_numeric_value(label)
			if value > 0:
				return { "stat": stat_map[abbr], "value": value }
	return {}

func _parse_numeric_value(label: String) -> int:
	## Extracts the first integer from a label like "HP +10" or "Mana +5"
	var regex = RegEx.new()
	regex.compile("\\+(\\d+)")
	var result = regex.search(label)
	if result:
		return int(result.get_string(1))
	# Try without + sign
	regex.compile("(\\d+)")
	result = regex.search(label)
	if result:
		return int(result.get_string(1))
	return 0

func _parse_passive_description(desc: String, node_id: int) -> Dictionary:
	## Parses passive descriptions like "On kill: heal 1 HP" into structured data.
	## Returns { "node_id": int, "trigger": String, "effect": String, "value": float, "chance": float }
	var passive: Dictionary = { "node_id": node_id, "trigger": "", "effect": "", "value": 0, "chance": 1.0 }

	# Extract trigger (everything before the colon)
	var colon_idx = desc.find(":")
	if colon_idx < 0:
		return {}

	var trigger_part = desc.substr(0, colon_idx).strip_edges().to_lower()
	var effect_part = desc.substr(colon_idx + 1).strip_edges().to_lower()

	# Map trigger text to trigger ID
	var trigger_map = {
		"on kill": "on_kill",
		"on card play": "on_card_play",
		"on move": "on_move",
		"on cycle": "on_cycle",
		"on tempo cycle": "on_tempo_cycle",
		"on attack": "on_attack",
		"on dodge": "on_dodge",
		"on heal": "on_heal",
		"on block": "on_block",
		"on crit": "on_crit",
		"on spell cast": "on_spell_cast",
		"on discard": "on_discard",
		"on draw": "on_draw",
	}

	for text in trigger_map:
		if trigger_part == text:
			passive["trigger"] = trigger_map[text]
			break

	if passive["trigger"] == "":
		return {}

	# Check for percentage chance (e.g., "5% draw extra" or "10% apply bleed").
	# NOT for magnitude percentages: "deal 50% bonus" and "overheal becomes
	# 200% armor" use % as an amount — stripping it would eat the effect.
	var chance_regex = RegEx.new()
	chance_regex.compile("(\\d+)%\\s*(.*)")
	var chance_match = chance_regex.search(effect_part)
	if chance_match and "bonus" not in effect_part and "overheal" not in effect_part:
		passive["chance"] = float(chance_match.get_string(1)) / 100.0
		effect_part = chance_match.get_string(2)

	# Parse the effect and value
	var value_regex = RegEx.new()
	value_regex.compile("(\\d+)")
	var value_match = value_regex.search(effect_part)
	if value_match:
		passive["value"] = int(value_match.get_string(1))

	# Categorize the effect.
	# Enemy-targeted and "costs 0" checks must come BEFORE the generic
	# armor/draw/damage checks (otherwise "all enemies -1 armor" reads as player
	# armor, and "draw costs 0" reads as a draw).
	if "enem" in effect_part and "armor" in effect_part:
		passive["effect"] = "enemy_armor_reduce"
	elif "enem" in effect_part and "damage" in effect_part:
		passive["effect"] = "aoe_damage"
	elif "costs 0" in effect_part or "cost 0" in effect_part:
		passive["effect"] = "free_draw"
	elif "overheal" in effect_part:
		# Must beat the generic "heal" checks — "overheal" contains "heal".
		passive["effect"] = "overheal_armor"
	elif "bonus" in effect_part:
		passive["effect"] = "bonus_damage"
	elif "heal" in effect_part and "hp" in effect_part:
		passive["effect"] = "heal"
	elif "heal" in effect_part:
		passive["effect"] = "heal"
	elif "draw" in effect_part:
		passive["effect"] = "draw_card"
	elif "armor" in effect_part:
		passive["effect"] = "gain_armor"
	elif "mana" in effect_part and "regen" in effect_part:
		passive["effect"] = "regen_mana"
	elif "refund" in effect_part:
		# Must beat the generic mana branch — "refund full mana cost" is a
		# refund, not a flat gain (a flat gain of 0, as it happens).
		passive["effect"] = "refund_mana"
	elif "mana" in effect_part and "gain" in effect_part:
		passive["effect"] = "gain_mana"
	elif "mana" in effect_part:
		passive["effect"] = "gain_mana"
	elif "bleed" in effect_part:
		passive["effect"] = "apply_bleed"
	elif "tempo" in effect_part:
		passive["effect"] = "gain_tempo"
	elif "cleanse" in effect_part:
		passive["effect"] = "cleanse_debuff"
	elif "reflect" in effect_part:
		passive["effect"] = "reflect_damage"
	elif "bonus" in effect_part and "damage" in effect_part:
		passive["effect"] = "bonus_damage"
	elif "deal" in effect_part and "damage" in effect_part:
		passive["effect"] = "deal_damage"
	elif "stun" in effect_part:
		passive["effect"] = "stun_enemy"
	elif "counterattack" in effect_part:
		passive["effect"] = "counterattack"
	elif "haste" in effect_part:
		passive["effect"] = "gain_haste"
	elif "empower" in effect_part:
		passive["effect"] = "gain_empower"
	elif "double cast" in effect_part:
		passive["effect"] = "double_cast"
	elif "refund" in effect_part:
		passive["effect"] = "refund_mana"
	elif "return" in effect_part:
		passive["effect"] = "return_to_hand"
	elif "cost" in effect_part and "less" in effect_part:
		passive["effect"] = "reduce_cost"
	elif "freeze" in effect_part:
		passive["effect"] = "freeze_enemy"
	elif "overheal" in effect_part:
		passive["effect"] = "overheal_armor"
	elif "costs 0" in effect_part:
		passive["effect"] = "free_draw"
	else:
		passive["effect"] = effect_part  # Store raw text as fallback

	# Secondary "... and N mana" rider when the primary effect isn't itself mana
	# (e.g. "draw 2 cards and gain 2 mana", "gain 2 armor and 1 mana").
	if passive["effect"] not in ["gain_mana", "regen_mana"] and "mana" in effect_part:
		var mana_regex = RegEx.new()
		mana_regex.compile("(\\d+)\\s*mana")
		var mm = mana_regex.search(effect_part)
		if mm:
			passive["mana_bonus"] = int(mm.get_string(1))

	passive["description"] = desc
	return passive

# ============================================
# CONSTELLATION COMPLETION
# ============================================

var _active_constellations: Array[String] = []  # IDs of completed constellations

func _on_constellation_completed(constellation_id: String) -> void:
	## Called when the player completes a constellation on the sphere grid.
	var grid = main.sphere_grid_ui.sphere_grid
	var c = grid.get_constellation(constellation_id)
	if not c:
		return

	if constellation_id not in _active_constellations:
		_active_constellations.append(constellation_id)
	_apply_constellation_bonus(constellation_id)
	main.add_battle_log("CONSTELLATION COMPLETE: %s" % c.name, c.color)
	main.add_battle_log("Bonus: %s" % c.bonus_description, Color(0.9, 0.85, 0.5))
	print("[MAIN] Constellation completed: %s — %s" % [c.name, c.bonus_description])

func _on_constellation_replaced(old_id: String, _new_id: String) -> void:
	## Called when a constellation is replaced by a new one. Removes old bonuses.
	var stats = _hero().get_stats()
	if not stats:
		return

	# Remove the old constellation from active list
	_active_constellations.erase(old_id)

	# Remove sphere grid passives associated with this constellation
	var passives_to_remove: Array[int] = []
	for i in range(stats.sphere_grid_passives.size() - 1, -1, -1):
		var passive = stats.sphere_grid_passives[i]
		var desc: String = passive.get("description", "")
		var grid = main.sphere_grid_ui.sphere_grid
		var old_c = grid.get_constellation(old_id)
		if old_c and old_c.name in desc:
			stats.sphere_grid_passives.remove_at(i)

	# Reverse stat bonuses for constellations that granted direct stats
	match old_id:
		"mind_weaver":
			stats.sphere_bonus_mana -= 30
			stats.max_mana -= 30
			stats.current_mana = min(stats.current_mana, stats.get_available_max_mana())
			stats.mana_changed.emit(stats.current_mana, stats.max_mana)
		"windwalker":
			stats.sphere_bonus_agility -= 5
			stats.base_agility -= 5
			stats.recalculate_derived_stats()
		"storm_runner":
			stats.sphere_bonus_agility -= 5
			stats.base_agility -= 5
			stats.recalculate_derived_stats()
		"unyielding":
			stats.sphere_bonus_determination -= 2
			stats.determination -= 2
			stats.recalculate_derived_stats()
		"iron_bastion":
			stats.sphere_bonus_armor -= 5
		"natures_grace":
			stats.sphere_bonus_regen -= 2
			stats.sphere_bonus_heal_power -= 5

	stats.stats_updated.emit()
	var grid = main.sphere_grid_ui.sphere_grid
	var old_c = grid.get_constellation(old_id)
	if old_c:
		main.add_battle_log("Constellation replaced: %s" % old_c.name, Color(0.7, 0.5, 0.3))
		print("[MAIN] Constellation removed: %s" % old_c.name)

## Set while ensure_constellation_passives re-registers passives: the stat
## side of a bonus is skipped (the restored stats already carry it).
var _passives_only: bool = false

## Every completed constellation's triggered passive is in the stats' list.
## Run after a progression restore: _apply_all_constellation_bonuses fires
## at scene set-up, before the carried stats overwrite sphere_grid_passives,
## so a constellation accepted somewhere that registered nothing (the town's
## grid panel has no listener; a disk load rebuilds the grid) used to lose
## its passive on every scene — Iron Will never fired on a kill.
## Registration is idempotent (add_sphere_grid_passive drops duplicates).
func ensure_constellation_passives() -> void:
	var grid = main.sphere_grid_ui.sphere_grid if main.sphere_grid_ui else null
	if grid == null:
		return
	_passives_only = true
	for c in grid.get_all_constellations():
		if c.completed:
			if c.id not in _active_constellations:
				_active_constellations.append(c.id)
			_apply_constellation_bonus(c.id)
	_passives_only = false

func _apply_constellation_bonus(constellation_id: String) -> void:
	## Applies the permanent bonus from a completed constellation.
	var stats = _hero().get_stats()
	if not stats:
		return

	match constellation_id:
		"iron_will":
			# On kill: gain 3 armor and heal 2 HP — register as a sphere passive
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_kill", "effect": "iron_will",
				"value": 0, "chance": 1.0,
				"description": "Iron Will: On kill: gain 3 armor and heal 2 HP"
			})
		"blood_hunter":
			# +15% bleed on attacks, bleed +2/tick — register as a sphere passive
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_attack", "effect": "blood_hunter",
				"value": 0, "chance": 0.15,
				"description": "Blood Hunter: 15% bleed on attacks, bleed +2/tick"
			})
		"arcane_current":
			# Spell cards deal +5 bonus damage — register as a sphere passive
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_spell_cast", "effect": "arcane_current",
				"value": 5, "chance": 1.0,
				"description": "Arcane Current: Spell cards deal +5 bonus damage"
			})
		"mind_weaver":
			# On spell cast: 20% draw a card. +30 max mana
			if not _passives_only:
				stats.apply_sphere_grid_mana(30)
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_spell_cast", "effect": "draw_card",
				"value": 1, "chance": 0.20,
				"description": "Mind Weaver: 20% chance to draw a card on spell cast"
			})
		"windwalker":
			# +5 AGI, first card after moving costs 10 less
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_move", "effect": "reduce_cost",
				"value": 10, "chance": 1.0,
				"description": "Windwalker: First card after moving costs 10 less"
			})
			# +5 AGI (flash points)
			if not _passives_only:
				stats.apply_sphere_grid_stat("agility", 5)  # +5 AGI = +5 max flash points
		"storm_runner":
			# +5 AGI, gain 20 mana on move
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_move", "effect": "gain_mana",
				"value": 20, "chance": 1.0,
				"description": "Storm Runner: Gain 20 mana on each move"
			})
			if not _passives_only:
				stats.apply_sphere_grid_stat("agility", 5)  # +5 AGI = +5 max flash points
		"sages_insight":
			# Draw 1 extra card per tempo cycle
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_cycle", "effect": "draw_card",
				"value": 1, "chance": 1.0,
				"description": "Sage's Insight: Draw 1 extra card per tempo cycle"
			})
		"unyielding":
			# Below 50% HP: gain 3 armor each cycle, +20% determination
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_cycle", "effect": "unyielding",
				"value": 3, "chance": 1.0,
				"description": "Unyielding: Below 50% HP: gain 3 armor each cycle"
			})
			if not _passives_only:
				stats.apply_sphere_grid_stat("determination", 2)

		# --- Ring 3-4 Constellations ---
		"crimson_edge":
			# Attacks heal for 8% of damage dealt
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_attack", "effect": "crimson_edge",
				"value": 8, "chance": 1.0,
				"description": "Crimson Edge: Attacks heal for 8% of damage dealt"
			})
		"shadow_strike":
			# Critical hits deal 2x damage instead of 1.5x — tracked as a flag
			stats.add_sphere_grid_passive({
				"node_id": -1, "trigger": "on_crit", "effect": "shadow_strike",
				"value": 0, "chance": 1.0,
				"description": "Shadow Strike: Critical hits deal 2x damage instead of 1.5x"
			})
		"iron_bastion":
			# +5 armor once on completion, and when hit: 15% chance the damage is halved
			# (applied inside PlayerStats.take_damage).
			if not _passives_only:
				stats.sphere_bonus_armor += 5
			if not _passives_only:
				stats.current_armor += 5
			if not _passives_only:
				stats.armor_changed.emit(stats.current_armor)
			if not _passives_only:
				stats.damage_proc_reduction_chance = 0.15
			if not _passives_only:
				stats.damage_proc_reduction_percent = 50.0
		"natures_grace":
			# Regen 2 HP per cycle, heal cards +5
			if not _passives_only:
				stats.sphere_bonus_regen += 2
			if not _passives_only:
				stats.sphere_bonus_heal_power += 5
			if not _passives_only:
				stats.stats_updated.emit()

# ============================================
# SKILL TREE → CHARACTER SYNC
# ============================================

func _on_skill_tree_stats_allocated(allocations: Dictionary) -> void:
	## Spend banked level-up stat points on the player's base stats.
	var stats = _hero().get_stats()
	if not stats:
		return
	if not stats.apply_stat_allocation(allocations):
		return
	var parts := []
	for stat_name in allocations:
		if allocations[stat_name] > 0:
			parts.append("+%d %s" % [allocations[stat_name], stat_name.substr(0, 3).to_upper()])
	main.add_battle_log("Stats allocated: %s" % ", ".join(parts), Color(0.4, 1.0, 0.5))

func _apply_skill_tree_option(option) -> void:
	## Applies a chosen skill tree option's effect to the main.player.
	var stats = main.player.get_stats()
	if not stats:
		return

	if option.option_type == SkillTreeData.OptionType.PASSIVE:
		var pid = option.passive_id
		if pid == "":
			pid = option.name.to_lower().replace(" ", "_")

		# Special handling for stat-granting passives (apply immediately + register)
		match pid:
			"ladder_work":
				# Ryan: rank-scaled +DEX/+AGI (read live via the stat getters,
				# NOT baked into base stats), plus the opening-strike spike
				stats.add_skill_tree_passive(pid)
				stats.stats_updated.emit()
				main.add_battle_log("Ladder Work: +DEX, +AGI — and your opening strike each cycle feeds on the discard pile", Color(0.3, 0.7, 1.0))
			"stone_skin":
				# Brad: +10% Fire, Physical, Lightning resistance
				stats.add_skill_tree_passive(pid)
				main.add_battle_log("Stone Skin: +1%%→11.5%% Fire/Physical/Lightning resistance", Color(0.4, 0.9, 0.4))
			"deadly":
				# Stephen: +3 damage and +50% crit damage vs targets with no allies within 2 tiles
				stats.add_skill_tree_passive(pid)
				main.add_battle_log("Deadly: +2→16 damage & +2%%→30%% crit damage vs isolated targets", Color(0.9, 0.3, 0.3))
			"eagle_eye":
				# Stephen: +2 range on ranged attacks (tracked via passive)
				stats.add_skill_tree_passive(pid)
				main.add_battle_log("Eagle Eye: ranged offensive cards add 100%%→142%% of their range as damage", Color(0.4, 0.9, 0.4))
			"tricks_of_death":
				# Jeremy: rank-scaled +% to all card chances — read live via
				# PlayerStats.get_chance_boost(), NOT baked into chance_boost.
				stats.add_skill_tree_passive(pid)
				main.add_battle_log("Tricks of Death: boosts all card chances", Color(0.4, 0.9, 0.4))
			_:
				stats.add_skill_tree_passive(pid)
				main.add_battle_log("Passive unlocked: %s" % option.name, Color(0.9, 0.7, 0.2))

	elif option.option_type == SkillTreeData.OptionType.STAT_BONUS:
		if option.stat_type != "" and option.stat_amount > 0:
			match option.stat_type:
				"strength": stats.base_strength += option.stat_amount
				"dexterity": stats.base_dexterity += option.stat_amount
				"intelligence": stats.base_intelligence += option.stat_amount
				"wisdom": stats.base_wisdom += option.stat_amount
				"agility": stats.base_agility += option.stat_amount
				"determination": stats.determination += option.stat_amount
			stats.stats_updated.emit()
			main.add_battle_log("+%d %s" % [option.stat_amount, option.stat_type.capitalize()], Color(0.3, 0.8, 1.0))

	# NOTE: the skill tree no longer offers CARD options — cards are bought at
	# the Card Dealer or found on drops, never granted by leveling.

# ============================================
# SKILL TREE PASSIVE TRIGGERS
# ============================================

## "Defense" / "defensive" in a passive's text (docs/CARD_TAXONOMY.md): the
## Defense type, or the `defense` tag on an instant or utility (Vengeful
## Shield). The hand and deck counts read this, as Clean Exchange does.
static func _is_defensive(c: Card) -> bool:
	return c != null and (c.card_type == Card.CardType.DEFENSE or c.has_keyword("defense"))

func _trigger_skill_tree_on_discard(card: Card) -> void:
	## Fired for TRUE discards only (deck_manager.non_play_discard) — a played
	## card also passes through the discard pile, and must not count.
	var stats = main.player.get_stats()
	if not stats:
		return

	# Keep Them Guessing: after a rank-scaled number of discards (18..4),
	# -3t from a random card in hand that still has tempo to lose. An instant
	# firing or a card let out of jail reaches the pile without being
	# discarded: "after discarding N cards" does not count it.
	if stats.has_skill_tree_passive("keep_them_guessing") \
			and not (main.deck_manager and main.deck_manager.non_play_discard_is_spend):
		var ktg_required: int = PassiveScaling.value("keep_them_guessing", "discards_required", stats.get_passive_level("keep_them_guessing"))
		stats.st_ktg_discard_count += 1
		if stats.st_ktg_discard_count >= ktg_required and main.deck_manager:
			var candidates: Array = []
			for c in main.deck_manager.hand:
				if c.tempo_cost > 0:
					candidates.append(c)
			if not candidates.is_empty():
				stats.st_ktg_discard_count = 0
				var target_card: Card = candidates[randi() % candidates.size()]
				# Timed (5 tempo) and in-hand only — never a permanent rewrite.
				target_card.apply_temp_mod(0, mini(3, target_card.tempo_cost), 0)
				main.add_battle_log("Keep Them Guessing: %s -3t for 5 tempo" % target_card.card_name, Color(0.9, 0.3, 0.3))

## Instants (reactions) fire from hand without being "played" — the card-play
## hooks never see them, so their passives listen here.
func _trigger_skill_tree_on_instant(card: Card) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return
	# Quick Step (Ryan): an instant played from hand → rank-scaled armor (2..16)
	if stats.has_skill_tree_passive("quick_step") and card.card_type == Card.CardType.REACTION:
		var qs_armor: int = PassiveScaling.value("quick_step", "armor", stats.get_passive_level("quick_step"))
		stats.add_armor(qs_armor)
		main.add_battle_log("Quick Step: +%d armor" % qs_armor, Color(0.3, 0.7, 1.0))

## The card played before the one now resolving — Mad Scientist and Clean
## Exchange read "the last card you played" (not the last instant, which is
## what main tracks for Lethal Recall).
var _last_played_card: Card = null

## From the Hip: "the discount is lost when any card is played". Gives back
## only what the discount took off, and only while the cost is still the one
## the discount left: a cost the card set on itself since (Consecutive Snap's
## per-use cut, its reset when redrawn) stands. Main calls it as a card
## resolves, BEFORE the card's effect runs (Snap re-prices itself there).
func end_from_the_hip_discount() -> void:
	var stats = main.player.get_stats() if main.player else null
	if not stats or stats.st_from_hip_card == null:
		return
	var discounted = stats.st_from_hip_card
	if is_instance_valid(discounted):
		if discounted.mana_cost == stats.st_from_hip_mana_left:
			discounted.mana_cost += stats.st_from_hip_mana_off
		if discounted.tempo_cost == stats.st_from_hip_tempo_left:
			discounted.tempo_cost += stats.st_from_hip_tempo_off
	stats.st_from_hip_card = null
	stats.st_from_hip_mana_off = 0
	stats.st_from_hip_tempo_off = 0

func _trigger_skill_tree_on_card_play(card: Card, target) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# From the Hip: clear the discount when any card is played (main already
	# ended it before the card executed; this covers the other play paths).
	end_from_the_hip_discount()

	# Nimble Assault: cards in hand but no Defense cards → draw on attack.
	# An empty hand does NOT qualify — there must be cards, just no Defense.
	# Rank-scaled tempo cooldown (15..8).
	if stats.has_skill_tree_passive("nimble_assault") and card.is_offensive() \
			and main.deck_manager.hand.size() > 0:
		var na_cooldown: int = PassiveScaling.value("nimble_assault", "cooldown", stats.get_passive_level("nimble_assault"))
		if main.tempo_manager.get_global_tempo() - stats.st_nimble_last_tempo >= na_cooldown:
			var has_defense = false
			for c in main.deck_manager.hand:
				if _is_defensive(c):
					has_defense = true
					break
			if not has_defense:
				stats.st_nimble_last_tempo = main.tempo_manager.get_global_tempo()
				main.deck_manager.attempt_draw()
				main.add_battle_log("Nimble Assault: drew a card!", Color(0.9, 0.3, 0.3))

	# (Quick Step listens to instants in _trigger_skill_tree_on_instant.)

	# Healing another player with a card: the ally-heal passives (Redemption,
	# Whispers of the Flock) hear it here — the healed ally's own `healed`
	# signal never reaches the caster's hooks.
	# "Ally" is anyone friendly but Jeremy himself: another player, a dojo
	# practice ally, or a summon (wolf, specter, penguin…).
	var healed_ally: bool = card.heal_amount > 0 and target != null and target != main.player \
			and (target is Player or main._is_summon(target))
	if healed_ally:
		_trigger_skill_tree_brad_on_heal_ally(target.name)
		_trigger_skill_tree_jeremy_on_heal_ally()

	# Stimulant: healing with a Pocket card → the HEALED character draws a card
	# (rank-scaled cooldown 19..5 tempo, ticked per tempo)
	# A heal Poisoned Blood turned into damage healed nobody: no draw, no
	# cooldown ("when healing yourself or an ally").
	var stim_flipped: bool = PlayerStats.heal_to_damage and card.is_heal_card()
	if stats.has_skill_tree_passive("stimulant") and card.has_slot_label(Card.CardKeyword.POCKET) and card.heal_amount > 0 \
			and not stim_flipped and stats.st_stimulant_cooldown <= 0:
		stats.st_stimulant_cooldown = PassiveScaling.value("stimulant", "cooldown", stats.get_passive_level("stimulant"))
		var healed_deck = main._deck_for_player(target) if target is Player else main.deck_manager
		healed_deck.attempt_draw()
		main.add_battle_log("Stimulant: healed target drew a card!", Color(0.4, 0.9, 0.4))

	# Mad Scientist: the card played BEFORE this potion (POCKET card) changes
	# its outcome. Heal-side buffs land on whoever was healed.
	if stats.has_skill_tree_passive("mad_scientist") and card.has_slot_label(Card.CardKeyword.POCKET) and _last_played_card:
		var last_type = _last_played_card.card_type
		var buff_mgr = target.get_buff_manager() if target is Player else main.player.get_buff_manager()
		var is_heal_outcome = card.heal_amount > 0
		# A poison potion (Poison Bomb) is a poison outcome on its own; before,
		# only a Poisoned-Blood-flipped heal ever reached the poison branch.
		var is_poison_outcome = "poison" in card.card_id

		# Poisoned Blood flips heal → poison outcome (regen = poison)
		if PlayerStats.heal_to_damage and card.is_heal_card():
			is_heal_outcome = false
			is_poison_outcome = true

		var ms_lvl: int = stats.get_passive_level("mad_scientist")
		if is_heal_outcome:
			if last_type == Card.CardType.UTILITY:
				# Utility → Heal: rank-scaled regen (2..8) on the healed target
				if buff_mgr:
					var ms_regen: int = PassiveScaling.value("mad_scientist", "regen", ms_lvl)
					buff_mgr.apply_buff(Buff.create_regen(ms_regen, 15, "Mad Scientist"))
					main.add_battle_log("Mad Scientist: +%d regen!" % ms_regen, Color(0.4, 0.9, 0.4))
			elif _last_played_card.is_attack():
				# Attack → Heal (the Attack shape: an offensive spell is not one): rank-scaled strengthen (2..8) on the healed target
				if buff_mgr:
					var ms_str: int = PassiveScaling.value("mad_scientist", "strengthen", ms_lvl)
					buff_mgr.apply_buff(Buff.create_strengthen(ms_str, 3, "Mad Scientist"))
					main.add_battle_log("Mad Scientist: +%d strengthen!" % ms_str, Color(0.4, 0.9, 0.4))

		elif is_poison_outcome:
			# The outcome lands on the enemies the potion poisoned: Poison Bomb
			# is aimed at a tile and poisons everyone around it (main records
			# them), so its card-play target is no enemy at all.
			var ms_victims: Array = []
			if card.card_id == "poison_bomb" and not main.last_poison_bomb_hits.is_empty():
				ms_victims = main.last_poison_bomb_hits.duplicate()
				main.last_poison_bomb_hits.clear()
			elif target != null:
				ms_victims = [target]
			for ms_t in ms_victims:
				if ms_t == null or not is_instance_valid(ms_t):
					continue
				if last_type == Card.CardType.UTILITY:
					# Utility → Poison: rank-scaled bonus poison stacks (2..9)
					if ms_t.has_method("apply_debuff"):
						var ms_poison: int = PassiveScaling.value("mad_scientist", "poison", ms_lvl)
						ms_t.apply_debuff("poison", ms_poison)
						main.add_battle_log("Mad Scientist: +%d poison stacks!" % ms_poison, Color(0.4, 0.9, 0.4))
				elif last_type == Card.CardType.DEFENSE:
					# Defense → Poison: lower enemy physical defense by a rank-scaled %
					# (1..15) for 1 stack — sheet: a stack is 5 tempo, and each
					# application is its own group on its own clock.
					if ms_t is Enemy:
						var ms_def: int = PassiveScaling.value("mad_scientist", "phys_defense", ms_lvl)
						ms_t.apply_phys_defense_debuff(float(ms_def), 1)
						main.add_battle_log("Mad Scientist: -%d%% physical defense (1 stack, 5 tempo)!" % ms_def, Color(0.4, 0.9, 0.4))

	_last_played_card = card

func _trigger_skill_tree_on_draw(card: Card) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Self Reliance: a discount earned with no paid card in hand lands on the
	# first paid card drawn.
	if stats.st_self_reliance_discount and stats.has_skill_tree_passive("self_reliance") \
			and card.mana_cost - card.temp_mana_discount > 0:
		stats.st_self_reliance_discount = false
		_self_reliance_apply(stats, card)

	# Clean Exchange: draw Defense after playing an offensive card (or vice
	# versa) → the drawn card gets -1t and a flat +1..8 block it gains when it
	# resolves, whatever it is: an attack deals its damage and gains the
	# block, a card that blocks 5 twice blocks 5 twice and then gains it.
	if stats.has_skill_tree_passive("clean_exchange") and _last_played_card:
		# "Offensive" is the rider: Attack cards and offensive-tagged spells.
		var drawn_is_defense = card.card_type == Card.CardType.DEFENSE or card.has_keyword("defense")
		var drawn_is_attack = card.is_offensive()
		var last_was_attack = _last_played_card.is_offensive()
		var last_was_defense = _last_played_card.card_type == Card.CardType.DEFENSE or _last_played_card.has_keyword("defense")
		if (drawn_is_defense and last_was_attack) or (drawn_is_attack and last_was_defense):
			var ce_msg := ""
			var ce_tempo: int = 1 if card.tempo_cost > 0 else 0
			var ce_block: int = PassiveScaling.value("clean_exchange", "block", stats.get_passive_level("clean_exchange"))
			if ce_tempo > 0:
				ce_msg = "-1t"
			if ce_block > 0:
				ce_msg += (", " if ce_msg != "" else "") + "+%d block" % ce_block
			# No time limit: the tweak rides the card until it is played (or
			# leaves the hand) — in-hand only, never a permanent rewrite.
			if ce_tempo > 0:
				card.apply_untimed_tempo_cut(ce_tempo)
			if ce_block > 0:
				card.apply_untimed_flat_block(ce_block)
			if ce_msg != "":
				main.add_battle_log("Clean Exchange: %s %s until played" % [card.card_name, ce_msg], Color(0.3, 0.7, 1.0))

	# From the Hip: if an attack card, discount the most recently drawn card's
	# mana (rank-scaled 10..75m) and, at high ranks, tempo (1..2t)
	if stats.has_skill_tree_passive("from_the_hip"):
		# "Most recently drawn": whatever was drawn, the previous discount ends.
		end_from_the_hip_discount()
	if stats.has_skill_tree_passive("from_the_hip") and card.is_attack():
		# Apply new discount: the mana cut needs a mana cost to cut, the tempo
		# cut (ranks 11+) applies to any attack card drawn.
		var fh_lvl: int = stats.get_passive_level("from_the_hip")
		var fh_mana: int = PassiveScaling.value("from_the_hip", "mana", fh_lvl)
		var fh_tempo: int = PassiveScaling.value("from_the_hip", "tempo", fh_lvl)
		if card.mana_cost > 0 or (fh_tempo > 0 and card.tempo_cost > 0):
			fh_mana = mini(fh_mana, card.mana_cost)
			var fh_tempo_off: int = mini(fh_tempo, card.tempo_cost)
			card.mana_cost -= fh_mana
			card.tempo_cost -= fh_tempo_off
			stats.st_from_hip_mana_off = fh_mana
			stats.st_from_hip_tempo_off = fh_tempo_off
			stats.st_from_hip_mana_left = card.mana_cost
			stats.st_from_hip_tempo_left = card.tempo_cost
			stats.st_from_hip_card = card
			var fh_label := "-%dm" % fh_mana if fh_tempo == 0 else "-%dm/-%dt" % [fh_mana, fh_tempo]
			main.add_battle_log("From the Hip: %s %s" % [card.card_name, fh_label], Color(0.9, 0.3, 0.3))

func _trigger_skill_tree_on_attack(card: Card, target) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Surprise Opener: bonus damage on first strike per enemy. Armor and health
	# are judged as they were BEFORE this hit landed (snapshot taken in
	# arm_pre_attack_passives), so the strike itself can't fake the conditions.
	if stats.has_skill_tree_passive("surprise_opener") and target and target is Enemy:
		var enemy_id = target.get_instance_id()
		if enemy_id not in stats.st_enemy_first_strikes:
			stats.st_enemy_first_strikes[enemy_id] = true
			var pre_armor = target.current_armor
			var pre_damaged: bool = target.has_been_damaged
			if stats.st_pre_attack_target_id == enemy_id:
				pre_armor = stats.st_pre_attack_armor
				pre_damaged = stats.st_pre_attack_damaged
			# All three bonuses scale with rank: first strike 1..8, no armor
			# 1..15, first source of damage 3..17
			var so_lvl: int = stats.get_passive_level("surprise_opener")
			var bonus: int = PassiveScaling.value("surprise_opener", "first_strike", so_lvl)
			if pre_armor <= 0:
				bonus += int(PassiveScaling.value("surprise_opener", "no_armor", so_lvl))
			# First source of damage: nothing at all had hurt them before this hit
			# (an ally's blow, your own poison tick — any damage disqualifies).
			if not pre_damaged:
				bonus += int(PassiveScaling.value("surprise_opener", "first_source", so_lvl))
			target.take_damage(bonus, true)
			main.add_battle_log("Surprise Opener: +%d bonus damage!" % bonus, Color(0.8, 0.4, 0.9))

	# Ladder Work: the first attack each cycle spends the banked count of cards
	# that hit the discard pile without being played last cycle (rank-scaled
	# 1..6 damage each)
	if stats.has_skill_tree_passive("ladder_work") and stats.st_ladder_banked > 0 and card.is_attack() \
			and target and target is Enemy and target.has_method("take_damage"):
		var lw_per: int = PassiveScaling.value("ladder_work", "damage_per_discard", stats.get_passive_level("ladder_work"))
		var lw_bonus = stats.st_ladder_banked * lw_per
		stats.st_ladder_banked = 0
		target.take_damage(lw_bonus, true)
		main.add_battle_log("Ladder Work: opening strike +%d!" % lw_bonus, Color(0.3, 0.7, 1.0))

	# (Solemn Independence's +5%..12% attack damage is a hit modifier — see
	# modify_player_hit — so it rides every enemy an AoE touches.)

## Re-read "surrounded" (3+ enemies within 2 tiles) for Solemn Independence.
## Called on every cycle, every movement and every kill so the heal block
## and the damage bonus track positioning together.
func refresh_solemn() -> void:
	var stats = main.player.get_stats() if main.player else null
	if not stats:
		return
	if stats.has_skill_tree_passive("solemn_independence"):
		stats.solemn_active = _solemn_surrounded()
	elif stats.solemn_active:
		stats.solemn_active = false

## Skill-tree percentage modifiers on the player's direct hits (cards,
## gauntlet skills, the auto attack — DoT ticks never come through here).
## Set on every enemy as Enemy.player_hit_modifier; runs inside
## Enemy.take_damage before armor, once per enemy hit, so AoEs scale on
## each target they touch.
##
## `preview`: the hover damage preview asking what a card WOULD do (Enemy.
## preview_player_hit) — treated as a direct offensive hit, with no battle
## log and no player state touched. The resolving-card multipliers
## (Megingjörð, Harnessed Power) are left out there: they are only armed
## while a card resolves, and the preview counts Harnessed Power itself.
func modify_player_hit(enemy: Enemy, amount: int, preview: bool = false) -> int:
	var stats = main.player.get_stats() if main.player else null
	if not stats or amount <= 0 or enemy == null:
		return amount
	var out := amount
	# Eat (Cory): +1% damage per percentage point the enemy sits below the
	# rank-scaled threshold (11%..39%), judged on its health before the hit.
	if stats.has_skill_tree_passive("eat") and enemy.max_health > 0 and (preview or PlayerStats.hit_source_direct):
		# ...and only on Cory's own action: a card, a gauntlet skill, the auto
		# attack. Summon bites and zone ticks (vines, fire spots) get nothing.
		var eat_threshold := float(PassiveScaling.value("eat", "threshold_percent", stats.get_passive_level("eat")))
		var pre_pct := 100.0 * float(enemy.current_health) / float(enemy.max_health)
		if pre_pct < eat_threshold:
			var bonus_pct := eat_threshold - pre_pct
			# Integer math (hundredths of a percent) so 10 × 1.20 is 12, not 11.999.
			out = (out * (10000 + roundi(bonus_pct * 100.0))) / 10000
			if not preview:
				main.add_battle_log("Eat: +%d%% damage on weakened prey" % roundi(bonus_pct), Color(0.3, 0.7, 1.0))
	# Megingjörð: a slotted card's hits are doubled here, after stat scaling
	# and every rider — the whole hit, not its base.
	if PlayerStats.hit_multiplier > 1.0 and not preview:
		var pre_mult := out
		out = floori(out * PlayerStats.hit_multiplier)
		PlayerStats.hit_multiplier_extra += out - pre_mult  # Fallen's Wrath's rebound reads this
	# Harnessed Power (Jeremy): the resolving card's damage scales while its
	# multiplier is armed (main sets it around the card's execution).
	if PlayerStats.harnessed_mult > 1.0 and not preview:
		out = floori(out * PlayerStats.harnessed_mult)
	# Solemn Independence (Brad): +5%..12% on every OFFENSIVE hit (an offensive
	# card or the auto attack) while surrounded.
	if stats.has_skill_tree_passive("solemn_independence") and (preview or PlayerStats.hit_source_offensive):
		var surrounded := _solemn_surrounded()
		if not preview:
			stats.solemn_active = surrounded
		if surrounded:
			var si_pct: int = PassiveScaling.value("solemn_independence", "damage_percent", stats.get_passive_level("solemn_independence"))
			out = (out * (100 + si_pct) + 99) / 100  # ceil, in integers
	return out

func _solemn_surrounded() -> bool:
	## True when 3 or more living enemies are within 2 tiles of the player.
	if not main.enemy_spawner:
		return false
	var count := 0
	for enemy in main.enemy_spawner.get_living_enemies():
		if main.player.position.distance_to(enemy.position) <= 2.0:
			count += 1
			if count >= 3:
				return true
	return false

## `crit_count`: how many critical strikes this report covers — a multi-hit
## card that crits on several hits is several critical strikes for Eye Scrape
## (the sphere on-crit passives and the Dragon Skull still fire once).
func _trigger_skill_tree_on_crit(target, crit_count: int = 1) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Sphere-grid on-crit passives (heal on crit, bleed on crit, Shadow Strike).
	_trigger_sphere_passives("on_crit", {"target": target})

	# Eye Scrape: every Nth crit (rank-scaled 15..1) → invisibility, on a
	# 10 tempo cooldown. Each crit counts on its own.
	if stats.has_skill_tree_passive("eye_scrape"):
		var es_required: int = PassiveScaling.value("eye_scrape", "crits_required", stats.get_passive_level("eye_scrape"))
		for _es_i in range(maxi(1, crit_count)):
			stats.st_crit_counter += 1
			if stats.st_crit_counter >= es_required \
					and main.tempo_manager.get_global_tempo() - stats.st_eye_scrape_last_tempo >= 10:
				stats.st_crit_counter = 0
				stats.st_eye_scrape_last_tempo = main.tempo_manager.get_global_tempo()
				var buff_mgr = main.player.get_buff_manager()
				if buff_mgr:
					buff_mgr.apply_buff(Buff.create_invisible(5, "Eye Scrape"))
					main._set_player_invisible(true)
					main.add_battle_log("Eye Scrape: Invisibility!", Color(0.8, 0.4, 0.9))

	# Dragon Skull: landing a crit breathes a fire cone in front of the wearer.
	main._helm_crit_fire_cone(target)

func _trigger_skill_tree_on_cycle() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# (Stimulant and Dominate cooldowns tick per tempo in _trigger_skill_tree_on_tempo.)

	# Ladder Work: bank last cycle's non-play discards for the opening strike.
	# An unspent bank is overwritten — the spike must be used within the cycle.
	if stats.has_skill_tree_passive("ladder_work"):
		stats.st_ladder_banked = stats.st_ladder_discard_count
		stats.st_ladder_discard_count = 0

	# Solemn Independence: while surrounded (3+ enemies w/in 2), +1..8 armor/cycle
	# (rank-scaled) and block ally healing (the flag is read in PlayerStats.heal).
	# Refresh it each cycle so the "cannot be healed by allies" clause tracks positioning.
	refresh_solemn()
	if stats.has_skill_tree_passive("solemn_independence") and stats.solemn_active:
		var si_armor: int = PassiveScaling.value("solemn_independence", "armor", stats.get_passive_level("solemn_independence"))
		stats.add_armor(si_armor)
		main.add_battle_log("Solemn Independence: +%d armor (surrounded)" % si_armor, Color(0.4, 0.9, 0.4))

	# Let's Dance: gain armor AND deal damage to the nearest enemy within 3,
	# both equal to spaces moved / divisor (rank-scaled 8..1), rounded down
	if stats.has_skill_tree_passive("let's_dance"):
		var spaces = main.tempo_manager.spaces_moved_this_cycle
		if spaces > 0:
			var ld_divisor: int = PassiveScaling.value("let's_dance", "divisor", stats.get_passive_level("let's_dance"))
			var ld_amount = floori(spaces / float(ld_divisor))
			if ld_amount > 0:
				stats.add_armor(ld_amount)
				main.add_battle_log("Let's Dance: +%d armor (%d spaces)" % [ld_amount, spaces], Color(0.3, 0.7, 1.0))
				# Deal damage to nearest enemy within 3 range
				var nearest: Enemy = null
				var nearest_dist: float = INF
				if main.enemy_spawner:
					for enemy in main.enemy_spawner.get_living_enemies():
						var dist = main.player.position.distance_to(enemy.position)
						if dist <= 3.0 and dist < nearest_dist:
							nearest_dist = dist
							nearest = enemy
				if nearest:
					nearest.take_damage(ld_amount, true)
					main.add_battle_log("Let's Dance: %d damage to %s!" % [ld_amount, nearest.enemy_name], Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_on_displacement() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return
	YariCards.on_displacement(main)  # Yari of the Spider Monkey: +50% on the next offensive card

	# Now You See Me: displacement → invisibility (rank-scaled tempo cooldown 15..1)
	if stats.has_skill_tree_passive("now_you_see_me"):
		var nysm_cooldown: int = PassiveScaling.value("now_you_see_me", "cooldown", stats.get_passive_level("now_you_see_me"))
		if main.tempo_manager.get_global_tempo() - stats.st_nysm_last_tempo >= nysm_cooldown:
			var buff_mgr = main.player.get_buff_manager()
			if buff_mgr:
				stats.st_nysm_last_tempo = main.tempo_manager.get_global_tempo()
				buff_mgr.apply_buff(Buff.create_invisible(5, "Now You See Me"))
				main._set_player_invisible(true)
				main.add_battle_log("Now You See Me: Invisibility!", Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_on_debuff_applied(target, debuff_name: String, value: int) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Pop Rocks: applying poison to already-poisoned enemy deals 1/3 current
	# stacks as immediate damage (rank-scaled tempo cooldown 19..5)
	if stats.has_skill_tree_passive("pop_rocks") and debuff_name == "poison" and target and target.has_method("take_damage"):
		var pr_cooldown: int = PassiveScaling.value("pop_rocks", "cooldown", stats.get_passive_level("pop_rocks"))
		var prev_stacks = target.poison_stacks - value
		if prev_stacks > 0 and main.tempo_manager.get_global_tempo() - stats.st_pop_rocks_last_tempo >= pr_cooldown:
			stats.st_pop_rocks_last_tempo = main.tempo_manager.get_global_tempo()
			var pop_damage = max(1, target.poison_stacks / 3)
			target.take_damage(pop_damage, true)
			main.add_battle_log("Pop Rocks: %d damage! (%d poison stacks)" % [pop_damage, target.poison_stacks], Color(0.4, 0.9, 0.4))

# ============================================
# BRAD SKILL TREE PASSIVE TRIGGERS
# ============================================

func _trigger_skill_tree_brad_on_damage_taken(damage: int) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Enraged Will: dropping below the rank-scaled HP threshold (10%..25%) → one
	# Reach AOE swing (1 base + 1 Reach = 2 range) + gain 1 mana per kill.
	# Rank-scaled cooldown (25..10 tempo) — staying low can re-trigger it once
	# the cooldown elapses.
	if stats.has_skill_tree_passive("enraged_will"):
		var ew_lvl: int = stats.get_passive_level("enraged_will")
		var ew_cooldown: int = PassiveScaling.value("enraged_will", "cooldown", ew_lvl)
		var ew_threshold: float = PassiveScaling.value("enraged_will", "hp_threshold", ew_lvl)
		var ew_elapsed = main.tempo_manager.get_global_tempo() - stats.st_enraged_will_last_tempo
		# "Below" the threshold, as written: exactly 10% does not trigger it.
		if stats.get_health_percent() < ew_threshold and stats.current_health > 0 and ew_elapsed >= ew_cooldown:
			stats.st_enraged_will_last_tempo = main.tempo_manager.get_global_tempo()
			var enemies = main.enemy_spawner.get_enemies_in_radius(main.player.position, 2.0) if main.enemy_spawner else []
			if enemies.size() > 0:
				var dmg = stats.get_effective_physical_damage(0)
				var kills = 0
				for enemy in enemies:
					_brad_passive_hit(enemy, dmg)
					if not enemy.is_alive():
						kills += 1
				if kills > 0:
					stats.gain_mana(kills * 10)
				main.add_battle_log("Enraged Will: AOE swing for %d! (+%d mana)" % [dmg, kills * 10], Color(0.9, 0.3, 0.3))

## A hit Brad's passives deal on their own (Enraged Will's swing, In the
## Trenches' free attack): lands like an attack and life steals like one.
func _brad_passive_hit(enemy: Enemy, dmg: int) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	enemy.take_damage(dmg, true)
	brad_life_steal(dmg)

## Life Steal (Brad): "all attacks" — cards run it in Card.execute; the auto
## attack and passive-generated hits call this with the damage they dealt.
func brad_life_steal(dealt: int) -> void:
	var stats = main.player.get_stats() if main.player else null
	if not stats or dealt <= 0 or not stats.has_skill_tree_passive("life_steal"):
		return
	var ls_pct: float = PassiveScaling.value("life_steal", "percent", stats.get_passive_level("life_steal"))
	stats.apply_life_steal(max(1, floori(dealt * ls_pct / 100.0)))

func _trigger_skill_tree_brad_on_attacked(attacker) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# In the Trenches: when attacked FROM ADJACENT, knock the attacker back
	# (consumes 1 charge). Ranged attackers are out of reach — no knockback,
	# no charge spent.
	if stats.has_skill_tree_passive("in_the_trenches") and _is_adjacent_to_player(attacker):
		_itt_try_refresh_charges(stats)
		if stats.st_itt_charges > 0:
			if attacker and attacker.has_method("knockback"):
				_itt_spend_charge(stats)
				attacker.knockback(main.player.position)
				main.add_battle_log("In the Trenches: knocked back %s! (%d charge(s) left)" % [attacker.enemy_name, stats.st_itt_charges], Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_brad_itt_on_enter(enemy: Enemy) -> void:
	## In the Trenches: free attack when an enemy enters an adjacent square (consumes 1 charge)
	var stats = main.player.get_stats()
	if not stats:
		return
	if not stats.has_skill_tree_passive("in_the_trenches"):
		return
	_itt_try_refresh_charges(stats)
	if stats.st_itt_charges <= 0:
		return
	_itt_spend_charge(stats)
	# Free attack at 50%..120% damage (rank-scaled: -50%..+20%).
	var itt_mod: int = PassiveScaling.value("in_the_trenches", "damage_mod", stats.get_passive_level("in_the_trenches"))
	var dmg = maxi(1, roundi(stats.get_effective_physical_damage(0) * (100 + itt_mod) / 100.0))
	_brad_passive_hit(enemy, dmg)
	main.add_battle_log("In the Trenches: free attack on %s for %d! (%d charge(s) left)" % [enemy.enemy_name, dmg, stats.st_itt_charges], Color(0.3, 0.7, 1.0))

## Melee reach: the attacker stands on a neighbouring tile (diagonals included).
func _is_adjacent_to_player(attacker) -> bool:
	if attacker == null or not is_instance_valid(attacker) or main.player == null:
		return false
	var diff: Vector3 = attacker.position - main.player.position
	return Vector2(diff.x, diff.z).length() <= 1.5

const ITT_MAX_CHARGES := 2
const ITT_RECHARGE_TEMPO := 10

func _itt_spend_charge(stats: PlayerStats) -> void:
	## The free attack and the knockback draw from one pool of 2; each spent
	## charge comes back on its own 10 tempo later.
	stats.st_itt_charges -= 1
	stats.st_itt_spent.append(main.tempo_manager.get_global_tempo())

func _itt_try_refresh_charges(stats: PlayerStats) -> void:
	## Return every In the Trenches charge whose 10 tempo have passed.
	var now: int = main.tempo_manager.get_global_tempo()
	var still_out: Array = []
	for t in stats.st_itt_spent:
		if now - t >= ITT_RECHARGE_TEMPO:
			stats.st_itt_charges = mini(ITT_MAX_CHARGES, stats.st_itt_charges + 1)
		else:
			still_out.append(t)
	stats.st_itt_spent = still_out

func _trigger_skill_tree_brad_on_defense_card_play(card: Card) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# The Way of the Plate: every Nth Defense card (rank-scaled: 9..2) refunds -10m/-1t
	if stats.has_skill_tree_passive("the_way_of_the_plate"):
		var wp_required: int = PassiveScaling.value("the_way_of_the_plate", "cards_required", stats.get_passive_level("the_way_of_the_plate"))
		stats.st_defense_cards_played += 1
		if stats.st_defense_cards_played >= wp_required:
			stats.st_defense_cards_played = 0
			# Refund 10 mana (code units) and wind the clock back 1 tempo
			stats.gain_mana(10)
			main.tempo_manager.refund_tempo(1)
			main.add_battle_log("Way of the Plate: -10m/-1t refund!", Color(0.3, 0.7, 1.0))

	# Pristine Armor: +1..5 armor on defense cards, +3..14 bonus for 3 in a row (rank-scaled)
	if stats.has_skill_tree_passive("pristine_armor"):
		var pa_lvl: int = stats.get_passive_level("pristine_armor")
		var pa_armor: int = PassiveScaling.value("pristine_armor", "armor", pa_lvl)
		var pa_streak_bonus: int = PassiveScaling.value("pristine_armor", "streak_bonus", pa_lvl)
		stats.add_armor(pa_armor)
		stats.st_consecutive_defense += 1
		if stats.st_consecutive_defense >= 3:
			stats.st_consecutive_defense = 0
			stats.add_armor(pa_streak_bonus)
			main.add_battle_log("Pristine Armor: +%d armor, +%d bonus (3 in a row)!" % [pa_armor, pa_streak_bonus], Color(0.3, 0.7, 1.0))
		else:
			main.add_battle_log("Pristine Armor: +%d armor" % pa_armor, Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_brad_on_heal() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Vines Codependence: whenever you heal, gain 1..8 thorns and 0..7 regen
	# (rank-scaled). Direct heals only — regen ticks and life steal set
	# _passive_heal, and must not re-trigger this (its own regen would
	# self-refresh forever otherwise).
	if stats.has_skill_tree_passive("vines_codependence") and not stats._passive_heal:
		var buff_mgr = main.player.get_buff_manager()
		if buff_mgr:
			var vc_lvl: int = stats.get_passive_level("vines_codependence")
			var vc_thorns: int = PassiveScaling.value("vines_codependence", "thorns", vc_lvl)
			var vc_regen: int = PassiveScaling.value("vines_codependence", "regen", vc_lvl)
			buff_mgr.apply_buff(Buff.create_thorns(vc_thorns, 5, "Vines Codependence"))
			if vc_regen > 0:
				buff_mgr.apply_buff(Buff.create_regen(vc_regen, 5, "Vines Codependence"))
				main.add_battle_log("Vines Codependence: +%d thorns, +%d regen" % [vc_thorns, vc_regen], Color(0.4, 0.9, 0.4))
			else:
				main.add_battle_log("Vines Codependence: +%d thorns" % vc_thorns, Color(0.4, 0.9, 0.4))

	# Redemption: healing (self or ally) → 1%..15% crit chance (rank-scaled)
	# on the next attack. Direct heals Brad performs only — regen and life
	# steal ticks would re-arm it on every attack, and a heal an ally gave
	# him is not his doing.
	if not stats._passive_heal and not stats.last_heal_from_ally:
		_redemption_arm(stats)

func _trigger_skill_tree_brad_on_heal_ally(_ally_name: String) -> void:
	## A card healed another player (see _trigger_skill_tree_on_card_play).
	var stats = main.player.get_stats()
	if not stats:
		return
	_redemption_arm(stats)

func _redemption_arm(stats: PlayerStats) -> void:
	## Arms its own crit number for the next attack roll (BuffManager.roll_crit
	## adds it on top of Keen rather than merging the two).
	if stats.has_skill_tree_passive("redemption"):
		var rd_crit: int = PassiveScaling.value("redemption", "crit_chance", stats.get_passive_level("redemption"))
		stats.st_redemption_crit = rd_crit
		main.add_battle_log("Redemption: +%d%% crit on next attack!" % rd_crit, Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_brad_on_cycle() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Ancestral Aid: every 5 cycles, depends on hand composition — more attacks =
	# rank-scaled mana discount on a random attack, more defense = rank-scaled heal
	if stats.has_skill_tree_passive("ancestral_aid"):
		stats.st_ancestral_cycle_counter += 1
		if stats.st_ancestral_cycle_counter >= 5:
			stats.st_ancestral_cycle_counter = 0
			var aa_lvl: int = stats.get_passive_level("ancestral_aid")
			var aa_discount: int = PassiveScaling.value("ancestral_aid", "mana_discount", aa_lvl)
			var aa_heal: int = PassiveScaling.value("ancestral_aid", "heal", aa_lvl)
			var attack_count = 0
			var defense_count = 0
			# "Offensive" is the rider: Attack cards and offensive-tagged spells.
			for c in main.deck_manager.hand:
				if c.is_offensive():
					attack_count += 1
				elif _is_defensive(c):
					defense_count += 1
			if attack_count > defense_count:
				# Discount a random offensive card (capped at the card's remaining cost)
				var attacks: Array[Card] = []
				for c in main.deck_manager.hand:
					if c.is_offensive() and c.mana_cost > 0:
						attacks.append(c)
				if attacks.size() > 0:
					var target_card = attacks[randi() % attacks.size()]
					var applied = mini(aa_discount, target_card.mana_cost)
					# Timed (5 tempo) and in-hand only — never a permanent rewrite.
					target_card.apply_temp_mod(applied, 0, 0)
					main.add_battle_log("Ancestral Aid: %s -%dm (offense)" % [target_card.card_name, applied], Color(0.4, 0.9, 0.4))
			elif defense_count > attack_count:
				stats.heal(aa_heal)
				main.add_battle_log("Ancestral Aid: +%d HP (defense)" % aa_heal, Color(0.4, 0.9, 0.4))
			# A tied hand does nothing.

	# Directed Strength is checked at attack time, not per-cycle

func _trigger_skill_tree_brad_on_attack(card: Card, target) -> int:
	## Returns bonus damage from Brad passives.
	var stats = main.player.get_stats()
	if not stats:
		return 0
	var bonus = 0

	# Directed Strength (+1..15 STR below 50% HP, rank-scaled) is applied as a
	# real strength modifier in PlayerStats._directed_strength_mod(), so every
	# strength-scaled formula picks it up — not as flat bonus damage here.

	# Life Steal: all attacks life steal by 1%..8% (rank-scaled) — applied directly
	# in Card.execute() (the generic LIFE_STEAL buff heals 100%, so it must NOT be
	# used here).

	return bonus

var _ptp_confirmed_callable: Callable
var _ptp_declined_callable: Callable

func _on_point_to_prove_triggered(debuff: Debuff) -> void:
	## Show dialog asking the player if they want to sacrifice HP to ignore the debuff.
	# Disconnect any previous one-shot connections
	if _ptp_confirmed_callable.is_valid() and main.point_to_prove_dialog.confirmed.is_connected(_ptp_confirmed_callable):
		main.point_to_prove_dialog.confirmed.disconnect(_ptp_confirmed_callable)
	if _ptp_declined_callable.is_valid() and main.point_to_prove_dialog.declined.is_connected(_ptp_declined_callable):
		main.point_to_prove_dialog.declined.disconnect(_ptp_declined_callable)

	var debuff_name = Debuff.DebuffType.keys()[debuff.debuff_type].capitalize()
	# Cost is a rank-scaled percentage of max HP (20%..6%).
	var stats = main.player.get_stats()
	var cost := 5
	if stats:
		var ptp_pct: int = PassiveScaling.value("point_to_prove", "hp_percent", stats.get_passive_level("point_to_prove"))
		cost = maxi(1, ceili(stats.max_health * ptp_pct / 100.0))
	main.point_to_prove_dialog.show_dialog(debuff_name, debuff.debuff_type, cost)
	_ptp_confirmed_callable = _on_point_to_prove_confirmed.bind(debuff, cost)
	_ptp_declined_callable = _on_point_to_prove_declined
	main.point_to_prove_dialog.confirmed.connect(_ptp_confirmed_callable, CONNECT_ONE_SHOT)
	main.point_to_prove_dialog.declined.connect(_ptp_declined_callable, CONNECT_ONE_SHOT)

func _on_point_to_prove_confirmed(debuff_type: int, debuff: Debuff, cost: int) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return
	# Sacrifice HP to remove the debuff
	stats.take_direct_damage(cost)
	var debuff_mgr = main.player.get_debuff_manager()
	if debuff_mgr:
		debuff_mgr.remove_debuff(debuff.debuff_type)
	var debuff_name = Debuff.DebuffType.keys()[debuff_type].capitalize()
	main.add_battle_log("Point to Prove: Sacrificed %d HP to ignore %s!" % [cost, debuff_name], Color(0.9, 0.7, 0.3))

func _on_point_to_prove_declined(debuff_type: int) -> void:
	var debuff_name = Debuff.DebuffType.keys()[debuff_type].capitalize()
	main.add_battle_log("Point to Prove: Accepted %s." % debuff_name, Color(0.6, 0.6, 0.6))

# ============================================
# STEPHEN SKILL TREE PASSIVE TRIGGERS
# ============================================

func _trigger_skill_tree_stephen_on_attack(card: Card, target, isolation_ref = null) -> int:
	## Returns bonus damage from Stephen passives (folded into the card's
	## damage before it executes). `isolation_ref` is the enemy Deadly judges
	## for a card aimed at a tile (the one nearest the aim).
	var stats = main.player.get_stats()
	if not stats:
		return 0
	var bonus = 0
	if isolation_ref == null:
		isolation_ref = target

	# "Damage" and "offensive" in Stephen's text mean the OFFENSIVE rider:
	# Attack cards and offensive-tagged spells alike. Scouted and Skilled
	# Momentum speak of attacks and stay Attack-type only.
	var offensive: bool = card.is_offensive()

	# Deadly: rank-scaled +2..16 damage (and +2%..30% crit damage, applied via
	# st_deadly_crit_active) when the target has no allies within 2 cells
	if offensive:
		bonus += deadly_flat_bonus(isolation_ref)

	# Eagle Eye: ranged offensive cards deal additional damage based on their
	# range (rank-scaled 100%..142% of the card's full range: the base 5, its
	# own modifier, and every in-play range bonus on top)
	if stats.has_skill_tree_passive("eagle_eye") and card.is_ranged and offensive:
		var ee_mult: int = PassiveScaling.value("eagle_eye", "multiplier", stats.get_passive_level("eagle_eye"))
		var ee_range: int = maxi(1, main._ranged_card_max_range(card, true))
		var ee_bonus: int = maxi(1, roundi(ee_range * ee_mult / 100.0))
		bonus += ee_bonus
		main.add_battle_log("Eagle Eye: +%d damage (range %d)" % [ee_bonus, ee_range], Color(0.4, 0.9, 0.4))

	# Scouted: hitting the same enemy 3 times in a row → rank-scaled bonus range
	# (2..6) and an auto-crit with rank-scaled bonus crit damage on the next
	# attack, usable against ANY enemy
	if stats.has_skill_tree_passive("scouted") and card.is_attack() and target and target is Enemy:
		var enemy_id = target.get_instance_id()
		if stats.st_scouted_bonus_active:
			# Consume on any target: auto-crit handled via a Keen roll applied when bonus activated
			stats.st_scouted_bonus_active = false
			stats.st_scouted_target_id = enemy_id
			stats.st_scouted_hits = 1  # This hit counts as the first of a new streak
			main.add_battle_log("Scouted: bonus consumed!", Color(0.4, 0.9, 0.4))
		elif enemy_id == stats.st_scouted_target_id:
			stats.st_scouted_hits += 1
			if stats.st_scouted_hits >= 3:
				stats.st_scouted_bonus_active = true
				stats.st_scouted_hits = 0
				# Auto-crit on the next ATTACK (designer, 2026-10-30: attacks
				# only) — rolled from st_scouted_crit_active in
				# BuffManager.roll_crit, which only an attack arms; a spell's
				# roll neither gains nor spends it (a generic Keen roll did).
				var sc_range: int = PassiveScaling.value("scouted", "range", stats.get_passive_level("scouted"))
				main.add_battle_log("Scouted: 3 hits! +%d range and auto-crit on your next attack — any target!" % sc_range, Color(0.4, 0.9, 0.4))
		else:
			# Switched targets — reset streak
			stats.st_scouted_target_id = enemy_id
			stats.st_scouted_hits = 1

	# Skilled Momentum: after a rank-scaled streak of attacks (10..3), the next
	# plays twice. 10 tempo cooldown.
	if stats.has_skill_tree_passive("skilled_momentum") and card.is_attack():
		var sm_required: int = PassiveScaling.value("skilled_momentum", "attacks_required", stats.get_passive_level("skilled_momentum"))
		stats.st_consecutive_attacks += 1
		if stats.st_consecutive_attacks >= sm_required + 1 \
				and main.tempo_manager.get_global_tempo() - stats.st_skilled_momentum_last_tempo >= 10:
			stats.st_consecutive_attacks = 0
			stats.st_skilled_momentum_last_tempo = main.tempo_manager.get_global_tempo()
			# The card is played again, in full (its own crit roll, riders and
			# debuffs), for no tempo: main runs the second execution.
			stats.st_skilled_momentum_echo = true
			main.add_battle_log("Skilled Momentum: %s plays twice!" % card.card_name, Color(0.9, 0.3, 0.3))

	# Swing for the Fences: ANY card with >4 tempo cost deals its tempo cost
	# times a rank-scaled multiplier (100%..380%) as additional damage — to
	# the card's enemy target, or to the nearest enemy when it has none.
	if stats.has_skill_tree_passive("swing_for_the_fences") and card.tempo_cost > 4:
		var sf_mult: int = PassiveScaling.value("swing_for_the_fences", "multiplier", stats.get_passive_level("swing_for_the_fences"))
		var sf_bonus: int = maxi(1, roundi(card.tempo_cost * sf_mult / 100.0))
		if (target is Enemy and is_instance_valid(target)) or (card.is_offensive() and (card.base_damage > 0 or card.damage > 0)):
			# Rides the card's own damage (every enemy an AoE touches gets it).
			bonus += sf_bonus
			main.add_battle_log("Swing for the Fences: +%d damage!" % sf_bonus, Color(0.8, 0.4, 0.9))
		else:
			var sf_target = main._get_nearest_enemy()
			if sf_target and sf_target.has_method("take_damage"):
				sf_target.take_damage(sf_bonus, true)
				main.add_battle_log("Swing for the Fences: %d damage to %s!" % [sf_bonus, sf_target.enemy_name], Color(0.8, 0.4, 0.9))

	return bonus

## Deadly's flat bonus for a hit on `target` (0 when the passive is absent
## or the target has company). The auto attack reads this too.
func deadly_flat_bonus(target) -> int:
	var stats = main.player.get_stats() if main.player else null
	if not stats or not stats.has_skill_tree_passive("deadly") or not _deadly_isolated(target):
		return 0
	var deadly_dmg: int = PassiveScaling.value("deadly", "damage", stats.get_passive_level("deadly"))
	main.add_battle_log("Deadly: +%d damage (isolated target)" % deadly_dmg, Color(0.9, 0.3, 0.3))
	return deadly_dmg

## Arm an attack's crit roll: Deadly's crit damage vs an isolated target and
## the Attack-only gate Exposed Blind Spot reads. The auto attack calls this
## around its roll; cards go through arm_pre_attack_passives.
func arm_basic_attack_roll(target) -> void:
	var stats = main.player.get_stats() if main.player else null
	if not stats:
		return
	stats.st_pre_attack_is_attack = true
	stats.st_pre_attack_is_offensive = true
	stats.st_pre_attack_armed = true
	PlayerStats.hit_source_offensive = true
	PlayerStats.hit_source_direct = true
	stats.st_deadly_crit_active = stats.has_skill_tree_passive("deadly") and _deadly_isolated(target)
	_serial_killer_ambush(stats, target)

## Serial Killer (Cory): attacking an enemy you're invisible to is an
## auto-crit — and the ambush reveals you to them. Attacks and the auto
## attack; a spell is not an attack.
func _serial_killer_ambush(stats, target) -> void:
	if stats.has_skill_tree_passive("serial_killer") \
			and target is Enemy and is_instance_valid(target) \
			and main.player in target.invisible_to_players:
		target.invisible_to_players.erase(main.player)
		var buff_mgr = main.player.get_buff_manager()
		if buff_mgr:
			buff_mgr.apply_buff(Buff.create_keen_rolls(100, 1, "Serial Killer"))
		main.add_battle_log("Serial Killer: ambush! Guaranteed crit — %s can see you now." % target.enemy_name, Color(0.3, 0.7, 1.0))

func _deadly_isolated(target) -> bool:
	## Deadly: true when the target has no living allies within 2 tiles of it.
	if not (target is Enemy) or not is_instance_valid(target):
		return false
	if not main.enemy_spawner:
		return true
	for enemy in main.enemy_spawner.get_living_enemies():
		if enemy == target:
			continue
		# Grid cells, as every other "within N spaces" is measured (height ignored).
		var cells: int = main.grid_manager.get_distance_in_cells(target.position, enemy.position) if main.grid_manager else int(round(target.position.distance_to(enemy.position)))
		if cells <= 2:
			return false
	return true

func arm_pre_attack_passives(card: Card, target) -> void:
	## Called right before an attack card executes, with the resolve-time
	## target — arms passives the in-execution crit roll needs to see.
	## Cleared by clear_pre_attack_passives() after execution.
	var stats = main.player.get_stats()
	if not stats:
		return
	var is_attack: bool = card != null and card.is_attack()   # not a spell
	var is_offensive: bool = card != null and card.is_offensive()
	# Exposed Blind Spot's crit is spent by an Attack's roll only; Redemption's
	# and Strengthen by an offensive card's.
	stats.st_pre_attack_is_attack = is_attack
	stats.st_pre_attack_is_offensive = is_offensive
	stats.st_pre_attack_armed = true

	# Deadly (Stephen): rank-scaled bonus crit damage vs a target with no allies
	# within 2 cells — on any offensive card, attack or spell.
	stats.st_deadly_crit_active = is_offensive \
		and stats.has_skill_tree_passive("deadly") and _deadly_isolated(target)

	# Scouted (Stephen): the scouted strike carries rank-scaled bonus crit damage.
	stats.st_scouted_crit_active = is_attack and stats.st_scouted_bonus_active \
		and stats.has_skill_tree_passive("scouted")

	# Snapshot the target's pre-hit state for post-resolution passives that
	# judge "as it was before the hit" conditions (Surprise Opener, which
	# fires on any offensive card — a spell's first strike counts too).
	if is_offensive and target is Enemy and is_instance_valid(target):
		stats.st_pre_attack_target_id = target.get_instance_id()
		stats.st_pre_attack_armor = target.current_armor
		stats.st_pre_attack_health = target.current_health
		stats.st_pre_attack_damaged = bool(target.get("has_been_damaged")) if target is Enemy else false
	else:
		stats.st_pre_attack_target_id = -1

	# Serial Killer (Cory): an ATTACK on an enemy you're invisible to.
	if is_attack:
		_serial_killer_ambush(stats, target)

func clear_pre_attack_passives() -> void:
	var stats = main.player.get_stats()
	if stats:
		stats.st_deadly_crit_active = false
		stats.st_scouted_crit_active = false
		stats.st_pre_attack_is_attack = false
		stats.st_pre_attack_is_offensive = false
		stats.st_pre_attack_armed = false

func _trigger_skill_tree_stephen_on_ranged_attack(_card: Card, _target) -> void:
	# Elemental Conclusion is now handled via _on_enemy_debuff_applied to add +1 when applying burn/cold/shock
	pass

func _trigger_skill_tree_stephen_on_expose(target) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Easy Target: when exposing an enemy, deal your damage again — repeat the
	# damage of the hit that broke the armor, not a generic strength swing —
	# and gain rank-scaled Strengthen (1..15).
	if stats.has_skill_tree_passive("easy_target") and target and target.has_method("take_damage"):
		var dmg: int = target.last_player_hit_damage if ("last_player_hit_damage" in target and target.last_player_hit_damage > 0) else stats.get_effective_physical_damage(0)
		target.take_damage(dmg, true)
		var et_str: int = PassiveScaling.value("easy_target", "strengthen", stats.get_passive_level("easy_target"))
		var buff_mgr = main.player.get_buff_manager()
		if buff_mgr:
			buff_mgr.apply_buff(Buff.create_strengthen(et_str, 3, "Easy Target"))
		main.add_battle_log("Easy Target: repeated %d damage on expose, +%d Strengthen!" % [dmg, et_str], Color(0.9, 0.3, 0.3))

func _trigger_skill_tree_stephen_on_attacked(attacker) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Exposed Blind Spot: when struck with a MELEE attack, gain crit chance =
	# number of non-attack cards in hand × rank-scaled % per card (1%..4.5%)
	if stats.has_skill_tree_passive("exposed_blind_spot") and _is_adjacent_to_player(attacker):
		var non_attack_count = 0
		for c in main.deck_manager.hand:
			if not c.is_attack():  # a spell is not an attack, offensive or not
				non_attack_count += 1
		if non_attack_count > 0:
			var ebs_per: float = PassiveScaling.value("exposed_blind_spot", "crit_per_card", stats.get_passive_level("exposed_blind_spot"))
			# Exactly as written (1.25%/card stays 1.25); a new strike overwrites.
			stats.st_exposed_blind_spot_crit = non_attack_count * ebs_per
			main.add_battle_log("Exposed Blind Spot: +%.2f%% crit on next attack!" % stats.st_exposed_blind_spot_crit, Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_stephen_on_card_play(card: Card) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Skilled Momentum: reset counter if non-attack card is played
	if stats.has_skill_tree_passive("skilled_momentum") and not card.is_attack():
		stats.st_consecutive_attacks = 0

	# Lethal Resourcefulness: 3 or less cards in hand + non-attack → free basic
	# attack (rank-scaled tempo cooldown 40..12)
	if stats.has_skill_tree_passive("lethal_resourcefulness") and not stats.st_lethal_resource_attacking:
		var lr_cooldown: int = PassiveScaling.value("lethal_resourcefulness", "cooldown", stats.get_passive_level("lethal_resourcefulness"))
		if not card.is_attack() and main.deck_manager.hand.size() <= 3 \
				and main.tempo_manager.get_global_tempo() - stats.st_lethal_last_tempo >= lr_cooldown:
			# A real auto attack — the weapon decides the reach (a bow shoots 5,
			# a blade the next tile) — at the nearest enemy inside it, for no tempo.
			var reach: int = main._basic_attack_reach()
			var target = null
			var best: int = reach + 1
			for e in main.enemy_spawner.get_living_enemies():
				var d: int = main._get_distance_to_target(e)
				if d <= reach and d < best:
					best = d
					target = e
			if target:
				stats.st_lethal_last_tempo = main.tempo_manager.get_global_tempo()
				stats.st_lethal_resource_attacking = true
				main.add_battle_log("Lethal Resourcefulness: free attack on %s!" % target.enemy_name, Color(0.3, 0.7, 1.0))
				main._execute_basic_attack(target, true)
				stats.st_lethal_resource_attacking = false

## Patience is a Virtue: one Endured Tolerance per this much Glut.
const PATIENCE_GLUT_PER_CARD := 5

func _trigger_skill_tree_stephen_on_glut(glut_amount: int) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Patience is a Virtue (designer, 2026-10-24): on receiving Glut, one
	# Endured Tolerance per 5 Glut (at least one) comes into the hand as a
	# draw — so Clean Exchange and the other on-draw passives see it. Its
	# Erase 20 waits for the Glut to end; a full hand loses the rest.
	if stats.has_skill_tree_passive("patience_is_a_virtue") and glut_amount > 0:
		var pv_pct: int = PassiveScaling.value("patience_is_a_virtue", "resist", stats.get_passive_level("patience_is_a_virtue"))
		var pv_count: int = maxi(1, glut_amount / PATIENCE_GLUT_PER_CARD)
		var pv_added := 0
		for i in range(pv_count):
			if main.deck_manager.add_card_as_drawn(Card.create_endured_tolerance(pv_pct)):
				pv_added += 1
		if pv_added > 0:
			main.add_battle_log("Patience is a Virtue: %d Endured Tolerance to hand!" % pv_added, Color(0.8, 0.4, 0.9))
		if pv_added < pv_count:
			main.add_battle_log("Patience is a Virtue: hand full, %d Endured Tolerance lost." % (pv_count - pv_added), Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_stephen_on_dex_proc() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Dominate: on attack speed proc, gain a 30m/0t basic attack card and
	# rank-scaled Strengthen (2..16). 5 tempo cooldown — at very low proc
	# thresholds the extra attack would otherwise chain into the next proc
	# and loop forever.
	if stats.has_skill_tree_passive("dominate") and stats.st_dominate_cooldown <= 0:
		stats.st_dominate_cooldown = 5
		# The sheet's Basic Attack card, at Dominate's own 30m/0t price.
		var free_attack = Card.create_basic_attack()
		free_attack.mana_cost = 30
		free_attack.tempo_cost = 0
		main.deck_manager._apply_conditional_range(free_attack)  # a bow makes it ranged 5
		main.deck_manager.hand.append(free_attack)
		main.deck_manager.hand_updated.emit()
		var dom_str: int = PassiveScaling.value("dominate", "strengthen", stats.get_passive_level("dominate"))
		var buff_mgr = main.player.get_buff_manager()
		if buff_mgr:
			buff_mgr.apply_buff(Buff.create_strengthen(dom_str, 3, "Dominate"))
		main.add_battle_log("Dominate: 30m/0t attack card, +%d Strengthen!" % dom_str, Color(0.8, 0.4, 0.9))

# ============================================
# CORY SKILL TREE PASSIVE TRIGGERS
# ============================================

func _trigger_skill_tree_cory_on_mana_gain(amount: int, is_regen: bool) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Energy Barrier: every 3rd non-regen mana gain → put Energy Barrier in hand
	# (the card's armor scales with rank: 3..17)
	if stats.has_skill_tree_passive("energy_barrier") and not is_regen and amount > 0:
		stats.st_mana_gain_counter += 1
		if stats.st_mana_gain_counter >= 3:
			stats.st_mana_gain_counter = 0
			var eb_armor: int = PassiveScaling.value("energy_barrier", "armor", stats.get_passive_level("energy_barrier"))
			var barrier = Card.create_energy_barrier(eb_armor)
			main.deck_manager.hand.append(barrier)
			main.deck_manager.hand_updated.emit()
			main.add_battle_log("Energy Barrier: defense card added to hand!", Color(0.9, 0.3, 0.3))

## Put Self Reliance's discount on a random card in hand that still costs
## mana. Returns false when no card can take it.
func _self_reliance_discount_hand(stats: PlayerStats) -> bool:
	var paid: Array[Card] = []
	for c in main.deck_manager.hand:
		if c.mana_cost - c.temp_mana_discount > 0:
			paid.append(c)
	if paid.is_empty():
		return false
	_self_reliance_apply(stats, paid[randi() % paid.size()])
	return true

func _self_reliance_apply(stats: PlayerStats, card: Card) -> void:
	var sr_discount: int = PassiveScaling.value("self_reliance", "mana_discount", stats.get_passive_level("self_reliance"))
	var sr_applied: int = mini(sr_discount, card.mana_cost - card.temp_mana_discount)
	card.apply_hand_discount(sr_applied)
	main.deck_manager.hand_updated.emit()
	main.add_battle_log("Self Reliance: %s costs -%dm" % [card.card_name, sr_applied], Color(0.9, 0.3, 0.3))

func _trigger_skill_tree_cory_on_card_play(card: Card) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Self Reliance: the 3rd card played in one tempo cycle puts a rank-scaled
	# mana discount (10..80m, capped at the card's cost) on a random paid card
	# in hand, where it sits until that card is played. It is a cost cut on
	# the card, not mana gained (so Energy Barrier never counts it). The count
	# starts over so the NEXT three earn the next one.
	if stats.has_skill_tree_passive("self_reliance"):
		stats.st_cards_this_cycle.append(card.card_type_name)
		if stats.st_cards_this_cycle.size() >= 3:
			stats.st_cards_this_cycle.clear()
			if not _self_reliance_discount_hand(stats):
				# Nothing in hand can take it: the next paid card drawn does.
				stats.st_self_reliance_discount = true

	# Budding: track card types (no back-to-back same type)
	if stats.has_skill_tree_passive("budding"):
		# "An offensive card, a utility and a defense" (designer, 2026-10-30):
		# an attack or an offensive spell fills the offensive slot alike.
		var ctype = ""
		if card.is_offensive():
			ctype = "offensive"
		else:
			match card.card_type:
				Card.CardType.DEFENSE: ctype = "defense"
				Card.CardType.UTILITY: ctype = "utility"

		if ctype != "":
			if ctype == stats.st_budding_last_type:
				# Back-to-back same type — reset tracking
				stats.st_budding_types.clear()
				stats.st_budding_types.append(ctype)
			else:
				if ctype not in stats.st_budding_types:
					stats.st_budding_types.append(ctype)
			stats.st_budding_last_type = ctype

			# Check if all 3 types played — heal and temp HP scale with rank (5..19)
			if stats.st_budding_types.has("offensive") and stats.st_budding_types.has("defense") and stats.st_budding_types.has("utility"):
				var bud_amount: int = PassiveScaling.value("budding", "amount", stats.get_passive_level("budding"))
				stats.heal(bud_amount)
				stats.add_temp_health(bud_amount, 15)
				stats.st_budding_types.clear()
				stats.st_budding_last_type = ""
				main.add_battle_log("Budding: healed %d, +%d temp HP!" % [bud_amount, bud_amount], Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_cory_on_damage_taken(damage: int) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Expel Negativity: transfer a debuff to an enemy when below the rank-scaled
	# HP threshold (35%..63%). 2 charges, refreshed 10 tempo after both are
	# spent; only one charge can trigger per damage event.
	if stats.has_skill_tree_passive("expel_negativity"):
		_expel_try_refresh_charges(stats)
		var en_threshold: float = PassiveScaling.value("expel_negativity", "hp_threshold", stats.get_passive_level("expel_negativity"))
		# "Drop below" the threshold, as written: exactly at it does not count.
		if stats.st_expel_charges > 0 and stats.get_health_percent() < en_threshold:
			var debuff_mgr = main.player.get_debuff_manager()
			# Only debuffs an enemy can actually carry are transferable — the
			# player's names differ from the enemy's keys (Slowed → slow).
			var transferable: Array = []
			if debuff_mgr:
				for d in debuff_mgr.debuffs:
					if PLAYER_DEBUFF_TO_ENEMY_KEY.has(d.debuff_name):
						transferable.append(d)
			if not transferable.is_empty():
				var debuff = transferable[randi() % transferable.size()]
				var target = main._get_nearest_enemy()
				if target and target.has_method("apply_debuff"):
					stats.st_expel_charges -= 1
					var en_key: String = PLAYER_DEBUFF_TO_ENEMY_KEY[debuff.debuff_name]
					target.apply_debuff(en_key, expel_transfer_amount(debuff, en_key))
					debuff_mgr.remove_debuff(debuff.debuff_type)
					main.add_battle_log("Expel Negativity: transferred %s to %s! (%d charge(s) left)" % [debuff.debuff_name, target.enemy_name, stats.st_expel_charges], Color(0.9, 0.3, 0.3))
					if stats.st_expel_charges <= 0:
						stats.st_expel_last_used_tempo = main.tempo_manager.get_global_tempo()

## Player debuff display names → the enemy's apply_debuff keys (Expel
## Negativity). Anything missing here has no enemy counterpart (Cuffed,
## Staggered, Clumsy, Brittle, Blind, Weighted, Hexed, Locked, Drain, Lost).
const PLAYER_DEBUFF_TO_ENEMY_KEY := {
	"Bleed": "bleed", "Stun": "stun", "Disarm": "disarmed", "Silence": "silenced",
	"Burn": "burn", "Poison": "poison", "Cursed": "cursed", "Frozen": "cold",
	"Shocked": "shock", "Slowed": "slow", "Rooted": "root", "Vulnerable": "vulnerable",
	"Cold": "cold", "Weakened": "weaken",
}
## The enemy keys whose apply_debuff value is a timer in raw tempo.
const EXPEL_TIMER_KEYS := ["stun", "disarmed", "silenced", "root", "cursed"]

## How much of a player debuff Expel Negativity hands over, in the enemy key's
## own unit. Player timed debuffs (Stun, Disarm, Silence, Rooted, Cursed)
## carry value 0 and their length in `duration`, so they move as the tempo
## they had left; stack debuffs move their stacks. A stack debuff riding a
## fixed timer (Approach's Slowed) moves as the stacks that timer is worth.
## Frozen has no enemy timer of its own: it arrives as a full 5 Cold, the
## amount that freezes an enemy.
static func expel_transfer_amount(d: Debuff, en_key: String) -> int:
	if d.debuff_type == Debuff.DebuffType.FROZEN:
		return 5
	if en_key in EXPEL_TIMER_KEYS:
		if d.duration > 0:
			return d.duration
		return maxi(1, d.value) * Debuff.STACK_TEMPO
	if d.clock_timed and d.duration > 0:
		return maxi(1, ceili(d.duration / float(Debuff.STACK_TEMPO)))
	return maxi(1, d.value)

func _expel_try_refresh_charges(stats: PlayerStats) -> void:
	## Refresh Expel Negativity charges if 10 tempo has passed since exhaustion.
	if stats.st_expel_charges <= 0:
		var elapsed = main.tempo_manager.get_global_tempo() - stats.st_expel_last_used_tempo
		if elapsed >= 10:
			stats.st_expel_charges = 2

func _trigger_skill_tree_cory_on_heal() -> void:
	pass  # (Expel Negativity no longer resets on heal — it runs on charges.)

func _trigger_skill_tree_cory_on_attack(card: Card, target) -> int:
	## Returns bonus damage from Cory passives (dealt after the card resolves).
	var stats = main.player.get_stats()
	if not stats:
		return 0
	var bonus = 0

	# (Eat's +1% damage per point below the threshold is a hit modifier — see
	# modify_player_hit — so cards, gauntlet skills and the auto attack all
	# carry it, and DoT ticks never do.)
	if card == null or target == null:
		return 0

	return bonus

func _trigger_skill_tree_cory_on_kill(enemy: Enemy) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Eat: killing an enemy with a card, a gauntlet skill or the auto attack
	# (its last hit was the player's own, not a tick or a summon) heals a
	# rank-scaled % of YOUR max HP (1%..15%)
	if stats.has_skill_tree_passive("eat") and bool(enemy.get("last_hit_direct")):
		var eat_heal_pct: int = PassiveScaling.value("eat", "heal_percent", stats.get_passive_level("eat"))
		var heal_amount = max(1, floori(stats.max_health * eat_heal_pct / 100.0))
		stats.heal(heal_amount)
		main.add_battle_log("Eat: healed %d HP!" % heal_amount, Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_cory_on_enemy_damaged(enemy: Enemy, damage: int) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Serial Killer: first time enemy drops below the rank-scaled HP threshold
	# (11%..25%) → player permanently invisible to them
	if stats.has_skill_tree_passive("serial_killer") and enemy.is_alive():
		var enemy_id = enemy.get_instance_id()
		if enemy_id not in stats.st_serial_killer_enemies:
			var sk_threshold: float = PassiveScaling.value("serial_killer", "hp_threshold", stats.get_passive_level("serial_killer"))
			var hp_pct = float(enemy.current_health) / float(enemy.max_health)
			if hp_pct < sk_threshold:  # "drops below", as written
				stats.st_serial_killer_enemies[enemy_id] = true
				# Add player to enemy's ignore list so it never targets them again
				enemy.target = null
				if main.player not in enemy.invisible_to_players:
					enemy.invisible_to_players.append(main.player)
				main.add_battle_log("Serial Killer: invisible to %s!" % enemy.enemy_name, Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_cory_on_debuff_applied(target, debuff_name: String, value: int, was_new: bool = true) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Prey on the Weak: NEW debuff type on an enemy below 50% HP → rank-scaled
	# damage (3..17). Unique debuffs only — re-stacking a debuff the enemy
	# already has doesn't re-trigger it.
	if stats.has_skill_tree_passive("prey_on_the_weak") and was_new and target and target is Enemy:
		var hp_pct = float(target.current_health) / float(target.max_health)
		if hp_pct < 0.5 and target.has_method("take_damage"):
			var pw_damage: int = PassiveScaling.value("prey_on_the_weak", "damage", stats.get_passive_level("prey_on_the_weak"))
			target.take_damage(pw_damage, true)
			main.add_battle_log("Prey on the Weak: %d damage to %s!" % [pw_damage, target.enemy_name], Color(0.3, 0.7, 1.0))

func _trigger_skill_tree_cory_on_cycle() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Self Reliance: reset cards-this-cycle counter
	stats.st_cards_this_cycle.clear()

	# (Regrowth's cooldown ticks per tempo in _trigger_skill_tree_on_tempo.)

	# Death as Lifeblood: every cycle, regen per enemy within 2 squares
	# (rank-scaled: 1..5 each, counting at most 3..12 enemies)
	if stats.has_skill_tree_passive("death_as_lifeblood"):
		var dal_lvl: int = stats.get_passive_level("death_as_lifeblood")
		var dal_regen: int = PassiveScaling.value("death_as_lifeblood", "regen_per_enemy", dal_lvl)
		var dal_max: int = PassiveScaling.value("death_as_lifeblood", "max_enemies", dal_lvl)
		var nearby = main.enemy_spawner.get_enemies_in_radius(main.player.position, 2.0) if main.enemy_spawner else []
		var counted: int = mini(nearby.size(), dal_max)
		if counted > 0:
			# Regen, not an "actual heal" — ring heal counters and heal-triggered
			# passives skip it.
			stats._passive_heal = true
			stats.heal(counted * dal_regen)
			stats._passive_heal = false
			main.add_battle_log("Death as Lifeblood: regenerated %d HP (%d enemies)" % [counted * dal_regen, counted], Color(0.4, 0.9, 0.4))

func _trigger_skill_tree_cory_on_hand_empty() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Regrowth: draw 4 cards when hand is empty (rank-scaled cooldown 25..11 tempo)
	if stats.has_skill_tree_passive("regrowth") and stats.st_regrowth_cooldown <= 0:
		stats.st_regrowth_cooldown = PassiveScaling.value("regrowth", "cooldown", stats.get_passive_level("regrowth"))
		for i in range(4):
			main.deck_manager.attempt_draw()
		main.add_battle_log("Regrowth: drew 4 cards!", Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_cory_on_shuffle() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Circle of Life: gain rank-scaled armor and the same bonus damage for 3
	# offensive cards (10..24) — attacks and spells alike, unlike other
	# Strengthen
	if stats.has_skill_tree_passive("circle_of_life"):
		var col_amount: int = PassiveScaling.value("circle_of_life", "amount", stats.get_passive_level("circle_of_life"))
		stats.add_armor(col_amount)
		var buff_mgr = main.player.get_buff_manager()
		if buff_mgr:
			var col_buff := Buff.new(Buff.BuffType.STRENGTHEN, col_amount, -1, 3)
			col_buff.source_name = "Circle of Life"
			col_buff.offensive_reach = true
			col_buff._set_name_and_description()
			buff_mgr.apply_buff(col_buff)
		main.add_battle_log("Circle of Life: +%d armor, +%d damage (3 offensive cards)!" % [col_amount, col_amount], Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_cory_on_enemy_enter_melee(enemy: Enemy) -> void:
	# Territorial Death: re-apply 1 random existing debuff
	_territorial_death_reapply(enemy, "")

func _trigger_skill_tree_cory_on_enemy_leave_melee(enemy: Enemy) -> void:
	# Territorial Death: re-apply 1 random existing debuff when enemy leaves melee range
	_territorial_death_reapply(enemy, " (leaving)")

func _territorial_death_reapply(enemy: Enemy, log_suffix: String) -> void:
	## Shared Territorial Death body — rank-scaled tempo cooldown (15..1) gates
	## the re-apply, shared across enter and leave triggers.
	var stats = main.player.get_stats()
	if not stats:
		return
	if not stats.has_skill_tree_passive("territorial_death") or not enemy.has_method("get_active_effects"):
		return
	var td_cooldown: int = PassiveScaling.value("territorial_death", "cooldown", stats.get_passive_level("territorial_death"))
	if main.tempo_manager.get_global_tempo() - stats.st_territorial_last_tempo < td_cooldown:
		return
	# Only effects that map back onto an apply_debuff key can be re-applied;
	# the cooldown is spent only when something actually lands.
	var reapplicable: Array = []
	for fx in enemy.get_active_effects():
		if Enemy.debuff_key_for_effect(str(fx.get("name", ""))) != "":
			reapplicable.append(fx)
	if reapplicable.size() > 0 and enemy.has_method("apply_debuff"):
		var random_effect = reapplicable[randi() % reapplicable.size()]
		var key: String = Enemy.debuff_key_for_effect(str(random_effect.get("name", "")))
		stats.st_territorial_last_tempo = main.tempo_manager.get_global_tempo()
		enemy.apply_debuff(key, 1)  # one more stack / charge of it
		main.add_battle_log("Territorial Death: re-applied %s to %s%s!" % [random_effect.get("name", "?"), enemy.enemy_name, log_suffix], Color(0.4, 0.9, 0.4))

# ============================================
# JEREMY SKILL TREE PASSIVE TRIGGERS
# ============================================

## I Heal You: 3 HP to every ally within 3 cells (Manhattan) of Jeremy —
## other players, the dojo's practice allies, and every summon (wolves,
## specters, the penguin…). "Allies … of you": never Jeremy himself.
## Returns how many were healed.
func _i_heal_you_pulse() -> int:
	var healed := 0
	var gm = main.grid_manager
	if gm == null:
		return 0
	var me = main.player.get_stats()
	for ally in main._all_allies():
		if ally == null or not is_instance_valid(ally) or not ally.has_method("get_stats"):
			continue
		var a_stats = ally.get_stats()
		if a_stats and a_stats.current_health > 0 and gm.get_distance_in_cells(main.player.position, ally.position) <= 3:
			if ally == main.player:
				a_stats.heal(3)  # Jeremy heals himself too (his own heal) — recorded ruling
			else:
				# An ally heal Jeremy performs: his Blood Libation stacks boost it.
				a_stats.heal(me.boost_performed_heal(3) if me else 3, true, true)
			healed += 1
	if main.enemy_spawner:
		for s in main.enemy_spawner.summons:
			if s == null or not is_instance_valid(s) or not s.has_method("heal") or bool(s.get("is_dead")):
				continue
			if gm.get_distance_in_cells(main.player.position, s.position) <= 3:
				s.heal(me.boost_performed_heal(3) if me else 3)
				healed += 1
	return healed

## A card's wind-up has begun (its first tick; a 0-tempo card at play).
## Arcane Overflow reads the mana pool HERE: a spell that starts ticking
## with the caster at 0 mana primes the next spell for -1 tempo.
func on_card_ticks_started(card: Card) -> void:
	var stats = main.player.get_stats() if main.player else null
	if not stats or card == null:
		return
	if stats.has_skill_tree_passive("arcane_overflow") and card.school == Card.CardSchool.SPELL \
			and card.mana_cost > 0 and stats.current_mana <= 0:
		var ao_cooldown: int = PassiveScaling.value("arcane_overflow", "cooldown", stats.get_passive_level("arcane_overflow"))
		if main.tempo_manager.get_global_tempo() - stats.st_arcane_overflow_last_tempo >= ao_cooldown:
			stats.st_arcane_overflow_last_tempo = main.tempo_manager.get_global_tempo()
			stats.st_arcane_overflow_discount = true
			main.add_battle_log("Arcane Overflow: 0 mana! Next offensive card -1 tempo", Color(0.9, 0.3, 0.3))

## `aim_was_empty`: whether the aimed tile stood empty when the card was
## PLAYED (Main captures it with the aim); null judges it now (callers
## without a play-time reading).
func _trigger_skill_tree_jeremy_on_card_play(card: Card, target, aim_world = null, aim_was_empty = null) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# (Arcane Overflow primes in on_card_ticks_started and is spent at play
	# time in main.play_selected_card — one spell, once.)

	# Mana Surge: track mana spending, 10 mana in 5 tempo → add Mana Surge card
	if stats.has_skill_tree_passive("mana_surge") and card.mana_cost > 0:
		var current_tempo = main.tempo_manager.global_tempo
		stats.st_mana_spent_window.append({"amount": card.mana_cost, "tempo": current_tempo})
		# Purge entries older than 5 tempo
		var fresh: Array = []
		for entry in stats.st_mana_spent_window:
			if current_tempo - entry["tempo"] <= 5:
				fresh.append(entry)
		stats.st_mana_spent_window = fresh
		# Check total
		var total_spent = 0
		for entry in stats.st_mana_spent_window:
			total_spent += entry["amount"]
		if total_spent >= 100:
			stats.st_mana_spent_window.clear()
			# The conjured card's damage scales with rank (4..18)
			var ms_damage: int = PassiveScaling.value("mana_surge", "damage", stats.get_passive_level("mana_surge"))
			var surge = Card.create_mana_surge(ms_damage)
			main.deck_manager.add_card_to_hand(surge)
			main.add_battle_log("Mana Surge: card added to hand!", Color(0.9, 0.3, 0.3))

	# Fresh Start: playing a card that empties hand → cleanse a debuff
	# (rank-scaled tempo cooldown 25..11)
	if stats.has_skill_tree_passive("fresh_start") and main.deck_manager.hand.is_empty():
		var fs_cooldown: int = PassiveScaling.value("fresh_start", "cooldown", stats.get_passive_level("fresh_start"))
		if main.tempo_manager.get_global_tempo() - stats.st_fresh_start_last_tempo >= fs_cooldown:
			var debuff_mgr = main.player.get_debuff_manager()
			if debuff_mgr and debuff_mgr.debuffs.size() > 0:
				stats.st_fresh_start_last_tempo = main.tempo_manager.get_global_tempo()
				var removed = debuff_mgr.debuffs[0]
				debuff_mgr.remove_debuff(removed.debuff_type)
				main.add_battle_log("Fresh Start: cleansed %s!" % removed.debuff_name, Color(0.8, 0.4, 0.9))

	# Seance: an OFFENSIVE card aimed at an EMPTY tile (a point-targeted cast whose
	# tile holds no unit) raises a Specter on that tile: a summon enemies
	# target by proximity, 25 tempo, HP and death damage 5..33 by rank.
	# The tile is the card's target point — a burst's centre, the green dot
	# — and "empty" is judged when the card was played (designer,
	# 2026-11-08): a Fireball at an enemy's tile that kills or shoves it
	# raises nothing. The Specter still needs the tile free now to stand on.
	if stats.has_skill_tree_passive("seance") and card.is_offensive() \
			and "point" in card.target_types and aim_world != null and main.grid_manager:
		var cell: Vector2i = main.grid_manager.world_to_grid(aim_world)
		var was_empty: bool = bool(aim_was_empty) if aim_was_empty != null else main._cell_is_empty_for_summon(cell)
		if was_empty and main._cell_is_empty_for_summon(cell):
			var sp_value: int = PassiveScaling.value("seance", "specter", stats.get_passive_level("seance"))
			if main._spawn_specter(cell, sp_value):
				main.add_battle_log("Seance: Specter raised on the empty tile (%d HP, 25 tempo)" % sp_value, Color(0.7, 0.5, 1.0))

func _trigger_skill_tree_jeremy_on_cycle() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# (Whispers of the Flock, Haunted Rebuke, I Heal You and Kinetic Armor run
	# on raw tempo in _trigger_skill_tree_on_tempo — their rank-scaled values
	# are not multiples of 5.)

	# (Seance specters are summon nodes now: main ticks them per tempo.)

## Every raw tempo tick: the timers whose rank-scaled values are exact tempo
## counts (cooldowns 25→11, intervals 18→4…) — a 5-tempo cycle step would
## flatten three ranks into one.
func _trigger_skill_tree_on_tempo(amount: int) -> void:
	var stats = main.player.get_stats()
	if not stats or amount <= 0:
		return

	# Ryan — Stimulant; Stephen — Dominate; Cory — Regrowth: plain cooldowns.
	if stats.st_stimulant_cooldown > 0:
		stats.st_stimulant_cooldown = maxi(0, stats.st_stimulant_cooldown - amount)
	if stats.st_dominate_cooldown > 0:
		stats.st_dominate_cooldown = maxi(0, stats.st_dominate_cooldown - amount)
	if stats.st_regrowth_cooldown > 0:
		stats.st_regrowth_cooldown = maxi(0, stats.st_regrowth_cooldown - amount)
	if stats.st_haunted_rebuke_cooldown > 0:
		stats.st_haunted_rebuke_cooldown = maxi(0, stats.st_haunted_rebuke_cooldown - amount)

	# Whispers of the Flock: a mark on the partner or a dojo ally runs out
	# on the same clock as one on the active character.
	for ally in main._all_allies():
		if ally == main.player or not ally.has_method("get_stats"):
			continue
		var a_st = ally.get_stats()
		if a_st and a_st.st_whispers_active:
			a_st.st_whispers_tempo -= amount
			if a_st.st_whispers_tempo <= 0:
				a_st.st_whispers_active = false
	# Whispers of the Flock: mark duration, then the cooldown.
	if stats.st_whispers_active:
		stats.st_whispers_tempo -= amount
		if stats.st_whispers_tempo <= 0:
			stats.st_whispers_active = false
			# Mark expired without triggering — no penalty; the cooldown has
			# been running since the card was granted.
			main.add_battle_log("Whispers of the Flock: mark expired.", Color(0.3, 0.7, 1.0))
	if stats.st_whispers_cooldown > 0:
		stats.st_whispers_cooldown = maxi(0, stats.st_whispers_cooldown - amount)

	# I Heal You: heal nearby allies 3 HP on a rank-scaled interval (every
	# 18..4 tempo) — covers both summoned specters (Seance) and a co-op
	# partner standing within 3 tiles.
	if stats.has_skill_tree_passive("i_heal_you"):
		var ihy_interval: int = PassiveScaling.value("i_heal_you", "interval", stats.get_passive_level("i_heal_you"))
		stats.st_i_heal_you_tempo += amount
		if stats.st_i_heal_you_tempo >= ihy_interval:
			stats.st_i_heal_you_tempo = 0
			var healed_any: int = _i_heal_you_pulse()
			if healed_any > 0:
				main.add_battle_log("I Heal You: healed %d all%s 3 HP" % [healed_any, "y" if healed_any == 1 else "ies"], Color(0.3, 0.7, 1.0))

	# Kinetic Armor: track armor retention, apply shock after a rank-scaled
	# hold (30..16 tempo)
	if stats.has_skill_tree_passive("kinetic_armor"):
		if stats.current_armor > 0:
			var ka_tempo: int = PassiveScaling.value("kinetic_armor", "tempo", stats.get_passive_level("kinetic_armor"))
			stats.st_kinetic_armor_tempo += amount
			if stats.st_kinetic_armor_tempo > ka_tempo and not stats.st_kinetic_armor_triggered:
				stats.st_kinetic_armor_triggered = true
				# Count defense cards across entire deck
				var defense_count = 0
				for c in main.deck_manager.hand:
					if _is_defensive(c):
						defense_count += 1
				for c in main.deck_manager.draw_pile:
					if _is_defensive(c):
						defense_count += 1
				for c in main.deck_manager.discard_pile:
					if _is_defensive(c):
						defense_count += 1
				if defense_count > 0:
					var enemies = main.enemy_spawner.get_living_enemies()
					if enemies.size() > 0:
						var nearest_enemy: Enemy = null
						var nearest_dist = 999.0
						for e in enemies:
							var d = (e.position - main.player.position).length()
							if d < nearest_dist:
								nearest_dist = d
								nearest_enemy = e
						if nearest_enemy and nearest_enemy.has_method("apply_debuff"):
							nearest_enemy.apply_debuff("shock", defense_count)
							main.add_battle_log("Kinetic Armor: %d shock to %s!" % [defense_count, nearest_enemy.enemy_name], Color(0.8, 0.4, 0.9))
		else:
			# Armor gone — reset tracking
			stats.st_kinetic_armor_tempo = 0
			stats.st_kinetic_armor_triggered = false

func _trigger_skill_tree_jeremy_on_enemy_attacked(enemy: Enemy) -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Haunted Rebuke: when an enemy attacks you, 3+ defense cards in hand → slow enemy's next action by +3 tempo
	if stats.has_skill_tree_passive("haunted_rebuke") and stats.st_haunted_rebuke_cooldown <= 0:
		var defense_in_hand = 0
		for card in main.deck_manager.hand:
			if _is_defensive(card):
				defense_in_hand += 1
		if defense_in_hand >= 3:
			stats.st_haunted_rebuke_cooldown = PassiveScaling.value("haunted_rebuke", "cooldown", stats.get_passive_level("haunted_rebuke"))
			# Its next action is pushed back 3 tempo on the action clock itself
			# (the Slow debuff only taxes movement, so it would never delay an
			# attack).
			enemy.next_action_tempo_tax += 3
			main.add_battle_log("Haunted Rebuke: %s's next action delayed 3 tempo!" % enemy.enemy_name, Color(0.4, 0.9, 0.4))

func _trigger_skill_tree_jeremy_on_rng_reroll() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# A Mage's Favor: RNG reroll changed outcome → Magic Barrier to hand (once
	# per batch; the card's armor scales with rank, 2..16)
	if stats.has_skill_tree_passive("a_mage's_favor"):
		var mb_armor: int = PassiveScaling.value("a_mage's_favor", "armor", stats.get_passive_level("a_mage's_favor"))
		var barrier = Card.create_magic_barrier(mb_armor)
		main.deck_manager.add_card_to_hand(barrier)
		main.add_battle_log("A Mage's Favor: Magic Barrier added!", Color(0.8, 0.4, 0.9))

func _trigger_skill_tree_jeremy_on_heal_ally() -> void:
	var stats = main.player.get_stats()
	if not stats:
		return

	# Whispers of the Flock: add Shepherd's Mark card to hand when healing an ally
	if stats.has_skill_tree_passive("whispers_of_the_flock") and not stats.st_whispers_active and stats.st_whispers_cooldown <= 0:
		# Don't generate if already holding one
		var already_holding = false
		for c in main.deck_manager.hand:
			if c.card_id == "shepherds_mark":
				already_holding = true
				break
		if not already_holding:
			var wf_armor: int = PassiveScaling.value("whispers_of_the_flock", "armor", stats.get_passive_level("whispers_of_the_flock"))
			var mark_card = Card.create_shepherds_mark(wf_armor)
			main.deck_manager.add_card_to_hand(mark_card)
			# The cooldown (60..46) starts the moment the card is granted.
			stats.st_whispers_cooldown = PassiveScaling.value("whispers_of_the_flock", "cooldown", stats.get_passive_level("whispers_of_the_flock"))
			main.add_battle_log("Whispers of the Flock: Shepherd's Mark added to hand!", Color(0.3, 0.7, 1.0))

func _get_jeremy_harnessed_power_multiplier() -> float:
	## Returns the Harnessed Power effectiveness multiplier (1.0 = no bonus;
	## rank-scaled +18%..32% with 2 or fewer cards in hand)
	var stats = main.player.get_stats()
	if not stats:
		return 1.0
	if stats.has_skill_tree_passive("harnessed_power") and main.deck_manager.hand.size() <= 2:
		var hp_percent: int = PassiveScaling.value("harnessed_power", "percent", stats.get_passive_level("harnessed_power"))
		return 1.0 + hp_percent / 100.0
	return 1.0

func _apply_all_constellation_bonuses() -> void:
	## Re-applies all completed constellation bonuses (called after character select).
	var grid = main.sphere_grid_ui.sphere_grid
	if not grid:
		return
	for c in grid.get_all_constellations():
		if c.completed and c.id not in _active_constellations:
			_active_constellations.append(c.id)
			_apply_constellation_bonus(c.id)

func _trigger_sphere_passives(trigger: String, context: Dictionary = {}) -> void:
	## Fires all sphere grid passives matching the trigger.
	## context may contain: "target" (enemy), "card" (Card), "damage" (int), etc.
	var stats = main.player.get_stats()
	if not stats:
		return

	var passives = stats.get_sphere_grid_passives_for_trigger(trigger)
	for passive in passives:
		# Roll chance
		var chance = passive.get("chance", 1.0)
		if chance < 1.0 and randf() > chance:
			continue

		var value = passive.get("value", 0)
		var effect = passive.get("effect", "")

		match effect:
			"heal":
				if value > 0:
					stats.heal(value)
					main.add_battle_log("Passive: Healed %d HP" % value, Color(0.5, 1.0, 0.5))
			"draw_card":
				if value <= 0:
					value = 1
				for i in range(value):
					main.deck_manager.attempt_draw()
				main.add_battle_log("Passive: Drew %d card(s)" % value, Color(0.3, 0.8, 1.0))
			"gain_armor":
				if value > 0:
					stats.add_armor(value)
					main.add_battle_log("Passive: Gained %d armor" % value, Color(0.6, 0.6, 0.8))
			"regen_mana", "gain_mana":
				if value > 0:
					stats.gain_mana(value)
					main.add_battle_log("Passive: Gained %d mana" % value, Color(0.2, 0.5, 1.0))
			"apply_bleed":
				# Enemies have no bleed track; use poison as the equivalent DoT.
				var target = context.get("target", null)
				if target and target.has_method("apply_debuff"):
					target.apply_debuff("poison", value if value > 0 else 2)
					main.add_battle_log("Passive: Applied bleed (poison)", Color(0.9, 0.3, 0.3))
			"gain_tempo":
				if value > 0:
					main.tempo_manager.add_tempo(-value)  # Negative tempo = gain turns
					main.add_battle_log("Passive: Gained %d tempo" % value, Color(0.9, 0.85, 0.2))
			"cleanse_debuff":
				if main.player.has_method("get_debuff_manager"):
					var dbm = main.player.get_debuff_manager()
					if dbm and dbm.debuffs.size() > 0:
						dbm.remove_debuff(dbm.debuffs[randi() % dbm.debuffs.size()].debuff_type)
						main.add_battle_log("Passive: Cleansed a debuff", Color(0.5, 1.0, 0.8))
			"reflect_damage":
				var target = context.get("target", null)
				if target and value > 0 and target.has_method("take_damage"):
					target.take_damage(value)
					main.add_battle_log("Passive: Reflected %d damage" % value, Color(1.0, 0.5, 0.2))
			"deal_damage":
				# Deal damage to a random enemy or specified target
				var target = context.get("target", null)
				if not target:
					var enemies = main.enemy_spawner.get_living_enemies() if main.enemy_spawner else []
					if enemies.size() > 0:
						target = enemies[randi() % enemies.size()]
				if target and value > 0 and target.has_method("take_damage"):
					target.take_damage(value)
					main.add_battle_log("Passive: Dealt %d damage" % value, Color(1.0, 0.4, 0.4))
			"stun_enemy":
				var target = context.get("target", null)
				if target and target.has_method("apply_stun"):
					target.apply_stun()
					main.add_battle_log("Passive: Stunned enemy", Color(1.0, 1.0, 0.3))
			"gain_haste":
				if main.player.has_method("get_buff_manager"):
					var bm = main.player.get_buff_manager()
					if bm and bm.has_method("apply_buff"):
						bm.apply_buff(Buff.create_haste(1, 5))
						main.add_battle_log("Passive: Gained haste", Color(0.3, 1.0, 0.5))
			"gain_empower":
				stats.apply_empower(1)
				main.add_battle_log("Passive: Gained empower", Color(1.0, 0.8, 0.3))
			"refund_mana":
				var card = context.get("card", null)
				if card:
					stats.gain_mana(card.mana_cost)
					main.add_battle_log("Passive: Refunded %d mana" % card.mana_cost, Color(0.2, 0.5, 1.0))
			"return_to_hand":
				var card = context.get("card", null)
				if card:
					# Move from discard back to hand
					var idx = main.deck_manager.discard_pile.find(card)
					if idx >= 0:
						main.deck_manager.discard_pile.remove_at(idx)
						main.deck_manager.add_card_to_hand(card)
						main.add_battle_log("Passive: %s returned to hand" % card.card_name, Color(0.7, 0.7, 1.0))
			"reduce_cost":
				# Reduce next card cost by value
				if value > 0:
					main.deck_manager.prep_utility_discount = value
					main.deck_manager.prep_utility_charges = 1
					main.add_battle_log("Passive: Next card costs %d less" % value, Color(0.8, 0.8, 0.3))
			"bonus_damage":
				# "Deal X% bonus" (on-crit nodes): follow up with X% of the hit
				# as extra damage, same shape as Shadow Strike.
				var bd_card = context.get("card", null)
				var bd_t = context.get("target", null)
				if bd_t and is_instance_valid(bd_t) and bd_t.has_method("take_damage"):
					var bd_base = bd_card.last_damage_dealt if bd_card and bd_card.last_damage_dealt > 0 else stats.get_effective_physical_damage(0)
					var bd_bonus = max(1, floori(bd_base * value / 100.0))
					bd_t.take_damage(bd_bonus, true)
					main.add_battle_log("Passive: +%d bonus damage" % bd_bonus, Color(1.0, 0.6, 0.2))
			"counterattack":
				var target = context.get("target", null)
				if target and target.has_method("take_damage"):
					var dmg = stats.get_effective_physical_damage(5)
					target.take_damage(dmg)
					main.add_battle_log("Passive: Counterattack for %d" % dmg, Color(1.0, 0.5, 0.2))
			"overheal_armor":
				# Convert overheal to armor. value is the conversion percent
				# (0 = unspecified = 100%; the upgraded node says 200%).
				var overheal = context.get("overheal", 0)
				if overheal > 0:
					var oh_pct = value if value > 0 else 100
					var oh_armor = max(1, floori(overheal * oh_pct / 100.0))
					stats.add_armor(oh_armor)
					main.add_battle_log("Passive: Overheal → %d armor" % oh_armor, Color(0.6, 0.8, 1.0))
			"free_draw":
				# Next drawn card costs 0 — apply via prep system
				main.deck_manager.prep_utility_discount = 99
				main.deck_manager.prep_utility_charges = 1
				main.add_battle_log("Passive: Next card costs 0", Color(0.8, 0.8, 0.3))
			"iron_will":
				# Constellation: On kill: gain 3 armor and heal 2 HP
				stats.add_armor(3)
				stats.heal(2)
				main.add_battle_log("Iron Will: +3 armor, healed 2 HP", Color(0.9, 0.45, 0.25))
			"blood_hunter":
				# Constellation: 15% chance to apply Bleed on attack (its +2 per
				# tick is in Enemy's bleed tile, BLOOD_HUNTER_BLEED_BONUS)
				var target = context.get("target", null)
				if target and target.has_method("apply_debuff"):
					target.apply_debuff("bleed", BLOOD_HUNTER_BLEED)
					main.add_battle_log("Blood Hunter: %d Bleed!" % BLOOD_HUNTER_BLEED, Color(0.75, 0.15, 0.15))
			"arcane_current":
				# Constellation: +5 spell damage — added on the cast itself
				# (Card.execute's riders); this only tells the log.
				main.add_battle_log("Arcane Current: +5 spell damage", Color(0.5, 0.2, 0.85))
			"unyielding":
				# Constellation: Below 50% HP: gain 3 armor each cycle
				if stats.get_health_percent() <= 0.5:
					stats.add_armor(value)
					main.add_battle_log("Unyielding: +%d armor (low HP)" % value, Color(0.85, 0.7, 0.2))
			"crimson_edge":
				# Attacks heal for value% of the damage just dealt.
				var ce_card = context.get("card", null)
				if ce_card and ce_card.last_damage_dealt > 0:
					var ce_heal = max(1, floori(ce_card.last_damage_dealt * value / 100.0))
					stats.apply_life_steal(ce_heal)
					main.add_battle_log("Crimson Edge: lifesteal %d" % ce_heal, Color(0.8, 0.1, 0.2))
			"freeze_enemy":
				# Deep chill: 5 Cold on the struck enemy. (It froze outright while
				# Cold turned to Frozen at 5 — no longer, since 2026-11-24.)
				var fz = context.get("target", null)
				if fz and is_instance_valid(fz) and fz.has_method("apply_debuff"):
					fz.apply_debuff("cold", 5)
					main.add_battle_log("Deep chill: 5 Cold!", Color(0.5, 0.8, 1.0))
			"shadow_strike":
				# Crits hit harder — add 50% of the crit damage to the target.
				var ss_card = context.get("card", null)
				var ss_t = context.get("target", null)
				if ss_t and ss_t.has_method("take_damage"):
					var ss_bonus = floori(ss_card.last_damage_dealt / 3.0) if ss_card and ss_card.last_damage_dealt > 0 else 5
					ss_t.take_damage(max(1, ss_bonus), true)
					main.add_battle_log("Shadow Strike: +%d crit damage" % max(1, ss_bonus), Color(0.4, 0.2, 0.6))
			"double_cast":
				# Re-deal the spell's damage to its target (chance already rolled).
				var dc_card = context.get("card", null)
				var dc_t = context.get("target", null)
				if dc_card and dc_t and dc_card.last_damage_dealt > 0 and dc_t.has_method("take_damage"):
					dc_t.take_damage(dc_card.last_damage_dealt, true)
					main.add_battle_log("Double Cast!", Color(0.6, 0.3, 0.9))
			"enemy_armor_reduce":
				if main.enemy_spawner:
					for en in main.enemy_spawner.get_living_enemies():
						en.current_armor = max(0, en.current_armor - value)
					main.add_battle_log("Passive: all enemies -%d armor" % value, Color(0.7, 0.7, 0.8))
			"aoe_damage":
				if main.enemy_spawner:
					for en in main.enemy_spawner.get_living_enemies():
						en.take_damage(value, true)
					main.add_battle_log("Passive: %d damage to all enemies" % value, Color(1.0, 0.4, 0.4))
			_:
				print("[MAIN] Unhandled sphere passive effect: %s" % effect)
		# Secondary "and N mana" rider parsed alongside the primary effect.
		var mana_bonus = passive.get("mana_bonus", 0)
		if mana_bonus > 0:
			stats.gain_mana(mana_bonus)

