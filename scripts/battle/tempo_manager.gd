class_name TempoManager
extends Node

## Manages the universal tempo counter - the global clock for all game systems.
## Everything (enemy actions, mana regen, card draw, buff durations) is driven by tempo.
##
## TICKED TEMPO SYSTEM (per-owner slotted):
## When a card is played, its tempo_cost ticks are scheduled on the shared global
## ticker. Scheduling is SEQUENTIAL PER OWNER but CONCURRENT ACROSS OWNERS:
##   * A new card waits only for that same owner's still-pending ticks, so one
##     character playing two cards back-to-back stacks them just like solo play.
##   * It does NOT wait for a teammate's ticks — it drops into the first global
##     slots its own cards aren't already using, freely sharing slots with the
##     partner. So two characters can act at the same time on one tempo bar.
## With a single owner (solo play) this reduces exactly to the old sequential
## queue, since every card shares owner 0.
## Cards resolve at their resolve_tick (relative to when that card starts ticking).
## The auto-ticker only runs while there are card ticks to process.

signal tempo_changed(current: int, threshold: int)
signal tempo_threshold_reached(times: int)  # Fires every 5 global tempo (for buff/draw/mana cycles)
signal tempo_advanced(global_total: int, amount: int)  # Fires on every tempo addition
signal tempo_step_began()  # A tempo step starts: before its cards resolve (DeckManager's Erase clock reads it)

# Tick system signals
signal card_resolved(card: Card)  # Fired when a card's resolve_tick is reached
signal card_started(card: Card)   # Fired on a card's first tick: its wind-up has begun
signal ticking_finished()  # All pending ticks have been processed

## How many global tempo = 1 cycle (used for mana regen, card draw, buff tick)
@export var tempo_threshold: int = 5

## How fast ticks process (seconds per tick). Lower = faster visual pacing.
@export var tick_speed: float = 1.5  # Default: 1.5s per tick. Adjustable in Settings (0.15s - 3.0s)

## The speed the player picked on the tempo bar. Every scene (a new area, a
## cave, town and back, a portal) builds a fresh TempoManager, which used to
## come up at the default 1.5s and throw the player's choice away; the
## choice is kept here for the session and in the settings file for the
## next one.
const SETTINGS_PATH := "user://settings.cfg"
static var preferred_tick_speed: float = -1.0

static func remember_tick_speed(speed: float) -> void:
	preferred_tick_speed = speed
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # keep whatever else is in there
	cfg.set_value("tempo", "tick_speed", speed)
	cfg.save(SETTINGS_PATH)

## The remembered speed, or -1 when the player never changed it.
static func load_preferred_tick_speed() -> float:
	if preferred_tick_speed < 0.0:
		var cfg := ConfigFile.new()
		if cfg.load(SETTINGS_PATH) == OK:
			preferred_tick_speed = float(cfg.get_value("tempo", "tick_speed", -1.0))
	return preferred_tick_speed

## The swing hold (designer, 2026-10-31): when an enemy's attack fires, the
## tick clock pauses for the length of its swing (SpriteEnemyFigure's
## attack frames, or the lunge) plus SWING_HOLD_BEAT, so the slash, bite or
## shot plays out before the next tick lands — otherwise at the fast tick
## tiers the swing is shorter than the tick and zips by. On by default;
## the Settings tab turns it off, and then ticks resolve as they always
## did. Kept for the session and in the settings file like the tick speed.
## The heroes' drawn actions hold it too (designer, 2026-11-08: the attack,
## block and spell cast play out before the next tick — Player
## action_started -> Main), under the same switch, which Settings shows as
## "Pause for animations"; the sim turns it off (tests/sim/sim_runner.gd).
const SWING_HOLD_BEAT := 0.1
static var preferred_swing_hold: int = -1   # -1 unread, 0 off, 1 on

static func remember_swing_hold(on: bool) -> void:
	preferred_swing_hold = 1 if on else 0
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("tempo", "swing_hold", on)
	cfg.save(SETTINGS_PATH)

## Whether the swing hold is on: the player's choice, else on.
static func swing_hold_enabled() -> bool:
	if preferred_swing_hold < 0:
		var cfg := ConfigFile.new()
		var on := true
		if cfg.load(SETTINGS_PATH) == OK:
			on = bool(cfg.get_value("tempo", "swing_hold", true))
		preferred_swing_hold = 1 if on else 0
	return preferred_swing_hold == 1

var _hold_timer: float = 0.0   # seconds the tick clock still waits for a swing

## Pause the tick clock for `seconds` (the longest swing on screen wins).
func hold_for(seconds: float) -> void:
	if seconds <= 0.0 or not swing_hold_enabled():
		return
	_hold_timer = maxf(_hold_timer, seconds)

## True while the clock waits for an enemy's swing.
func is_holding_for_swing() -> bool:
	return _hold_timer > 0.0

var current_tempo: int = 0   # Accumulator for the UI bar (resets at each cycle)
var global_tempo: int = 0    # Ever-increasing universal tempo clock
var _cycles_since_flash_refresh: int = 0  # Counts cycles toward the flash-point refresh
var _cycles_since_brain_refresh: int = 0  # Counts cycles toward the brain-point refresh
var last_tempo_source: String = ""  # Tracks what caused the last tempo addition ("movement", "card", etc.)
var spaces_moved_this_cycle: int = 0  # Tiles moved since the cycle started (read by the Let's Dance passive)

var player_stats: PlayerStats
var debuff_manager = null  # DebuffManager — Slowed prices movement tempo here

# Tick system state
var _ticking: bool = false          # Whether we're currently processing ticks
var _tick_timer: float = 0.0        # Countdown to next tick
## Held while the player has a menu open (the character sheet, the skill
## tree, the deck, the quest log, Help...): pending ticks wait, so a played
## card never resolves — and enemies never act — behind a window being read
## (designer, 2026-10-30). Set each frame by Main.
var menu_hold: bool = false
var _pending_ticks: int = 0         # Global ticks remaining until ALL cards finish (max, not sum)

# Active card tracking — per-owner sequential, cross-owner concurrent.
# Each card's delay counts only that same owner's still-pending ticks, so a
# teammate's in-flight card shares global slots rather than pushing this one back.
var _active_cards: Array[Dictionary] = []  # [{card, resolve_tick, total_ticks, ticks_elapsed, delay, resolved, owner_id}]

func initialize(p_stats: PlayerStats) -> void:
	player_stats = p_stats
	current_tempo = 0
	global_tempo = 0
	_cycles_since_flash_refresh = 0
	_cycles_since_brain_refresh = 0
	_ticking = false
	_pending_ticks = 0
	_active_cards.clear()
	var preferred := load_preferred_tick_speed()
	if preferred > 0.0:
		tick_speed = preferred
	print("[TEMPO] Initialized (ticked). Cycle every %d tempo, tick speed %.2fs" % [tempo_threshold, tick_speed])

func _process(delta: float) -> void:
	if _hold_timer > 0.0:
		# A swing is playing (an enemy's, or a hero's drawn action): the
		# clock waits for it (hold_for). The hold runs down in real time
		# like the animation it waits for — also while nothing is queued or
		# a menu is open — so a hold left by a free swing or a block between
		# cards never delays a later card after its animation has ended.
		_hold_timer = maxf(0.0, _hold_timer - delta)
		if _ticking and _pending_ticks > 0:
			return
	if not _ticking or _pending_ticks <= 0 or menu_hold:
		return

	_tick_timer -= delta
	if _tick_timer <= 0.0:
		_tick_timer = tick_speed
		_process_one_tick()

## Queue a card for ticked processing. The new card waits only for THIS OWNER's
## still-pending ticks (so one character's cards stack sequentially), but shares
## global slots with other owners' cards (so teammates can act simultaneously).
func start_card_ticks(card: Card, tempo_cost: int, resolve_tick: int, owner_id: int = 0) -> void:
	var card_entry := {
		"card": card,
		"resolve_tick": resolve_tick,
		"total_ticks": tempo_cost,
		"ticks_elapsed": 0,
		"delay": _owner_busy_ticks(owner_id),  # Wait only for our own queued ticks
		"resolved": false,
		"owner_id": owner_id,
	}
	_active_cards.append(card_entry)

	_recompute_pending()
	print("[TEMPO] Card '%s' (owner %d) queued: %d ticks (resolve at tick %d), delay %d. Global pending: %d" % [
		card.card_name, owner_id, tempo_cost, resolve_tick, card_entry["delay"], _pending_ticks])

	if not _ticking:
		_ticking = true
		_tick_timer = tick_speed
		print("[TEMPO] Tick processing started")

## How many ticks from now until this owner's currently-queued cards all finish.
## A new card from this owner starts ticking after this many global ticks.
func _owner_busy_ticks(owner_id: int) -> int:
	var busy := 0
	for e in _active_cards:
		if e["owner_id"] == owner_id:
			var remaining: int = e["delay"] + (e["total_ticks"] - e["ticks_elapsed"])
			busy = max(busy, remaining)
	return busy

## Global ticks remaining until every active card has fully resolved. Because
## owners overlap, this is the MAX finish time across cards, not the sum.
func _recompute_pending() -> void:
	var m := 0
	for e in _active_cards:
		var remaining: int = e["delay"] + (e["total_ticks"] - e["ticks_elapsed"])
		m = max(m, remaining)
	_pending_ticks = m

## Process a single tick of tempo
## True while a tick's cards are resolving, before that tick's
## tempo_advanced goes out: a clock started by a resolving card (Glut) will
## still be charged this very tick.
var resolving_in_tick: bool = false

func _process_one_tick() -> void:
	tempo_step_began.emit()
	# Advance global state by 1
	resolving_in_tick = true
	global_tempo += 1
	current_tempo += 1

	# Advance all active cards. Owners tick concurrently: every card whose own
	# delay has elapsed advances on this same global tick.
	for entry in _active_cards:
		# If this card still has delay, decrement delay instead of ticking
		if entry["delay"] > 0:
			entry["delay"] -= 1
			continue

		if entry["ticks_elapsed"] < entry["total_ticks"]:
			entry["ticks_elapsed"] += 1
			if entry["ticks_elapsed"] == 1:
				card_started.emit(entry["card"])

			# Check if this card should resolve on this tick
			if entry["ticks_elapsed"] == entry["resolve_tick"] and not entry["resolved"]:
				entry["resolved"] = true
				print("[TEMPO] Card '%s' RESOLVES at tick %d/%d" % [
					entry["card"].card_name, entry["ticks_elapsed"], entry["total_ticks"]])
				card_resolved.emit(entry["card"])

	resolving_in_tick = false
	# Clean up finished cards (all ticks elapsed and no delay remaining)
	_active_cards = _active_cards.filter(func(e): return e["ticks_elapsed"] < e["total_ticks"] or e["delay"] > 0)
	_recompute_pending()

	print("[TEMPO] Tick %d | %d in cycle | %d pending" % [global_tempo, current_tempo, _pending_ticks])

	# Emit standard signals so all existing systems (enemies, mana, draw) work per-tick
	tempo_advanced.emit(global_tempo, 1)

	tempo_changed.emit(current_tempo, tempo_threshold)
	_check_threshold()

	# Check if all ticks are done
	if _pending_ticks <= 0:
		_ticking = false
		_active_cards.clear()
		print("[TEMPO] All ticks complete. Global tempo: %d" % global_tempo)
		ticking_finished.emit()

## Cancel all pending ticks for a specific card. Returns the number of ticks removed.
## Used when an enemy dies mid-queue and remaining cards targeting it need to be returned.
func cancel_card_ticks(card: Card) -> int:
	var cancelled_ticks := 0
	for i in range(_active_cards.size() - 1, -1, -1):
		var entry = _active_cards[i]
		if entry["card"] == card:
			# Refund only the card's OWN unelapsed ticks — its queue delay is
			# just waiting on earlier actions, not tempo this card would spend.
			var remaining = entry["total_ticks"] - entry["ticks_elapsed"]
			cancelled_ticks += remaining
			_active_cards.remove_at(i)
			print("[TEMPO] Cancelled card '%s': removed %d ticks" % [card.card_name, remaining])

	# Recalculate delays for remaining cards after removal, then recompute the
	# global remaining-tick count from the survivors.
	_recalculate_delays()
	_recompute_pending()
	if _pending_ticks <= 0:
		_ticking = false
		_active_cards.clear()
		print("[TEMPO] All ticks cancelled. Stopping tick processing.")
		ticking_finished.emit()

	return cancelled_ticks

## Recalculate delay values for active cards after a cancellation. Delays chain
## sequentially WITHIN each owner but are independent ACROSS owners (so removing
## one player's card never reshuffles the teammate's timeline).
func _recalculate_delays() -> void:
	var cumulative_by_owner := {}  # owner_id -> ticks consumed so far by that owner
	for entry in _active_cards:
		var owner_id: int = entry["owner_id"]
		var cumulative: int = cumulative_by_owner.get(owner_id, 0)
		if entry["ticks_elapsed"] > 0:
			# Already ticking — it keeps its current slot (delay 0)
			entry["delay"] = 0
			cumulative = max(cumulative, entry["total_ticks"] - entry["ticks_elapsed"])
		else:
			# Not yet started — wait for this owner's prior remaining ticks
			entry["delay"] = cumulative
			cumulative += entry["total_ticks"]
		cumulative_by_owner[owner_id] = cumulative

## Check if ticks are currently being processed
func is_ticking() -> bool:
	return _ticking

## True once this card's own ticks have begun (its queue delay elapsed) —
## the point of no return: a started action can no longer be cancelled.
func is_card_started(card: Card) -> bool:
	for e in _active_cards:
		if e["card"] == card:
			return e["delay"] <= 0
	return false

## True while this owner has ANY action ticking or queued — the "glued to
## your position" state: no movement until the ticks run out.
func owner_is_busy(owner_id: int = 0) -> bool:
	return _owner_busy_ticks(owner_id) > 0

## Get ticking progress for the currently active card (the one actually ticking, not delayed).
func get_active_card_progress(owner_id: int = 0) -> Dictionary:
	for entry in _active_cards:
		if entry["owner_id"] == owner_id and entry["delay"] <= 0 and entry["ticks_elapsed"] < entry["total_ticks"]:
			return {
				"ticks_elapsed": entry["ticks_elapsed"],
				"total_ticks": entry["total_ticks"],
				"resolve_tick": entry["resolve_tick"],
				"resolved": entry["resolved"],
			}
	return {}

func _check_threshold() -> void:
	var times_triggered = 0

	while current_tempo >= tempo_threshold:
		current_tempo -= tempo_threshold
		times_triggered += 1
		print("[TEMPO] Cycle complete! Overflow: %d" % current_tempo)

	if times_triggered > 0:
		# Flash points (Agility) refresh every FLASH_REFRESH_CYCLES cycles
		_cycles_since_flash_refresh += times_triggered
		if player_stats and _cycles_since_flash_refresh >= PlayerStats.FLASH_REFRESH_CYCLES:
			_cycles_since_flash_refresh = 0
			player_stats.refresh_flash_points()
			print("[TEMPO] Flash points refreshed: %d" % player_stats.current_flash_points)
		# Brain points (Wisdom) refresh every BRAIN_REFRESH_CYCLES cycles —
		# deliberately slower than flash: the mind plans, the body reacts.
		_cycles_since_brain_refresh += times_triggered
		if player_stats and _cycles_since_brain_refresh >= PlayerStats.BRAIN_REFRESH_CYCLES:
			_cycles_since_brain_refresh = 0
			player_stats.refresh_brain_points()
			print("[TEMPO] Brain points refreshed: %d" % player_stats.current_brain_points)
		tempo_threshold_reached.emit(times_triggered)
		tempo_changed.emit(current_tempo, tempo_threshold)

## Instant tempo add for non-card sources (movement, pass-through, wait, basic attack/block).
## These resolve immediately and advance the global counter.
func add_tempo(amount: int) -> void:
	if amount <= 0:
		return

	tempo_step_began.emit()
	global_tempo += amount
	current_tempo += amount
	print("[TEMPO] +%d tempo (instant) → %d in cycle | %d global" % [amount, current_tempo, global_tempo])

	# Notify all systems that tempo has advanced (enemies check their own counters here)
	tempo_advanced.emit(global_tempo, amount)

	tempo_changed.emit(current_tempo, tempo_threshold)
	_check_threshold()

## Give tempo back (The Way of the Plate's refund): winds the clock back by
## `amount`, never past zero. Nothing else resolves — it only delays the
## next cycle boundary.
func refund_tempo(amount: int) -> void:
	if amount <= 0:
		return
	global_tempo = maxi(0, global_tempo - amount)
	current_tempo = maxi(0, current_tempo - amount)
	print("[TEMPO] -%d tempo (refund) → %d in cycle | %d global" % [amount, current_tempo, global_tempo])
	tempo_changed.emit(current_tempo, tempo_threshold)

## Start ticked processing for a card. Wraps start_card_ticks.
func add_card_tempo(tempo_cost: int, card: Card = null, resolve_tick: int = 1, owner_id: int = 0) -> void:
	last_tempo_source = "card"
	if card:
		start_card_ticks(card, tempo_cost, resolve_tick, owner_id)
	else:
		# Fallback: no card reference, use instant bulk add (basic attacks, etc.)
		add_tempo(tempo_cost)

## `slow_source` is the MOVER's DebuffManager: in co-op the partner who
## stepped is not always the one `debuff_manager` points at, and only their
## own Slowed may price the tile. Omitted, the wired manager is used.
func add_movement_tempo(slow_source = null) -> void:
	spaces_moved_this_cycle += 1
	# Shadow Cowl shift: free tiles spend neither tempo nor flash.
	if player_stats and player_stats.free_move_tiles > 0:
		player_stats.free_move_tiles -= 1
		print("[TEMPO] Shift: free tile (%d left)" % player_stats.free_move_tiles)
		return
	# Flash points (Agility) make the move tempo-free — but only when the player
	# has toggled flash movement on (the HUD lightning-bolt button). Spending
	# the pool is a choice, not automatic.
	if player_stats and player_stats.flash_movement_enabled:
		# Rollerblades discount the movement flash cost (min 1).
		var move_cost: int = max(1, PlayerStats.FLASH_COST_MOVE - player_stats.equipment_movement_flash_discount)
		if player_stats.spend_flash_points(move_cost):
			print("[TEMPO] Flash move (%d left) | %d tiles this cycle" % [
				player_stats.current_flash_points, spaces_moved_this_cycle])
			# Boots of Speed: bank movement flash; at the threshold, fire the bonus.
			if player_stats.movement_flash_tempo_threshold > 0:
				player_stats.movement_flash_accum += move_cost
				if player_stats.movement_flash_accum >= player_stats.movement_flash_tempo_threshold:
					player_stats.movement_flash_accum -= player_stats.movement_flash_tempo_threshold
					player_stats.movement_flash_threshold_reached.emit()
			return
	last_tempo_source = "movement"
	# Adimantium: heavy plate makes every tile cost extra tempo.
	var surcharge: int = player_stats.movement_tempo_surcharge if player_stats else 0
	# Slowed: the tile costs SLOWED_TEMPO_PER_TILE instead of 1. Moving burns
	# nothing — the stacks fall on the debuff's own 5-tempo clock.
	var base_cost := 1
	var slow_dm = slow_source if slow_source != null else debuff_manager
	if slow_dm and slow_dm.is_slowed():
		base_cost = Debuff.SLOWED_TEMPO_PER_TILE
		print("[TEMPO] Slowed: tile costs %d tempo" % base_cost)
	add_tempo(base_cost + maxi(0, surcharge))

func add_pass_through_tempo() -> void:
	## Moving through an occupied tile always costs 2 tempo regardless of flash points.
	print("[TEMPO] Pass-through occupied tile — forced 2 tempo")
	add_tempo(2)

func get_tempo() -> int:
	return current_tempo

func get_global_tempo() -> int:
	return global_tempo

func get_threshold() -> int:
	return tempo_threshold

func get_tempo_until_flash_refresh() -> int:
	## Whole tempo remaining before the next flash-point refill.
	return maxi(1, (PlayerStats.FLASH_REFRESH_CYCLES - _cycles_since_flash_refresh) * tempo_threshold - current_tempo)

func get_tempo_until_brain_refresh() -> int:
	## Whole tempo remaining before the next brain-point refill.
	return maxi(1, (PlayerStats.BRAIN_REFRESH_CYCLES - _cycles_since_brain_refresh) * tempo_threshold - current_tempo)
