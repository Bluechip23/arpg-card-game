extends SceneTree

## Two HUD additions (designer, 2026-12-21):
##  - The discard pile's menu lists the cards erased in the last 60 tempo
##    ("Recently Erased"), newest first with how long ago each went; a card
##    leaves the list once 60 tempo have passed.
##  - Co-op: a card or move that is locked in — put in, waiting on everyone's
##    decision — shows blue in the tempo ticker (its ticks, the name line,
##    the counter and a row in the queue dropdown) until it is released.
## Run: godot --headless --path . --script tests/test_recently_erased_and_hold.gd

var failures: int = 0
var main = null

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		print("  FAIL: %s" % msg)

func _initialize() -> void:
	_run()

func _run() -> void:
	main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_interior_id", "dojo")
	get_root().add_child(main)
	for _i in range(12):
		await process_frame
	main.draw_timer.tempo_until_draw = 100000.0
	for e in main.enemy_spawner.get_living_enemies().duplicate():
		main.enemy_spawner.despawn_enemy(e)
	_t_deck_log()
	await _t_discard_menu()
	await _t_hold()
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)

func _blues() -> int:
	var n := 0
	for r in main._tick_bar_rects:
		if r.color.is_equal_approx(main.HOLD_COLOR):
			n += 1
	return n

func _card(card_name: String, tempo: int = 3) -> Card:
	var c := Card.new()
	c.card_name = card_name
	c.tempo_cost = tempo
	return c

# ------------------------------------------------------------------ tests

func _t_deck_log() -> void:
	print("-- The deck's erased log keeps 60 tempo --")
	var dm := DeckManager.new()
	var a := _card("A")
	var b := _card("B")
	dm.log_erased(a, 10)
	dm.log_erased(b, 40)
	var r: Array = dm.recently_erased(40)
	_check(r.size() == 2 and r[0]["card"] == b and r[1]["card"] == a, "newest first")
	_check(dm.recently_erased(70).size() == 2, "a card erased exactly 60 tempo ago still shows")
	r = dm.recently_erased(71)
	_check(r.size() == 1 and r[0]["card"] == b, "at 61 tempo it has left the list")
	_check(dm.recently_erased(101).is_empty(), "and the other follows")
	dm.log_erased(_card("C"), 200)
	_check(dm.erased_log.size() == 1, "logging prunes what is past the window")
	dm.free()

func _t_discard_menu() -> void:
	print("-- The discard menu lists recently erased cards --")
	var pp = main._pile_popup
	var dm = main.deck_manager
	var tm = main.tempo_manager
	main._discard_pile_btn.pressed.emit()
	await process_frame
	var head = pp._container.find_child("RecentlyErasedTitle", true, false)
	_check(head != null and head.text == "Recently Erased (0)", "the discard menu has a Recently Erased heading (empty)")
	main._draw_pile_btn.pressed.emit()
	await process_frame
	_check(pp._container.find_child("RecentlyErasedTitle", true, false) == null, "the draw pile's menu does not")
	main._discard_pile_btn.pressed.emit()
	await process_frame

	# Erase two cards the way the game does (the deck's erase_counted signal).
	var one := _card("Test Erased One")
	dm.note_erased(one, false)
	await process_frame
	_check(dm.erased_log.size() == 1 and dm.erased_log[0]["at"] == tm.global_tempo, "an erasure is logged with the tempo it went")
	head = pp._container.find_child("RecentlyErasedTitle", true, false)
	_check(head != null and head.text == "Recently Erased (1)", "the open menu picks it up at once: " + (head.text if head else "-"))
	_check(pp._erased_rows.size() == 1 and pp._erased_rows[0]["entry"].text == "Test Erased One (1) · just now",
		"its row: " + (pp._erased_rows[0]["entry"].text if pp._erased_rows.size() == 1 else "-"))
	tm.add_tempo(12)
	_check(pp._erased_rows[0]["entry"].text == "Test Erased One (1) · 12 tempo ago", "the age follows the clock: " + pp._erased_rows[0]["entry"].text)
	dm.note_erased(_card("Test Erased Two"), false)
	dm.note_erased(_card("Test Erased One"), false)
	await process_frame
	_check(pp._erased_rows.size() == 2 and pp._erased_rows[0]["entry"].text == "Test Erased One (2) · just now"
		and pp._erased_rows[1]["name"] == "Test Erased Two", "copies share a row, newest first")
	pp._erased_rows[0]["entry"].mouse_entered.emit()
	_check(pp._card_preview.visible, "hovering an erased card previews it")
	pp._erased_rows[0]["entry"].mouse_exited.emit()

	# 49 tempo on: the first erasure (61 ago) is gone, the later two (49) stay.
	tm.add_tempo(49)
	await process_frame
	head = pp._container.find_child("RecentlyErasedTitle", true, false)
	_check(head != null and head.text == "Recently Erased (2)", "after 61 tempo the first erasure has left: " + (head.text if head else "-"))
	tm.add_tempo(12)
	await process_frame
	head = pp._container.find_child("RecentlyErasedTitle", true, false)
	_check(head != null and head.text == "Recently Erased (0)" and pp._erased_rows.is_empty(), "and the rest follow")
	pp.close()

func _t_hold() -> void:
	print("-- Co-op: locked-in actions show blue in the tempo ticker --")
	var dm = main.deck_manager
	var card: Card = dm.hand[0] if not dm.hand.is_empty() else null
	_check(card != null, "a card in hand")
	if card == null:
		return
	# Solo: nothing is ever on hold.
	main._refresh_tick_bar()
	_check(_blues() == 0, "solo: no blue ticks")

	main._on_sandbox_add_ally("Jeremy")
	await process_frame
	_check(main.is_multiplayer and main._p2_player != null, "a partner joins")
	if not main._queue_open:
		main._toggle_action_queue()
	main._refresh_tick_bar()
	_check(_blues() == 0, "nothing locked: no blue ticks")

	main._pending_card = card
	main._pending_card_target = null
	main._on_card_lock_in()
	await process_frame
	var cost: int = maxi(0, card.get_burden_tempo_cost())
	_check(main._locked_cards.size() == 1, "Lock In holds the card")
	_check(_blues() == mini(cost, 20), "the ticker shows its %d tempo in blue (%d blue)" % [cost, _blues()])
	var name_lbl: Label = main._tick_bar_card_name_label
	_check(name_lbl.visible and name_lbl.text == "On hold: %s (P1)" % card.card_name, "the name line: " + name_lbl.text)
	_check(name_lbl.get_theme_color("font_color").is_equal_approx(main.HOLD_COLOR), "...in blue")
	_check(main._tick_bar_label.text.ends_with("1 on hold"), "the counter: " + main._tick_bar_label.text)
	var held_rows: Array = main._queue_list.get_children().filter(func(c): return not c.is_queued_for_deletion() and String(c.name).begins_with("HeldRow"))
	_check(held_rows.size() == 1, "the queue dropdown lists it (%d held row)" % held_rows.size())

	# A locked move joins it.
	var dest: Vector3 = main._p1_player.position + Vector3(2, 0, 0)
	main._on_move_lock_in(dest, 2)
	await process_frame
	_check(main._locked_moves.size() == 1 and _blues() == mini(cost + 2, 20), "a locked move adds its steps in blue (%d blue)" % _blues())
	_check(name_lbl.text.contains("Move 2 (P1)"), "...and its name: " + name_lbl.text)

	# The dropdown's ✕ takes the move back off hold.
	main._release_held_action("move", 0, null)
	await process_frame
	_check(main._locked_moves.is_empty() and not main._locked_move_markers.has(0), "✕ takes the move off hold (marker gone)")
	_check(_blues() == mini(cost, 20), "the blue shrinks back")
	_check(main._move_players_button == null or not main._move_players_button.visible, "Move Players hides with nothing to move")

	# ...and the card: it never left the hand.
	main._release_held_action("card", 0, card)
	await process_frame
	_check(main._locked_cards.is_empty() and dm.hand.has(card), "✕ takes the card off hold; it is still in hand")
	_check(_blues() == 0 and not name_lbl.visible, "no blue left")
	_check(not main._play_cards_button.visible, "Play Cards hides with nothing held")

	# Released for real: Play Cards clears the hold.
	main._pending_card = card
	main._pending_card_target = null
	main._on_card_lock_in()
	_check(_blues() == mini(cost, 20), "locked again: blue")
	main._on_play_cards_pressed()
	_check(main._locked_cards.is_empty() and _blues() == 0, "Play Cards releases it: no blue ticks")
