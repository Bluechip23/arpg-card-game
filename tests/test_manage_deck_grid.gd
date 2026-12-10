extends SceneTree

## The Manage Deck grid (designer, 2026-12-10):
##  - one row per card (the deck's, then the card inventory's), one column per
##    worn item with card slots, headed by its generic image
##  - each crossing square: lit if the card fits the item, shaded if not, a
##    green check where it sits
##  - clicking a lit square slots the card (no dragging, designer 2026-12-10);
##    a shaded square does nothing; clicking the check takes the card out
##  - a column head's hover names the item and its on-self effect
##  - no hint line and no empty-inventory note
##  - a full item asks which card to replace; the replaced card goes back to
##    the deck
##  - with the deck full and no Culling Stone the swap is blocked; with a
##    stone a deck card is culled to make room
## Run: godot --headless --path . --script tests/test_manage_deck_grid.gd

var failures := 0
var main = null

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		print("  FAIL: %s" % msg)

func _settle(frames: int = 6) -> void:
	for _i in range(frames):
		await process_frame

func _card(id: String, label: int) -> Card:
	var card := Card.new()
	card.card_id = id
	card.card_name = id.capitalize()
	card.card_type = Card.CardType.ATTACK
	card.base_damage = 5
	if label >= 0:
		card.slot_labels = [label]
	return card

## The row of `card` in the grid (null if none).
func _row(mp: ManageDeckPanel, card: Card) -> Node:
	for r in mp.rows_box.get_children():
		if r.has_meta("card") and r.get_meta("card") == card:
			return r
	return null

## The square where `card`'s row crosses column `col`.
func _cell(mp: ManageDeckPanel, card: Card, col: int) -> Node:
	var r := _row(mp, card)
	if r == null:
		return null
	var cells := r.find_children("Cell", "", false, false)
	return cells[col] if col < cells.size() else null

func _buttons(node: Node, prefix: String) -> Array:
	var out: Array = []
	if node == null:
		return out
	for b in node.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(prefix):
			out.append(b)
	return out

func _click(c: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	c._gui_input(ev)

func _in_deck(card: Card) -> bool:
	var dm = main.deck_manager
	for pile in [dm.draw_pile, dm.hand, dm.discard_pile, dm.jail_pile, dm.maintained_cards]:
		if pile.has(card):
			return true
	return false

func _initialize() -> void:
	_run()

func _run() -> void:
	print("=== Manage Deck grid test ===")
	main = load("res://scenes/core/main.tscn").instantiate()
	main.set("starting_character", CharacterData.create_brad())
	main.set("current_interior_id", "dojo")
	get_root().add_child(main)
	await _settle()
	var guard := 0
	while main.olorin and main.olorin.is_busy() and guard < 10:
		main.olorin._close()
		guard += 1
		await process_frame
	var inv = main.player.get_inventory()
	var dm = main.deck_manager

	# Clear any worn slotted gear so the test owns the columns.
	for it in inv.get_all_items_with_card_slots():
		for c in it.slotted_cards.duplicate():
			inv.extract_card(it, it.slotted_cards.find(c))
	var sword := ItemData.new()
	sword.item_name = "Grid Sword"
	sword.item_type = ItemData.ItemType.WEAPON
	sword.weapon_subtype = ItemData.WeaponSubtype.SWORD
	sword.card_slots = 1
	sword.vanilla_slots = 0
	inv.stored_items.append(sword)
	_check(inv.equip_item(sword, 0), "the test sword is equipped")

	# Two Sword cards in the deck, an Axe card, and a Sword card carried.
	var s1 := _card("grid_sword_one", Card.CardKeyword.SWORD)
	var s2 := _card("grid_sword_two", Card.CardKeyword.SWORD)
	var ax := _card("grid_axe", Card.CardKeyword.AXE)
	var carried := _card("grid_sword_bag", Card.CardKeyword.SWORD)
	# Make room in the base deck for the three test cards.
	var guard2 := 0
	while dm.get_deck_size() > dm.get_max_deck_size() - 3 and guard2 < 40:
		guard2 += 1
		for pile in [dm.draw_pile, dm.hand, dm.discard_pile]:
			var gone := false
			for c in pile:
				if c.slotted_in_item == null and c.granted_by_item == null:
					pile.erase(c)
					gone = true
					break
			if gone:
				break
	print("  deck %d / %d" % [dm.get_deck_size(), dm.get_max_deck_size()])
	dm.draw_pile.append_array([s1, s2, ax])
	inv.stored_cards.append(carried)

	main._deck_panels.open_manage()
	await _settle(2)
	var mp: ManageDeckPanel = main._deck_panels.manage_panel
	_check(mp != null and mp.visible, "Manage Deck opens the grid")
	var col: int = mp._items.find(sword)
	_check(col >= 0, "the sword has a column")
	var heads := mp._header.find_children("ItemHead", "", false, false)
	_check(heads.size() == mp._items.size(), "one column head per worn item with slots (%d)" % heads.size())
	var head_icon: TextureRect = heads[col].get_node("Icon") if col >= 0 else null
	_check(head_icon != null and head_icon.texture != null, "the column head shows the item's generic image")
	_check(_row(mp, s1) != null and _row(mp, ax) != null, "each deck card has its own row")
	_check(_row(mp, carried) != null, "the card inventory's cards have rows too")
	var deck_rows := 0
	var seen_inv := false
	var order_ok := true
	for r in mp.rows_box.get_children():
		if r is Label and (r as Label).text == "Card inventory":
			seen_inv = true
		if r.has_meta("card"):
			if r.get_meta("card") == carried and not seen_inv:
				order_ok = false
			if r.get_meta("card") != carried and seen_inv:
				order_ok = false
	_check(order_ok, "the card inventory comes after the deck")
	_check(_cell(mp, s1, col).state == "lit", "a Sword card's square under the sword is lit")
	_check(_cell(mp, ax, col).state == "shaded", "an Axe card's square under the sword is shaded")

	_check(not mp.has_method("spring_back") and not mp.find_children("*", "Label", true, false).any(
		func(l): return (l as Label).text.begins_with("Drag a card")), "no drag hint")
	_check(String(heads[col].tooltip_text).begins_with("Grid Sword"), "the column head's hover names the item")

	# A shaded square does nothing when clicked.
	_click(_cell(mp, ax, col))
	await _settle(1)
	_check(ax.slotted_in_item == null, "clicking a shaded square slots nothing")

	# Clicking s1's lit square slots it.
	_click(_cell(mp, s1, col))
	await _settle(1)
	_check(s1.slotted_in_item == sword, "clicking the lit square slots the card")
	_check(_cell(mp, s1, col).state == "slotted", "its square shows the green check")

	# The sword is full: clicking s2's square asks which card to replace.
	_click(_cell(mp, s2, col))
	await _settle(1)
	_check(mp.popup != null, "a full item asks which card to replace")
	var msg_ok := false
	for l in mp.popup.find_children("*", "Label", true, false):
		if (l as Label).text.contains("goes back to your deck"):
			msg_ok = true
	_check(msg_ok, "and says the replaced card goes back to the deck")
	var rep := _buttons(mp.popup, "Replace")
	_check(rep.size() == 1 and not rep[0].disabled, "it offers the slotted card to replace")
	rep[0].pressed.emit()
	await _settle(1)
	_check(s2.slotted_in_item == sword and s1.slotted_in_item == null, "the new card took the slot")
	_check(_in_deck(s1), "the replaced card is back in the deck")

	# Deck full, no Culling Stone: swapping the carried card in is blocked.
	while dm.get_deck_size() < dm.get_max_deck_size() and guard2 < 80:
		guard2 += 1
		dm.draw_pile.append(_card("filler_%d" % dm.get_deck_size(), -1))
	inv.culling_stones = 0
	mp.refresh()
	mp.place(carried, sword)
	await _settle(1)
	rep = _buttons(mp.popup, "Replace")
	_check(rep.size() == 1 and rep[0].disabled, "with the deck full and no stone the swap is blocked")
	var blocked := mp.popup.find_children("Blocked", "Label", true, false)
	_check(blocked.size() > 0, "and the window says why")
	mp._close_popup()
	_check(s2.slotted_in_item == sword and inv.stored_cards.has(carried), "nothing moved")

	# With a stone: pick the card to replace, then a deck card to cull.
	inv.culling_stones = 1
	mp.place(carried, sword)
	await _settle(1)
	rep = _buttons(mp.popup, "Replace")
	_check(rep.size() == 1 and not rep[0].disabled, "with a stone the swap is offered")
	rep[0].pressed.emit()
	await _settle(1)
	var culls := _buttons(mp.popup, "Cull ")
	_check(culls.size() > 0, "it asks which deck card to cull to make room")
	var victim: Card = null
	for b in culls:
		if (b as Button).text == "Cull Grid Axe":
			b.pressed.emit()
			victim = ax
			break
	await _settle(1)
	_check(victim != null and not _in_deck(ax), "the chosen card is culled")
	_check(inv.get_culling_stone_count() == 0, "the stone is spent")
	_check(carried.slotted_in_item == sword and not inv.stored_cards.has(carried) and _in_deck(carried),
		"the carried card is slotted and joins the deck")
	_check(s2.slotted_in_item == null and _in_deck(s2), "the replaced card went back to the deck")
	_check(dm.get_deck_size() <= dm.get_max_deck_size(), "the base deck stays within its cap")

	# A green check click takes the card out.
	mp.refresh()
	var chk = _cell(mp, carried, col)
	_check(chk != null and chk.state == "slotted", "the slotted card's square is checked")
	_click(chk)
	await _settle(1)
	_check(carried.slotted_in_item == null, "clicking the check takes the card out")

	# Hover text of an item with an on-self rider (Band of Aid).
	var boa := ItemData.create("band_of_aid")
	var tip := ManageDeckPanel.item_tooltip(boa)
	_check(tip.begins_with("Band of Aid") and tip.contains("On-self: Heal effects +1, otherwise heal self 1"),
		"an item's hover shows its on-self effect: " + tip.replace("\n", " | "))
	_check(ManageDeckPanel.item_tooltip(sword).contains("No on-self effect"), "and says so when there is none")

	# No carried cards: no inventory section and no note about it.
	inv.stored_cards.clear()
	mp.refresh()
	var notes := false
	for l in mp.rows_box.find_children("*", "Label", true, false):
		if (l as Label).text.contains("Card inventory") or (l as Label).text.contains("no cards"):
			notes = true
	_check(not notes, "an empty card inventory adds no rows or notes")
	mp.close()

	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
