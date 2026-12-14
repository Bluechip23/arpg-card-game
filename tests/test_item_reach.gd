extends SceneTree

## Reach from items (designer, 2026-12-14: "reach on items seems broken").
## The Spartan Spear with a shield in the other hand gives Reach (+1 melee
## range): melee cards and the auto attack both reach 2 tiles; without the
## shield, or without the spear, neither does. A bow's auto attack still
## reaches 5. Run: godot --headless --path . --script tests/test_item_reach.gd

var failures := 0
var main = null

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _initialize() -> void:
	_run()

func _run() -> void:
	print("=== Reach on items ===")
	TempoManager.preferred_swing_hold = 0  # land on the tick, no swing wait
	main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_interior_id", "dojo")
	get_root().add_child(main)
	for _i in range(6):
		await process_frame
	while main.olorin and main.olorin.is_busy():
		main.olorin._close()
	var inv = main.player.get_inventory()
	var st = main.player.get_stats()
	for i in range(inv.equipped_weapons.size()):
		if inv.equipped_weapons[i]:
			inv.unequip_item(ItemData.ItemType.WEAPON, i)
	var pc: Vector2i = main.grid_manager.world_to_grid(main.player.position)
	var far = main.enemy_spawner.spawn_enemy(Enemy.EnemyType.DUMMY, main._ground_pos(pc + Vector2i(2, 0)))
	far.chosen_action = {}
	var slash := Card.create_by_id("slash")
	slash.apply_conditional_range(false)

	_check(not main._is_target_in_card_range(slash, far), "bare hands: a melee card does not reach 2 tiles")
	_check(main._basic_attack_reach() == 1, "bare hands: the auto attack reaches 1")

	var spear := ItemData.create("spartan_spear")
	var shield := ItemData.create("buckler")
	inv.equip_item(spear, 0)
	_check(st.equipment_melee_reach == 0 and not main._is_target_in_card_range(slash, far), "the spear alone gives no Reach")
	inv.equip_item(shield, 1)
	_check(st.equipment_melee_reach == 1, "spear and shield: Reach")
	_check(main._is_target_in_card_range(slash, far), "a melee card reaches 2 tiles")
	_check(main._basic_attack_reach() == 2, "the auto attack reaches 2 tiles (%d)" % main._basic_attack_reach())
	# The auto attack really swings at the enemy 2 tiles away.
	main.deck_manager.next_attack_half_tempo = false
	var hp0: int = far.current_health
	var tm = main.tempo_manager
	main._execute_basic_attack(far)
	var guard := 0
	while tm._pending_ticks > 0 and guard < 30:
		tm._process_one_tick()
		guard += 1
	for _i in range(60):
		if far.current_health < hp0:
			break
		await process_frame
	_check(far.current_health < hp0, "the auto attack hits the enemy 2 tiles away (%d -> %d)" % [hp0, far.current_health])
	inv.unequip_item(ItemData.ItemType.WEAPON, 1)
	_check(st.equipment_melee_reach == 0 and main._basic_attack_reach() == 1 and not main._is_target_in_card_range(slash, far),
		"the shield off: Reach is gone again")
	inv.unequip_item(ItemData.ItemType.WEAPON, 0)
	var bow := ItemData.create("bow") if ResourceLoader.exists("res://data/items/bow.tres") else null
	if bow == null:
		bow = load("res://tests/item_fixtures.gd").bow()
	inv.equip_item(bow, 0)
	_check(main._basic_attack_is_ranged() and main._basic_attack_reach() == 5, "a bow's auto attack still reaches 5")
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
