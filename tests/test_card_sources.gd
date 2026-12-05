extends SceneTree

## Every card that is made rather than found (never in drops or the shop)
## says where it comes from, and the Compendium's card popup shows it
## (designer, 2026-12-03). Run: godot --headless --path . --script tests/test_card_sources.gd

var failures := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _initialize() -> void:
	print("=== Card sources ===")
	var missing: Array = []
	for cid in Card.DROP_EXCLUDED_CARD_IDS:
		if CardSources.sources(cid).is_empty():
			missing.append(cid)
	for cid in Card.GENERATED_CARD_IDS:
		if CardSources.sources(cid).is_empty() and not cid in missing:
			missing.append(cid)
	_check(missing.is_empty(), "every card that never drops names its source (missing: %s)" % str(missing))
	for cid in CardSources.MADE_BY:
		_check(Card.create_by_id(cid) != null, "%s is a real card" % cid)
	_check(str(CardSources.sources("ember")[0]).contains("Rolling Flame"), "Ember: Rolling Flame")
	_check(str(CardSources.sources("paralysis")[0]).contains("Crypt Crawler"), "Webbed: the Crypt Crawler")
	_check(CardSources.sources("sprinkle_bomb").any(func(l): return str(l).contains("Bladed Doughnut (level 3)")), "Sprinkle Bomb: the Bladed Doughnut at level 3")
	_check(CardSources.sources("reapers_taking").any(func(l): return str(l).contains("Reaper Scythe")), "Reaper's Taking: the Reaper Scythe")
	_check(CardSources.sources("slash").is_empty(), "a starting card has no source line")
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
