class_name ManageDeckPanel
extends PanelContainer

## The Manage Deck window (designer, 2026-12-10): one row per card — every
## card in the deck, then every card carried in the card inventory — and one
## column per worn item that has card slots, headed by that item's generic
## image. Where a row crosses a column sits a small square: lit when the card
## can go into that item, shaded when it can't, a green check where it sits.
## Drag a card's name onto an item's column to slot it there; a drop the item
## refuses (or one off the columns) springs the card back to its row. A full
## item asks which of its cards the new one replaces; the replaced card goes
## back to the deck. When the deck has no room for it, a Culling Stone culls a
## deck card to make room, and with no stone the swap is blocked. Each deck
## row can still be culled (1 stone), each carried card added to the deck.

const NAME_W := 230.0
const COL_W := 54.0
const ACT_W := 96.0
const CELL := 18.0
const ROW_H := 26.0

const LIT := Color(0.55, 0.80, 0.45)
const SHADED := Color(0.16, 0.17, 0.17)
const CHECK := Color(0.30, 0.95, 0.40)

var deck_panels: DeckPanels = null
var main: Main = null
var _info_label: Label = null
var _header: HBoxContainer = null
var rows_box: VBoxContainer = null
var _items: Array[ItemData] = []
var _pending_cull: Card = null   # two-click confirm on a row's Cull
var popup: PanelContainer = null  # the replace / make-room question


func _init(panels: DeckPanels) -> void:
	deck_panels = panels
	main = panels.main
	name = "ManageDeckPanel"
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	z_index = 250  # above hovered hand cards
	add_theme_stylebox_override("panel", EmeraldTheme.panel_box(EmeraldTheme.PANEL_BG_SOLID, EmeraldTheme.GOLD_DIM, 2, 6, 12.0))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	add_child(vbox)

	var title := Label.new()
	title.text = "Manage Deck"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", EmeraldTheme.GOLD)
	vbox.add_child(title)

	_info_label = Label.new()
	_info_label.name = "Info"
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.add_theme_font_size_override("font_size", 13)
	_info_label.add_theme_color_override("font_color", Color(0.9, 0.72, 0.4))
	vbox.add_child(_info_label)

	var hint := Label.new()
	hint.text = "Drag a card onto an item's column to slot it.  Lit square: it fits.  Shaded: it can't go there.  Green check: slotted there (click it to take the card out)."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", EmeraldTheme.TEXT_DIM)
	vbox.add_child(hint)

	vbox.add_child(HSeparator.new())

	_header = HBoxContainer.new()
	_header.name = "Header"
	_header.add_theme_constant_override("separation", 0)
	vbox.add_child(_header)

	var scroll := ScrollContainer.new()
	scroll.name = "Rows"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 420)
	vbox.add_child(scroll)
	rows_box = VBoxContainer.new()
	rows_box.add_theme_constant_override("separation", 1)
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows_box)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(close)
	vbox.add_child(close_btn)
	visible = false

func close() -> void:
	_close_popup()
	_pending_cull = null
	visible = false
	if deck_panels and deck_panels._card_preview:
		deck_panels._card_preview.visible = false

func open() -> void:
	_pending_cull = null
	_close_popup()
	visible = true
	refresh()

# ---------------------------------------------------------------------------
# Building the grid
# ---------------------------------------------------------------------------

func _inv() -> Inventory:
	return main.player.get_inventory() if main and main.player else null

func _dm():
	return main.deck_manager if main else null

## The worn items with card slots, one column each.
func _slot_items() -> Array[ItemData]:
	var inv := _inv()
	return inv.get_all_items_with_card_slots() if inv else ([] as Array[ItemData])

## Every card instance in the deck the player owns (an item's granted cards
## are its kit, not the player's: they are left out), by name.
func deck_cards() -> Array:
	var out: Array = []
	var dm = _dm()
	if dm == null:
		return out
	for pile in [dm.draw_pile, dm.hand, dm.discard_pile, dm.jail_pile, dm.maintained_cards]:
		for c in pile:
			if c and c.granted_by_item == null and not out.has(c):
				out.append(c)
	out.sort_custom(func(a, b): return a.card_name < b.card_name if a.card_name != b.card_name else (a.slotted_in_item == null and b.slotted_in_item != null))
	return out

func _in_deck(card) -> bool:
	return deck_cards().has(card)

func refresh() -> void:
	if not visible:
		return
	var inv := _inv()
	var dm = _dm()
	_items = _slot_items()
	if dm:
		_info_label.text = "Deck: %d / %d     With slotted cards: %d / %d     Culling Stones: %d" % [
			dm.get_deck_size(), dm.get_max_deck_size(), dm.get_total_deck_size(), dm.get_max_total_deck_size(),
			inv.get_culling_stone_count() if inv else 0]
	_build_header()
	for c in rows_box.get_children():
		rows_box.remove_child(c)
		c.queue_free()
	rows_box.add_child(_section_label("Deck"))
	for card in deck_cards():
		rows_box.add_child(_make_row(card, false))
	rows_box.add_child(_section_label("Card inventory"))
	var stored := 0
	if inv:
		for i in range(inv.get_stored_card_count()):
			var card = inv.get_stored_card(i)
			if card is Card:
				rows_box.add_child(_make_row(card, true))
				stored += 1
	if stored == 0:
		var none := Label.new()
		none.text = "   (no cards in your card inventory)"
		none.add_theme_font_size_override("font_size", 13)
		none.add_theme_color_override("font_color", EmeraldTheme.TEXT_DIM)
		rows_box.add_child(none)
	custom_minimum_size = Vector2(maxf(560.0, NAME_W + COL_W * _items.size() + ACT_W + 40.0), 600)
	reset_size()

func _build_header() -> void:
	for c in _header.get_children():
		_header.remove_child(c)
		c.queue_free()
	var lbl := Label.new()
	lbl.text = "Card"
	lbl.custom_minimum_size = Vector2(NAME_W, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	lbl.add_theme_color_override("font_color", EmeraldTheme.GOLD)
	_header.add_child(lbl)
	for item in _items:
		var head := ItemHead.new()
		head.setup(self, item)
		_header.add_child(head)
	if _items.is_empty():
		var none := Label.new()
		none.text = "(no worn item has card slots)"
		none.add_theme_color_override("font_color", EmeraldTheme.TEXT_DIM)
		none.add_theme_font_size_override("font_size", 12)
		_header.add_child(none)

func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", EmeraldTheme.TITLE)
	return l

func _make_row(card: Card, from_inventory: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Row"
	row.custom_minimum_size = Vector2(0, ROW_H)
	row.add_theme_constant_override("separation", 0)
	row.set_meta("card", card)
	var handle := CardHandle.new()
	handle.setup(self, card, from_inventory)
	row.add_child(handle)
	for item in _items:
		var cell := SlotCell.new()
		cell.setup(self, card, item)
		row.add_child(cell)
	var act := Button.new()
	act.name = "Action"
	act.custom_minimum_size = Vector2(ACT_W, 0)
	act.add_theme_font_size_override("font_size", 12)
	act.focus_mode = Control.FOCUS_NONE
	if from_inventory:
		act.text = "Add to deck"
		act.tooltip_text = "Shuffle this card into your draw pile."
		act.pressed.connect(_on_add_pressed.bind(card))
	elif card.slotted_in_item != null:
		act.text = "Cull"
		act.disabled = true
		act.tooltip_text = "Take it out of %s first." % card.slotted_in_item.item_name
	elif _pending_cull == card:
		act.text = "Confirm cull"
		act.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
		act.pressed.connect(_on_cull_pressed.bind(card))
	else:
		act.text = "Cull"
		act.tooltip_text = "Remove this card from your deck for good (1 Culling Stone)."
		act.pressed.connect(_on_cull_pressed.bind(card))
	row.add_child(act)
	return row

# ---------------------------------------------------------------------------
# Slotting
# ---------------------------------------------------------------------------

## Whether a drop of `card` on `item`'s column is taken.
func can_place(card: Card, item: ItemData) -> bool:
	return card != null and item != null and card.slotted_in_item != item and item.card_fits(card)

func _log(msg: String, color: Color = Color(0.75, 0.6, 1.0)) -> void:
	if main and main.has_method("add_battle_log"):
		main.add_battle_log(msg, color)

func _changed() -> void:
	if main:
		main.update_deck_info()
	if deck_panels and deck_panels._showing:
		deck_panels._populate()
	refresh()

## A card dropped on an item's column (or a lit square clicked).
func place(card: Card, item: ItemData) -> void:
	if not can_place(card, item):
		return
	var inv := _inv()
	if inv == null:
		return
	var free_idx := _free_fitting_index(card, item)
	if free_idx < 0:
		_ask_replace(card, item)
		return
	var from: ItemData = card.slotted_in_item
	var from_idx := -1
	if from:
		from_idx = from._slot_index_of(card)
		from.unslot_card(from.slotted_cards.find(card))
	if inv.enchant_card(card, item, free_idx):
		_log("Slotted %s into %s." % [card.card_name, item.item_name])
	else:
		if from and not from.slot_card_at(card, from_idx):
			from.slot_card(card)
		var why: String = inv.last_refusal if inv.last_refusal != "" else "it does not fit there"
		_log("Could not slot %s: %s." % [card.card_name, why.trim_suffix(".")], Color(1.0, 0.5, 0.3))
	inv.equipment_changed.emit()
	_changed()

## The first free square of `item` the card may take (-1: none).
func _free_fitting_index(card: Card, item: ItemData) -> int:
	var taken := {}
	for c in item.slotted_cards:
		taken[item._slot_index_of(c)] = true
	for i in range(item.total_card_slots()):
		if not taken.has(i) and item.card_fits_at(card, i):
			return i
	return -1

## Clicking a green check: the card comes out of its item.
func unslot(card: Card) -> void:
	var item: ItemData = card.slotted_in_item
	var inv := _inv()
	if item == null or inv == null:
		return
	if inv.extract_card(item, item.slotted_cards.find(card)):
		_log("Took %s out of %s." % [card.card_name, item.item_name])
	_changed()

## Base-deck room the swap needs: the replaced card comes back into the deck
## (an Engrave card goes to the card inventory instead), and a new card that
## was in the base deck leaves it for the slot.
func needs_room(card: Card, replaced: Card) -> bool:
	var dm = _dm()
	if dm == null:
		return false
	var joins := 0 if replaced.requires_engraving else 1
	var leaves := 1 if (card.slotted_in_item == null and _in_deck(card)) else 0
	if dm.get_deck_size() + joins - leaves > dm.get_max_deck_size():
		return true
	# A card from the card inventory adds one to the deck counting slots.
	return not _in_deck(card) and dm.is_total_deck_full()

## Why the swap can't happen at all ("" when it can): a card from the card
## inventory still has to pass the copy limit.
func _swap_blocker(card: Card) -> String:
	var dm = _dm()
	if dm and not _in_deck(card) and not dm.can_add_copy(card.card_id):
		return "Deck limit: only %d cop%s of %s (%s) allowed." % [Card.max_deck_copies(card.card_id),
			"y" if Card.max_deck_copies(card.card_id) == 1 else "ies", card.card_name, card.get_rarity_name()]
	return ""

func _ask_replace(card: Card, item: ItemData) -> void:
	var inv := _inv()
	var stones: int = inv.get_culling_stone_count() if inv else 0
	var body := _open_popup("%s is full" % item.item_name)
	var blocker := _swap_blocker(card)
	var msg := Label.new()
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.custom_minimum_size = Vector2(380, 0)
	msg.add_theme_font_size_override("font_size", 14)
	msg.text = "Every slot in %s is taken. Slotting %s here removes one of its cards to make space.\nChoose the card to replace — it simply goes back to your deck." % [item.item_name, card.card_name]
	body.add_child(msg)
	if blocker != "":
		body.add_child(_warn(blocker))
	var any := false
	for r in item.slotted_cards:
		var idx: int = item._slot_index_of(r)
		if not item.card_fits_at(card, idx):
			continue
		any = true
		var b := Button.new()
		b.name = "Replace"
		b.text = "Replace %s" % r.card_name
		if r.requires_engraving:
			b.text += "  (Engrave: goes to your card inventory)"
		var room := needs_room(card, r)
		if blocker != "":
			b.disabled = true
		elif room and stones <= 0:
			b.disabled = true
			b.tooltip_text = "Your deck is full and you have no Culling Stone."
		b.pressed.connect(_on_replace_chosen.bind(card, item, r))
		body.add_child(b)
	if not any:
		body.add_child(_warn("None of its slots can take %s." % card.card_name))
	elif blocker == "" and stones <= 0 and _all_need_room(card, item):
		body.add_child(_warn("Your deck is full (%d / %d) and you have no Culling Stone: the replaced card would have no room in your deck, so this swap is blocked." % [
			_dm().get_deck_size(), _dm().get_max_deck_size()]))
	elif blocker == "" and _all_need_room(card, item):
		body.add_child(_note("Your deck is full: you'll pick a card to cull to make room (1 of %d Culling Stones)." % stones))
	_popup_cancel(body)

func _all_need_room(card: Card, item: ItemData) -> bool:
	for r in item.slotted_cards:
		if item.card_fits_at(card, item._slot_index_of(r)) and not needs_room(card, r):
			return false
	return true

func _on_replace_chosen(card: Card, item: ItemData, replaced: Card) -> void:
	if not needs_room(card, replaced):
		_close_popup()
		replace(card, item, replaced, null)
		return
	var inv := _inv()
	if inv == null or inv.get_culling_stone_count() <= 0:
		_close_popup()
		_log("Your deck is full and you have no Culling Stone: can't swap %s in." % card.card_name, Color(1.0, 0.5, 0.3))
		return
	# Make room: cull a deck card with a stone, then swap.
	var body := _open_popup("Your deck is full")
	var msg := Label.new()
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.custom_minimum_size = Vector2(380, 0)
	msg.add_theme_font_size_override("font_size", 14)
	msg.text = "%s needs room in your deck. Cull a card to make space (uses 1 of %d Culling Stones):" % [
		replaced.card_name, inv.get_culling_stone_count()]
	body.add_child(msg)
	for c in deck_cards():
		if c == card or c.slotted_in_item != null:
			continue
		var b := Button.new()
		b.name = "CullFor"
		b.text = "Cull %s" % c.card_name
		b.pressed.connect(func():
			_close_popup()
			replace(card, item, replaced, c))
		body.add_child(b)
	_popup_cancel(body)

## Swap `card` into `replaced`'s square of `item`, the replaced card back to
## the deck; `cull` (if any) is culled first with a stone to make room.
func replace(card: Card, item: ItemData, replaced: Card, cull: Card) -> bool:
	var inv := _inv()
	if inv == null or replaced.slotted_in_item != item:
		return false
	if cull != null and not cull_card(cull):
		return false
	var from: ItemData = card.slotted_in_item
	var from_idx := -1
	if from:
		from_idx = from._slot_index_of(card)
		from.unslot_card(from.slotted_cards.find(card))
	var r_idx: int = item._slot_index_of(replaced)
	inv.extract_card(item, item.slotted_cards.find(replaced))
	var ok := inv.enchant_card(card, item, r_idx)
	if ok:
		_log("Slotted %s into %s; %s went back to your %s." % [card.card_name, item.item_name, replaced.card_name,
			"card inventory" if inv.stored_cards.has(replaced) else "deck"])
	else:
		# Undo: the replaced card back in its square, the new one where it was.
		if inv.stored_cards.has(replaced):
			inv.enchant_card(replaced, item, r_idx)
		elif not item.slot_card_at(replaced, r_idx):
			item.slot_card(replaced)
		if from and not from.slot_card_at(card, from_idx):
			from.slot_card(card)
		var why: String = inv.last_refusal if inv.last_refusal != "" else "it does not fit there"
		_log("Could not slot %s: %s." % [card.card_name, why.trim_suffix(".")], Color(1.0, 0.5, 0.3))
	inv.equipment_changed.emit()
	_changed()
	return ok

# ---------------------------------------------------------------------------
# Cull / add
# ---------------------------------------------------------------------------

func _on_cull_pressed(card: Card) -> void:
	if _pending_cull != card:
		_pending_cull = card
		refresh()
		return
	_pending_cull = null
	cull_card(card)
	_changed()

## Cull one deck card with a Culling Stone. False when there is no stone.
func cull_card(card: Card) -> bool:
	var inv := _inv()
	if inv == null or inv.get_culling_stone_count() <= 0:
		_log("No Culling Stones left.", Color(1.0, 0.5, 0.4))
		return false
	if card.slotted_in_item != null or not inv.use_culling_stone():
		return false
	main.deck_manager.remove_card_from_all_piles(card)
	main.deck_manager.maintained_cards.erase(card)
	# Keep the character's card lists in sync, matching the town cull flow.
	if main.starting_character:
		var pidx: int = main.starting_character.purchased_card_ids.find(card.card_id)
		if pidx >= 0:
			main.starting_character.purchased_card_ids.remove_at(pidx)
		else:
			main.starting_character.removed_card_ids.append(card.card_id)
	_log("Culled %s from the deck." % card.card_name, Color(1.0, 0.6, 0.3))
	return true

func _on_add_pressed(card: Card) -> void:
	var inv := _inv()
	if inv == null:
		return
	var idx: int = inv.stored_cards.find(card)
	if idx < 0:
		return
	if inv.add_card_to_deck(idx, main.deck_manager):
		_log("Added %s to your deck (shuffled into the draw pile)." % card.card_name, Color(0.4, 1.0, 0.5))
	elif card.requires_engraving:
		_log("%s is an Engrave card: it can only join the deck inside an item." % card.card_name, Color(1.0, 0.5, 0.3))
	elif main.deck_manager.is_deck_full():
		_log("Your deck is full (%d / %d)." % [main.deck_manager.get_deck_size(), main.deck_manager.get_max_deck_size()], Color(1.0, 0.5, 0.3))
	elif not main.deck_manager.can_add_copy(card.card_id):
		_log("Deck limit: only %d cop%s of %s (%s) allowed." % [Card.max_deck_copies(card.card_id),
			"y" if Card.max_deck_copies(card.card_id) == 1 else "ies", card.card_name, card.get_rarity_name()], Color(1.0, 0.5, 0.3))
	_changed()

# ---------------------------------------------------------------------------
# The question popup
# ---------------------------------------------------------------------------

func _open_popup(title_text: String) -> VBoxContainer:
	_close_popup()
	popup = PanelContainer.new()
	popup.name = "ManageDeckQuestion"
	popup.top_level = true
	popup.z_index = 300
	popup.add_theme_stylebox_override("panel", EmeraldTheme.panel_box(EmeraldTheme.PANEL_BG_SOLID, EmeraldTheme.GOLD, 2, 6, 14.0))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	popup.add_child(body)
	var t := Label.new()
	t.text = title_text
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 17)
	t.add_theme_color_override("font_color", EmeraldTheme.GOLD)
	body.add_child(t)
	add_child(popup)
	_center_popup.call_deferred()
	return body

func _center_popup() -> void:
	if popup == null or not is_instance_valid(popup):
		return
	popup.reset_size()
	popup.global_position = (global_position + (size - popup.size) * 0.5).floor()

func _popup_cancel(body: VBoxContainer) -> void:
	var c := Button.new()
	c.name = "Cancel"
	c.text = "Cancel"
	c.pressed.connect(_close_popup)
	body.add_child(c)

func _close_popup() -> void:
	if popup and is_instance_valid(popup):
		popup.queue_free()
	popup = null

func _warn(text: String) -> Label:
	var l := Label.new()
	l.name = "Blocked"
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(380, 0)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(1.0, 0.5, 0.4))
	return l

func _note(text: String) -> Label:
	var l := _warn(text)
	l.name = "Note"
	l.add_theme_color_override("font_color", IconTooltip.NOTE_COLOR)
	return l

# ---------------------------------------------------------------------------
# Hover preview and the spring-back of a refused drag
# ---------------------------------------------------------------------------

func show_preview(card: Card, at: Control) -> void:
	if deck_panels == null:
		return
	deck_panels._on_entry_hovered(card, at)
	var pv: Control = deck_panels._card_preview
	pv.z_index = 320
	var r := at.get_global_rect()
	var x := global_position.x - pv.size.x - 8.0
	if x < 4.0:
		x = global_position.x + size.x + 8.0
	pv.global_position = Vector2(x, clampf(r.position.y, 4.0, get_viewport_rect().size.y - pv.size.y - 4.0))

func hide_preview() -> void:
	if deck_panels:
		deck_panels._on_entry_unhovered()

## A drag the columns refused: a ghost of the card's name flies from the
## mouse back to its row.
func spring_back(handle: Control, text: String) -> void:
	var ghost := Label.new()
	ghost.text = text
	ghost.top_level = true
	ghost.z_index = 310
	ghost.add_theme_color_override("font_color", EmeraldTheme.GOLD)
	ghost.add_theme_color_override("font_outline_color", Color.BLACK)
	ghost.add_theme_constant_override("outline_size", 4)
	add_child(ghost)
	ghost.global_position = get_global_mouse_position() - Vector2(10, 10)
	var tw := ghost.create_tween()
	tw.tween_property(ghost, "global_position", handle.global_position + Vector2(6, 2), 0.28) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(ghost.queue_free)
	var flash := handle.create_tween()
	handle.modulate = Color(1.4, 1.2, 0.7)
	flash.tween_property(handle, "modulate", Color.WHITE, 0.4)


## A row's card name: hover for the card, drag it onto an item's column.
class CardHandle extends Label:
	var panel: ManageDeckPanel
	var card: Card
	var _dragging := false

	func setup(p: ManageDeckPanel, c: Card, from_inventory: bool) -> void:
		panel = p
		card = c
		name = "Handle"
		text = "  " + c.card_name
		custom_minimum_size = Vector2(ManageDeckPanel.NAME_W, ManageDeckPanel.ROW_H)
		vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		clip_text = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_DRAG
		add_theme_font_size_override("font_size", 14)
		add_theme_color_override("font_color", Color(0.75, 0.95, 0.75) if from_inventory else EmeraldTheme.TEXT)
		tooltip_text = ""
		mouse_entered.connect(func(): panel.show_preview(card, self))
		mouse_exited.connect(func(): panel.hide_preview())

	func _get_drag_data(_at: Vector2) -> Variant:
		_dragging = true
		panel.hide_preview()
		var pv := Label.new()
		pv.text = card.card_name
		pv.add_theme_color_override("font_color", EmeraldTheme.GOLD)
		pv.add_theme_color_override("font_outline_color", Color.BLACK)
		pv.add_theme_constant_override("outline_size", 4)
		set_drag_preview(pv)
		return {"md_card": card}

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _dragging:
			_dragging = false
			if not get_viewport().gui_is_drag_successful() and is_instance_valid(panel):
				panel.spring_back(self, card.card_name)


## Where a row crosses an item's column: lit if the card fits the item,
## shaded if not, a green check where the card sits. Takes the drop of any
## row's card for its item.
class SlotCell extends Control:
	var panel: ManageDeckPanel
	var card: Card
	var item: ItemData
	var state := "shaded"   # "lit", "shaded", "slotted"

	func setup(p: ManageDeckPanel, c: Card, it: ItemData) -> void:
		panel = p
		card = c
		item = it
		name = "Cell"
		custom_minimum_size = Vector2(ManageDeckPanel.COL_W, ManageDeckPanel.ROW_H)
		mouse_filter = Control.MOUSE_FILTER_STOP
		if c.slotted_in_item == it:
			state = "slotted"
			tooltip_text = "%s is slotted in %s. Click to take it out." % [c.card_name, it.item_name]
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		elif it.card_fits(c):
			state = "lit"
			tooltip_text = "%s can go in %s." % [c.card_name, it.item_name]
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		else:
			state = "shaded"
			tooltip_text = "%s can't go in %s." % [c.card_name, it.item_name]

	func _draw() -> void:
		var s := ManageDeckPanel.CELL
		var r := Rect2((size - Vector2(s, s)) * 0.5, Vector2(s, s))
		match state:
			"slotted":
				draw_rect(r, Color(0.05, 0.25, 0.08))
				draw_rect(r, ManageDeckPanel.CHECK, false, 1.5)
				var a := r.position + Vector2(s * 0.2, s * 0.52)
				var b := r.position + Vector2(s * 0.42, s * 0.75)
				var c := r.position + Vector2(s * 0.82, s * 0.25)
				draw_polyline(PackedVector2Array([a, b, c]), ManageDeckPanel.CHECK, 3.0, true)
			"lit":
				draw_rect(r, Color(ManageDeckPanel.LIT, 0.35))
				draw_rect(r, ManageDeckPanel.LIT, false, 1.5)
			_:
				draw_rect(r, ManageDeckPanel.SHADED)
				draw_rect(r, Color(0.3, 0.3, 0.3, 0.6), false, 1.0)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if state == "slotted":
				panel.unslot(card)
				accept_event()
			elif state == "lit":
				panel.place(card, item)
				accept_event()

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return data is Dictionary and data.has("md_card") and panel.can_place(data["md_card"], item)

	func _drop_data(_at: Vector2, data: Variant) -> void:
		panel.place(data["md_card"], item)


## An item's column head: its generic image, its slots used / total, its name
## on hover. Takes drops like the column's squares.
class ItemHead extends VBoxContainer:
	var panel: ManageDeckPanel
	var item: ItemData

	func setup(p: ManageDeckPanel, it: ItemData) -> void:
		panel = p
		item = it
		name = "ItemHead"
		custom_minimum_size = Vector2(ManageDeckPanel.COL_W, 0)
		add_theme_constant_override("separation", 0)
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "%s — %d / %d slots used" % [it.item_name, it.slotted_cards.size(), it.total_card_slots()]
		var pic := TextureRect.new()
		pic.name = "Icon"
		var subtype: int = it.weapon_subtype if it.item_type == ItemData.ItemType.WEAPON else -1
		var tex: Texture2D = ItemSilhouette.icon_for(it.item_type, subtype)
		pic.texture = tex if tex else CardUI.slot_badge_texture(it)
		pic.custom_minimum_size = Vector2(32, 32)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(pic)
		var n := Label.new()
		n.text = "%d/%d" % [it.slotted_cards.size(), it.total_card_slots()]
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.add_theme_font_size_override("font_size", 11)
		n.add_theme_color_override("font_color", EmeraldTheme.TEXT_DIM if it.get_free_card_slots() > 0 else Color(1.0, 0.6, 0.4))
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(n)

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return data is Dictionary and data.has("md_card") and panel.can_place(data["md_card"], item)

	func _drop_data(_at: Vector2, data: Variant) -> void:
		panel.place(data["md_card"], item)
