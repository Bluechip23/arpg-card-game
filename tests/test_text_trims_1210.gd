extends SceneTree

## Text trims (designer, 2026-12-10):
##  - a card does not explain a keyword in brackets (the keyword tooltip does)
##  - skill-tree passives carry no bracketed asides after their point
##  - Band of Aid: "heal effects +1, otherwise heal self 1"
## Run: godot --headless --path . --script tests/test_text_trims_1210.gd

var failures := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		print("  FAIL: %s" % msg)

func _initialize() -> void:
	print("=== Text trims 12-10 ===")
	var want := {
		"arcane_tide": "Grant an ally Attune 3.",
		"clarity": "Focused for 2 cycles and Attune 2.",
	}
	for id in want:
		var c := Card.create_by_id(id)
		_check(c != null and c.description == want[id], "%s reads \"%s\"" % [id, c.description if c else "?"])
	for id in ["the_wolfs_howl", "endured_tolerance", "living_armor"]:
		var c := Card.create_by_id(id)
		_check(c != null and not c.description.contains("("), "%s explains no keyword in brackets" % id)

	var tree = load("res://scripts/progression/skill_tree_data.gd")
	var src: String = FileAccess.get_file_as_string("res://scripts/progression/skill_tree_data.gd")
	var bracketed := 0
	var re := RegEx.new()
	re.compile("(?m)^\\t+description = \"([^\"]*)\"")
	for m in re.search_all(src):
		if m.get_string(1).contains("("):
			bracketed += 1
			print("    bracketed: " + m.get_string(1).left(80))
	_check(tree != null and bracketed == 0, "no skill-tree passive has bracketed text (%d)" % bracketed)

	var boa := ItemData.create("band_of_aid")
	_check(boa.description.ends_with("On-self: heal effects +1, otherwise heal self 1."), "Band of Aid: " + boa.description)
	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
