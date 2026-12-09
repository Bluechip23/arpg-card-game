class_name IconTooltipButton
extends Button

## A button whose hover tooltip shows `tooltip_icon` large beside its
## tooltip_text (IconTooltip): the skill tree's passive nodes. A
## `tooltip_note` (a locked passive's unlock rule) rides under it in a box of
## its own, in dark gold, so it reads as the important line (designer,
## 2026-12-09).

var tooltip_icon: Texture2D = null
var tooltip_accent: Color = EmeraldTheme.GOLD_DIM
var tooltip_note: String = ""

func _make_custom_tooltip(for_text: String) -> Object:
	if tooltip_icon == null and tooltip_note == "":
		return null
	var body: Control
	if tooltip_icon != null:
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
