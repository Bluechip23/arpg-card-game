extends SceneTree

## The size of the world (designer, 2026-12-21: "make the current areas
## bigger … one play through to be about 7 hours with the level reached at
## the end … the same as it is now, just adjust the timing of leveling,
## finding cards and items"). One number, DungeonManager.WORLD_SCALE, says
## how much the roaming areas hold; the rest follows it:
##  - Maps: an open map's area is WORLD_SCALE times what it was, its rooms
##    as many more; fixed plans gain extra packs in their rooms; sealed
##    rooms (bosses, guardians) are untouched. Maps stay deterministic and
##    all of a piece.
##  - Levelling: a level costs level × 10 × WORLD_SCALE; quest XP is paid at
##    the same multiple.
##  - Finds: a roaming creature's gold and odds are thinned by
##    DropRates.pace(); a boss's are not; chests are rolled at
##    CHEST_CHANCE / WORLD_SCALE.
##  - World 2's ruined building holds the Underworld's creatures, and World
##    2 keeps one cave and one ruin (one Labyrinth door); World 4 keeps its
##    two caves and its ruin.
## Run: godot --headless --path . --script tests/test_world_scale.gd

const T := Enemy.EnemyType
var failures: int = 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		print("  FAIL: %s" % msg)

func _initialize() -> void:
	_test_numbers()
	_test_maps()
	_test_room_packs()
	_test_sites()
	_test_loot()
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)

func _build(interior: String, level: int = 1) -> DungeonManager:
	var holder = Node3D.new()
	get_root().add_child(holder)
	var gm = GridManager.new()
	holder.add_child(gm)
	var parent = Node3D.new()
	holder.add_child(parent)
	var dm = DungeonManager.new()
	holder.add_child(dm)
	dm._opened_chests_ref = {}
	dm.initialize(gm, parent, level, interior)
	return dm

func _floor(dm: DungeonManager) -> int:
	var n := 0
	for x in range(dm.GRID_W):
		for z in range(dm.GRID_H):
			if dm.is_floor(Vector2i(x, z)):
				n += 1
	return n

func _enemies(dm: DungeonManager) -> int:
	var n := 0
	for z in dm.spawn_zones:
		n += (z["enemy_types"] as Array).size()
	return n

func _sig(dm: DungeonManager) -> String:
	var out := "%dx%d" % [dm.GRID_W, dm.GRID_H]
	for z in dm.spawn_zones:
		out += "|%s%s" % [str(z["enemy_types"]), str(z["spawn_points"])]
	return out

func _test_numbers() -> void:
	print("-- one number --")
	var k: float = DungeonManager.WORLD_SCALE
	_check(k >= 1.0, "WORLD_SCALE is %.2f" % k)
	_check(PlayerStats.xp_per_level_step() == int(round(10.0 * k)), "a level's step is 10 x WORLD_SCALE (%d)" % PlayerStats.xp_per_level_step())
	var stats := PlayerStats.new()
	stats.current_level = 7
	_check(stats.get_xp_to_next_level() == 7 * PlayerStats.xp_per_level_step(), "level 7 -> 8 costs 7 steps (%d)" % stats.get_xp_to_next_level())
	stats.free()
	_check(QuestManager.paced_xp(50) == int(round(50 * k)), "a quest's 50 XP is paid at the same multiple (%d)" % QuestManager.paced_xp(50))
	_check(is_equal_approx(DropRates.pace(), 1.0 / k), "DropRates.pace() is 1 / WORLD_SCALE")
	_check(DungeonManager._grown(100) == int(round(100 * sqrt(k))) and DungeonManager._more(6) == int(round(6 * k)),
		"a side grows by the root of it, a count by all of it")

func _test_maps() -> void:
	print("-- the maps --")
	var k: float = DungeonManager.WORLD_SCALE
	# The surface: World 1's was 70 x 46.
	var w1 := _build("")
	_check(w1.GRID_W == DungeonManager._grown(70) and w1.GRID_H == DungeonManager._grown(46),
		"World 1's surface is %d x %d (was 70 x 46)" % [w1.GRID_W, w1.GRID_H])
	_check(_enemies(w1) >= int(41 * (k - 0.4)), "  and holds its share more creatures (%d; was 41)" % _enemies(w1))
	_check(_sig(w1) == _sig(_build("")), "  the same map every time")
	# A generated dungeon makes more rooms: World 1's cave had 6 chambers.
	var cave := _build("cave_0")
	var chambers := 0
	for r in cave.rooms:
		if r["kind"] in ["chamber", "deep", "start"]:
			chambers += 1
	_check(chambers >= DungeonManager._more(6) - 2, "the cave has its share more chambers (%d; was 6)" % chambers)
	# Every map of every world: nothing wakes in a wall, and no pack is out of
	# the hero's reach.
	for level in [1, 2, 3, 4]:
		var ids: Array = [""]
		var top := _build("", level)
		for s in top.site_nodes:
			ids.append(s["id"])
		var bad := 0
		var walled := 0
		var maps := 0
		for id in ids:
			if DungeonManager.is_boss_room(str(id)) or str(id) in ["exit", "portal", "waypoint"]:
				continue
			var dm := top if str(id) == "" else _build(str(id), level)
			if dm.spawn_zones.is_empty():
				continue
			maps += 1
			var reach := _reach(dm)
			for z in dm.spawn_zones:
				for p in z["spawn_points"]:
					if not dm.is_floor(p):
						walled += 1
					elif not reach.has(p) and not _flier_only(z):
						bad += 1
		_check(walled == 0 and bad == 0, "World %d: %d maps, every creature on open floor in reach (%d in a wall, %d cut off)" % [level, maps, walled, bad])
	# A sealed room is the size it was.
	var lair := _build("ratking")
	var conf := _build("confluence", 4)
	_check(conf.GRID_W == DungeonManager.CF_SIZE.x and conf.GRID_H == DungeonManager.CF_SIZE.y, "the Confluence is the size it was")
	_check(lair.spawn_zones.is_empty(), "the Rat King's Lair holds no roaming packs")

## Whether a zone is kept by fliers alone (the Rift's islands, the heights):
## they may stand where no one walks.
func _flier_only(z: Dictionary) -> bool:
	return z.get("fliers", false) or z.get("island", false)

func _reach(dm: DungeonManager) -> Dictionary:
	var seen := {dm.player_start: true}
	var q: Array = [dm.player_start]
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if seen.has(n) or not dm.is_floor(n) or not dm.can_step(c, n):
				continue
			seen[n] = true
			q.append(n)
	return seen

func _test_room_packs() -> void:
	print("-- extra packs in the fixed plans --")
	var citadel := _build("citadel_0", 2)
	var extra := 0
	var ok := true
	var kin := true
	for z in citadel.spawn_zones:
		if not z.has("beside"):
			continue
		extra += 1
		var host: Dictionary = citadel.spawn_zones[z["beside"]]
		for t in z["enemy_types"]:
			kin = kin and t in host["enemy_types"]
		for p in z["spawn_points"]:
			ok = ok and (z["trigger_rect"] as Rect2i).has_point(p)
		ok = ok and (z["spawn_points"] as Array).size() == (z["enemy_types"] as Array).size()
	_check(extra > 0 or DungeonManager.WORLD_SCALE <= 1.0, "the Citadel's rooms hold extra packs (%d)" % extra)
	_check(ok, "  each stands inside its own trigger")
	_check(kin, "  each is of the creatures its room already holds")
	var none := true
	for z in _build("ratking").spawn_zones:
		none = none and not z.has("beside")
	_check(none, "none in a sealed room")

func _test_sites() -> void:
	print("-- sites and the Buildings --")
	var w2 := _build("", 2)
	var caves := 0
	var ruins := 0
	for s in w2.site_nodes:
		if str(s["id"]).begins_with("cave_"):
			caves += 1
		if str(s["id"]).begins_with("building_"):
			ruins += 1
	_check(caves == 1 and ruins == 1, "World 2 keeps one cave and one ruin (%d, %d)" % [caves, ruins])
	var w4 := _build("", 4)
	_check(w4.get_site_by_id("cave_0") >= 0 and w4.get_site_by_id("cave_1") >= 0 and w4.get_site_by_id("building_0") >= 0,
		"World 4 keeps two caves and its ruin")
	var b2 := _build("building_0", 2)
	var earthly := 0
	var total := 0
	for z in b2.spawn_zones:
		for t in z["enemy_types"]:
			total += 1
			if t in [T.WERERAT, T.ARCHER_RAT, T.SKELETON, T.ARMORED_TROLL, T.SLUDGE, T.COYOTE]:
				earthly += 1
	_check(total > 0 and earthly == 0, "World 2's ruin holds the Underworld's creatures (%d, %d of World 1's)" % [total, earthly])
	var b1 := _build("building_0", 1)
	var trolls := 0
	for z in b1.spawn_zones:
		trolls += (z["enemy_types"] as Array).count(T.ARMORED_TROLL)
	_check(trolls == 0, "World 1's ruin still has no Armored Troll")

func _test_loot() -> void:
	print("-- the pace of finds --")
	var sp := EnemySpawner.new()
	var pace := DropRates.pace()
	_check(is_equal_approx(sp.kill_pace(T.WERERAT), pace) and is_equal_approx(sp.kill_pace(T.ARMORED_TROLL), pace),
		"a roaming creature's finds are thinned by the pace")
	_check(is_equal_approx(sp.kill_pace(T.RAT_KING), 1.0), "a boss's are not")
	for t in [T.WERERAT, T.SKELETON, T.ARMORED_TROLL]:
		_check(is_equal_approx(sp._get_item_drop_chance(t), sp._base_item_drop_chance(t) * pace)
			and is_equal_approx(sp._get_card_drop_chance(t), sp._base_card_drop_chance(t) * pace),
			"  %s: items and cards at the paced odds" % Enemy.EnemyType.keys()[t])
	_check(is_equal_approx(sp._get_item_drop_chance(T.RAT_KING), sp._base_item_drop_chance(T.RAT_KING)), "  the Rat King: the design's odds")
	sp.free()
	_check(is_equal_approx(DropRates.creep_chance(1), DropRates.MYTHIC_CREEP_BASE * pace), "the mythic creep starts at the paced base")
	# The same point along the act: kill 2n now is where kill n was.
	var old_at_60: float = DropRates.MYTHIC_CREEP_BASE + DropRates.MYTHIC_CREEP_STEP * 59
	var now: float = DropRates.creep_chance(int(60 / pace)) + DropRates.creep_chance(int(60 / pace) - 1)
	_check(absf(now - old_at_60) < old_at_60 * 0.1 or pace >= 1.0, "  and climbs with the share of the act cleared")
	_check(is_equal_approx(DropRates.mythic_chance(2, true, 0, DropRates.TIER_BOSS), float(DropRates.MYTHIC_BASELINE_BY_TIER[DropRates.TIER_BOSS])),
		"a boss's mythic baseline is the design's")
