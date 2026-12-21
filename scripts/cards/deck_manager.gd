class_name DeckManager
extends Node

## Manages the player's deck, hand, and card piles

signal greedy_cheese_added(card: Card)  # a thin-discard reshuffle left a Heavy Greedy Cheese in the discard
signal hand_updated
signal card_drawn(card: Card)
signal card_discarded(card: Card)
signal deck_shuffled
signal card_peaked(card: Card)
signal overflow_triggered(mode: String, card: Card)
signal on_draw_triggered(card: Card)
signal reaction_triggered(card: Card)
signal card_erased(card: Card)
## Every card erased, by any route — on play (erase_on_play), its Erase timer,
## a hatch, a brood discard, an erasing instant. card_erased drives the hand's
## disintegrate animation and log; this one is for riders that count erasures
## (the Blueringed Skitter's shift). Emit through note_erased().
signal erase_counted(card: Card)
# A card reached the discard pile by some means other than being played —
# forced discards, on-draw dumps, triggered instants, jail releases, expiring
# enchantments. Ryan's Ladder Work counts these toward his opening strike.
signal non_play_discard(card: Card)
signal maintained_changed  # a card entered or left the maintained pile


var draw_pile: Array[Card] = []
var hand: Array[Card] = []
var discard_pile: Array[Card] = []
var jail_pile: Array[Card] = []
var maintained_cards: Array[Card] = []  # Active Maintain cards reserving mana

var player_stats = null  # PlayerStats - untyped to avoid circular dependency
var inventory = null  # Inventory - untyped to avoid circular dependency
var overflow_manager = null  # OverflowManager - untyped to avoid circular dependency
var debuff_manager = null  # DebuffManager - for checking Cuffed on draw

var peaked_card: Card = null

var next_attack_half_tempo: bool = false
var next_attack_mana_discount: int = 0
var prep_utility_discount: int = 0  # Preparation: reduces next utility card cost
var prep_utility_charges: int = 0   # How many more utility cards get the discount
var prep_utility_persist: bool = false  # Preparation: the discount waits for utility cards; other plays don't break it
var discards_this_cycle: int = 0  # Cards that reached the discard pile since the last cycle (plays included)
var true_discards_this_cycle: int = 0  # Cards DISCARDED (never played) since the last cycle — Exacerbate Wounds
# True while non_play_discard announces a card that was SPENT or set free, not
# discarded: an instant firing from hand, a card released from jail. Listeners
# that want discards only (Keep Them Guessing) skip those.
var non_play_discard_is_spend: bool = false
var skip_next_tempo_draw: bool = false  # Give In: suppress the next tempo-triggered draw
# Brain-point peeks (Wisdom): how many cards from the top of the draw pile are
# currently revealed. Drawing consumes one revealed card; shuffling the pile
# invalidates all of them.
var brain_peek_depth: int = 0
# Hand slots held for queued cards whose effects draw (Draw, Reload, …).
# While such a card ticks toward its resolve, the slot it freed on play must
# not be stolen by a tempo draw — otherwise the effect resolves into a full
# hand and silently does nothing.
var reserved_draw_slots: int = 0
# Cards played but still winding up toward their resolve tick. play_card has
# already put them in the discard pile, but they are not done: a reshuffle
# leaves them there, or a draw effect (Redline's 2 per offensive card) would
# pull a still-queued card back into the hand and a replay would queue the
# same card twice, jamming the resolve queue. Released with the draw
# reservation, on resolve or cancel.
var in_flight: Array[Card] = []
var fire_spells_this_turn: int = 0  # Fireball synergy: fire spells cast since the cycle started

func connect_player_stats(stats) -> void:
	player_stats = stats

func connect_inventory(inv) -> void:
	inventory = inv
	# Conditional cards re-read the held weapon whenever equipment changes.
	if inv and inv.has_signal("equipment_changed") \
			and not inv.equipment_changed.is_connected(refresh_conditional_ranges):
		inv.equipment_changed.connect(refresh_conditional_ranges)

func _apply_conditional_range(card: Card) -> void:
	## Resolve a Conditional card's melee/ranged state from the held weapon.
	if card and card.conditional_range:
		var ranged: bool = inventory != null and (inventory.holds_ranged_weapon() \
			or (card.conditional_magic_ranged and inventory.holds_magic_weapon()))
		card.apply_conditional_range(ranged)

func refresh_conditional_ranges() -> void:
	## Re-resolve every Conditional card in hand (weapon swapped).
	var changed := false
	for card in hand:
		if card.conditional_range:
			var was: bool = card.is_ranged
			_apply_conditional_range(card)
			changed = changed or was != card.is_ranged
	if changed:
		hand_updated.emit()

func connect_overflow_manager(om) -> void:
	overflow_manager = om
	overflow_manager.connect_deck_manager(self)

## Hexed / Locked claims are kept honest by one hook: every way a card
## leaves the hand (a play, a discard, a jail, a steal, a reaction, a hatch,
## an erase — here, in Card or in Main) announces itself with hand_updated,
## and this sweep ends the claims whose card left the game and hands any
## waiting claim a card. A card that only moved to the discard or draw pile
## or to jail keeps its hex (the negative-card rule). The debuff manager it
## tends is the last one bound here.
var _claims_dm = null

func _init() -> void:
	hand_updated.connect(_on_hand_changed_claims)

func _on_hand_changed_claims() -> void:
	var dm = _claims_dm if _claims_dm and is_instance_valid(_claims_dm) else debuff_manager
	if dm and is_instance_valid(dm):
		assign_hexed_locked_cards(dm)

func _bind_claims(dm) -> void:
	if dm == null or not ("hand_owner" in dm):
		return
	_claims_dm = dm
	dm.hand_owner = self

func connect_debuff_manager(dm) -> void:
	debuff_manager = dm
	_bind_claims(dm)

## Where a claimed card sits, for the debuff manager: a hex or lock freezes
## while its card is jailed, and ends once the deck no longer holds the card
## anywhere (erased, burnt, stolen).
func is_card_jailed(card: Card) -> bool:
	return card != null and jail_pile.has(card)

func holds_card(card: Card) -> bool:
	if card == null:
		return false
	for pile in [hand, draw_pile, discard_pile, jail_pile, maintained_cards]:
		if pile.has(card):
			return true
	return false

func get_hand_cap() -> int:
	if player_stats:
		return player_stats.hand_size
	return 6

## Save the full deck state across all piles (for world transitions).
##
## Two layers travel together:
##   * "live"  — the actual Card instances (Resources, so they survive scene
##     changes exactly like the ItemData arrays do). In-memory transitions
##     restore from these, preserving EVERYTHING: jail timers, burden plays,
##     erase timers, sticky uses, and — critically — the granted_by_item /
##     slotted_in_item links to the equipment that owns them.
##   * per-pile data lists — plain dictionaries for the disk path
##     (ProgressionIO strips "live" before writing a SaveData resource).
func save_deck_state() -> Dictionary:
	var state := {}
	for pair in [["hand", hand], ["draw_pile", draw_pile], ["discard_pile", discard_pile],
			["jail_pile", jail_pile], ["maintained", maintained_cards]]:
		var entries := []
		for card in pair[1]:
			entries.append(_card_to_state(card))
		state[pair[0]] = entries
	state["live"] = {
		"hand": hand.duplicate(),
		"draw_pile": draw_pile.duplicate(),
		"discard_pile": discard_pile.duplicate(),
		"jail_pile": jail_pile.duplicate(),
		"maintained": maintained_cards.duplicate(),
	}
	return state

## Volatile per-card state that must survive the disk round-trip (item links
## can't — equipment isn't serialized to disk — but timers and counters can).
func _card_to_state(card: Card) -> Dictionary:
	return {
		"id": card.card_id,
		"jail": card.jail_time_remaining,
		"burden_plays": card.burden_plays,
		"erase_remaining": card.erase_tempo_remaining,
		"enhanced": card.is_enhanced,
	}

## Rebuild one card from a saved entry — a state Dictionary, or a bare id
## String from a pre-state-format save.
func _card_from_state(entry) -> Card:
	var cid: String = entry.get("id", "") if entry is Dictionary else str(entry)
	var card = _create_card_from_id(cid)
	if card and entry is Dictionary:
		card.jail_time_remaining = int(entry.get("jail", 0))
		card.burden_plays = int(entry.get("burden_plays", 0))
		card.erase_tempo_remaining = int(entry.get("erase_remaining", card.erase_tempo_remaining))
		card.is_enhanced = bool(entry.get("enhanced", false))
	return card

## Restore deck state from saved piles (preserves hand, draw, discard, jail exactly).
## Prefers the live Card instances (in-memory world transitions); falls back to
## the data lists (disk loads, where the original instances are gone).
func restore_deck_state(state: Dictionary) -> void:
	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	jail_pile.clear()
	maintained_cards.clear()
	peaked_card = null
	in_flight.clear()
	var live: Dictionary = state.get("live", {})
	if not live.is_empty():
		draw_pile.assign(live.get("draw_pile", []))
		hand.assign(live.get("hand", []))
		discard_pile.assign(live.get("discard_pile", []))
		jail_pile.assign(live.get("jail_pile", []))
		for card in live.get("maintained", []):
			maintained_cards.append(card)
	else:
		for entry in state.get("draw_pile", []):
			var card = _card_from_state(entry)
			if card:
				draw_pile.append(card)
		for entry in state.get("hand", []):
			var card = _card_from_state(entry)
			if card:
				hand.append(card)
		for entry in state.get("discard_pile", []):
			var card = _card_from_state(entry)
			if card:
				discard_pile.append(card)
		for entry in state.get("jail_pile", []):
			var card = _card_from_state(entry)
			if card:
				jail_pile.append(card)
		for entry in state.get("maintained", []):
			var card = _card_from_state(entry)
			if card:
				maintained_cards.append(card)
	for card in maintained_cards:
		# A maintained Power stays maintained across world transitions —
		# effect intact AND its mana still reserved, exactly as it was.
		# (Without this, every active Power became free after a zone change.)
		if player_stats and card.maintain_cost > 0:
			player_stats.reserve_mana(card.maintain_cost)
	expel_unslotted_engraved()
	hand_updated.emit()
	maintained_changed.emit()
	print("[DECK] Restored deck state: hand=%d, draw=%d, discard=%d, jail=%d" % [hand.size(), draw_pile.size(), discard_pile.size(), jail_pile.size()])

## Engrave: a card that is not slotted into an item may not sit in ANY deck
## zone. Sweeps every pile and moves offenders into the card inventory (run
## after deck builds and restores, so purchases and old saves migrate too).
## Base deck cap. Cards slotted into (or granted by) items ride along with
## their item and do NOT count toward it — they can push the deck past the cap
## (8 deck cards + an engraved card in your boots = 9 in play, and that is
## fine). Adding a 9th card DIRECTLY is what the cap refuses. The base deck
## is deliberately small: item card slots are where a build's extra cards
## live, so gear shapes the deck (a belt-heavy character carries more
## daggers and potions than the 8 alone would allow). Slotted cards still
## count toward MAX_TOTAL_DECK_SIZE below.
const MAX_DECK_SIZE := 8

func get_max_deck_size() -> int:
	return MAX_DECK_SIZE

## The starting deck (2026-10-20): five cards — an attack, an attack that also
## exposes, a block, a block that also draws, and a heal. The build comes from
## gear: cards slotted into items ride beyond the 8-card base cap. Single
## source of truth for the deck builder and the town's card dealer.
const BASIC_DECK_IDS := ["slash", "exposing_strike", "block", "braced_draw", "heal"]

## Cards counting toward the cap: everything in the deck piles no item owns.
func get_deck_size() -> int:
	var n := 0
	for pile in [draw_pile, hand, discard_pile, jail_pile, maintained_cards]:
		for c in pile:
			if c and c.slotted_in_item == null and c.granted_by_item == null:
				n += 1
	return n

## Item-owned cards currently riding in the deck (slotted + granted).
func get_item_card_count() -> int:
	var n := 0
	for pile in [draw_pile, hand, discard_pile, jail_pile, maintained_cards]:
		for c in pile:
			if c and (c.slotted_in_item != null or c.granted_by_item != null):
				n += 1
	return n

func is_deck_full() -> bool:
	return get_deck_size() >= MAX_DECK_SIZE

## Total deck cap: the base cards PLUS the cards slotted into worn items.
## The base cap above still holds (at most 8 cards outside items); on top
## of it, slotting cards into gear can grow the deck to this many in all.
## Cards an item GRANTS (Detonova from its belt, a boot's Blink) never count
## toward either cap — the item brings them whether or not the deck has
## room. The 25 is a trial number.
const MAX_TOTAL_DECK_SIZE := 25

func get_max_total_deck_size() -> int:
	return MAX_TOTAL_DECK_SIZE

## Cards in play that are slotted into a worn item (granted cards excluded).
func get_slotted_card_count() -> int:
	var n := 0
	for pile in [draw_pile, hand, discard_pile, jail_pile, maintained_cards]:
		for c in pile:
			if c and c.slotted_in_item != null and c.granted_by_item == null:
				n += 1
	return n

## What the total cap counts: base cards + slotted cards.
func get_total_deck_size() -> int:
	return get_deck_size() + get_slotted_card_count()

func is_total_deck_full() -> bool:
	return get_total_deck_size() >= MAX_TOTAL_DECK_SIZE

func expel_unslotted_engraved() -> void:
	var expelled := 0
	for pile in [draw_pile, hand, discard_pile, jail_pile, maintained_cards]:
		for i in range(pile.size() - 1, -1, -1):
			var c = pile[i]
			if c and c.requires_engraving and c.slotted_in_item == null:
				pile.remove_at(i)
				expelled += 1
				if inventory:
					# Straight into stored_cards (past the cap if need be) —
					# losing the card would be worse than an over-full stash.
					inventory.stored_cards.append(c)
	if expelled > 0:
		print("[DECK] Engrave: moved %d unslotted engraved card(s) to the card inventory" % expelled)

func initialize_deck(character: CharacterData) -> void:
	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	jail_pile.clear()
	maintained_cards.clear()
	peaked_card = null
	reserved_draw_slots = 0
	in_flight.clear()
	
	# Create default starter deck based on character
	_create_default_deck(character)
	
	expel_unslotted_engraved()
	shuffle_draw_pile()
	
	for i in range(min(get_hand_cap(), draw_pile.size())):
		draw_card()
	
	print("[DECK] Initialized with %d cards. Hand: %d" % [draw_pile.size() + hand.size(), hand.size()])

func _create_default_deck(character: CharacterData) -> void:
	# Build full card id list: base + starting + purchased
	var all_card_ids: Array = []

	# Every character starts with the same basic deck (BASIC_DECK_IDS).
	all_card_ids.append_array(BASIC_DECK_IDS)

	# Character-specific starting cards are intentionally NOT added — every
	# character shares the identical basic deck above.

	# Purchased cards
	all_card_ids.append_array(character.purchased_card_ids)

	# Remove culled cards (each entry in removed_card_ids removes one matching card)
	var removals = character.removed_card_ids.duplicate()
	for removal_id in removals:
		var idx = all_card_ids.find(removal_id)
		if idx >= 0:
			all_card_ids.remove_at(idx)
			print("[DECK] Culled card skipped: %s" % removal_id)
		else:
			print("[DECK] WARNING: Culled card not found in deck: %s" % removal_id)

	# Create actual Card objects from the remaining ids
	for i in range(all_card_ids.size()):
		var card_id = all_card_ids[i]
		var card = _create_card_from_id(card_id)
		if card:
			draw_pile.append(card)
		else:
			print("[DECK] WARNING: Unknown card_id: %s" % card_id)
## Default overflow behavior is NONE: when the hand is full a draw simply does
## nothing (the card is left on the draw pile). An overflow mode has to be set
## by a card or item for overflow to do anything.

## A fresh card by id (Card.create_by_id does the factory discovery once).
func _create_card_from_id(card_id: String) -> Card:
	var card := Card.create_by_id(card_id)
	if card == null:
		print("[DECK] Unknown card_id: %s" % card_id)
	return card

func shuffle_draw_pile() -> void:
	draw_pile.shuffle()
	brain_peek_depth = 0  # Shuffling scrambles everything the player had scried
	deck_shuffled.emit()

## Slips one card into a random spot of the draw pile. This is NOT a full
## shuffle: the player's scried order stays and deck_shuffled does not fire, so
## "add a card to your deck" effects never feed shuffle-triggered passives.
func shuffle_card_into_draw_pile(card: Card) -> void:
	if card == null:
		return
	draw_pile.insert(randi() % (draw_pile.size() + 1), card)

func shuffle_discard_into_draw() -> void:
	if discard_pile.size() == 0:
		return
	# Heavy Greedy Cheese: a reshuffle of a thin discard pile (a skin-and-bones
	# deck, or a hand hoarding the rest of it) leaves a Cheese in the discard.
	# Cards still in flight (queued, not yet resolved) stay in the discard.
	var held: Array[Card] = []
	var going: Array[Card] = []
	for c in discard_pile:
		if c in in_flight:
			held.append(c)
		else:
			going.append(c)
	if going.is_empty():
		return
	var greedy := going.size() < GREEDY_CHEESE_DISCARD_MIN

	draw_pile.append_array(going)
	discard_pile.assign(held)
	shuffle_draw_pile()
	if greedy:
		var cheese := _create_card_from_id(GREEDY_CHEESE_ID)
		if cheese:
			discard_pile.append(cheese)
			greedy_cheese_added.emit(cheese)
			print("[DECK] Reshuffled a thin discard pile: Heavy Greedy Cheese added to the discard")

## Heavy Greedy Cheese (the thin-deck tax). Reshuffling a discard pile of
## fewer than GREEDY_CHEESE_DISCARD_MIN cards adds one to the discard pile.
## While held, each Cheese makes every OTHER card in the hand (other Cheese
## included) cost +GREEDY_CHEESE_MANA mana and +GREEDY_CHEESE_TEMPO tempo.
## Playing it erases it; its own price is GREEDY_CHEESE_OWN_PERCENT of the
## player's max mana (so it keeps biting as the pool grows) plus the tax of
## any other Cheese held, at 5 tempo.
const GREEDY_CHEESE_ID := "heavy_greedy_cheese"
const SUMMON_SKELETON_BASE_MANA := 45   # Summon Skeleton costs this minus INT
const GREEDY_CHEESE_OWN_PERCENT := 0.25
const GREEDY_CHEESE_DISCARD_MIN := 3
const GREEDY_CHEESE_MANA := 100
const GREEDY_CHEESE_TEMPO := 2

## A Cheese's own mana price right now: 25% of max mana, rounded up (the
## printed 100 stands in when there are no stats to read).
func greedy_cheese_mana() -> int:
	if player_stats == null:
		return GREEDY_CHEESE_MANA
	return ceili(float(player_stats.max_mana) * GREEDY_CHEESE_OWN_PERCENT)

## The Cheese surcharge on `card` right now: {"mana", "tempo"}, zero unless
## the card is in the hand alongside a Cheese that is not itself.
func greedy_tax(card) -> Dictionary:
	if card == null or not hand.has(card):
		return {"mana": 0, "tempo": 0}
	var n := 0
	for c in hand:
		if c != card and c.card_id == GREEDY_CHEESE_ID:
			n += 1
	# (Batch E tempo cuts — Ward of Hallow Glass, Both Sides of the Candle —
	# ride the same number, so the hand face and the play both show them.)
	return {"mana": n * GREEDY_CHEESE_MANA, "tempo": n * GREEDY_CHEESE_TEMPO - NewCardsE.tempo_cut(card, player_stats)}

func draw_card() -> Card:
	# Lost in the Labyrinth (the Inflamed Minotaur's curse): no draw of any
	# kind — not the tempo draw, not a card's draw effect, not a brain draw.
	# (Cuffed only stops the tempo and brain draws; this is stricter.)
	if debuff_manager and debuff_manager.has_method("is_lost") and debuff_manager.is_lost():
		print("[DECK] Cannot draw — Lost in the Labyrinth!")
		return null
	# The hand cap applies to every draw — tempo draws and card effects alike
	# (only Linger cards may exceed it, via add_card_to_hand). At capacity the
	# draw routes through the overflow system instead, same as a tempo draw.
	if hand.size() >= get_hand_cap():
		handle_overflow()
		return null
	if draw_pile.size() == 0:
		shuffle_discard_into_draw()
		if draw_pile.size() == 0:
			print("[DECK] No cards to draw!")
			return null

	var card = draw_pile.pop_back()

	# In-hand tempo reduction (Boots of Speed) lasts until played or discarded —
	# a card can only re-enter the hand through a draw, so a fresh draw is clean.
	card.clear_temp_mods()

	# Feral Evocation: conversion only holds while the card stays in hand — a
	# card re-entering through a draw is back to its printed element.
	if card.has_meta("feral_color"):
		card.remove_meta("feral_color")

	# Empower: the next offensive cards drawn (attacks and offensive spells,
	# designer 2026-11-18) carry +3 damage until played.
	card.draw_empowered = false
	if card.is_offensive() and player_stats \
			and player_stats.is_empowered() and player_stats.consume_empower():
		card.draw_empowered = true

	# Reset enchantment cycle counter when drawn into hand
	if card.card_type == Card.CardType.ENCHANTMENT or card.card_id == "healthy_bliss":
		card.cycles_in_hand = 0

	# Reset sticky card state when drawn into hand
	if card.sticky > 0:
		card.consecutive_uses = 0
		# Restore original mana/tempo costs for cards that modify them during use
		if card.card_id == "consecutive_snap":
			card.mana_cost = 30  # factory cost (post mana rescale)
			card.tempo_cost = 3

	_apply_conditional_range(card)
	hand.append(card)
	peaked_card = null
	# The drawn card was the top of the pile — one revealed card is consumed.
	if brain_peek_depth > 0:
		brain_peek_depth -= 1
	card_drawn.emit(card)
	hand_updated.emit()

	if inventory:
		inventory.on_card_drawn()

	# Trigger on-draw effects (card stays in hand unless stated otherwise)
	if card.has_on_draw:
		on_draw_triggered.emit(card)
		print("[DECK] On Draw triggered: %s" % card.card_name)
		# Some cards discard immediately after their on-draw effect
		if card.discard_on_draw:
			var idx = hand.find(card)
			if idx >= 0:
				hand.remove_at(idx)
				discard_pile.append(card)
				discards_this_cycle += 1
				card_discarded.emit(card)
				true_discards_this_cycle += 1
				non_play_discard.emit(card)
				hand_updated.emit()
				print("[DECK] %s discarded after on-draw effect" % card.card_name)

	print("[DECK] Drew: %s | Hand: %d/%d" % [card.card_name, hand.size(), get_hand_cap()])
	return card

## Put a conjured card into the hand as if it had been drawn: the hand cap
## applies (a full hand loses it), and everything that watches draws sees it
## (card_drawn: Clean Exchange and the other on-draw passives; the
## inventory's draw counters). Returns false when the hand was full.
func add_card_as_drawn(card: Card) -> bool:
	if card == null or (not card.linger and hand.size() >= get_hand_cap()):
		print("[DECK] Hand full, %s is lost" % (card.card_name if card else "card"))
		return false
	card.clear_temp_mods()
	_apply_conditional_range(card)
	hand.append(card)
	card_drawn.emit(card)
	hand_updated.emit()
	if inventory:
		inventory.on_card_drawn()
	print("[DECK] %s added to hand as a draw | Hand: %d/%d" % [card.card_name, hand.size(), get_hand_cap()])
	return true

func attempt_draw() -> void:
	peaked_card = null

	# Cuffed / Lost in the Labyrinth: cannot draw cards
	if debuff_manager and debuff_manager.has_method("can_draw_cards") and not debuff_manager.can_draw_cards():
		print("[DECK] Cannot draw - Cuffed or Lost!")
		return

	# Tempo draws respect reserved slots (queued draw-effect cards); the
	# resolving effects themselves draw through draw_card() unaffected.
	if hand.size() + reserved_draw_slots >= get_hand_cap():
		handle_overflow()
	else:
		draw_card()

## A card left the game by erasure: the hand's erase animation and log
## (card_erased, unless `announce` is false) and the erase counters.
func note_erased(card: Card, announce: bool = true) -> void:
	if announce:
		card_erased.emit(card)
	erase_counted.emit(card)

## Recently erased (designer, 2026-12-21): the discard pile's menu lists the
## cards this deck lost to Erase in the last RECENT_ERASE_TEMPO tempo. The
## deck has no clock of its own, so Main logs each erasure with the tempo it
## went (main._on_erase_counted) and asks with the tempo it is now.
const RECENT_ERASE_TEMPO := 60
var erased_log: Array = []   # [{"card": Card, "at": int}], oldest first

func log_erased(card: Card, now: int) -> void:
	if card == null:
		return
	erased_log = erased_log.filter(func(e): return now - int(e["at"]) <= RECENT_ERASE_TEMPO)
	erased_log.append({"card": card, "at": now})

## The erasures of the last RECENT_ERASE_TEMPO tempo, newest first.
func recently_erased(now: int) -> Array:
	var out: Array = []
	for i in range(erased_log.size() - 1, -1, -1):
		var e: Dictionary = erased_log[i]
		if e["card"] != null and now - int(e["at"]) <= RECENT_ERASE_TEMPO:
			out.append(e)
	return out

func release_draw_reservation(card: Card) -> void:
	## Frees the hand slots held for a queued card (on resolve or cancel).
	reserved_draw_slots = maxi(0, reserved_draw_slots - card.get_effect_draw_count())
	in_flight.erase(card)

func handle_overflow() -> void:
	# Default overflow does NOTHING: with no active overflow effect the player
	# simply doesn't draw — the extra card stays on the draw pile. Only an
	# active overflow effect (Jailed, Skip, Enhance, Manifest, Peak, Overcharge,
	# Quiver…) pulls the card off the pile and processes it.
	if not overflow_manager or overflow_manager.overflow_effects.size() == 0:
		print("[DECK] Hand full — overflow does nothing (no overflow mode active)")
		# The card stays put, but it was still an overdraw: equipment Overdraw
		# riders (Castle Wall's heal and Rain of Arrows, Delfin's, Treebeard's,
		# the Sleeve's Cinquedea) fire on it. They used to fire only while an
		# overflow mode was active, i.e. almost never.
		if overflow_manager:
			overflow_manager.overdraw_processed.emit(draw_pile.back() if not draw_pile.is_empty() else null)
		return

	if draw_pile.size() == 0:
		shuffle_discard_into_draw()
		if draw_pile.size() == 0:
			print("[DECK] No cards to overflow!")
			return

	var card = draw_pile.pop_back()
	overflow_manager.process_overflow(card)
	overflow_triggered.emit("Processed", card)

## What a play costs right now: its mana and the Bow of Arash's life half,
## by every rule play_card applies (Burden, the DEX proc, Specific Strike,
## belt and on-self discounts, Preparation, fire synergy, debuffs, spell
## weapons, Grounding, percent-mana cards). `commit` is play_card's own
## call: it logs each adjustment and records a percent-mana price on the
## card. Anything else (a preview, the simulator) asks quietly.
## Every item the wearer has on (all slots).
func _equipped_items_all() -> Array:
	var out: Array = []
	if inventory == null:
		return out
	for key in ["equipped_helms", "equipped_chests", "equipped_rings", "equipped_belts",
			"equipped_boots", "equipped_gauntlets", "equipped_weapons"]:
		if key in inventory:
			out.append_array(inventory.get(key))
	return out

func compute_play_cost(card: Card, index: int, target = null, debuff_mgr = null, commit: bool = false) -> Dictionary:
	NewCardsB.price_foresight(card, player_stats)  # 60 mana, 2 less per Brain point held
	var mana_cost = card.get_burden_mana_cost()  # Burden: +10 mana per prior play
	# Heavy Greedy Cheese's own price scales with the mana pool.
	if card.card_id == GREEDY_CHEESE_ID:
		mana_cost = greedy_cheese_mana()
		card.mana_cost = mana_cost  # keep the face and the log honest
	# Heavy Greedy Cheese in the hand: +100 mana per OTHER Cheese held.
	var cheese_mana: int = int(greedy_tax(card)["mana"])
	if cheese_mana > 0:
		mana_cost += cheese_mana
		if commit: print("[DECK] Heavy Greedy Cheese: +%d mana on %s" % [cheese_mana, card.card_name])
	mana_cost -= card.temp_mana_discount  # timed passive discount (Ancestral Aid)
	if card.is_attack():  # the DEX proc discounts attacks, not spells
		mana_cost -= next_attack_mana_discount

	# Summon Skeleton: 45 mana minus the summoner's INT (never below 0; above
	# 45 INT the excess is refunded when it resolves, main.gd).
	if card.card_id == "summon_skeleton":
		var ss_int: int = player_stats.intelligence if player_stats else 0
		mana_cost = maxi(0, SUMMON_SKELETON_BASE_MANA - ss_int)
		card.mana_cost = mana_cost  # keep the face and the log honest

	# Specific Strike: +10 mana per OTHER card in hand.
	if card.card_id == "specific_strike":
		mana_cost += max(0, hand.size() - 1) * 10
	# Exhausted Assault: free to play while you have no mana.
	if card.card_id == "exhausted_assault" and player_stats and player_stats.current_mana <= 0:
		mana_cost = 0

	# Ryan's belt passive covers BOTH kinds of belt card: the ones a belt
	# grants (discounted at creation in Inventory) and the ones slotted into a
	# belt, handled here so the two paths behave the same.
	if card.is_slotted() and inventory and inventory.belt_card_mana_reduction > 0 \
			and card.slotted_in_item and card.slotted_in_item.item_type == ItemData.ItemType.BELT:
		mana_cost = max(0, mana_cost - inventory.belt_card_mana_reduction)
		if commit: print("[DECK] Belt passive: -%d mana on slotted %s" % [inventory.belt_card_mana_reduction, card.card_name])

	# On-Self mana reduction from item card slot
	if card.is_slotted():
		var on_self = card.get_on_self_bonus()
		if on_self["mana_reduction"] != 0:
			# Positive = discount; negative = surcharge (Stringless Sender -10).
			mana_cost -= on_self["mana_reduction"]
			if commit: print("[DECK] On-Self mana adjustment: %+d from %s" % [-on_self["mana_reduction"], card.slotted_in_item.item_name])
		# The Headbandz: percentage mana-cost cut for slotted cards.
		var pct = on_self.get("mana_reduction_percent", 0.0)
		if pct > 0.0:
			mana_cost = floori(mana_cost * (1.0 - pct / 100.0))
			if commit: print("[DECK] On-Self mana reduction: -%.0f%% from %s" % [pct, card.slotted_in_item.item_name])
		# Megingjord: slotted cards cost double mana (and deal double damage).
		var mana_mult = float(on_self.get("mana_multiplier", 1.0))
		if mana_mult > 1.0:
			mana_cost = ceili(mana_cost * mana_mult)
			if commit: print("[DECK] On-Self mana multiplier: x%.1f from %s" % [mana_mult, card.slotted_in_item.item_name])

	# Preparation: utility cards cost less (limited charges)
	if prep_utility_discount > 0 and prep_utility_charges > 0 and card.card_type == Card.CardType.UTILITY:
		mana_cost -= prep_utility_discount
		if commit: print("[DECK] Preparation discount: -%d mana (%d charges left)" % [prep_utility_discount, prep_utility_charges])

	# Fireball synergy: -10 mana for each OTHER fire spell already cast this cycle.
	if card.is_fire_spell and fire_spells_this_turn > 0:
		mana_cost -= fire_spells_this_turn * 10
		if commit: print("[DECK] Fire synergy: -%d mana (%d fire spell(s) this cycle)" % [fire_spells_this_turn * 10, fire_spells_this_turn])

	if debuff_mgr:
		# Staggered: "Attack cards cost more" — attacks, not spells.
		if card.is_attack():
			mana_cost += debuff_mgr.get_attack_mana_increase()

		mana_cost += debuff_mgr.card_hex_surcharge(card)

	# Spell weapons: global percentage adjustments from the wielder's weapons.
	if inventory and "equipped_weapons" in inventory:
		for sw_w in inventory.equipped_weapons:
			if sw_w == null:
				continue
			# Blast Stick: offensive spells cost more — and its damage rider
			# reads this same surcharged price.
			if sw_w.spell_mana_surcharge_percent > 0.0 and card.is_offensive() \
					and card.school == Card.CardSchool.SPELL:
				mana_cost = ceili(mana_cost * (1.0 + sw_w.spell_mana_surcharge_percent / 100.0))
				if commit: print("[DECK] %s: +%.0f%% mana on offensive spell" % [sw_w.item_name, sw_w.spell_mana_surcharge_percent])
			# Reaper Scythe: a card aimed at a target below half health costs
			# 10% less — the reaping is easier once the soul is loose.
			if sw_w.reaper_weapon and target != null and is_instance_valid(target) \
					and "current_health" in target and "max_health" in target \
					and int(target.current_health) * 2 < int(target.max_health):
				mana_cost = floori(mana_cost * 0.9)
				if commit: print("[DECK] %s: -10%% mana against a target below half health" % sw_w.item_name)
			# Wand of Clarity: a clear mind casts cheaper — while no debuff
			# clouds you, ALL cards cost 15% less.
			var wc_dm = debuff_mgr if debuff_mgr else debuff_manager
			if sw_w.no_debuff_mana_discount_percent > 0.0 and wc_dm \
					and "debuffs" in wc_dm and wc_dm.debuffs.is_empty():
				var wc_pct: float = sw_w.no_debuff_mana_discount_percent * sw_w.rider_scale()
				mana_cost = floori(mana_cost * (1.0 - wc_pct / 100.0))
				if commit: print("[DECK] %s: -%.1f%% mana (no debuffs)" % [sw_w.item_name, wc_pct])

	# Grounding (Reaction Rod): -5 mana per absorbable Shock in range, kept
	# live on the card by main each tempo tick.
	if card.card_id == "grounding" and card.has_meta("grounding_discount"):
		mana_cost -= int(card.get_meta("grounding_discount"))
		if commit: print("[DECK] Grounding: -%d mana (Shock in range)" % int(card.get_meta("grounding_discount")))

	# Energizer: 1 less mana for each Shock on the enemy it is aimed at.
	var shock_cut: int = NewCardsF.mana_cut(card, target)
	if shock_cut > 0:
		mana_cost -= shock_cut
		if commit: print("[DECK] Energizer: -%d mana (Shock on the target)" % shock_cut)

	# Percent-mana cards (Wrath of the Sea): the price is a fraction of CURRENT
	# mana — discounts don't touch it, and the actual spend is recorded on the
	# card so its damage can read what the sea drank.
	if card.percent_mana_cost > 0.0 and player_stats:
		mana_cost = maxi(0, floori(player_stats.current_mana * card.percent_mana_cost))
		if commit:
			card.last_percent_mana_paid = mana_cost

	mana_cost = max(0, mana_cost)

	# Bow of Arash: half a slotted card's mana cost is converted to LIFE. The
	# life half is a true cost like health_cost — armor-ignoring, refundable.
	var arash_life_cost := 0
	if mana_cost > 0 and card.is_slotted() \
			and bool(card.get_on_self_bonus().get("mana_to_life", false)):
		arash_life_cost = floori(mana_cost / 2.0)
		mana_cost -= arash_life_cost
		if arash_life_cost > 0:
			if commit: print("[DECK] Bow of Arash: %d of %s's cost is paid in life" % [arash_life_cost, card.card_name])
	# Boots of the Balancer: Maintain cards cost 20% less, and half of what
	# is left is paid in health (a true cost, like the Arash half).
	if mana_cost > 0 and card.maintain_cost > 0 and inventory and "equipped_boots" in inventory:
		for bal in _equipped_items_all():
			if bal == null or bal.maintain_discount_percent <= 0.0 and bal.maintain_health_share <= 0.0:
				continue
			if bal.maintain_discount_percent > 0.0:
				mana_cost = floori(mana_cost * (1.0 - bal.maintain_discount_percent / 100.0))
			if bal.maintain_health_share > 0.0:
				var bal_life := floori(mana_cost * bal.maintain_health_share)
				mana_cost -= bal_life
				arash_life_cost += bal_life
			if commit: print("[DECK] %s: %s costs -%.0f%%, %.0f%% of it in health" % [bal.item_name, card.card_name, bal.maintain_discount_percent, bal.maintain_health_share * 100.0])
			break
	# Exhausted Assault: "While you have zero mana, this card costs 0 mana" —
	# after every surcharge (Staggered, Hex…), or it could never be played.
	if card.card_id == "exhausted_assault" and player_stats and player_stats.current_mana <= 0:
		mana_cost = 0
	return {"mana": mana_cost, "arash_life": arash_life_cost}

## A refused play: printed, and handed back with a "reason" Main writes to
## the log — a silent refusal reads as a click that did nothing.
func _refuse(reason: String) -> Dictionary:
	print("[DECK] Refused: %s" % reason)
	return { "played": false, "half_tempo": false, "reason": reason }

func play_card(index: int, target, player_node = null, defer_execution: bool = false) -> Dictionary:
	if index < 0 or index >= hand.size():
		print("[DECK] Invalid card index: %d" % index)
		return { "played": false, "half_tempo": false }
	
	var card = hand[index]
	# Timing-safe snapshot for Consecutive Snap: how many uses were complete
	# BEFORE this play (the sticky counter increments later this function).
	card.snap_uses_at_play = card.consecutive_uses

	if card.is_jailed():
		return _refuse("%s is jailed and cannot be played." % card.card_name)

	if card.card_type == Card.CardType.UNPLAYABLE:
		return _refuse("%s is unplayable." % card.card_name)

	if card.card_type == Card.CardType.ENCHANTMENT:
		return _refuse("%s is an Enchantment: it works while it sits in your hand and cannot be played." % card.card_name)

	if card.card_type == Card.CardType.REACTION:
		return _refuse("%s is a Reaction: it triggers on its own and cannot be played." % card.card_name)
	
	var debuff_mgr = null
	if player_node and player_node.has_method("get_debuff_manager"):
		debuff_mgr = player_node.get_debuff_manager()
	
	# Engrave: the card only works from inside an equipped item's card slot.
	if card.requires_engraving and card.slotted_in_item == null:
		return _refuse("%s must be engraved into an equipped item's card slot to be played." % card.card_name)

	# A world state holding the card (the Bastion's shield still in flight).
	if card.world_block_reason() != "":
		return _refuse("%s cannot be played: %s" % [card.card_name, card.world_block_reason()])

	if debuff_mgr:
		_bind_claims(debuff_mgr)
		if debuff_mgr.card_is_locked(card):
			return _refuse("%s is Locked and cannot be played." % card.card_name)
		
		if not debuff_mgr.can_play_cards():
			return _refuse("Cannot play %s — Stunned or Frozen!" % card.card_name)
		
		# Disarm blocks every attack (is_attack(): the Attack shape, and any card
		# tagged attack — an attack-and-spell card like If Pigs Could Fly too,
		# designer 2026-10-30). A disarmed caster can still hurl a pure spell;
		# Silence is its counter.
		if card.is_attack() and not debuff_mgr.can_play_attack_cards():
			return _refuse("Cannot play %s — Disarmed (no attacks)!" % card.card_name)

		# Silence blocks the SPELL school in ANY role — offense (Fireball),
		# defense (Magic Barrier), or support (Lady Luck). What matters is the
		# casting, not what the spell does.
		if card.school == Card.CardSchool.SPELL and not debuff_mgr.can_play_spell_cards():
			return _refuse("Cannot play %s — Silenced (no spells)!" % card.card_name)
	
	# Heavy Swing: only playable when the hand holds nothing but OFFENSIVE cards.
	if card.card_id == "heavy_swing":
		for hc in hand:
			if hc != card and not hc.is_offensive():
				return _refuse("Heavy Swing can only be played when every other card in your hand is Offensive (%s is not)." % hc.card_name)

	var play_cost := compute_play_cost(card, index, target, debuff_mgr, true)
	var mana_cost: int = int(play_cost["mana"])
	var arash_life_cost: int = int(play_cost["arash_life"])

	# Demonic Rage: mana costs use health instead, at the standing
	# 10-mana-per-1-HP exchange rate (mana runs on a x10 scale; HP does not).
	# Wielded Flame of Anor: the mana of the next cards is paid in Burn on
	# the caster instead (never a Maintain card's). It goes before Demonic
	# Rage, which is then neither used nor spent.
	var anor_burn: int = NewCardsG.anor_burn_for(card, player_stats, mana_cost) if debuff_mgr else 0

	var demonic_rage_active = false
	var demonic_rage_hp_cost = maxi(1, ceili(mana_cost / 10.0)) if mana_cost > 0 else 0
	if mana_cost > 0 and anor_burn == 0 and player_node and player_node.has_method("get_buff_manager"):
		var dr_buff_mgr = player_node.get_buff_manager()
		if dr_buff_mgr and dr_buff_mgr.has_demonic_rage():
			demonic_rage_active = true
			# Check if player has enough health (must survive)
			if player_stats and player_stats.current_health <= demonic_rage_hp_cost:
				return _refuse("Demonic Rage: not enough health to pay %d for %s." % [demonic_rage_hp_cost, card.card_name])

	if not demonic_rage_active and anor_burn == 0:
		if player_stats and not player_stats.has_mana(mana_cost):
			return _refuse("Not enough mana for %s: needs %d, you have %d." % [card.card_name, mana_cost, int(player_stats.current_mana)])

	# Health-cost cards (Mind Mend): paid in HP on top of any mana, and the
	# play is refused rather than letting the cost kill you.
	if card.health_cost > 0 and player_stats and player_stats.current_health <= card.health_cost:
		return _refuse("Not enough health for %s: it costs %d health." % [card.card_name, card.health_cost])
	# The Arash life half obeys the same rule: refuse rather than let it kill.
	if arash_life_cost > 0 and player_stats \
			and player_stats.current_health <= arash_life_cost + card.health_cost:
		return _refuse("Not enough health for %s: it needs %d life for the Bow of Arash." % [card.card_name, arash_life_cost])

	# Remember what this play actually cost so a voluntary cancel can give it
	# back exactly (mana normally; health when Demonic Rage footed the bill).
	var mana_paid := 0
	var health_paid := 0
	if anor_burn > 0:
		NewCardsG.anor_pay(player_node, player_stats, debuff_mgr, anor_burn)
		print("[DECK] Wielded Flame of Anor: paid %d Burn instead of %d mana" % [anor_burn, mana_cost])
	elif player_stats and mana_cost > 0:
		if demonic_rage_active:
			# Spend health instead of mana (10 mana = 1 HP)
			var dr_buff_mgr = player_node.get_buff_manager()
			# "Use health instead": the price comes out of HEALTH — armor never
			# soaks it (take_damage let armor eat the whole cost).
			player_stats.take_direct_damage(demonic_rage_hp_cost)
			dr_buff_mgr.consume_demonic_rage()
			health_paid = demonic_rage_hp_cost
			print("[DECK] Demonic Rage: paid %d health instead of %d mana (%d charges left)" % [demonic_rage_hp_cost, mana_cost, dr_buff_mgr.get_buff(Buff.BuffType.DEMONIC_RAGE).charges if dr_buff_mgr.has_demonic_rage() else 0])
		else:
			player_stats.spend_mana(mana_cost)
			mana_paid = mana_cost
	# The health price is a true cost: it ignores armor, and a cancel refunds it.
	if card.health_cost > 0 and player_stats:
		player_stats.take_direct_damage(card.health_cost)
		health_paid += card.health_cost
		print("[DECK] %s: paid %d health" % [card.card_name, card.health_cost])
	# The Bow of Arash's converted half is paid the same way.
	if arash_life_cost > 0 and player_stats:
		player_stats.take_direct_damage(arash_life_cost)
		health_paid += arash_life_cost
		print("[DECK] %s: paid %d life (Bow of Arash)" % [card.card_name, arash_life_cost])

	# Count this fire spell so the next one this cycle is cheaper.
	if card.is_fire_spell:
		fire_spells_this_turn += 1

	# Colored slots (Mauls Sabre): capture what preceded this play for the
	# card's combo checks, then record this play. Any unrelated play breaks
	# the chain — "immediately after" means immediately.
	if inventory:
		for cw in inventory.equipped_weapons:
			if cw != null and cw.slot_colors.size() > 0:
				if card.slotted_in_item == cw:
					card.set_meta("combo_prev_color", cw.last_color_played)
					cw.last_color_played = cw.get_slot_color(card)
				else:
					cw.last_color_played = ""

	var was_half_tempo = next_attack_half_tempo and card.is_attack()  # DEX: attacks only

	# Only an attack spends the proc (a spell is offensive, not an attack:
	# casting one must not waste a pending DEX proc).
	if card.is_attack():
		next_attack_half_tempo = false
		next_attack_mana_discount = 0

	# Preparation chain: consume a charge when utility played. Preparation's
	# own discount waits for the next utility cards whenever they come; the
	# passive "next card" discounts still clear on a non-utility play.
	if prep_utility_discount > 0:
		if card.card_type == Card.CardType.UTILITY:
			prep_utility_charges -= 1
			if prep_utility_charges <= 0:
				prep_utility_discount = 0
				prep_utility_charges = 0
				prep_utility_persist = false
				print("[DECK] Preparation charges depleted")
		elif not prep_utility_persist:
			prep_utility_discount = 0
			prep_utility_charges = 0
			print("[DECK] Preparation chain broken (non-utility played)")
	
	var clumsy_triggered = false
	if debuff_mgr and debuff_mgr.roll_clumsy():
		clumsy_triggered = true
	
	hand.remove_at(index)

	if debuff_mgr:
		# "Until played": the hexes riding this card are paid and gone. A
		# locked card cannot be played, so a lock only ends here when a
		# bypass played it anyway. Released before a Sticky card goes back
		# into the hand, which is a new stay, not the old claim.
		debuff_mgr.release_card_claims(card)
		# Weighted burns a stack on every card (Staggered/Clumsy ride the clock).
		debuff_mgr.on_card_played(card.is_attack(), card.is_offensive())  # Cold bites an offensive card

	var damage_reduction_pct = 0.0
	var self_damage_percent = 0.0
	var buff_mgr = null

	if debuff_mgr:
		damage_reduction_pct = debuff_mgr.get_damage_reduction_percent()
		self_damage_percent = debuff_mgr.get_self_damage_percent()

	if player_node and player_node.has_method("get_buff_manager"):
		buff_mgr = player_node.get_buff_manager()

	if not defer_execution:
		# Killing Rhythm (DEX keystone): fold the armed bonus into this attack, then
		# strip it back off so the card's own bonus_damage isn't permanently changed.
		var dex_flat_bonus = 0
		if card.is_attack() and player_stats:
			dex_flat_bonus = player_stats.consume_pending_dex_bonus_damage()
			if dex_flat_bonus > 0:
				card.bonus_damage += dex_flat_bonus

		card.execute(target, player_stats, self, damage_reduction_pct, self_damage_percent, buff_mgr)

		# Flurry Form (DEX keystone): a proc-empowered attack strikes a second time.
		if was_half_tempo and card.is_attack() \
				and player_stats and player_stats.keystone_dex_twin_strike:
			card.execute(target, player_stats, self, damage_reduction_pct, self_damage_percent, buff_mgr)
			print("[DECK] Flurry Form: second strike!")

		if dex_flat_bonus > 0:
			card.bonus_damage -= dex_flat_bonus

		# Register attack for attack speed counter (DEX proc) - all attack cards count
		# Proc-bonus attacks don't count towards the next cycle
		if card.is_attack() and player_stats and not was_half_tempo:
			player_stats.register_attack()  # DEX attack speed: attacks, not spells
			# Free hand: the 12th attack echoes — the card runs again, free.
			if player_stats.consume_free_hand_echo():
				card.execute(target, player_stats, self, damage_reduction_pct, self_damage_percent, buff_mgr)
				print("[DECK] Free hand echo: %s strikes twice!" % card.card_name)

		if inventory:
			inventory.on_card_played(card)

	# Maintain cards go to the maintained pile instead of discard
	if card.maintain_cost > 0 and card.auto_maintain:
		maintained_cards.append(card)
		if player_stats:
			player_stats.reserve_mana(card.maintain_cost)
		print("[DECK] %s maintained! Reserving %dM. Active maintains: %d" % [card.card_name, card.maintain_cost, maintained_cards.size()])
		maintained_changed.emit()
	# Sticky cards stay in hand until played enough times
	elif card.sticky > 0:
		card.consecutive_uses += 1
		if card.consecutive_uses >= card.sticky:
			# Fully used up - discard
			discard_pile.append(card)
			discards_this_cycle += 1
			card_discarded.emit(card)
			print("[DECK] %s sticky exhausted (%d/%d uses) - discarded" % [card.card_name, card.consecutive_uses, card.sticky])
		else:
			# Put back in hand
			hand.insert(min(index, hand.size()), card)
			print("[DECK] %s sticky (%d/%d uses) - stays in hand" % [card.card_name, card.consecutive_uses, card.sticky])
	elif card.erase_on_play:
		# Erased — removed from the deck entirely the moment it's played (not discarded).
		card_discarded.emit(card)
		erase_counted.emit(card)  # the play animation stands in for the disintegrate
		print("[DECK] %s erased after play." % card.card_name)
	elif card.jail_on_play > 0:
		# Jail-on-play (e.g. Meister of Faustmesser): the card sits in jail for
		# its stated tempo before returning to the discard pile.
		card.jail_time_remaining = card.jail_on_play
		jail_pile.append(card)
		NewCardsA.on_card_jailed(self, card)
		print("[DECK] %s jailed for %d tempo after play." % [card.card_name, card.jail_on_play])
	elif card.is_slotted() and int(card.get_on_self_bonus().get("jail_tempo", 0)) > 0:
		# The Rapid Recurve: cards fired from it are jailed after every play.
		card.jail_time_remaining = int(card.get_on_self_bonus().get("jail_tempo", 0))
		jail_pile.append(card)
		NewCardsA.on_card_jailed(self, card)
		print("[DECK] %s jailed for %d tempo by %s." % [card.card_name, card.jail_time_remaining, card.slotted_in_item.item_name])
	else:
		discard_pile.append(card)
		discards_this_cycle += 1
		card_discarded.emit(card)

	if clumsy_triggered and hand.size() > 0:
		var random_index = randi() % hand.size()
		var discarded_card = hand[random_index]
		hand.remove_at(random_index)
		discard_pile.append(discarded_card)
		discards_this_cycle += 1
		true_discards_this_cycle += 1
		non_play_discard.emit(discarded_card)
		print("[DECK] Clumsy discarded: %s" % discarded_card.card_name)
		# Its hexes and locks leave with it: hand_updated's sweep below.

	hand_updated.emit()

	# Queued play: hold the freed slot for this card's own draw effect until
	# it resolves (released in execute_deferred_card / on cancel).
	if defer_execution:
		reserved_draw_slots += card.get_effect_draw_count()
		if not card in in_flight:
			in_flight.append(card)

	print("[DECK] Played: %s (cost %d mana) | Hand: %d/%d" % [card.card_name, mana_cost, hand.size(), get_hand_cap()])

	card.apply_burden()  # Burden cards get heavier with every play

	return { "played": true, "half_tempo": was_half_tempo, "mana_spent": mana_paid, "health_spent": health_paid }

## Execute a deferred card (called when the resolve tick fires in the ticked tempo system)
func execute_deferred_card(card: Card, target, player_node = null) -> void:
	# The card is resolving: its held hand slots become real again so its own
	# draw effect can use them.
	release_draw_reservation(card)
	var damage_reduction_pct = 0.0
	var self_damage_percent = 0.0
	var buff_mgr = null
	var debuff_mgr = null

	# Co-op ally targeting: when the card targets a (different) player character —
	# e.g. a heal or buff aimed at the partner — the stat/buff/debuff effects must
	# land on that targeted ally, not the caster. Attacks (Enemy target) and self
	# casts (target is the caster) keep the caster's own stats.
	var effect_stats: PlayerStats = player_stats
	var effect_player = player_node
	if target is Player:
		effect_player = target
		if target.has_method("get_stats") and target.get_stats():
			effect_stats = target.get_stats()

	if effect_player and effect_player.has_method("get_debuff_manager"):
		debuff_mgr = effect_player.get_debuff_manager()
	if effect_player and effect_player.has_method("get_buff_manager"):
		buff_mgr = effect_player.get_buff_manager()

	if debuff_mgr:
		damage_reduction_pct = debuff_mgr.get_damage_reduction_percent()
		self_damage_percent = debuff_mgr.get_self_damage_percent()

	# Killing Rhythm (DEX keystone): spend any armed bonus on this attack.
	var dex_flat_bonus = 0
	if card.is_attack() and player_stats:
		dex_flat_bonus = player_stats.consume_pending_dex_bonus_damage()
		if dex_flat_bonus > 0:
			card.bonus_damage += dex_flat_bonus

	# While an ally's card resolves on the partner's stats, every heal it
	# performs is an ally heal (Solemn Independence, Redemption read this).
	var ally_cast: bool = effect_stats != null and effect_stats != player_stats
	if ally_cast:
		effect_stats._ally_cast = true
		PlayerStats.ally_heal_caster = player_stats  # Blood Libation boosts heals Jeremy performs on others
		# Poisoned Blood sits on the caster: their heal on an ally hurts too.
		if player_node and player_node.has_method("get_buff_manager"):
			Card.caster_buff_manager = player_node.get_buff_manager()
	card.execute(target, effect_stats, self, damage_reduction_pct, self_damage_percent, buff_mgr)
	PlayerStats.ally_heal_caster = null

	if dex_flat_bonus > 0:
		card.bonus_damage -= dex_flat_bonus

	# Register attack for attack speed counter (DEX proc): attacks, not spells
	if card.is_attack() and player_stats:
		player_stats.register_attack()
		# Free hand: the 12th attack echoes — the card runs again, free.
		if player_stats.consume_free_hand_echo():
			card.execute(target, effect_stats, self, damage_reduction_pct, self_damage_percent, buff_mgr)
			print("[DECK] Free hand echo: %s strikes twice!" % card.card_name)
	if ally_cast:
		effect_stats._ally_cast = false
		Card.caster_buff_manager = null

	if inventory:
		inventory.on_card_played(card)

	print("[DECK] Deferred card executed: %s" % card.card_name)

## Each Hexed / Locked claims a card in hand (the Card itself — see
## Debuff.affected_card). Ends the claims whose card left the game — a card
## resting in the discard or draw pile or in jail keeps its claim — then
## gives every waiting claim a card: a hex takes a card no hex holds yet,
## stacking onto the least-hexed card only when there are more hexes than
## cards; a lock takes a card no lock holds, preferably one no hex sits on
## either. Only cards in hand are ever claimed. Runs when a debuff lands
## (DebuffManager.apply_debuff) and on every hand change, so nothing sits
## unassigned while a hand exists.
func assign_hexed_locked_cards(debuff_mgr) -> void:
	if debuff_mgr == null:
		return
	_bind_claims(debuff_mgr)
	debuff_mgr.drop_claims_off_deck(self)
	if hand.size() == 0:
		return

	var hex_count := {}  # Card -> hexes riding it
	for c in hand:
		hex_count[c] = 0
	for hex in debuff_mgr.get_hexed_debuffs():
		# A hex resting on a card in a pile has no say in which hand card
		# the next one takes.
		if hex.affected_card != null and hex_count.has(hex.affected_card):
			hex_count[hex.affected_card] += 1
	for hex in debuff_mgr.get_hexed_debuffs():
		if hex.affected_card != null:
			continue
		var fewest: int = hex_count.values().min()
		var pool: Array = hand.filter(func(c): return hex_count[c] == fewest)
		var pick: Card = pool[randi() % pool.size()]
		hex.affected_card = pick
		hex_count[pick] += 1
		print("[DECK] Hexed claims %s" % pick.card_name)

	# With more locks than cards they stack onto shared cards — the hand is
	# simply all locked.
	for lock in debuff_mgr.get_locked_debuffs():
		if lock.affected_card != null:
			continue
		var unlocked: Array = hand.filter(func(c): return not debuff_mgr.card_is_locked(c))
		var unlocked_unhexed: Array = unlocked.filter(func(c): return hex_count[c] == 0)
		var pool: Array = unlocked_unhexed if not unlocked_unhexed.is_empty() \
				else (unlocked if not unlocked.is_empty() else hand)
		var pick: Card = pool[randi() % pool.size()]
		lock.affected_card = pick
		print("[DECK] Locked claims %s" % pick.card_name)

## Lost in the Labyrinth: the hand is shuffled into a random order. Hexes and
## locks belong to their cards, so they ride along to wherever each lands.
func scramble_hand() -> void:
	if hand.size() >= 2:
		hand.shuffle()
		print("[DECK] Lost in the Labyrinth — the hand is scrambled")
	hand_updated.emit()

func apply_dex_proc_bonus() -> void:
	next_attack_half_tempo = true
	next_attack_mana_discount = 20
	print("[DECK] Next attack: HALF TEMPO + 20 mana discount!")

func process_turn() -> void:
	discards_this_cycle = 0
	true_discards_this_cycle = 0
	fire_spells_this_turn = 0
	# (Jail clocks, Erase fuses and timed in-hand tweaks tick per tempo in
	# tick_temp_mods, not per cycle.)

	# Djinn Wishes: every wish held in hand sears its holder once per cycle.
	if player_stats:
		for held in hand:
			if held.held_damage_per_cycle > 0:
				player_stats.take_damage(held.held_damage_per_cycle)
				print("[DECK] %s sears its holder for %d" % [held.card_name, held.held_damage_per_cycle])

func jail_burden_card(index: int) -> bool:
	## Burden relief: jail the card FROM HAND to reset its accumulated burden
	## (keyword: 30 tempo in jail, costs 1m — the 1t is charged by the caller).
	if index < 0 or index >= hand.size():
		return false
	var card = hand[index]
	if not card.has_burden or card.burden_plays <= 0:
		return false
	if player_stats and not player_stats.spend_mana(card.burden_jail_cost_mana):
		return false
	hand.remove_at(index)
	card.jail_burden()  # resets plays + arms the 30-tempo jail timer
	jail_pile.append(card)
	NewCardsA.on_card_jailed(self, card)
	hand_updated.emit()
	print("[DECK] %s jailed to shed its burden" % card.card_name)
	return true

## Whether the player is Glutted right now (main sets it): cards with
## erase_waits_for_glut hold their Erase fuse until it is false.
var glut_active: Callable = Callable()

## The hand as this tempo step began (instance ids; TempoManager's
## tempo_step_began -> begin_tempo_step). A card not in it arrived during the
## step (conjured as a card resolved: a Fire Punch copy, an Ember) and its
## fuse starts on the next step: "Erase 1" is a tempo in your hand, not gone
## the moment it lands. Outside a step (a direct call) every card ticks.
var _erase_hand_seen: Dictionary = {}
var _erase_step_open: bool = false

func begin_tempo_step() -> void:
	_erase_hand_seen.clear()
	for c in hand:
		_erase_hand_seen[c.get_instance_id()] = true
	_erase_step_open = true

func _process_erase_timers(amount: int = 1) -> void:
	## Tick down erase_tempo_remaining on cards with erase_tempo > 0, by the
	## tempo that passed: "Erase 5" erases in 5 tempo, exactly (designer,
	## 2026-12-01; until then fuses fell 5 at each cycle).
	if amount <= 0:
		return
	## A card the player chose keeps its fuse only while it sits in the
	## HAND — a token resting in the draw/discard piles keeps its fuse intact.
	## A negative card (Card.is_negative_card — Lightly Dazed, Minor Wounds)
	## follows the designer's rule for negative card effects instead: its
	## fuse keeps burning in the draw and discard piles too. Jail freezes
	## every fuse. When a card's timer hits 0, permanently remove it.
	var piles = [
		{"pile": hand, "name": "hand"},
		{"pile": draw_pile, "name": "draw pile"},
		{"pile": discard_pile, "name": "discard pile"},
	]
	var changed = false
	for pile_info in piles:
		var pile = pile_info["pile"]
		var in_hand: bool = pile_info["name"] == "hand"
		for i in range(pile.size() - 1, -1, -1):
			var card = pile[i]
			if card.erase_tempo <= 0 or not (in_hand or card.is_negative_card()):
				continue
			if in_hand and _erase_step_open and not _erase_hand_seen.has(card.get_instance_id()):
				continue  # it arrived during this step: its fuse starts on the next

			# Endured Tolerance's fuse waits for the Glut to end.
			if card.erase_waits_for_glut and glut_active.is_valid() and glut_active.call():
				continue
			card.erase_tempo_remaining -= amount
			if card.erase_tempo_remaining > 0:
				continue
			# A scried card burning away off the top of the draw pile takes
			# its reveal with it; the peek still covers the cards beneath.
			if pile_info["name"] == "draw pile":
				if i >= draw_pile.size() - brain_peek_depth:
					brain_peek_depth -= 1
				if peaked_card == card:
					peaked_card = null
			pile.remove_at(i)
			note_erased(card)
			changed = true
			print("[DECK] Erased '%s' from %s (Erase: %d tempo expired)" % [card.card_name, pile_info["name"], card.erase_tempo])
	_erase_step_open = false
	# Also runs the claims sweep: a hex riding an erased card left the game.
	if changed:
		hand_updated.emit()

## Timed in-hand tweaks (Ancestral Aid, Clean Exchange, Keep Them Guessing)
## run out after their exact tempo: main ticks this on every tempo step.
## Jail N is N tempo, to the tempo (designer, 2026-12-01; until then the
## clocks fell 5 at each cycle). A released card goes to the discard pile.
func _process_jail_timers(amount: int = 1) -> void:
	if amount <= 0:
		return
	for i in range(jail_pile.size() - 1, -1, -1):
		var card = jail_pile[i]
		card.jail_time_remaining -= amount
		if card.jail_time_remaining <= 0:
			card.jail_time_remaining = 0
			jail_pile.remove_at(i)
			discard_pile.append(card)
			true_discards_this_cycle += 1
			_emit_spent_to_discard(card)  # released, not discarded
			print("[DECK] Released from jail: %s" % card.card_name)

func tick_temp_mods(amount: int) -> void:
	_process_jail_timers(amount)
	_process_erase_timers(amount)  # Erase N is N tempo, to the tempo (designer, 2026-12-01)
	_process_temp_mods(amount)
	_process_hatch_timers(amount)
	NewCardsD.tick_tithe(self, amount)  # Berserker's Tithe: its 40-tempo clock, in every pile

func _process_hatch_timers(amount: int) -> void:
	## Rat King's Infest: the fuse (Card.hatch_tempo, 5 on the sheet) counts
	## down only while the card sits in the HAND — the sheet's "in 5 tempo, if
	## the infest is still in the player's hand". At zero the card leaves the
	## hand for good and its hatch_handler runs (the king bound the spawner:
	## 2 Wererats beside the holder). Playing it (erase_on_play) or discarding
	## it (discard_card_from_hand erases it) means it is no longer here to tick.
	var hatched: Array = []
	for i in range(hand.size() - 1, -1, -1):
		var card = hand[i]
		if card.hatch_tempo <= 0:
			continue
		card.hatch_tempo_left -= amount
		if card.hatch_tempo_left <= 0:
			hand.remove_at(i)
			hatched.append(card)
	if hatched.is_empty():
		return
	hand_updated.emit()
	for card in hatched:
		note_erased(card)
		print("[DECK] %s hatches!" % card.card_name)
		if card.hatch_handler.is_valid():
			card.hatch_handler.call()

func _process_temp_mods(amount: int = 5) -> void:
	var changed := false
	for card in hand:
		if card.temp_mod_tempo_left > 0:
			card.temp_mod_tempo_left -= amount
			if card.temp_mod_tempo_left <= 0:
				card.clear_timed_mods()  # Clean Exchange's untimed share stays
				changed = true
	if changed:
		hand_updated.emit()

func get_brain_peeked_cards() -> Array[Card]:
	## The revealed top of the draw pile (brain-point peeks), in draw order —
	## element 0 is the very next card. Top of the pile is the array's BACK.
	var out: Array[Card] = []
	var depth = mini(brain_peek_depth, draw_pile.size())
	for i in range(depth):
		out.append(draw_pile[draw_pile.size() - 1 - i])
	return out

func get_draw_pile_size() -> int:
	return draw_pile.size()

func get_discard_pile_size() -> int:
	return discard_pile.size()

## Copies of a card the player owns: every deck pile, maintained cards, and
## every socket in their gear (a socketed copy is still a copy).
func count_copies_in_deck(card_id: String) -> int:
	var n := 0
	for pile in [draw_pile, discard_pile, hand, jail_pile, maintained_cards]:
		for c in pile:
			if c and c.card_id == card_id:
				n += 1
	if inventory and inventory.has_method("get_all_socketed_cards"):
		for c in inventory.get_all_socketed_cards():
			if c and c.card_id == card_id:
				n += 1
	return n

## Mythic cards owned as a group (deck piles + sockets), for the level cap.
func count_mythic_cards() -> int:
	var n := 0
	for pile in [draw_pile, discard_pile, hand, jail_pile, maintained_cards]:
		for c in pile:
			if c and c.get_rarity() == Card.Rarity.MYTHIC:
				n += 1
	if inventory and inventory.has_method("get_all_socketed_cards"):
		for c in inventory.get_all_socketed_cards():
			if c and c.get_rarity() == Card.Rarity.MYTHIC:
				n += 1
	return n

## How many mythic cards the deck may hold: the same per-level allowance as
## mythic items (see Inventory.get_mythic_capacity).
func mythic_card_capacity() -> int:
	if inventory and inventory.has_method("get_mythic_capacity"):
		return inventory.get_mythic_capacity()
	return 0

## Rarity-based copy limit (see Card.MAX_COPIES_BY_RARITY) plus the mythic
## group cap: true when the deck has room for one more copy of this card.
func can_add_copy(card_id: String) -> bool:
	var cap := Card.max_deck_copies(card_id)
	if cap >= 0 and count_copies_in_deck(card_id) >= cap:
		return false
	if Card.CARD_RARITIES.get(card_id, Card.Rarity.COMMON) == Card.Rarity.MYTHIC \
			and count_mythic_cards() >= mythic_card_capacity():
		return false
	return true

func add_card_to_deck_from_id(card_id: String, to_draw_pile: bool = true, ignore_copy_cap: bool = false) -> bool:
	## Creates a card from its ID and shuffles it into the DRAW pile — "shuffle
	## into your deck" always means the draw pile unless a card says "discard
	## pile" (pass to_draw_pile = false for those). `ignore_copy_cap`: the
	## rarity copy limit is a deck-building rule; a card whose own text adds a
	## copy mid-fight (Savage Strike) adds it regardless.
	if not ignore_copy_cap and not can_add_copy(card_id):
		print("[DECK] Copy limit reached for %s (%d max) — not added" % [card_id, Card.max_deck_copies(card_id)])
		return false
	var card = _create_card_from_id(card_id)
	if card:
		if to_draw_pile:
			shuffle_card_into_draw_pile(card)
		else:
			discard_pile.append(card)
		print("[DECK] Added card: %s (to %s)" % [card.card_name, "draw pile" if to_draw_pile else "discard pile"])
		return true
	print("[DECK] WARNING: Sphere grid tried to unlock unknown card: %s" % card_id)
	return false

## Ragnarok (Hide of Garmr): free every jailed card at once. Cards go to the
## hand while it has room; overflow lands in the discard pile (still counts as
## released). `exclude` skips the card doing the releasing — a jail-on-play card
## is already sitting in the jail pile by the time a deferred execute runs.
func release_jailed_to_hand(exclude: Card = null) -> int:
	var released := 0
	for i in range(jail_pile.size() - 1, -1, -1):
		var card = jail_pile[i]
		if card == exclude:
			continue
		jail_pile.remove_at(i)
		card.jail_time_remaining = 0
		released += 1
		if card.linger or hand.size() < get_hand_cap():
			hand.append(card)
			print("[DECK] Ragnarok releases %s to hand" % card.card_name)
		else:
			discard_pile.append(card)
			true_discards_this_cycle += 1
			non_play_discard.emit(card)
			print("[DECK] Ragnarok releases %s — hand full, discarded" % card.card_name)
	if released > 0:
		hand_updated.emit()
	return released

func add_card_to_hand(card: Card, force: bool = false) -> void:
	# Linger cards can exceed hand size; non-linger cards are blocked at capacity.
	# `force` is for a card that was already the player's and is coming back
	# (an Ash Harpy's steal returning on its death): it is never lost to the cap.
	if not force and not card.linger and hand.size() >= get_hand_cap():
		print("[DECK] Hand full, cannot add %s (no Linger)" % card.card_name)
		return
	_apply_conditional_range(card)
	hand.append(card)
	hand_updated.emit()
	print("[DECK] Card added to hand: %s | Hand: %d/%d" % [card.card_name, hand.size(), get_hand_cap()])

func discard_card_from_hand(card: Card) -> bool:
	## Move a specific card from hand to the discard pile (e.g. Shed Weight).
	var idx = hand.find(card)
	if idx < 0:
		return false
	hand.remove_at(idx)
	card.clear_temp_mods()  # in-hand tweaks end on discard
	if card.hatch_tempo > 0:
		# sheet: "the player CAN DISCARD the infest out of hand and the rat
		# production will not carry out." A brood is a token, not a deck
		# card: discarding it erases it rather than banking it in the
		# discard pile to be drawn (and hatch) again later.
		# Still a discard as far as reactions and counters are concerned.
		discards_this_cycle += 1
		card_discarded.emit(card)
		true_discards_this_cycle += 1
		non_play_discard.emit(card)
		note_erased(card)
		hand_updated.emit()
		print("[DECK] %s discarded — the brood is gone" % card.card_name)
		return true
	discard_pile.append(card)
	discards_this_cycle += 1
	card_discarded.emit(card)
	true_discards_this_cycle += 1
	non_play_discard.emit(card)
	hand_updated.emit()
	return true

func trigger_reactions(trigger_type: String) -> Array[Card]:
	var triggered: Array[Card] = []
	for i in range(hand.size() - 1, -1, -1):
		var card = hand[i]
		if card.card_type == Card.CardType.REACTION and card.reaction_trigger == trigger_type:
			# Silence stops spell-school instants (Magic Barrier, Gift from the
			# Phoenix) from firing — the reflex is still a cast.
			if card.school == Card.CardSchool.SPELL and debuff_manager \
					and debuff_manager.has_method("can_play_spell_cards") \
					and not debuff_manager.can_play_spell_cards():
				print("[DECK] Silenced — spell reaction %s cannot fire" % card.card_name)
				continue
			hand.remove_at(i)
			triggered.append(card)
			discard_pile.append(card)
			reaction_triggered.emit(card)
			true_discards_this_cycle += 1
			_emit_spent_to_discard(card)  # an instant fired: spent, not discarded
			print("[DECK] Reaction triggered: %s" % card.card_name)
	if triggered.size() > 0:
		hand_updated.emit()
	return triggered

## Fire one specific reaction card sitting in hand (a timer-driven instant
## like Healthy Bliss, whose copies each keep their own clock). Same
## bookkeeping as trigger_reactions. False when it is not in hand or Silence
## stops a spell instant.
func fire_reaction(card: Card) -> bool:
	var i := hand.find(card)
	if i < 0:
		return false
	if card.school == Card.CardSchool.SPELL and debuff_manager \
			and debuff_manager.has_method("can_play_spell_cards") \
			and not debuff_manager.can_play_spell_cards():
		print("[DECK] Silenced — spell reaction %s cannot fire" % card.card_name)
		return false
	hand.remove_at(i)
	discard_pile.append(card)
	reaction_triggered.emit(card)
	true_discards_this_cycle += 1
	_emit_spent_to_discard(card)  # an instant fired: spent, not discarded
	hand_updated.emit()
	print("[DECK] Reaction triggered: %s" % card.card_name)
	return true

## non_play_discard for a card that was spent or released into the pile, not
## discarded (see non_play_discard_is_spend).
func _emit_spent_to_discard(card: Card) -> void:
	var was := non_play_discard_is_spend
	non_play_discard_is_spend = true
	non_play_discard.emit(card)
	non_play_discard_is_spend = was

## Fire exactly ONE reaction card of the given trigger from hand, jailing it
## for jail_tempo instead of discarding — Polymorph's 25-tempo cooldown, so a
## second copy in hand survives for the next transformation. Returns the fired
## card, or null when none was in hand (or Silence stopped every copy).
func trigger_one_reaction_jailed(trigger_type: String, jail_tempo: int) -> Card:
	for i in range(hand.size()):
		var card = hand[i]
		if card.card_type == Card.CardType.REACTION and card.reaction_trigger == trigger_type:
			if card.school == Card.CardSchool.SPELL and debuff_manager \
					and debuff_manager.has_method("can_play_spell_cards") \
					and not debuff_manager.can_play_spell_cards():
				print("[DECK] Silenced — spell reaction %s cannot fire" % card.card_name)
				continue
			hand.remove_at(i)
			card.jail_time_remaining = jail_tempo
			jail_pile.append(card)
			NewCardsA.on_card_jailed(self, card)
			reaction_triggered.emit(card)
			hand_updated.emit()
			print("[DECK] Reaction triggered: %s (jailed %d tempo)" % [card.card_name, jail_tempo])
			return card
	return null

## Spend a choice instant straight from hand into the discard pile WITHOUT
## counting as a discard (no card_discarded / non_play_discard) — using
## Defensive Sacrifice is spending it, not discarding it, so it must not feed
## its own cane's discard-block rider.
func spend_reaction_from_hand(card: Card) -> void:
	var i = hand.find(card)
	if i < 0:
		return
	hand.remove_at(i)
	discard_pile.append(card)
	reaction_triggered.emit(card)
	hand_updated.emit()
	print("[DECK] %s spent from hand" % card.card_name)

func remove_card_from_all_piles(card: Card) -> bool:
	## Removes a specific card instance from draw pile, hand, discard pile, or jail.
	## Used when enchanting a card into an item.
	for i in range(hand.size() - 1, -1, -1):
		if hand[i] == card:
			hand.remove_at(i)
			hand_updated.emit()
			print("[DECK] Removed '%s' from hand for enchanting" % card.card_name)
			return true

	for i in range(draw_pile.size() - 1, -1, -1):
		if draw_pile[i] == card:
			draw_pile.remove_at(i)
			print("[DECK] Removed '%s' from draw pile for enchanting" % card.card_name)
			return true

	for i in range(discard_pile.size() - 1, -1, -1):
		if discard_pile[i] == card:
			discard_pile.remove_at(i)
			print("[DECK] Removed '%s' from discard pile for enchanting" % card.card_name)
			return true

	for i in range(jail_pile.size() - 1, -1, -1):
		if jail_pile[i] == card:
			jail_pile.remove_at(i)
			print("[DECK] Removed '%s' from jail for enchanting" % card.card_name)
			return true

	for i in range(maintained_cards.size() - 1, -1, -1):
		if maintained_cards[i] == card:
			maintained_cards.remove_at(i)
			if player_stats:
				player_stats.release_mana(card.maintain_cost)
			print("[DECK] Removed '%s' from maintained cards for enchanting" % card.card_name)
			return true

	return false

#region MAINTAINED CARDS (Power / Maintain keyword)
# ============================================
# MAINTAINED CARDS (Power / Maintain keyword)
# ============================================

func get_maintained_cards() -> Array[Card]:
	return maintained_cards

func process_maintained_cards() -> Dictionary:
	## Called each tempo cycle. Processes ongoing effects from maintained cards.
	## Returns a summary of effects applied.
	var result = {"heals": 0, "total_heal": 0, "fountain_self_damage": 0, "fountain_draws": 0, "self_damage": 0}
	for card in maintained_cards:
		match card.card_id:
			"halo":
				result["heals"] += 1
				result["total_heal"] += card.heal_amount
			"fountain_of_life":
				result["fountain_self_damage"] += card.damage
				result["fountain_draws"] += 1
			"cultish_wounds":
				result["self_damage"] += 1
	return result

## Whether a card could be maintained now: its reserve fits under the mana
## the player has left unreserved.
func can_maintain(card: Card) -> bool:
	if card.maintain_cost <= 0:
		return false
	if player_stats == null:
		return true
	return player_stats.get_available_max_mana() >= card.maintain_cost

## Maintain a card the player chose to keep after it resolved (Peshtigo's
## Kiss): it leaves the discard pile for the maintained pile and reserves
## its mana. Returns false when the reserve does not fit.
func maintain_card(card: Card) -> bool:
	if not can_maintain(card):
		return false
	discard_pile.erase(card)
	if not maintained_cards.has(card):
		maintained_cards.append(card)
	if player_stats:
		player_stats.reserve_mana(card.maintain_cost)
	print("[DECK] %s maintained on request. Reserving %dM." % [card.card_name, card.maintain_cost])
	maintained_changed.emit()
	return true

func break_all_maintained_cards() -> void:
	## Discard all maintained cards and release all reserved mana.
	## Called when player's mana drops to 0.
	if maintained_cards.size() == 0:
		return
	print("[DECK] === ALL MAINTAINED CARDS BROKEN ===")
	for card in maintained_cards:
		discard_pile.append(card)
		card_discarded.emit(card)
		print("[DECK] Maintained card discarded: %s (released %dM)" % [card.card_name, card.maintain_cost])
	maintained_cards.clear()
	# Note: PlayerStats already reset maintained_mana to 0 when it emitted the signal
	maintained_changed.emit()

func dismiss_maintained_card(index: int) -> void:
	## Player voluntarily dismisses a maintained card to free up mana.
	if index < 0 or index >= maintained_cards.size():
		return
	var card = maintained_cards[index]
	maintained_cards.remove_at(index)
	discard_pile.append(card)
	card_discarded.emit(card)
	if player_stats:
		player_stats.release_mana(card.maintain_cost)
	print("[DECK] Dismissed maintained card: %s (freed %dM)" % [card.card_name, card.maintain_cost])
	maintained_changed.emit()
#endregion
