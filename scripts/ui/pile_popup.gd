class_name PilePopup
extends Node

## The shared Draw / Discard / Jail pile contents popup: a list of the pile's
## cards aggregated by name, with a hover preview. Lifted out of main.gd; it
## is a child of Main and reads the live deck through `main.deck_manager`
## (co-op swaps that reference per owner).

var main: Main = null
var panel: PanelContainer = null
var _container: VBoxContainer = null
var _title_label: Label = null
var _card_preview: PanelContainer = null
var _showing: bool = false
var _current_pile: String = ""  # "draw", "discard", or "jail"

const CARD_UI_SCENE := preload("res://scenes/cards/card_ui.tscn")
const FACE_SCALE := 1.5   # as the inventory's card window shows it


func is_showing() -> bool:
	return panel != null and panel.visible

func setup_panel() -> void:
	## Creates the shared popup panel used by the Draw, Discard, and Jail buttons.
	var ui := main.get_node("UI") as CanvasLayer
	panel = PanelContainer.new()
	panel.name = "PilePopupPanel"
	main.window_layer().add_child(panel)
	panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	panel.offset_left = -290.0
	panel.offset_top = -220.0
	panel.offset_right = -10.0
	panel.offset_bottom = 220.0
	panel.custom_minimum_size = Vector2(280, 320)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.1, 0.1, 0.15, 0.95)
	panel_style.border_width_left = 2
	panel_style.border_width_right = 2
	panel_style.border_width_top = 2
	panel_style.border_width_bottom = 2
	panel_style.border_color = Color(0.4, 0.55, 0.8)
	panel_style.corner_radius_top_left = 6
	panel_style.corner_radius_top_right = 6
	panel_style.corner_radius_bottom_left = 6
	panel_style.corner_radius_bottom_right = 6
	panel_style.content_margin_left = 10.0
	panel_style.content_margin_right = 10.0
	panel_style.content_margin_top = 10.0
	panel_style.content_margin_bottom = 10.0
	panel.add_theme_stylebox_override("panel", panel_style)
	EmeraldTheme.apply_in_game(panel)

	var margin := MarginContainer.new()
	margin.layout_mode = 1
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	margin.add_child(vbox)

	_title_label = Label.new()
	_title_label.text = ""
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 18)
	_title_label.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
	vbox.add_child(_title_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 270)
	vbox.add_child(scroll)

	_container = VBoxContainer.new()
	_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_container)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(close)
	vbox.add_child(close_btn)

	panel.visible = false

	# Hover preview panel for pile entries
	_card_preview = PanelContainer.new()
	_card_preview.name = "PilePopupCardPreview"
	main.window_layer().add_child(_card_preview)
	# No frame of its own: the card window and keyword boxes carry theirs.
	_card_preview.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	EmeraldTheme.apply_in_game(_card_preview)
	_card_preview.visible = false
	_card_preview.z_index = 200
	_card_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE

func toggle(pile: String) -> void:
	## Opens the popup for the given pile, or closes it if already showing the same pile.
	if _showing and _current_pile == pile:
		close()
		return
	_current_pile = pile
	_showing = true
	panel.visible = true
	_populate()

func close() -> void:
	_showing = false
	_current_pile = ""
	if panel:
		panel.visible = false
	if _card_preview:
		_card_preview.visible = false

func _populate() -> void:
	if not _container or not _title_label:
		return

	for child in _container.get_children():
		child.queue_free()

	var cards: Array = []
	var title_text = ""
	var title_color = Color(0.55, 0.85, 1.0)
	match _current_pile:
		"draw":
			cards = main.deck_manager.draw_pile.duplicate()
			title_text = "Draw Pile (%d)" % cards.size()
			title_color = Color(0.55, 0.85, 1.0)
		"discard":
			cards = main.deck_manager.discard_pile.duplicate()
			title_text = "Discard Pile (%d)" % cards.size()
			title_color = Color(1.0, 0.7, 0.4)
		"jail":
			cards = main.deck_manager.jail_pile.duplicate()
			title_text = "Jail Pile (%d)" % cards.size()
			title_color = Color(0.85, 0.45, 0.85)

	_title_label.text = title_text
	_title_label.add_theme_color_override("font_color", title_color)

	if cards.size() == 0:
		var empty_lbl := Label.new()
		empty_lbl.text = "Empty."
		empty_lbl.add_theme_font_size_override("font_size", 14)
		empty_lbl.add_theme_color_override("font_color", EmeraldTheme.TEXT_DIM)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_container.add_child(empty_lbl)
		return

	# Aggregate by card name to avoid huge lists
	var card_counts: Dictionary = {}
	var card_refs: Dictionary = {}
	for card in cards:
		if card.card_name in card_counts:
			card_counts[card.card_name] += 1
		else:
			card_counts[card.card_name] = 1
			card_refs[card.card_name] = card

	var names := card_counts.keys()
	names.sort()

	for card_name in names:
		var count = card_counts[card_name]
		var card_ref = card_refs[card_name]
		var entry := Button.new()
		entry.text = "%s (%d)" % [card_name, count]
		entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
		entry.flat = true
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_theme_color_override("font_color", EmeraldTheme.TEXT)
		entry.add_theme_color_override("font_hover_color", title_color)
		entry.add_theme_font_size_override("font_size", 14)
		entry.mouse_entered.connect(_on_entry_hovered.bind(card_ref, entry))
		entry.mouse_exited.connect(_on_entry_unhovered)
		_container.add_child(entry)

## The hovered card as the inventory shows it (designer, 2026-12-09): the
## full card face with its rarity, and beside it the keyword boxes and the
## kinds of item it slots into (KeywordWindow).
func _on_entry_hovered(card: Card, entry: Button) -> void:
	for child in _card_preview.get_children():
		_card_preview.remove_child(child)
		child.queue_free()

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_preview.add_child(row)

	# Keywords on the left: the pile list sits on the right of the preview.
	var kw_win := KeywordWindow.for_card(card)
	if kw_win:
		kw_win.z_index = 0
		row.add_child(kw_win)

	var card_box := PanelContainer.new()
	card_box.name = "CardWindow"
	card_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.1, 0.1, 0.14, 0.95)
	st.set_corner_radius_all(6)
	st.set_border_width_all(2)
	st.border_color = Color(1.0, 0.84, 0.0)
	st.content_margin_left = 16
	st.content_margin_right = 16
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	card_box.add_theme_stylebox_override("panel", st)
	row.add_child(card_box)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card_box.add_child(vbox)

	var face_holder := Control.new()
	face_holder.name = "CardFace"
	# (+14: some frames' foot ornaments hang below the card's own box.)
	face_holder.custom_minimum_size = Vector2(CardUI.CARD_W, CardUI.CARD_H) * FACE_SCALE + Vector2(0, 14)
	face_holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(face_holder)
	var face: CardUI = CARD_UI_SCENE.instantiate()
	face.scale = Vector2.ONE * FACE_SCALE
	face_holder.add_child(face)
	face.setup(card, 0)
	face.pivot_offset = Vector2.ZERO
	face.position = Vector2.ZERO
	var kb = face.get_node_or_null("Panel/KeybindBadge")
	if kb:
		kb.visible = false

	var rarity_label := Label.new()
	rarity_label.text = "Rarity: %s" % card.get_rarity_name()
	rarity_label.add_theme_font_size_override("font_size", 11)
	rarity_label.add_theme_color_override("font_color", card.get_rarity_color())
	rarity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(rarity_label)

	# A preview only: nothing in it takes the mouse.
	for n in _card_preview.find_children("*", "Control", true, false):
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Left of the pile list, level with the hovered entry, kept on screen.
	_card_preview.reset_size()
	var psize: Vector2 = _card_preview.get_combined_minimum_size()
	var screen: Vector2 = panel.get_viewport_rect().size
	var entry_rect := entry.get_global_rect()
	var preview_x: float = maxf(4.0, panel.global_position.x - psize.x - 10.0)
	var preview_y: float = clampf(entry_rect.position.y - psize.y * 0.3, 4.0, maxf(4.0, screen.y - psize.y - 4.0))
	_card_preview.global_position = Vector2(preview_x, preview_y)
	_card_preview.visible = true

func _on_entry_unhovered() -> void:
	if _card_preview:
		_card_preview.visible = false

func refresh_if_open() -> void:
	## Refreshes the pile popup if it's currently visible (to keep counts in sync).
	if _showing:
		_populate()
