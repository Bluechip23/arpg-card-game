class_name IconTooltipButton
extends Button

## A button whose hover tooltip shows `tooltip_icon` large beside its
## tooltip_text (IconTooltip): the skill tree's passive nodes. A
## `tooltip_note` (a locked passive's unlock rule) rides under it in a box of
## its own, in dark gold, so it reads as the important line (designer,
## 2026-12-09). A `tooltip_key` (a hotkey's name, "Space") heads it as a
## keycap beside `tooltip_title`.

var tooltip_icon: Texture2D = null
var tooltip_accent: Color = EmeraldTheme.GOLD_DIM
var tooltip_note: String = ""
var tooltip_key: String = ""
var tooltip_title: String = ""

func _make_custom_tooltip(for_text: String) -> Object:
	if tooltip_icon == null and tooltip_note == "" and tooltip_key == "":
		return null
	var body: Control
	if tooltip_key != "":
		body = _key_body(for_text)
	elif tooltip_icon != null:
		body = IconTooltip.make(tooltip_icon, for_text, tooltip_accent)
	else:
		var lbl := Label.new()
		lbl.name = "Text"
		lbl.text = for_text
		lbl.theme_type_variation = &"TooltipLabel"
		body = lbl
	if tooltip_note == "":
		return body
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.add_child(body)
	col.add_child(IconTooltip.note_box(tooltip_note))
	return col

## The hotkey's keycap and the title on one line, the text under them.
func _key_body(for_text: String) -> Control:
	var col := VBoxContainer.new()
	col.name = "KeyBody"
	col.add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.name = "Head"
	head.add_theme_constant_override("separation", 8)
	head.add_child(IconTooltip.key_cap(tooltip_key, 96.0 if tooltip_key.length() > 1 else 0.0))
	if tooltip_title != "":
		var t := Label.new()
		t.name = "Title"
		t.text = tooltip_title
		t.theme_type_variation = &"TooltipLabel"
		t.add_theme_color_override("font_color", EmeraldTheme.GOLD_DIM)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(t)
	col.add_child(head)
	var lbl := Label.new()
	lbl.name = "Text"
	lbl.text = for_text
	lbl.theme_type_variation = &"TooltipLabel"
	col.add_child(lbl)
	return col
