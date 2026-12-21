class_name EnemySpawner
extends Node

## Spawns and manages enemies in the dungeon

signal all_enemies_defeated
signal enemy_killed(enemy: Enemy)
signal enemy_spawned(enemy: Enemy)
signal loot_dropped(loot: Dictionary, position: Vector3)

const EnemyScene = preload("res://scenes/battle/enemy.tscn")

var enemies: Array[Enemy] = []
var grid_manager: GridManager
var player: Player
# All player characters enemies may target (co-op aware). When empty, falls back
# to the single `player`. Enemies attack the nearest living one.
var players: Array = []

func initialize(gm: GridManager, p: Player) -> void:
	grid_manager = gm
	player = p

func spawn_test_arena() -> void:
	# Clear existing enemies
	clear_enemies()

	# 3 Wererats (fast, aggressive)
	spawn_enemy(Enemy.EnemyType.WERERAT, Vector3(12.5, 0, 3.0))
	spawn_enemy(Enemy.EnemyType.WERERAT, Vector3(14.0, 0, 5.5))
	spawn_enemy(Enemy.EnemyType.WERERAT, Vector3(11.5, 0, 8.0))

	# 2 Skeletons (slow but sturdy)
	spawn_enemy(Enemy.EnemyType.SKELETON, Vector3(15.5, 0, 4.0))
	spawn_enemy(Enemy.EnemyType.SKELETON, Vector3(15.0, 0, 7.0))

	# 1 Armored Troll (elite, regenerating)
	spawn_enemy(Enemy.EnemyType.ARMORED_TROLL, Vector3(17.0, 0, 6.0))

	print("[SPAWNER] Test arena spawned: %d enemies" % enemies.size())

func spawn_enemy(type: Enemy.EnemyType, pos: Vector3) -> Enemy:
	var enemy = EnemyScene.instantiate() as Enemy
	get_parent().add_child(enemy)

	enemy.position = pos
	# Where the ground sets a band (Act 4), everything met on it stands there.
	var main = get_parent()
	if main and "dungeon_manager" in main and main.dungeon_manager:
		enemy.band_floor = main.dungeon_manager.spawn_band_floor()
	enemy.initialize(type, grid_manager)
	enemy.died.connect(_on_enemy_died)
	enemy.turn_completed.connect(_on_enemy_turn_completed)

	enemies.append(enemy)
	enemy_spawned.emit(enemy)
	return enemy

## Rat King's Infest hatching: `count` enemies of `type` on free floor cells
## ringed around `near` (the holder of the brood), nearest ring first. Taken
## means any living enemy's intended tile, a player or a summon; floor is
## the dungeon's word when main has one. Returns what was spawned (fewer
## than asked when the holder is hemmed in).
func spawn_hatchlings(near: Node3D, type: Enemy.EnemyType, count: int) -> Array:
	var out: Array = []
	if count <= 0 or near == null or not is_instance_valid(near) or grid_manager == null:
		return out
	var main = get_parent()
	var dungeon = main.dungeon_manager if main and "dungeon_manager" in main else null
	var taken := {}
	for e in get_living_enemies():
		taken[e.intended_cell()] = true
	for u in _living_players() + _living_summons():
		taken[grid_manager.world_to_grid(u.position)] = true
	var base: Vector2i = grid_manager.world_to_grid(near.position)
	taken[base] = true
	for r in range(1, 4):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var cell := base + Vector2i(dx, dz)
				if taken.has(cell):
					continue
				if dungeon and dungeon.has_method("is_floor") and not dungeon.is_floor(cell):
					continue
				var pos: Vector3 = main._ground_pos(cell) if main and main.has_method("_ground_pos") else grid_manager.grid_to_world(cell)
				var e := spawn_enemy(type, pos)
				if e:
					out.append(e)
					taken[cell] = true
					print("[SPAWNER] A brood hatches: %s at %s" % [e.enemy_name, cell])
				if out.size() >= count:
					return out
	return out

## Quietly remove an enemy WITHOUT killing it: no loot, no on-kill triggers,
## no death animation (The Precious ring wraiths vanish when shadow form
## ends). Since no died signal fires, the wave check is re-run here.
func despawn_enemy(enemy: Enemy) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	enemies.erase(enemy)
	enemy.queue_free()
	if get_living_enemies().size() == 0:
		all_enemies_defeated.emit()
		print("[SPAWNER] All enemies defeated (last hostile vanished)")

func clear_enemies() -> void:
	for enemy in enemies:
		if is_instance_valid(enemy):
			enemy.queue_free()
	enemies.clear()

func get_living_enemies() -> Array[Enemy]:
	var living: Array[Enemy] = []
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.is_alive():
			living.append(enemy)
	return living

## [victim, countdown, name] — see adopt_venom.
var _orphan_venoms: Array = []

## Cerberus died with a Venom Tail stun still on its victim: the aftermath
## (2 Vulnerable, Cuffed 10) still lands the moment the stun is gone.
func adopt_venom(victim: Node3D, countdown: int, who: String) -> void:
	if victim != null and is_instance_valid(victim) and countdown > 0:
		_orphan_venoms.append([victim, countdown, who])

## Called every time global tempo advances.
## Each enemy manages its own action counter independently.
func on_tempo_advanced(amount: int) -> void:
	# Venom Tail aftermaths whose Cerberus died during the stun.
	for i in range(_orphan_venoms.size() - 1, -1, -1):
		var v: Array = _orphan_venoms[i]
		v[1] = Enemy.venom_step(v[0], v[1], amount, v[2])
		if v[1] <= 0:
			_orphan_venoms.remove_at(i)
	var living = get_living_enemies()
	for enemy in living:
		# Reserve every other enemy's INTENDED destination (not just its current
		# tile) right before this one decides, so two enemies acting in the same
		# tick can't pick the same cell and end up stacked.
		_reserve_occupancy(living, enemy)
		enemy.on_tempo_advanced(amount, _target_for(enemy))

func _reserve_occupancy(living: Array, acting) -> void:
	var cells: Array[Vector2i] = []
	for e in living:
		if e == acting or not is_instance_valid(e):
			continue
		cells.append(e.intended_cell())
	acting.occupied_tiles = cells

# Player summons (Frankensteins Monsters, Bull Worms). Main refreshes this
# each tempo tick so enemies treat summons as ordinary targetable units.
var summons: Array = []

func _living_summons() -> Array:
	var out := []
	for s in summons:
		if not is_instance_valid(s):
			continue
		if s.get("is_dead") == true:
			continue
		if s.get("burrowed") == true:
			continue  # burrowed worms are untargetable
		out.append(s)
	return out

## Pick the unit this enemy acts against (co-op aware): the closest player
## or summon it can walk to.
func _target_for(enemy: Enemy) -> Node3D:
	var candidates := _living_players()
	# Summons count as units: the enemy simply goes for whatever is nearest.
	candidates = candidates + _living_summons()
	if candidates.is_empty():
		# Solo fallback (or both downed — let it act on P1). An iced character
		# (Cryonics) is untargetable: with nothing else to go for, the enemy
		# has no target and waits out the ice.
		if is_instance_valid(player) and player.get("untargetable") == true:
			return null
		return player
	# Whoever is closest on foot (designer, 2026-10-28): walking distance
	# round the walls, and no one it cannot reach — a unit behind a wall with
	# no way round is not its target. Straight-line distance breaks ties.
	# With no one reachable it has no target and keeps to itself.
	var walk: Dictionary = enemy.walk_map() if enemy.has_method("walk_map") else {}
	var best: Node3D = null
	var best_d := INF
	for p in candidates:
		var d: float = enemy.position.distance_to(p.position)
		if not walk.is_empty():
			var steps: int = Enemy.steps_to(walk, grid_manager.world_to_grid(p.position))
			if steps < 0:
				continue
			d = steps * 1000.0 + d
		if d < best_d:
			best_d = d
			best = p
	return best

func _living_players() -> Array:
	var out := []
	# Solo play leaves `players` empty: the one hero is `player`. Without this
	# a solo hero was never weighed against the summons — any summon on the
	# field drew every enemy, however close the hero stood.
	var roster: Array = players if not players.is_empty() else ([player] if player != null else [])
	for p in roster:
		if is_instance_valid(p) and p.has_method("get_stats"):
			# Cryonics-iced characters are untargetable.
			if p.get("untargetable") == true:
				continue
			var st = p.get_stats()
			if st and st.current_health > 0:
				out.append(p)
	return out

func _on_enemy_died(enemy: Enemy) -> void:
	enemy_killed.emit(enemy)

	# Trigger keyword: the fallen one's packmates react.
	for other in get_living_enemies():
		if other != enemy:
			other.fire_trigger("ally_died")

	# Generate and emit loot
	var loot = _generate_loot(enemy)
	if not loot.is_empty():
		loot_dropped.emit(loot, enemy.position)

	# Trigger ring effects
	if player:
		var inventory = player.get_inventory()
		if inventory:
			inventory.on_enemy_killed(enemy.killed_by_player)

	# Check if all enemies defeated
	await get_tree().create_timer(0.6).timeout  # Wait for death animation

	# Structures (rat nests) are targets, not foes: the wave does not wait on them.
	var living = get_living_enemies().filter(func(e): return not e.is_structure)
	if living.size() == 0:
		all_enemies_defeated.emit()
		print("[SPAWNER] All enemies defeated!")

func _on_enemy_turn_completed() -> void:
	pass  # Can add logic here for sequential turns

# ============================================
# LOOT DROP SYSTEM
# ============================================

func _generate_loot(enemy: Enemy) -> Dictionary:
	var loot: Dictionary = {"gold": 0, "item": null, "card": null, "card_pack": null, "culling_stones": 0, "holy_water": 0}

	# Ring Wraiths resummon and grant no XP — no loot either, so the shadow
	# can never be farmed. Structures (rat nests) are not creatures: nothing.
	# A Demon's mimic is a copy with 1 health: no XP (set on it) and no loot.
	if enemy.enemy_type == Enemy.EnemyType.RING_WRAITH or enemy.is_structure or enemy.is_mimic:
		return {}

	# Gold drop (always). A few types carry hand-tuned amounts; everything
	# else pays by its loot tier so no enemy drops zero gold.
	match enemy.enemy_type:
		Enemy.EnemyType.WERERAT:
			loot["gold"] = randi_range(3, 10)
		Enemy.EnemyType.ARCHER_RAT:
			loot["gold"] = randi_range(2, 6)
		Enemy.EnemyType.SKELETON:
			loot["gold"] = randi_range(5, 15)
		Enemy.EnemyType.ARMORED_TROLL:
			loot["gold"] = randi_range(10, 25)
		_:
			match get_loot_tier(enemy.enemy_type):
				DropRates.TIER_TRASH:
					loot["gold"] = randi_range(2, 8)
				DropRates.TIER_ELITE:
					loot["gold"] = randi_range(15, 40)
				DropRates.TIER_BOSS:
					loot["gold"] = randi_range(30, 80)
				_:
					loot["gold"] = randi_range(5, 15)
	# Paced (DropRates.pace): the longer road pays the same purse in all.
	loot["gold"] = maxi(1, int(round(loot["gold"] * kill_pace(enemy.enemy_type))))

	# Culling stone drop chance
	var culling_chance = _get_culling_stone_drop_chance(enemy.enemy_type)
	if randf() < culling_chance:
		loot["culling_stones"] = 1

	# Holy Water vial: the fountain currency. Rarer than gold on trash,
	# common on elites, and every boss carries one.
	if randf() < _holy_water_drop_chance(enemy.enemy_type):
		loot["holy_water"] = 1

	# Item drop chance (varies by enemy type)
	var item_chance = _get_item_drop_chance(enemy.enemy_type)
	if randf() < item_chance:
		loot["item"] = _get_random_loot_item(enemy.enemy_type)

	# Card drop chance (rarer than items). A successful card drop sometimes
	# arrives as a sealed PACK instead of a single card (see DropRates).
	var card_chance = _get_card_drop_chance(enemy.enemy_type)
	if randf() < card_chance:
		if randf() < DropRates.PACK_CHANCE_OF_CARD_DROP:
			loot["card_pack"] = DropRates.roll_weighted(DropRates.PACK_TIER_WEIGHTS)
		else:
			loot["card"] = _get_random_loot_card(enemy.enemy_type)

	return loot

## The pace of a kill's loot: DropRates.pace() for a roaming creature, 1 for
## a boss (the boss rooms did not multiply with the world).
func kill_pace(type: Enemy.EnemyType) -> float:
	return 1.0 if get_loot_tier(type) == DropRates.TIER_BOSS else DropRates.pace()

## The odds below are the design's per-kill numbers; _generate_loot's callers
## get them paced (kill_pace).
func _get_item_drop_chance(type: Enemy.EnemyType) -> float:
	return _base_item_drop_chance(type) * kill_pace(type)

func _get_card_drop_chance(type: Enemy.EnemyType) -> float:
	return _base_card_drop_chance(type) * kill_pace(type)

func _get_culling_stone_drop_chance(type: Enemy.EnemyType) -> float:
	return _base_culling_stone_drop_chance(type) * kill_pace(type)

func _holy_water_drop_chance(type: Enemy.EnemyType) -> float:
	return _base_holy_water_drop_chance(type) * kill_pace(type)

func _base_item_drop_chance(type: Enemy.EnemyType) -> float:
	# Hand-tuned entries first; everything else rolls by its loot tier, so an
	# elite's drop ODDS match the elite table it rolls on.
	# Trash drops small commons often enough that a new character starts
	# gearing up within the first few fights (trash tables are 92% common).
	match type:
		Enemy.EnemyType.WERERAT: return 0.15
		Enemy.EnemyType.ARCHER_RAT: return 0.12
		Enemy.EnemyType.SKELETON: return 0.18
		Enemy.EnemyType.ARMORED_TROLL: return 0.25
	match get_loot_tier(type):
		DropRates.TIER_TRASH: return 0.12
		DropRates.TIER_ELITE: return 0.30
		DropRates.TIER_BOSS: return 0.80
	return 0.15

func _base_card_drop_chance(type: Enemy.EnemyType) -> float:
	match type:
		Enemy.EnemyType.WERERAT: return 0.08
		Enemy.EnemyType.ARCHER_RAT: return 0.06
		Enemy.EnemyType.SKELETON: return 0.10
		Enemy.EnemyType.ARMORED_TROLL: return 0.15
	match get_loot_tier(type):
		DropRates.TIER_TRASH: return 0.06
		DropRates.TIER_ELITE: return 0.20
		DropRates.TIER_BOSS: return 0.60
	return 0.08

func _base_culling_stone_drop_chance(type: Enemy.EnemyType) -> float:
	match type:
		Enemy.EnemyType.WERERAT: return 0.03
		Enemy.EnemyType.ARCHER_RAT: return 0.03
		Enemy.EnemyType.SKELETON: return 0.05
		Enemy.EnemyType.ARMORED_TROLL: return 0.08
	match get_loot_tier(type):
		DropRates.TIER_TRASH: return 0.02
		DropRates.TIER_ELITE: return 0.15
		DropRates.TIER_BOSS: return 0.40
	return 0.05

func _base_holy_water_drop_chance(type: Enemy.EnemyType) -> float:
	match get_loot_tier(type):
		DropRates.TIER_TRASH: return 0.08
		DropRates.TIER_ELITE: return 0.40
		DropRates.TIER_BOSS: return 1.0
	return 0.15

## The loot table an enemy type rolls on, derived from its sheet tier in
## EnemyDefs ("Special" and anything unknown fall to the mid table), unless
## the entry names a "loot_tier" of its own (the Rat King's nests roll trash).
const LOOT_TIER_BY_SHEET_TIER := {
	"Trash": DropRates.TIER_TRASH, "Mid-tier": DropRates.TIER_MID,
	"Elite": DropRates.TIER_ELITE, "Boss": DropRates.TIER_BOSS,
}

func get_loot_tier(type: Enemy.EnemyType) -> String:
	var def: Dictionary = EnemyDefs.DEFS.get(Enemy.EnemyType.keys()[type], {})
	if def.has("loot_tier"):
		return str(def["loot_tier"])
	return str(LOOT_TIER_BY_SHEET_TIER.get(def.get("tier", ""), DropRates.TIER_MID))

func _get_random_loot_item(type: Enemy.EnemyType) -> ItemData:
	## Rarity-weighted by enemy tier (see DropRates.ENEMY_ITEM_WEIGHTS).
	## Mythics never roll here — they come exclusively from the per-kill
	## act-mythic layer in main (DropRates.roll_act_mythic_kill).
	var weights: Dictionary = DropRates.ENEMY_ITEM_WEIGHTS[get_loot_tier(type)]
	var rarity = DropRates.roll_weighted(weights)
	var pool = ItemData.get_items_of_rarity(rarity)
	if pool.is_empty():
		pool = ItemData.get_items_of_rarity(ItemData.Rarity.COMMON)
	return pool[randi() % pool.size()]

func _get_random_loot_card(type: Enemy.EnemyType) -> Card:
	## Rarity-weighted by the enemy's loot tier (DropRates.ENEMY_CARD_WEIGHTS)
	## over every droppable card (Card.CARD_RARITIES).
	return DropRates.roll_card(DropRates.ENEMY_CARD_WEIGHTS[get_loot_tier(type)])

# ============================================
# SPATIAL QUERIES
# ============================================

## The enemy under a point — how a click, the auto attack and a gauntlet
## skill pick their target. A hidden enemy (Specter, Cherub, Screecher)
## cannot be picked this way; the sweeps below still find it.
func get_enemy_at_position(pos: Vector3, radius: float = 1.0) -> Enemy:
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.is_alive() and not enemy.is_hidden():
			var diff = enemy.position - pos
			var flat_dist = Vector3(diff.x, 0, diff.z).length()
			if flat_dist <= radius:
				return enemy
	return null

func get_enemies_in_radius(pos: Vector3, radius: float) -> Array[Enemy]:
	var result: Array[Enemy] = []
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.is_alive():
			var diff = enemy.position - pos
			var flat_dist = Vector3(diff.x, 0, diff.z).length()
			if flat_dist <= radius:
				result.append(enemy)
				enemy.note_area_hit()  # an area sweep: hidden enemies take it
	return result

func get_enemies_in_line(start: Vector3, end: Vector3, width: float = 0.6) -> Array[Enemy]:
	var result: Array[Enemy] = []
	var line_vec = end - start
	var line_dir = Vector3(line_vec.x, 0, line_vec.z).normalized()
	var line_length = Vector3(line_vec.x, 0, line_vec.z).length()
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.is_alive():
			var to_enemy = enemy.position - start
			var to_enemy_flat = Vector3(to_enemy.x, 0, to_enemy.z)
			var projection = to_enemy_flat.dot(line_dir)
			if projection >= 0 and projection <= line_length:
				var closest_point = start + line_dir * projection
				var diff = enemy.position - closest_point
				var perpendicular_dist = Vector3(diff.x, 0, diff.z).length()
				if perpendicular_dist <= width:
					result.append(enemy)
					enemy.note_area_hit()
	return result

func get_enemies_in_cone(origin: Vector3, direction: Vector3, length: float, half_angle_deg: float = 30.0) -> Array[Enemy]:
	var result: Array[Enemy] = []
	var dir_flat = Vector3(direction.x, 0, direction.z).normalized()
	var cos_threshold = cos(deg_to_rad(half_angle_deg))
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.is_alive():
			var to_enemy = enemy.position - origin
			var to_enemy_flat = Vector3(to_enemy.x, 0, to_enemy.z)
			var dist = to_enemy_flat.length()
			if dist > 0 and dist <= length:
				var dot = to_enemy_flat.normalized().dot(dir_flat)
				if dot >= cos_threshold:
					result.append(enemy)
					enemy.note_area_hit()
	return result
