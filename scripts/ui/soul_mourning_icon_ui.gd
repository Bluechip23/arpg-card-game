class_name SoulMourningIconUI
extends "res://scripts/shared/status_badge_ui.gd"

## HUD badge for Soul Mourning, pinned in the debuff row. It shows while
## the hero carries one or more (xN past one). Hovering says what they hold
## back and where each one waits to be reclaimed. Soul Mourning is not a
## Debuff: no cleanse or timer touches it, only going back for it.

const COLOR := Color(0.45, 0.7, 1.0)

var stats: PlayerStats = null

func set_stats(s: PlayerStats) -> void:
	if stats and stats.soul_mournings_changed.is_connected(refresh):
		stats.soul_mournings_changed.disconnect(refresh)
	stats = s
	if stats:
		stats.soul_mournings_changed.connect(refresh)
	refresh()

func refresh() -> void:
	var n := stats.get_soul_mourning_count() if stats else 0
	visible = n > 0
	if n > 0:
		_paint(COLOR, StatusIcons.get_icon("Soul Mourning"), ("x%d" % n) if n > 1 else "")

func _on_hover_in() -> void:
	if stats == null or stats.get_soul_mourning_count() == 0:
		return
	var n := stats.get_soul_mourning_count()
	var desc := "Your soul mourns where you fell. Go back to that spot and press Shift while standing on it to reclaim everything."
	var lines: Array[String] = []
	lines.append("Held back: %d XP, -%d hand size, %d mana" % [
		stats.get_soul_mourning_xp(), stats.get_soul_mourning_hand_penalty(), stats.get_soul_mourning_mana_lock()])
	for sm in stats.soul_mournings:
		var where := str(sm.get("location", ""))
		if where == "":
			where = "World %d" % int(sm.get("world", 0))
		lines.append("• %s (%d XP)" % [where, int(sm.get("xp", 0))])
	StatusHoverPopup.show_for(self, "Soul Mourning" + (" x%d" % n if n > 1 else ""), COLOR, desc,
		func() -> String: return "Remaining: until reclaimed",
		"\n".join(lines), StatusIcons.get_icon("Soul Mourning"))
