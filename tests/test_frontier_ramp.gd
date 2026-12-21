extends SceneTree

## World 1's ramp (designer, 2026-12-21: "too many Armored Trolls early",
## "nothing between the Skeleton and the Armored Troll"). The first world's
## fields, ruined building and caves climb a ladder (DungeonManager
## FRONTIER_*) instead of rolling the troll into any room:
##  - The frontier: every room past the start holds a pack; the town's edge
##    is vermin in pairs (and has the Wererats Olorin's first quest wants);
##    each band's rank and file keep to its rung, led by ONE creature a rung
##    up (two in a room of five); the creatures between the Skeleton and the
##    troll (Crypt Crawler, the Consumed, Wolf) are met before it.
##  - The Armored Troll is kept — in the widest far field and the arena on
##    the road east — and nowhere west of them.
##  - A site's room shows what waits inside (goblins at the cave mouth).
##  - The cave: the warband and its shaman, crawlers and bear cubs in the
##    middle chambers, a troll in the last chamber and one in the deepest.
##  - The ruined building: no troll; something worse on each treasure.
##  - The Old Graveyard's hunters stand in its far crypts, not at the gate.
##  - Other worlds keep their own tables; the maps stay deterministic; and
##    in the game every creature of the ladder wakes on open ground.
## Run: godot --headless --path . --script tests/test_frontier_ramp.gd

const T := Enemy.EnemyType
var failures: int = 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		print("  FAIL: %s" % msg)

func _initialize() -> void:
	_run()

func _run() -> void:
	_test_frontier()
	_test_cave()
	_test_building()
	_test_graveyard()
	_test_other_worlds()
	await _test_in_game("")
	await _test_in_game("cave_0")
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

func _rung(t) -> int:
	return int(DungeonManager.FRONTIER_RUNG.get(t, 9))

func _zone_of(dm: DungeonManager, room: Dictionary) -> Dictionary:
	for z in dm.spawn_zones:
		if z["trigger_rect"] == (room["rect"] as Rect2i).grow(1):
			return z
	return {}

func _count(dm: DungeonManager, t) -> int:
	var n := 0
	for z in dm.spawn_zones:
		n += (z["enemy_types"] as Array).count(t)
	return n

func _sig(dm: DungeonManager) -> String:
	var parts: Array = []
	for z in dm.spawn_zones:
		parts.append("%s%s%s" % [z["trigger_rect"], z["spawn_points"], z["enemy_types"]])
	return "|".join(parts)

func _test_frontier() -> void:
	print("-- The Verdant Frontier climbs a ladder --")
	var dm := _build("")
	var every_room := true
	var files_ok := true
	var leads_ok := true
	var edge_pairs := true
	var troll_bands: Array = []
	var seen_by_band := {0: {}, 1: {}, 2: {}, 3: {}}
	for room in dm.rooms:
		var kind: String = room["kind"]
		if kind in ["start", "exit"]:
			_check(_zone_of(dm, room).is_empty(), "the %s room stays empty" % kind)
			continue
		var z := _zone_of(dm, room)
		if z.is_empty():
			every_room = false
			continue
		var types: Array = z["enemy_types"]
		if kind == "arena":
			_check(types.count(T.ARMORED_TROLL) == 1 and types.size() == 4, "the arena: the troll and three (%d)" % types.size())
			continue
		var band: int = dm.frontier_band(room["rect"])
		var file_rung: int = DungeonManager.FRONTIER_FILE_RUNG[band]
		var over := 0
		for t in types:
			seen_by_band[band][t] = true
			if t == T.ARMORED_TROLL:
				troll_bands.append(band)
				_check(kind == "field", "the field troll stands in an open field, not at a site's door")
				_check(types.size() <= 3, "...with two at most beside it (%d)" % (types.size() - 1))
			if _rung(t) > file_rung:
				over += 1
				if t != T.ARMORED_TROLL and _rung(t) != DungeonManager.FRONTIER_LEAD_RUNG[band]:
					leads_ok = false
		if over > (2 if types.size() >= 5 else 1):
			files_ok = false
		if band > 0 and over == 0:
			leads_ok = false
		if band == 0 and (types.size() != 2 or over > 0):
			edge_pairs = false
	_check(every_room, "every room past the start holds a pack")
	_check(edge_pairs, "the town's edge: vermin, a pair at a time")
	_check(files_ok, "each room's rank and file keep to its band's rung (one lead; two in a room of five)")
	_check(leads_ok, "every room past the town's edge has its lead, one rung up")
	_check(troll_bands == [3], "one field troll, in the far band (%s)" % [troll_bands])
	_check(_count(dm, T.ARMORED_TROLL) == 2, "two Armored Trolls on the frontier (%d): kept, not everywhere" % _count(dm, T.ARMORED_TROLL))
	_check(_count(dm, T.WERERAT) >= 5, "the Wererats of Olorin's first quest are on the surface (%d)" % _count(dm, T.WERERAT))
	var between := 0
	for t in [T.CRYPT_CRAWLER, T.CONSUMED, T.WOLF]:
		between += _count(dm, t)
		_check(not seen_by_band[0].has(t) and not seen_by_band[1].has(t), "no %s in the two near bands" % T.keys()[t])
	_check(between >= 4, "the creatures between the Skeleton and the troll are met (%d)" % between)
	# The road east (the middle row) meets no troll before the arena.
	var road_clear := true
	for room in dm.rooms:
		if room["kind"] in ["start", "exit", "arena"]:
			continue
		var c: Vector2i = (room["rect"] as Rect2i).get_center()
		if absi(c.y - dm.GRID_H / 2) <= 4 and (_zone_of(dm, room).get("enemy_types", []) as Array).has(T.ARMORED_TROLL):
			road_clear = false
	_check(road_clear, "the road east meets no troll before the arena")
	# A site's room shows what waits inside.
	for room in dm.rooms:
		if dm._frontier_site_kind(room["rect"]) == "cave":
			var types: Array = _zone_of(dm, room).get("enemy_types", [])
			_check(types.has(T.FIRE_GOBLIN_SOLDIER) or types.has(T.FIRE_GOBLIN_MAGE), "Fire Goblins stand at the cave mouth")
			_check(not types.has(T.ARMORED_TROLL), "...and no troll")
	_check(_sig(dm) == _sig(_build("")), "the same frontier every time")

func _test_cave() -> void:
	print("-- The cave: goblins, then what dens in the dark, then the trolls --")
	for iid in ["cave_0", "cave_1"]:
		var dm := _build(iid)
		_check(_count(dm, T.FIRE_GOBLIN_SHAMAN) == 1, "%s: one Fire Goblin Shaman" % iid)
		_check(_count(dm, T.ARMORED_TROLL) == 2, "%s: two Armored Trolls (%d)" % [iid, _count(dm, T.ARMORED_TROLL)])
		var deep_troll := false
		var near_troll := false
		var stacked := false
		var mids := 0
		for room in dm.rooms:
			var types: Array = _zone_of(dm, room).get("enemy_types", [])
			var trolls := types.count(T.ARMORED_TROLL)
			if trolls > 1:
				stacked = true
			if room["kind"] == "deep" and trolls == 1:
				deep_troll = true
			if trolls > 0 and room["kind"] != "deep" and dm.frontier_band(room["rect"]) < 2:
				near_troll = true
			for t in [T.CRYPT_CRAWLER, T.MINI_BEAR, T.WOLF]:
				mids += types.count(t)
		_check(deep_troll, "%s: one holds the deepest chamber" % iid)
		_check(not near_troll and not stacked, "%s: the other stands alone in a far chamber, never near the mouth" % iid)
		_check(mids >= 3, "%s: crawlers, bear cubs and wolves stand between the goblins and the trolls (%d)" % [iid, mids])
		_check(dm.spawn_zones.size() == dm.rooms.size() - 1, "%s: every chamber past the mouth is lived in" % iid)

func _test_building() -> void:
	print("-- The ruined building --")
	var dm := _build("building_0")
	_check(_count(dm, T.ARMORED_TROLL) == 0, "no Armored Troll beside the town")
	var guarded := true
	for room in dm.rooms:
		if room["kind"] != "treasure":
			continue
		var types: Array = _zone_of(dm, room).get("enemy_types", [])
		if types.is_empty() or not (types[0] in DungeonManager.FRONTIER_BUILDING_GUARD):
			guarded = false
	_check(guarded, "each treasure room is led by its guard")

func _test_graveyard() -> void:
	print("-- The Old Graveyard's gate --")
	var dm := _build("graveyard_0")
	var gate: Dictionary = {}
	for z in dm.spawn_zones:
		if gate.is_empty() or (z["trigger_rect"] as Rect2i).get_center().x < (gate["trigger_rect"] as Rect2i).get_center().x:
			gate = z
	var hunters := false
	for t in [T.WEREWOLF, T.VAMPIRE, T.GRAVE_TITAN, T.NECROMANCER]:
		if (gate["enemy_types"] as Array).has(t):
			hunters = true
	_check(not hunters, "the room inside the gate holds shamblers, not the hunters")
	_check(_count(dm, T.WEREWOLF) >= 1 and _count(dm, T.VAMPIRE) >= 1, "the Werewolf and the Vampire still walk the graveyard")

func _test_other_worlds() -> void:
	print("-- The other worlds keep their own tables --")
	for lvl in [2, 3, 4]:
		var dm := _build("", lvl)
		var rats := _count(dm, T.WERERAT) + _count(dm, T.SLUDGE) + _count(dm, T.PIPE_CRAWLER)
		_check(rats == 0, "World %d's surface has none of the frontier's vermin" % lvl)

func _settle(frames: int = 8) -> void:
	for _i in range(frames):
		await process_frame

func _test_in_game(interior: String) -> void:
	print("-- Booting main.tscn in '%s' and waking every zone --" % interior)
	var main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_world_level", 1)
	main.set("current_interior_id", interior)
	get_root().add_child(main)
	await _settle(20)
	var guard := 0
	while main.olorin and main.olorin.is_busy() and guard < 10:
		main.olorin._close()
		guard += 1
		await process_frame
	var stats = main.player.get_stats()
	stats.max_health = 50000
	stats.current_health = 50000
	var dm: DungeonManager = main.dungeon_manager
	var want := 0
	for z in dm.spawn_zones:
		want += mini((z["spawn_points"] as Array).size(), (z["enemy_types"] as Array).size())
	for i in range(dm.spawn_zones.size()):
		main._spawn_dungeon_zone(i)
		await _settle(1)
	await _settle(4)
	var living: Array = main.enemy_spawner.get_living_enemies()
	var on_open := true
	var figured := true
	for e in living:
		var c: Vector2i = main.grid_manager.world_to_grid(e.position)
		if not e.is_structure and not dm.is_floor(c):
			on_open = false
		if e.actions.is_empty():
			figured = false
	_check(living.size() >= want, "%s: all %d creatures wake (%d)" % [interior if interior != "" else "the frontier", want, living.size()])
	_check(on_open, "...each on open ground")
	_check(figured, "...each with its moves")
	main.queue_free()
	await _settle(4)
