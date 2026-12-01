class_name Player
extends CharacterBody3D

## Player character with tempo-based grid movement in 3D

const LevelUpFX = preload("res://scripts/effects/level_up_fx.gd")

signal move_completed
signal tile_reached  # Emitted each time the player reaches a single tile
## A drawn action began (the attack, block, spell cast...: SpriteFigure
## last_action_time): it runs `seconds`, and Main holds the tick clock that
## long so it plays out before the next tick (the hero pause, 2026-11-08).
signal action_started(hero: Player, seconds: float)

@export var move_speed: float = 5.0  # Units per second (1 unit = 1 grid cell)

@onready var mesh: MeshInstance3D = $MeshInstance3D
@onready var character_sprite: Sprite3D = $CharacterSprite
@onready var stats: PlayerStats = $PlayerStats
@onready var inventory: Inventory = $Inventory
@onready var debuff_manager: DebuffManager = $DebuffManager
@onready var buff_manager: BuffManager = $BuffManager

## The grid direction of the player's last step (zero until they first move).
## Their summons walk this way on their own (main._update_skeletons).
var heading := Vector2i.ZERO

# Battle visual: Mana Seed billboard sprites (play_action, set_walking, pop_*, …).
var _figure: SpriteFigure = null

var target_position: Vector3
var is_moving: bool = false
var spaces_to_move: int = 0
var spaces_moved: int = 0
var move_path: Array[Vector3] = []

var movement_paused: bool = false  # Pause movement while enemies act
var untargetable: bool = false  # Cryonics: enemies cannot target this character while iced
var grid_manager: GridManager
var enemy_spawner = null  # Set by main.gd so pathfinding can avoid enemy tiles
var blocked_tiles: Array[Vector2i] = []  # Set by main.gd for barricade obstacles
## The terrain's step rule (DungeonManager.can_step: up or down one elevation
## level a step, no walking a cliff face); set by main.gd in a dungeon, empty
## elsewhere (town, menus). Climbing gear waives it (PlayerStats.climbs_cliffs).
var step_check: Callable = Callable()
## The terrain's blink rule (DungeonManager.blink_clear: no teleporting onto
## or across high mountains); set by main.gd in a dungeon. A blink it
## refuses does not happen.
var blink_check: Callable = Callable()
var ground_y_provider: Callable = Callable()  # Set by main.gd: world_pos -> desired ground Y
var _last_position: Vector3 = Vector3.ZERO
var _stuck_frames: int = 0
const STUCK_THRESHOLD: int = 10  # Cancel movement after this many frames with no progress
const CLIMB_GLIDE_SPEED: float = 3.5  # Vertical units/sec when stepping up/down terrain

var _mana_seen: float = 0.0   # the mana pool as last reported (mana_changed)
var _mana_rose: bool = false  # the last report raised it: a gain worth showing

func _ready() -> void:
	target_position = position

	if not has_node("PlayerStats"):
		var stats_node = PlayerStats.new()
		stats_node.name = "PlayerStats"
		add_child(stats_node)
		stats = stats_node

	# Every hero shows its own overhead heart / shield: a heal or an armour
	# gain from any source (self, an ally, a ring, a passive…) lands on these
	# signals, so the hero answers them itself (designer, 2026-11-03).
	if stats:
		stats.healed.connect(func(amount: int):
			if amount > 0:
				show_heal_icon())
		stats.armor_gained.connect(func(amount: int):
			if amount > 0:
				show_armor_gained())
		# Mana regen or any other gain pops the mana drop — only when the
		# bar really rose (regen ticks at a full pool gain nothing).
		_mana_seen = stats.current_mana
		stats.mana_changed.connect(func(cur, _max):
			_mana_rose = float(cur) > _mana_seen + 0.01
			_mana_seen = float(cur))
		stats.mana_gained.connect(func(amount: int, _is_regen: bool):
			if amount > 0 and _mana_rose:
				_mana_rose = false
				show_mana_gained())

	if not has_node("Inventory"):
		var inv_node = Inventory.new()
		inv_node.name = "Inventory"
		add_child(inv_node)
		inventory = inv_node

	if not has_node("DebuffManager"):
		var debuff_node = DebuffManager.new()
		debuff_node.name = "DebuffManager"
		add_child(debuff_node)
		debuff_manager = debuff_node

	if not has_node("BuffManager"):
		var buff_node = BuffManager.new()
		buff_node.name = "BuffManager"
		add_child(buff_node)
		buff_manager = buff_node

func set_grid_manager(gm: GridManager) -> void:
	grid_manager = gm
	if grid_manager:
		position = grid_manager.snap_to_grid(position)
		target_position = position

func initialize_character(data: CharacterData) -> void:
	stats.initialize(data)
	# Slot identity keys off the preset identity, not the (renamable) display name.
	inventory.initialize(data.get_base_character())
	inventory.connect_player_stats(stats)
	debuff_manager.initialize(stats, self)
	buff_manager.initialize(stats, self)
	buff_manager.connect_debuff_manager(debuff_manager)  # For Cleanse
	_load_mesh_color(data)
	_setup_figure(data)

func _load_mesh_color(data: CharacterData) -> void:
	# Apply a unique color per character to the mesh material
	if not mesh:
		return
	var mat = mesh.get_surface_override_material(0)
	if mat is StandardMaterial3D:
		# Keep the default blue; characters will insert their own sprites later
		pass

func _setup_figure(data: CharacterData) -> void:
	# Build the character visual in place of the capsule + sprite.
	if _figure:
		return
	_figure = SpriteFigure.new()
	_figure.name = "SpriteFigure"
	add_child(_figure)
	_figure.setup(SpriteFigure.preset_for(data))

	# The figure replaces the prototype graphics
	if mesh:
		mesh.visible = false
	if character_sprite:
		character_sprite.visible = false
	var label := get_node_or_null("PlayerLabel")
	if label:
		label.visible = false

## `spell`: a Spell card's (the hero's drawn cast plays, with the card's own
## effect; SpriteFigure.DRAWN_SPELL).
func play_animation(action: String, direction: CharacterAnimator.Direction = CharacterAnimator.Direction.SOUTH, spell: bool = false) -> void:
	if _figure:
		_figure.play_action(action, direction, spell)
		# A drawn action (attack, block, spell cast...): Main holds the tick
		# clock while it plays, as it does for an enemy's swing.
		if _figure.last_action_time > 0.0:
			action_started.emit(self, _figure.last_action_time)

## The way the figure faces now (CharacterAnimator.Direction).
func get_facing() -> CharacterAnimator.Direction:
	if _figure:
		return _figure.facing
	return CharacterAnimator.Direction.SOUTH

## Seconds into `action` (facing `direction`) that its blow lands, as the
## hero's drawn animation shows it; 0 when nothing is drawn.
func hit_delay(action: String, direction: CharacterAnimator.Direction = CharacterAnimator.Direction.SOUTH) -> float:
	if _figure and _figure.has_method("hit_delay"):
		return _figure.hit_delay(action, direction)
	return 0.0

## Seconds the whole of `action` runs as drawn (frames, hold, play back);
## 0 when nothing is drawn.
func action_time(action: String, direction: CharacterAnimator.Direction = CharacterAnimator.Direction.SOUTH) -> float:
	if _figure and _figure.has_method("action_time"):
		return _figure.action_time(action, direction)
	return 0.0

func set_weapon_kind(kind: String, has_shield: bool, art: Texture2D = null) -> void:
	## What the figure is holding (weapon layer + attack animation); `art` is
	## the item's own picture when it has one (mythics).
	if _figure and _figure.has_method("set_weapon_kind"):
		_figure.set_weapon_kind(kind, has_shield, art)

func face_toward(world_pos: Vector3) -> void:
	## Aim the figure exactly at a world point (used so attacks line up with the
	## precise target rather than snapping to a cardinal direction).
	if _figure:
		_figure.face_toward(world_pos)

func set_translucent(on: bool) -> void:
	## Fade the 3D figure to translucent (Invisible buff) or back to solid.
	if _figure:
		_figure.set_translucent(on)

func set_hover_highlight(enabled: bool) -> void:
	## Glow the figure when hovered as a valid target (e.g. self-target cards),
	## mirroring the enemy hover highlight.
	if _figure and _figure.has_method("set_highlight"):
		_figure.set_highlight(enabled)

func show_armor_gained() -> void:
	## Pops the overhead armour icon — call whenever armour is gained from any source.
	if _figure:
		_figure.pop_armor_icon()

func show_mana_gained() -> void:
	## Pops the overhead mana drop — mana regen or any other mana gain.
	if _figure and _figure.has_method("pop_mana_icon"):
		_figure.pop_mana_icon()

func show_ring_trigger() -> void:
	## Pops the overhead ring icon — call whenever an equipped ring triggers.
	if _figure:
		_figure.pop_ring_icon()

func show_gauntlet_skill() -> void:
	## Pops the overhead gauntlet icon — call whenever a gauntlet skill is used.
	if _figure:
		_figure.pop_gauntlet_icon()

func show_heal_icon() -> void:
	## Pops the overhead heart icon — call whenever HP is healed from any source.
	if _figure:
		_figure.pop_heart()

func show_level_up() -> void:
	## The level-up pillar of golden light round the hero (the designer's
	## board, 2026-11-07; it replaced the old mist swirl) — call whenever the
	## character gains a level. The floating "LEVEL UP!" still pops over it.
	LevelUpFX.play(self)
	if _figure:
		_figure.pop_level_up()

func show_no_mana() -> void:
	## The "no mana" sign over the hero: a card refused for want of mana.
	if _figure and _figure.has_method("pop_no_mana"):
		_figure.pop_no_mana()

func show_worm_summon() -> void:
	## Spawns the Alaskan Bull Worm VFX — call when Worms Armageddon summons one.
	if _figure:
		_figure.pop_worm()

func pause_movement() -> void:
	movement_paused = true

func resume_movement() -> void:
	movement_paused = false

func _physics_process(delta: float) -> void:
	# Glide Y toward the terrain height (elevation steps, pillars) so climbs
	# look like climbing instead of teleporting upward
	if ground_y_provider.is_valid():
		var ground_y: float = ground_y_provider.call(position)
		if absf(position.y - ground_y) > 0.002:
			position.y = move_toward(position.y, ground_y, CLIMB_GLIDE_SPEED * delta)
		target_position.y = position.y

	if is_moving and not movement_paused:
		var diff = target_position - position
		var flat_diff = Vector3(diff.x, 0, diff.z)
		var distance = flat_diff.length()

		if distance < 0.1:
			# Snap XZ only — Y keeps gliding toward the terrain height
			position.x = target_position.x
			position.z = target_position.z
			spaces_moved += 1
			_stuck_frames = 0

			# Trigger bleed damage on movement
			var bled: int = debuff_manager.on_movement(1)
			if bled > 0:
				# Rage of the bear: enraged Large Bears feed on bleed damage.
				var bleed_main = get_parent()
				if bleed_main and bleed_main.has_method("on_player_bled"):
					bleed_main.on_player_bled(bled)

			# Trigger buff effects on movement (e.g. Approach armor)
			buff_manager.on_movement(1)

			# Emit per-tile signal so tempo updates in real time
			tile_reached.emit()

			# A unit that stepped onto the route's end since we set out cuts
			# the route short — never finish a move on top of someone.
			_trim_path_tail()
			if move_path.size() > 0:
				target_position = move_path.pop_front()
			else:
				is_moving = false
				velocity = Vector3.ZERO
				# Return to idle when movement completes
				if _figure:
					_figure.set_walking(false)
				move_completed.emit()
		else:
			var direction = flat_diff.normalized()
			velocity = direction * move_speed
			# The way they're walking, on the grid: their summons march this way.
			if absf(direction.x) > absf(direction.z):
				heading = Vector2i(1 if direction.x > 0.0 else -1, 0)
			elif absf(direction.z) > 0.0:
				heading = Vector2i(0, 1 if direction.z > 0.0 else -1)

			# Update facing + walk bob on the 3D figure
			if _figure:
				_figure.set_facing_from_velocity(velocity)
				_figure.set_walking(true)

			# Detect if stuck (collision blocking progress toward target)
			var moved_dist = (position - _last_position).length()
			if moved_dist < 0.01:
				_stuck_frames += 1
				if _stuck_frames >= STUCK_THRESHOLD:
					print("[PLAYER] Movement blocked - cancelling path")
					# Snap to nearest grid cell and stop
					if grid_manager:
						position = grid_manager.snap_to_grid(position)
						target_position = position
					is_moving = false
					velocity = Vector3.ZERO
					move_path.clear()
					_stuck_frames = 0
					if _figure:
						_figure.set_walking(false)
					move_completed.emit()
			else:
				_stuck_frames = 0
		_last_position = position
	else:
		velocity = Vector3.ZERO

	move_and_slide()

func calculate_path_to(target_pos: Vector3) -> Array[Vector3]:
	if not grid_manager:
		return [target_pos]

	var current_grid = grid_manager.world_to_grid(position)
	var target_grid = grid_manager.world_to_grid(target_pos)

	if current_grid == target_grid:
		return []

	# BFS pathfinding — walls/barricades are impassable, enemy tiles are passable.
	# Blocked tiles go into a Dictionary first: large worlds have thousands of
	# wall tiles and per-cell Array scans make clicks visibly laggy.
	var blocked_lookup: Dictionary = {}
	for tile in blocked_tiles:
		blocked_lookup[tile] = true

	var frontier: Array[Vector2i] = [current_grid]
	var frontier_head: int = 0
	var came_from: Dictionary = {}
	came_from[current_grid] = current_grid

	var directions = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var climbing_rule := step_check.is_valid() and not (stats != null and stats.climbs_cliffs)

	while frontier_head < frontier.size():
		var current = frontier[frontier_head]
		frontier_head += 1

		if current == target_grid:
			break

		for dir in directions:
			var next = current + dir
			if came_from.has(next):
				continue
			if blocked_lookup.has(next):
				continue
			if next.x < 0 or next.x >= grid_manager.grid_width or next.y < 0 or next.y >= grid_manager.grid_height:
				continue
			if climbing_rule and not step_check.call(current, next):
				continue  # a cliff face: up or down one level at a time
			came_from[next] = current
			frontier.append(next)

	if not came_from.has(target_grid):
		return []  # No path found

	# Reconstruct path from target back to start
	var path: Array[Vector3] = []
	var trace = target_grid
	while trace != current_grid:
		path.push_front(grid_manager.grid_to_world(trace))
		trace = came_from[trace]

	return path

## A fallen (0 HP) character stays where they fell until they rise — in
## normal play, test mode and co-op alike.
func is_fallen() -> bool:
	return stats != null and stats.current_health <= 0

func move_to_grid(target_pos: Vector3, spaces: int) -> bool:
	if is_moving:
		return false
	if is_fallen():
		print("[PLAYER] Fallen — cannot move")
		return false

	if not debuff_manager.can_move():
		print("[PLAYER] Cannot move - stunned or rooted!")
		return false

	# Webbed (Crypt Crawler web; id `paralysis`): cannot move while the card sits in hand —
	# every other action is fine; playing it tears the webbing free.
	if _is_webbed():
		print("[PLAYER] Webbed! Cannot move until the Webbed card is played.")
		return false

	# Slowed no longer trims spaces — it taxes tempo per tile instead (see
	# TempoManager.add_movement_tempo), burning a stack per tile.

	# Haste: charge-based — the bonus tiles are tempo-free, and every move
	# burns one charge, Flash moves included (Haste and Flash do not stack for
	# free: moving on Flash still uses Haste up).
	var haste_bonus = buff_manager.get_haste_bonus()
	if haste_bonus > 0:
		spaces += haste_bonus
		print("[PLAYER] Haste grants +%d movement" % haste_bonus)

	if not grid_manager:
		target_position = target_pos
		is_moving = true
		spaces_to_move = 1
		spaces_moved = 0
		_consume_haste_for_move(haste_bonus)
		return true

	var snapped_target = grid_manager.snap_to_grid(target_pos)
	move_path = calculate_path_to(snapped_target)

	if move_path.size() > spaces:
		move_path.resize(spaces)

	# Enemy tiles may be crossed but never ended on: a route that runs out of
	# movement on top of a unit (or was aimed at one) stops one tile short.
	_trim_path_tail()

	if move_path.size() > 0:
		spaces_to_move = move_path.size()
		spaces_moved = 0
		_stuck_frames = 0
		_last_position = position
		target_position = move_path.pop_front()
		is_moving = true
		_consume_haste_for_move(haste_bonus)
		return true

	return false

func _is_webbed() -> bool:
	## Webbed card in hand: movement is refused until it is played.
	if deck_manager_ref:
		for held in deck_manager_ref.hand:
			if held.card_id == "paralysis":
				return true
	return false

func preview_path_cells(target_pos: Vector3, spaces: int) -> Array[Vector2i]:
	## The tiles a move_to_grid(target_pos, spaces) order would walk, in
	## walking order (start tile excluded), without starting it: the same BFS
	## route, cut to the movement budget (haste included) and trimmed off any
	## taken tile at its end. Empty when the order would do nothing — the
	## tile is unreachable, the character is rooted/stunned/webbed, or the
	## cursor sits on the tile they already stand on.
	if not grid_manager:
		return []
	if not debuff_manager.can_move() or _is_webbed() or is_fallen():
		return []
	var path := calculate_path_to(grid_manager.snap_to_grid(target_pos))
	var budget: int = spaces + buff_manager.get_haste_bonus()
	if path.size() > budget:
		path.resize(maxi(budget, 0))
	_trim_taken_tail(path)
	var cells: Array[Vector2i] = []
	for waypoint in path:
		cells.append(grid_manager.world_to_grid(waypoint))
	return cells

## Haste bookkeeping when a move actually starts: the bonus tiles ride free
## (via the free-move-tiles pool the tempo charger already honors, which a
## Flash move spends before any flash points) and one charge burns. Flash
## moves are not exempt — the player has to choose when to spend Haste.
func _consume_haste_for_move(haste_bonus: int) -> void:
	if haste_bonus <= 0:
		return
	var pstats = get_stats()
	if pstats:
		pstats.free_move_tiles += haste_bonus
	buff_manager.consume_haste()

func intended_cell() -> Vector2i:
	## The tile this character will end on: the final queued waypoint while
	## moving, otherwise the current tile. Enemies reserve it so nobody plans
	## a route onto a player who is still walking there.
	if not grid_manager:
		return Vector2i.ZERO
	if is_moving:
		if move_path.size() > 0:
			return grid_manager.world_to_grid(move_path[move_path.size() - 1])
		return grid_manager.world_to_grid(target_position)
	return grid_manager.world_to_grid(position)

func _taken_cells() -> Array:
	## Tiles no move may end on: every living enemy (current tile and where its
	## move ends), the co-op partner, and player summons.
	var cells: Array = []
	if not grid_manager or enemy_spawner == null or not is_instance_valid(enemy_spawner):
		return cells
	for e in enemy_spawner.get_living_enemies():
		cells.append(grid_manager.world_to_grid(e.position))
		if e.has_method("intended_cell"):
			cells.append(e.intended_cell())
	for p in enemy_spawner.players:
		if p == self or not is_instance_valid(p):
			continue
		cells.append(grid_manager.world_to_grid(p.position))
		if p.has_method("intended_cell"):
			cells.append(p.intended_cell())
	if enemy_spawner.has_method("_living_summons"):
		for s in enemy_spawner._living_summons():
			cells.append(grid_manager.world_to_grid(s.position))
	return cells

func _trim_path_tail() -> void:
	## Pop trailing waypoints of the live route that sit on a taken tile.
	_trim_taken_tail(move_path)

func _trim_taken_tail(path: Array[Vector3]) -> void:
	## Pop trailing waypoints of `path` that sit on a taken tile (see
	## _taken_cells). Mutates the array in place.
	if path.is_empty() or not grid_manager:
		return
	var taken: Array = _taken_cells()
	if taken.is_empty():
		return
	while not path.is_empty():
		var last_cell := grid_manager.world_to_grid(path[path.size() - 1])
		if last_cell in taken:
			path.pop_back()
		else:
			break

func cancel_movement() -> void:
	## Stop a move that is already underway: the step in progress finishes (so
	## the character stays grid-aligned) but the rest of the path is dropped.
	## Position is NOT reverted, and no further per-tile tempo accrues.
	if not is_moving:
		return
	move_path.clear()
	spaces_to_move = spaces_moved + 1
	print("[PLAYER] Movement cancelled after %d step(s)" % spaces_moved)

func blink_to(target_pos: Vector3) -> void:
	if grid_manager:
		target_pos = grid_manager.snap_to_grid(target_pos)
		if blink_check.is_valid() and not blink_check.call(grid_manager.world_to_grid(position), grid_manager.world_to_grid(target_pos)):
			print("[PLAYER] Blink refused: high mountains in the way")
			return
	position = target_pos
	# Teleports land directly at terrain height (no glide)
	if ground_y_provider.is_valid():
		position.y = ground_y_provider.call(position)
	target_position = position
	is_moving = false
	move_path.clear()
	print("[PLAYER] Blinked to %s" % target_pos)
	# A teleport is a completed move: fog, zones, pickups and the melee-range
	# edges (Territorial Death, In the Trenches) all refresh.
	move_completed.emit()

var deck_manager_ref: DeckManager = null

func get_stats() -> PlayerStats:
	return stats
func connect_deck_to_inventory(deck: DeckManager) -> void:
	deck_manager_ref = deck
	if inventory:
		inventory.connect_deck_manager(deck)
func get_deck_manager() -> DeckManager:
	return deck_manager_ref
func get_inventory() -> Inventory:
	return inventory

func get_debuff_manager() -> DebuffManager:
	return debuff_manager

func get_buff_manager() -> BuffManager:
	return buff_manager

func on_attacked_by(attacker) -> void:
	# Called when this player is attacked
	buff_manager.on_attacked(attacker)
	# Shields pass: a shield only answers a blow struck from arm's length, so
	# the melee test lives here, where both positions are known.
	if inventory and is_instance_valid(attacker):
		var reach_diff: Vector3 = attacker.position - position
		var in_melee: bool = Vector3(reach_diff.x, 0, reach_diff.z).length() <= 1.5
		inventory.on_attacked_by(attacker, in_melee)

# ============================================
# FLOATING NUMBERS
# ============================================

func spawn_damage_number(amount: int) -> void:
	if amount <= 0:
		return
	WorldText.float_number(get_parent(), position + Vector3(randf_range(-0.3, 0.3), 1.8, 0),
		str(amount), Color(1.0, 0.3, 0.3), 48, 16, 1.2, 0.7, 0.5)

func spawn_heal_number(amount: int) -> void:
	if amount <= 0:
		return
	WorldText.float_number(get_parent(), position + Vector3(randf_range(-0.2, 0.2), 1.8, 0),
		"+" + str(amount), Color(0.3, 1.0, 0.4), 42, 14, 1.0, 0.7, 0.5)


## Which way this player is going, on the grid: their last step, or before
## they've moved, the way their figure faces.
func get_heading() -> Vector2i:
	if heading != Vector2i.ZERO:
		return heading
	if _figure and "facing" in _figure:
		match int(_figure.facing):
			CharacterAnimator.Direction.NORTH: return Vector2i(0, -1)
			CharacterAnimator.Direction.EAST: return Vector2i(1, 0)
			CharacterAnimator.Direction.WEST: return Vector2i(-1, 0)
	return Vector2i(0, 1)
