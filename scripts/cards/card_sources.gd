class_name CardSources
extends RefCounted

## Where a card comes from when it is not found in drops or the shop
## (designer, 2026-12-03): the card is produced by an item, a skill, another
## card or an enemy. The Compendium's card popup shows it so the player knows
## how the card is reached in the game.
##
## Item sources are read off the items themselves (every field that names a
## card, their level 2 / level 3 changes included), so a new item that
## grants a card shows up here with no edit. Everything else — cards made by
## other cards, passives and enemies — is the table below, kept beside the
## code that makes them. tests/test_card_sources.gd fails if a card that
## never drops has no source.

## card_id -> how it is made, for sources that are not items.
const MADE_BY := {
	# Made by another card.
	"ember": "Card: Rolling Flame puts an Ember in your hand for every card that reaches your discard pile (25 tempo).",
	"composed_reaction": "Card: Composed Response (Overflow 5) adds a Whirling Weapon to your hand on each overflow.",
	"energy_ball": "Card: Absorb Essence gives you an Energy Ball 10 tempo after it is played.",
	"savage_strike_copy": "Card: Savage Strike adds a copy to your discard pile when played.",
	"biscuit": "Card: Risk It (30% chance) gives you a Biscuit.",
	"quick_arrow": "Card: Enchanted Quiver makes a Quick Arrow after each ranged attack while it lasts.",
	"prepare": "Card: Anticipation shuffles a Prepare into your draw pile.",
	"minor_wounds": "Card: Reckless Strike shuffles 2 Minor Wounds into your draw pile.",
	"shuriken": "Card: Shuriken Pouch — your next 3 overflow cards become Shuriken.",
	# Made by a passive (the skill tree).
	"basic_attack": "Passive: Dominate (Stephen, Avenger) — your attack-speed proc gives a free Basic Attack.",
	"endured_tolerance": "Passive: Patience is a Virtue (Stephen, Avenger) — Glut gives you Endured Tolerance.",
	"energy_barrier": "Passive: Energy Barrier (Cory, Monk) — every 3rd time you gain mana (not regen) gives an Energy Barrier.",
	"mana_surge": "Passive: Mana Surge (Jeremy, Evocation) — spending mana quickly on cards gives you a Mana Surge.",
	"magic_barrier": "Passive: A Mage's Favor (Jeremy, Abjurer) — a reroll that changes the outcome gives a Magic Barrier.",
	"shepherds_mark": "Passive: Whispers of the Flock (Jeremy, Shepherd) — healing an ally gives a Shepherd's Mark.",
	# Forced on you by an enemy, or by the deck itself.
	"paralysis": "Enemy: the Crypt Crawler's web puts Webbed in your hand.",
	"infest": "Enemy: the Rat King puts Infest in your hand.",
	"release_soul": "Enemy: the Spirit Collector cages a piece of your soul as Release Soul.",
	"lightly_dazed": "Enemy: the Armored Troll's Smash puts Lightly Dazed in your hand.",
	"djinn_wish": "Enemy: the Djinn grants Wishes.",
	"heavy_greedy_cheese": "Deck: joins your discards when your draw pile runs dry with fewer than 3 cards to shuffle back.",
}

## Item fields that name one card, and what the item does to give it.
const _ITEM_FIELDS := {
	"overdraw_card_id": "conjures it",
	"overdraw_spell_id": "casts it",
	"on_kill_card_id": "on a kill",
	"debuff_removed_conjure_id": "when a debuff leaves you",
	"on_self_conjure_on_play_id": "when a slotted card is played",
}

static var _item_index: Dictionary = {}   # card_id -> [String], built once

## The lines saying where `card_id` comes from: [] for a card that is simply
## found (drops, the shop, a starting deck) and made by nothing.
static func sources(card_id: String) -> Array:
	var out: Array = []
	if MADE_BY.has(card_id):
		out.append(MADE_BY[card_id])
	out.append_array(_items_for(card_id))
	return out

static func _items_for(card_id: String) -> Array:
	if _item_index.is_empty():
		_build_item_index()
	return _item_index.get(card_id, [])

static func _note(card_id: String, line: String) -> void:
	if card_id == "":
		return
	if not _item_index.has(card_id):
		_item_index[card_id] = []
	if not (line in _item_index[card_id]):
		_item_index[card_id].append(line)

static func _build_item_index() -> void:
	_item_index["__built__"] = []
	for item in ItemData.get_all_items():
		var name: String = item.item_name
		for cid in item.granted_card_ids:
			_note(cid, "Item: %s grants it while equipped." % name)
		if item.special_effect == ItemData.SpecialEffect.GRANT_BLINK_CARD:
			_note("blink", "Item: %s grants Blink while equipped." % name)
		for f in _ITEM_FIELDS:
			_note(str(item.get(f)), "Item: %s %s." % [name, _ITEM_FIELDS[f]])
		# Level 2 / level 3 changes that bring a card in.
		for lv in [[2, item.level_2_overrides], [3, item.level_3_overrides]]:
			var ov: Dictionary = lv[1]
			for f in ov:
				if f == "granted_card_ids":
					for cid in ov[f]:
						_note(str(cid), "Item: %s (level %d) grants it while equipped." % [name, lv[0]])
				elif _ITEM_FIELDS.has(f):
					_note(str(ov[f]), "Item: %s (level %d) %s." % [name, lv[0], _ITEM_FIELDS[f]])
		# Gauntlet skills that put a card in the hand.
		match item.gauntlet_skill_effect_id:
			"three_count":
				_note("switch_kick", "Item: %s — Three Count adds Switch Kick after two offensive cards in a row." % name)
		# Rings and the like whose card is made in code, keyed by the item.
		if item.item_name == "Ring of Nibelung":
			_note("the_nibelung_curse", "Item: %s conjures The Nibelung Curse." % name)
	_item_index.erase("__built__")
	if _item_index.is_empty():
		_item_index["__built__"] = []  # built, and empty
