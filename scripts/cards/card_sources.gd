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

## card_id -> what grants it, for sources that are not items: the card,
## passive or enemy that puts it in your deck (designer, 2026-12-14: the
## Compendium says just "Granted by: <name>").
const MADE_BY := {
	# Another card.
	"ember": "Rolling Flame",
	"composed_reaction": "Composed Response",
	"energy_ball": "Absorb Essence",
	"savage_strike_copy": "Savage Strike",
	"biscuit": "Risk It",
	"quick_arrow": "Enchanted Quiver",
	"prepare": "Anticipation",
	"minor_wounds": "Reckless Strike",
	"shuriken": "Shuriken Pouch",
	# A passive (the skill tree).
	"basic_attack": "Dominate (Stephen's passive)",
	"endured_tolerance": "Patience is a Virtue (Stephen's passive)",
	"energy_barrier": "Energy Barrier (Cory's passive)",
	"mana_surge": "Mana Surge (Jeremy's passive)",
	"magic_barrier": "A Mage's Favor (Jeremy's passive)",
	"shepherds_mark": "Whispers of the Flock (Jeremy's passive)",
	# An enemy, or the deck itself.
	"paralysis": "the Crypt Crawler",
	"infest": "the Rat King",
	"release_soul": "the Spirit Collector",
	"lightly_dazed": "the Armored Troll",
	"djinn_wish": "the Djinn",
	"heavy_greedy_cheese": "a deck run too thin",
}

## Item fields that name one card.
const _ITEM_FIELDS := ["overdraw_card_id", "overdraw_spell_id", "on_kill_card_id",
	"debuff_removed_conjure_id", "on_self_conjure_on_play_id"]

static var _item_index: Dictionary = {}   # card_id -> [String], built once

## What grants `card_id` — card, passive, enemy and item names — [] for a
## card that is simply found (drops, the shop, a starting deck).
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
			_note(cid, name)
		if item.special_effect == ItemData.SpecialEffect.GRANT_BLINK_CARD:
			_note("blink", name)
		for f in _ITEM_FIELDS:
			_note(str(item.get(f)), name)
		# Level 2 / level 3 changes that bring a card in.
		for lv in [[2, item.level_2_overrides], [3, item.level_3_overrides]]:
			var ov: Dictionary = lv[1]
			for f in ov:
				if f == "granted_card_ids":
					for cid in ov[f]:
						_note(str(cid), "%s (level %d)" % [name, lv[0]])
				elif f in _ITEM_FIELDS:
					_note(str(ov[f]), "%s (level %d)" % [name, lv[0]])
		# A gauntlet skill that puts a card in the hand.
		if item.gauntlet_skill_effect_id == "three_count":
			_note("switch_kick", name)
		# A ring whose card is made in code.
		if item.item_name == "Ring of Nibelung":
			_note("the_nibelung_curse", name)
	_item_index.erase("__built__")
	if _item_index.is_empty():
		_item_index["__built__"] = []  # built, and empty
