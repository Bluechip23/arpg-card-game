extends SceneTree

## An Erase card's face counts its fuse down as tempo passes (designer,
## 2026-12-11): Lightly Dazed reads "Erase 40", then "Erase 35" five tempo
## later, on the hand's card face too. "Erased after use" is left alone.
## Run: godot --headless --path . --script tests/test_erase_countdown_face.gd

var failures := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _settle(n := 8) -> void:
	for _i in range(n):
		await process_frame

func _initialize() -> void:
	print("=== Erase countdown on the card face ===")
	var c := Card.create_by_id("lightly_dazed")
	_check(c.get_display_description({}).contains("Erase 40"), "a fresh Lightly Dazed reads Erase 40")
	c.erase_tempo_remaining = 33
	_check(c.get_display_description({}).contains("Erase 33") and not c.get_display_description({}).contains("40"),
		"with 33 tempo left it reads Erase 33 (%s)" % c.get_display_description({}))
	var once := Card.new()
	once.description = "Deal 5 damage. Erased after use. Erase 5."
	once.erase_tempo = 5
	once.erase_tempo_remaining = 2
	_check(once.get_display_description({}) == "Deal 5 damage. Erased after use. Erase 2.",
		"only the number after Erase moves (%s)" % once.get_display_description({}))

	var main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("sandbox_mode", true)
	get_root().add_child(main)
	await _settle()
	if main.olorin and main.olorin.is_busy():
		main.olorin._close()
	var dkm = main.deck_manager
	var dazed := Card.create_by_id("lightly_dazed")
	dkm.add_card_to_hand(dazed)
	main._on_hand_updated()
	await _settle(2)
	var ui = main._hand_ui_for_card(dazed)
	_check(ui != null and ui.desc_label.text.contains("Erase 40"), "in hand it starts at Erase 40")
	main._on_tempo_advanced(5, 5)  # the world clock moves 5 tempo
	await _settle(2)
	ui = main._hand_ui_for_card(dazed)
	_check(dazed.erase_tempo_remaining == 35, "five tempo burn five off the fuse (%d)" % dazed.erase_tempo_remaining)
	_check(ui != null and ui.desc_label.text.contains("Erase 35"), "…and the face reads Erase 35 (%s)" % (ui.desc_label.text if ui else "?"))
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
