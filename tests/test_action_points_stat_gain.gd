extends SceneTree

## Spending stat points on AGI / WIS updates the Flash / Brain pools at once
## (designer, 2026-12-09): the pool gains what its maximum gained, and the
## HUD hears about it through flash_points_changed / brain_points_changed.
## Run: godot --headless --path . --script tests/test_action_points_stat_gain.gd

var failures := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)

func _initialize() -> void:
	print("=== Flash / Brain points follow AGI / WIS ===")
	var stats = load("res://scripts/character/player_stats.gd").new()
	stats.initialize(CharacterData.create_ryan())
	var flash0: int = stats.get_max_flash_points()
	var brain0: int = stats.get_max_brain_points()
	_check(stats.current_flash_points == flash0 and stats.current_brain_points == brain0, "pools start full")

	var heard := {"flash": [], "brain": []}
	stats.flash_points_changed.connect(func(c, m): heard["flash"].append([c, m]))
	stats.brain_points_changed.connect(func(c, m): heard["brain"].append([c, m]))

	# Level-up points spent from the Stats tab.
	stats.unspent_stat_points = 5
	stats.spend_flash_points(1)
	heard["flash"].clear()
	_check(stats.apply_stat_allocation({"agility": 2, "wisdom": 3}), "the points are spent")
	_check(stats.get_max_flash_points() == flash0 + 2, "AGI +2: Flash max +2")
	_check(stats.current_flash_points == flash0 + 1, "...and the pool gains the 2 at once (%d)" % stats.current_flash_points)
	_check(stats.get_max_brain_points() == brain0 + 3 and stats.current_brain_points == brain0 + 3, "WIS +3: Brain max and pool +3")
	_check(not heard["flash"].is_empty() and heard["flash"][-1] == [stats.current_flash_points, stats.get_max_flash_points()],
		"the HUD hears the new Flash numbers (%s)" % [heard["flash"]])
	_check(not heard["brain"].is_empty() and heard["brain"][-1] == [stats.current_brain_points, stats.get_max_brain_points()],
		"the HUD hears the new Brain numbers (%s)" % [heard["brain"]])

	# A sphere grid node.
	var f1: int = stats.current_flash_points
	stats.apply_sphere_grid_stat("agility", 3)
	_check(stats.current_flash_points == f1 + 3, "a sphere grid AGI node adds to the pool at once")
	var b1: int = stats.current_brain_points
	stats.apply_sphere_grid_stat("wisdom", 1)
	_check(stats.current_brain_points == b1 + 1, "a sphere grid WIS node adds to the pool at once")

	# Other stats leave the pools be.
	var f2: int = stats.current_flash_points
	stats.unspent_stat_points = 1
	stats.apply_stat_allocation({"strength": 1})
	_check(stats.current_flash_points == f2, "STR leaves Flash alone")

	print("=== %d failure(s) ===" % failures)
	quit(1 if failures > 0 else 0)
