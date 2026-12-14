extends SceneTree

## Auto attack: Space (and only Space, designer 2026-12-10) arms it like the
## button does; the tooltip heads with a space-bar keycap and counts the
## swings to the speed proc; the button shows the damage number beside the
## sword from the moment the game loads.
## Run: godot --headless --path . --script tests/test_auto_attack_hotkey.gd

var failures := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _initialize() -> void:
	print("=== Auto attack hotkey test ===")
	_run()

func _run() -> void:
	var main = load("res://scenes/core/main.tscn").instantiate()
	main.starting_character = CharacterData.create_ryan()
	get_root().add_child(main)
	for _i in range(8):
		await process_frame

	# Damage number sits beside the sword icon as soon as the game is up.
	var expected: int = main._get_basic_attack_display_damage()
	_check(main._attack_damage_label != null and main._attack_damage_label.text == str(expected),
		"attack button shows the damage number on load (%s)" % main._attack_damage_label.text)
	_check(expected >= PlayerStats.BASIC_ATTACK_BASE_DAMAGE, "displayed damage covers the base swing")
	_check(not main._attack_button.tooltip_text.contains("~"), "the tooltip no longer names ~")
	var tip: Control = main._attack_button._make_custom_tooltip(main._attack_button.tooltip_text)
	var cap: Node = tip.find_child("KeyCap", true, false) if tip else null
	_check(cap != null and (cap.get_node("Key") as Label).text == "Space", "the tooltip shows a space-bar keycap")
	if tip:
		tip.free()
	var until: int = main.player.get_stats().get_attacks_until_proc()
	_check(main._attack_button.tooltip_text.contains("%d until next attack speed proc" % until),
		"the tooltip counts the swings to the speed proc (%d)" % until)
	_check(main._attack_button.find_child("HotkeyBadge", true, false) != null, "the button wears a Space badge")

	# Space arms the attack; pressing it again disarms.
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	main._input(key)
	_check(main._basic_attack_pending, "Space arms the auto attack")
	main._input(key)
	_check(not main._basic_attack_pending, "Space again disarms it")

	# ~ no longer does anything (Space only).
	for code in [KEY_QUOTELEFT, KEY_ASCIITILDE]:
		var tilde := InputEventKey.new()
		tilde.keycode = code
		tilde.pressed = true
		main._input(tilde)
		_check(not main._basic_attack_pending, "~ does not arm the auto attack")
	main._set_basic_attack_pending(false)

	# The readout tracks a stat change on the next tempo step.
	var stats = main.player.get_stats()
	var before: int = int(main._attack_damage_label.text)
	stats.base_strength += 20
	main._update_attack_button_text()
	var after: int = int(main._attack_damage_label.text)
	_check(after > before, "damage number climbs with strength (%d -> %d)" % [before, after])

	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
