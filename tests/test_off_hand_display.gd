extends SceneTree

## An item in the off hand shows its stats with the off-hand modifier on
## them (designer, 2026-12-03): -10%, the numbers the character really gets.
## Run: godot --headless --path . --script tests/test_off_hand_display.gd

const Fx = preload("res://tests/item_fixtures.gd")

var failures := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _initialize() -> void:
	_run()

func _run() -> void:
	print("=== Off-hand stats on the item ===")
	var main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_interior_id", "dojo")
	get_root().add_child(main)
	for _i in range(6):
		await process_frame
	var inv = main.player.get_inventory()
	var st = main.player.get_stats()
	var panel = main.character_panel
	for i in range(inv.equipped_weapons.size()):
		if inv.equipped_weapons[i]:
			inv.unequip_item(ItemData.ItemType.WEAPON, i)
	var a: ItemData = Fx.dagger()
	a.strength_bonus = 10
	a.health_bonus = 20
	a.weapon_damage = 10
	var b: ItemData = Fx.dagger()
	b.strength_bonus = 10
	b.health_bonus = 20
	b.weapon_damage = 10
	var str0: int = st.base_strength
	_check(inv.equip_item(a, 0), "a dagger in the main hand")
	var main_text: String = panel._build_item_stats_text(a)
	_check(main_text.contains("+10 Strength") and main_text.contains("+20 Health") and not main_text.contains("off hand"),
		"main hand: its own numbers (%s)" % main_text.replace("\\n", " | "))
	_check(inv.equip_item(b, 1), "a dagger in the off hand")
	var off_text: String = panel._build_item_stats_text(b)
	_check(off_text.contains("In your off hand: -10%"), "off hand: the -10%% is named (%s)" % off_text.replace("\\n", " | "))
	_check(off_text.contains("+9 Strength") and off_text.contains("+18 Health") and off_text.contains("9 Weapon Damage"),
		"off hand: 10 STR shows 9, 20 health 18, 10 damage 9")
	_check(st.base_strength - str0 == 10 + 9, "…and those are what the character gets (+%d STR)" % (st.base_strength - str0))
	inv.unequip_item(ItemData.ItemType.WEAPON, 1)
	_check(not panel._build_item_stats_text(b).contains("off hand") and panel._build_item_stats_text(b).contains("+10 Strength"),
		"taken off: its own numbers again")
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
