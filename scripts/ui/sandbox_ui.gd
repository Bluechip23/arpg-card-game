class_name SandboxUI
extends CanvasLayer

## Sandbox control panel: a collapsible right-side window that lets the player
## add any card to their hand (sorted by the character it belongs to) and spawn
## any enemy (sorted by the realm/habitat it lives in). All the normal battle
## UI — inventory, stats, buff/debuff bars, enemy inspect pop-ups — keeps
## working alongside it, since sandbox is just the regular battle scene.

signal add_card_requested(card_id: String)
signal spawn_enemy_requested(enemy_type: int)
signal clear_enemies_requested
signal refill_requested
signal add_ally_requested(character_name: String)
signal spawn_summon_requested(summon_id: String)  # one of SUMMON_ORDER's ids
signal grant_passive_requested(option, rank: int)  # SkillTreeData.SkillOption, at this rank (1-15)
signal add_item_requested(item_name: String)
signal enter_boss_room_requested(interior_id: String)  # Boss Simulator: step into a boss room
signal leave_boss_room_requested                       # Boss Simulator: back to the arena

# The boss rooms the simulator can enter (interior id -> what the player sees).
const BOSS_ROOMS := [
	["ratking_lair", "Rat King's Lair", "Sewer — the Rat King, three nests"],
	["boneyard", "The Boneyard", "Graveyard — the Bone Dragon, twelve stones, three diggers"],
	["hellgate", "Hell's Gate", "Caves — Cerberus and Hell's Door (break the door)"],
	["labyrinth", "The Labyrinth", "Underworld — the Inflamed Minotaur, Lost in the Labyrinth"],
	["thanatoshall", "Thanatos's Hall", "Underworld — Thanatos (first pass)"],
	["crucible", "The Crucible", "Underworld — two ifrits round a lava lake (off the Brimstone Rift)"],
	["throne", "Throne of Dis", "Underworld — the court of Dis (off the Citadel of Dis)"],
	["breach", "The Breach", "Underworld — the wardens of the way up (off the Ashen Stair)"],
	["altar", "The Desecrated Altar", "Heaven — a djinn on the altar and its keepers (off the Defiled Sanctum)"],
	["font", "The Sickened Font", "Heaven — two djinn round a fountain gone to bog (off the Gilded Garden)"],
	["belfry", "The Belfry", "Heaven — the keepers of the bell frame (top of the Silent Spire)"],
	["rent", "The Rent", "Heaven — the wardens of the way down (off the Sundered Causeway)"],
	["green", "The Blighted Green", "Earth returned — keepers of all three planes round a burning well (off the Forsaken Hamlet)"],
	["hellmouth", "The Hellmouth", "Earth returned — two ifrits and a fire mage where Hell broke through (off the Smouldering Vale)"],
	["reliquary", "The Fallen Reliquary", "Earth returned — two djinn and the mountains' fliers at Heaven's fallen altar (off the Shattered Basilica)"],
	["confluence", "The Confluence", "Earth returned — the final chamber: boss [TBD], a guard gauntlet for now (top of the Riven Heights)"],
]

# The sandbox's card pool: card_id lists grouped by the character whose kit
# they belong to, matching the canonical cards-and-passives spreadsheet (each
# character owns their full kit; Core / Shared holds only the neutral cards
# everyone can find). The Add Card list shows them by card type instead
# (CARD_TYPE_ORDER, card_category).
const CARD_GROUPS := {
	"Brad": ["approach", "armor_break", "armor_patch", "armored_discipline", "charge", "cover", "down_but_not_out", "give_in", "harden", "heavy_swing", "heroic_leap", "hold_the_line", "hunker_down", "internal_combustion", "life_steal", "life_swap", "living_armor", "morphine", "parry", "poke", "roar", "roll", "savage_strike", "shed_weight", "shield_slam", "smith_thy_soul", "succumb", "taunt", "the_lights_favor", "tower_shield", "turtle_up", "wear_down"],
	"Ryan": ["adrenaline_shot", "anticipation", "blade_barrage", "bloodlust", "elixir", "exacerbate_wounds", "gargle_and_spit", "item_mastery", "lethal_recall", "patience", "poisoned_blood", "premeditated", "preparation", "raged_circulation", "reposition", "shadows", "shuriken", "shuriken_pouch", "understanding", "volatile_mixture"],
	"Stephen": ["barricade", "bottomless_quiver", "collect_arrows", "down_town", "enchanted_quiver", "exhausted_assault", "last_breath", "lead_arrow", "mark", "mixed_bag", "multishot", "quick_arrow", "quick_shot", "reload", "rise", "sky_attack", "sky_fall", "specific_strike", "spirit_arrow", "tighten_string"],
	"Cory": ["absorb_essence", "bob_and_weave", "choke", "consecutive_snap", "defensive_awareness", "energy_ball", "energy_barrier", "exposed_artery", "meditate", "misery_loves_company", "potion_of_continuance", "push", "release_tension", "round_em_up", "swap", "sweeping_disarm", "trip", "vines"],
	"Jeremy": ["best_offense", "biscuit", "communal_donation", "cryonics", "deep_pockets", "demonic_rage", "fireball", "friendship", "god_of_thunder", "harness_lightning", "healthy_bliss", "hope_this_works", "house_money", "if_pigs_could_fly", "lady_luck", "loaded_die", "magic_barrier", "mana_surge", "meister_of_faustmesser", "mirror_mirror", "oops", "prepare", "provider", "risk_it", "shepherds_mark", "snowballs_chance", "spark", "surrounding_ice", "trick_shot", "try_this", "vengeful_shield", "worms_armageddon", "worst_that_could_happen"],
	"Core / Shared": ["blink", "block", "braced_draw", "cultish_wounds", "dagger_throw", "discard", "draw", "empower", "enchantment_attack", "enchantment_defense", "enchantment_mana_regen", "enchantment_movement", "fumbleitis", "lemon_drop", "life_from_resource", "exposing_strike", "fortify_alliance", "fountain_of_life", "gain_mana", "gift_from_the_phoenix", "gulped_potion", "halo", "heal", "healing_potion", "healthy_habit", "lightly_dazed", "minor_wounds", "petey_the_pet_rock", "reckless_strike", "repelled_block", "self_infliction", "shield_of_growth", "shield_ready", "slash", "spider_senses", "thrown_stone"],
	"Summons": ["summon_skeleton", "skeleton_army", "summon_battle_turtle", "turtle_power", "summon_shadow_hound"],  # designer, 2026-10-27
	"New (Nov 11)": ["wraiths_piercer", "pandora_panic", "the_wolfs_howl", "spirit_armor", "ember_heart", "lodestone_field", "wardens_hound", "war_shout", "stone_wheel", "arcane_tide", "clarity", "soul_consumption", "not_so_fast", "spiteful_sting", "pocket_shiv", "slow_and_steady_wins", "self_admission", "reverse_reverse", "foresight", "lunge", "grapple_chain", "back_pedal", "deliberate_arch", "harvest", "momentous_slam", "bastion_battle", "acro_medic", "berserkers_tithe", "internal_sickness", "fan_of_knives", "static_sting", "feint", "cadence", "grit", "spine_release", "ward_of_hallow_glass", "the_ledger", "both_sides_of_the_candle", "thickened_nature", "flames_of_alexandria", "surprise_pick_up", "inspiring_whistle", "stoked_pride"],  # the sheet's 2026-11-11 rows
	"New (Dec 1)": ["generator", "energizer", "blue_lightning", "wet_metal", "shocked_attraction", "polarization", "shared_current", "shock_paralysis", "overload", "shock_absorber", "speed_force", "detonate_flames", "flame_thrower", "extinguish", "cauterize_wound", "ash_to_riches", "wielded_flame_of_anor", "phoenix_whelming", "rolling_flame", "ember", "frozen_joints", "frost_armor", "frostbitten", "shatter", "sculpture"],  # the Shock and Burn cards (designer, 2026-12-01)
}

# The Add Card dropdown (designer, 2026-11-14): cards by type, each card in
# exactly one. "Other" keeps the Enchantments and Unplayables reachable.
const CARD_TYPE_ORDER := ["Spell", "Offensive", "Attack", "Defensive", "Utility", "Instant", "Maintain", "Other"]

## The one Add Card group a card falls in. A card can wear several tags
## (docs/CARD_TAXONOMY.md); the designer's precedence decides: Instant,
## Maintain, Defensive and Utility always win over Spell, Attack and
## Offensive, and Spell or Attack win over plain Offensive.
static func card_category(c: Card) -> String:
	if c.card_type == Card.CardType.REACTION:
		return "Instant"
	if c.card_type == Card.CardType.POWER or c.maintain_cost > 0 or c.auto_maintain:
		return "Maintain"
	if c.card_type == Card.CardType.DEFENSE or c.has_keyword("defense"):
		return "Defensive"
	if c.card_type == Card.CardType.UTILITY or c.has_keyword("utility"):
		return "Utility"
	if c.school == Card.CardSchool.SPELL:
		return "Spell"
	if c.is_attack():
		return "Attack"
	if c.is_offensive():
		return "Offensive"
	return "Other"

# Enemy types grouped by realm/habitat (per STORY.md section 5).
var _enemy_groups: Dictionary = {}
var _enemy_group_order: Array = ["Sewer", "Graveyard", "Cave", "Forest", "Mountains", "Underworld", "Heavens", "Generic"]

var _panel: PanelContainer = null
var _toggle: Button = null
# Add Card and Add Passive share one player/character dropdown and swap between
# two tabs in the same slot.
var _char_dd: OptionButton = null
var _tab_card_btn: Button = null
var _tab_passive_btn: Button = null
var _active_tab: int = 0  # 0 = Add Card, 1 = Add Passive
var _card_list: VBoxContainer = null
var _card_scroll: ScrollContainer = null
var _passive_list: VBoxContainer = null
var _passive_rank_row: HBoxContainer = null
var _passive_rank: SpinBox = null
var _passive_scroll: ScrollContainer = null
var _enemy_realm_dd: OptionButton = null
var _enemy_list: VBoxContainer = null
var _item_type_dd: OptionButton = null
var _item_list: VBoxContainer = null

const ITEM_TYPE_ORDER := ["Helms", "Chests", "Belts", "Boots", "Gauntlets", "Weapons", "Shields", "Quivers", "Rings", "Other"]
var _ally_dd: OptionButton = null
var _summon_dd: OptionButton = null

# Every summoned ally the game has, for the Summon row: [id, what the list shows].
# Main places each beside the player the way its card / item / passive would.
const SUMMON_ORDER := [
	["card_skeleton", "Skeleton (card)"],
	["shadow_hound", "Shadow Hound"],
	["battle_turtle", "Battle Turtle"],
	["bone_skeleton", "Skeleton (item)"],
	["spirit", "Spirit"],
	["golem", "Golem"],
	["specter", "Specter (Seance)"],
	["frankenstein", "Frankenstein"],
	["wolf", "Wolf"],
	["penguin", "Sanguine (penguin)"],
	["bull_worm", "Bull Worm"],
]
var _ally_btn: Button = null
var _boss_status: Label = null       # "In: <room>" while inside a boss room
var _boss_restart_btn: Button = null
var _boss_leave_btn: Button = null
var _in_boss_room_id: String = ""
var _boss_picker: Control = null
var _open: bool = false

const CHARACTER_ORDER := ["Brad", "Ryan", "Stephen", "Cory", "Jeremy"]

# Cached skill trees per character (built lazily for the passive picker).
var _trees: Dictionary = {}
# The card pool sorted into CARD_TYPE_ORDER (built lazily): type -> [card_id].
var _cards_by_type: Dictionary = {}
# The shared dropdown lists card types on the Card tab and characters on the
# Passive tab; each tab keeps its own pick.
var _tab_pick: Array[int] = [0, 0]


func _ready() -> void:
	layer = 90
	_build_enemy_groups()
	_build_ui()
	# The menus' Emerald Sanctum look, before _keep_in_width measures buttons.
	EmeraldTheme.dress_layer(self)
	_refresh_enemy_list()
	_set_tab(0)  # start on the Add Card tab
	_keep_in_width()


## Nothing in the panel may be wider than the panel: a dropdown otherwise
## sizes itself to its longest entry and shoves the panel off the right edge
## of the screen (its Spawn buttons with it).
func _keep_in_width() -> void:
	for c in _panel.find_children("*", "Control", true, false):
		if c is OptionButton:
			c.fit_to_longest_item = false
			c.clip_text = true
		elif c is Button:
			# A clipped button can shrink to nothing: one that doesn't fill
			# its row (Spawn, Restart...) keeps the width its text needs.
			var natural: float = c.get_combined_minimum_size().x
			c.clip_text = true
			if not (c.size_flags_horizontal & Control.SIZE_EXPAND):
				c.custom_minimum_size.x = maxf(c.custom_minimum_size.x, natural)


func _tree_for(char_name: String) -> SkillTreeData:
	if _trees.has(char_name):
		return _trees[char_name]
	var tree: SkillTreeData = null
	match char_name:
		"Brad": tree = SkillTreeData.create_brad_tree()
		"Ryan": tree = SkillTreeData.create_ryan_tree()
		"Stephen": tree = SkillTreeData.create_stephen_tree()
		"Cory": tree = SkillTreeData.create_cory_tree()
		"Jeremy": tree = SkillTreeData.create_jeremy_tree()
	_trees[char_name] = tree
	return tree


func _build_enemy_groups() -> void:
	var E := Enemy.EnemyType
	_enemy_groups = {
		"Sewer": [E.WERERAT, E.ARCHER_RAT, E.SLUDGE, E.PIPE_CRAWLER, E.SEWER_CROC, E.RAT_KING, E.SWARM],
		"Graveyard": [E.SKELETON, E.ZOMBIE, E.WEREWOLF, E.TREASURE_BUNNY, E.VAMPIRE, E.NECROMANCER, E.BONE_DRAGON, E.SPIRIT_COLLECTOR, E.GRAVE_TITAN, E.CRYPT_CRAWLER, E.SCREECHER, E.CONSUMED],
		"Cave": [E.ARMORED_TROLL, E.FIRE_GOBLIN_SOLDIER, E.FIRE_GOBLIN_MAGE, E.FIRE_GOBLIN_SHAMAN],
		"Forest": [E.GIANT_BEAVER, E.MINI_BEAR, E.LARGE_BEAR, E.WOLF, E.COYOTE, E.BUGBEAR, E.INFECTED_HUNTER, E.GIANT_HAWK, E.TREANT, E.ICE_MAGE, E.FIRE_MAGE, E.SPARK_MAGE, E.AIR_MAGE, E.EARTH_MAGE, E.HYDRA],
		"Mountains": [E.WEREGOAT, E.WYVERN, E.ROC, E.ICE_TROLL, E.SNOW_WRAITH, E.GRANITE_COLOSSUS, E.WHITE_MANTICORE, E.SABERTOOTH],
		"Underworld": [E.CERBERUS, E.SUCCUBUS, E.DEMON, E.IFRIT, E.MIND_EATER, E.SPECTER, E.MAGMA_SPIDER, E.PIT_FIEND, E.ASH_HARPY, E.INFLAMED_MINOTAUR],
		"Heavens": [E.CHERUB, E.DJINN, E.CORRUPTED_ARCHANGEL],
		"Generic": [E.MINION, E.ELITE, E.BOSS],
	}


func _pretty(id_or_enum) -> String:
	var s := str(id_or_enum)
	s = s.replace("_", " ")
	var words := s.split(" ")
	var out := ""
	for w in words:
		if w.length() > 0:
			out += w[0].to_upper() + w.substr(1).to_lower() + " "
	return out.strip_edges()


func _enemy_name(t: int) -> String:
	return _pretty(Enemy.EnemyType.keys()[t])


# =============================================================
# UI CONSTRUCTION
# =============================================================

func _build_ui() -> void:
	_toggle = Button.new()
	_toggle.text = "≡ Sandbox"
	_toggle.add_theme_font_size_override("font_size", 14)
	add_child(_toggle)
	# Sits LEFT of the battle-log column (which spans x -200..-8 on $UI) so
	# the log toggle underneath this CanvasLayer stays clickable in sandbox.
	_toggle.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toggle.offset_left = -328.0
	_toggle.offset_top = 44.0
	_toggle.offset_right = -208.0
	_toggle.offset_bottom = 76.0
	_toggle.pressed.connect(_on_toggle)

	_panel = PanelContainer.new()
	add_child(_panel)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.09, 0.09, 0.13, 0.96)
	st.border_width_left = 2
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.border_width_right = 2
	st.border_color = Color(0.4, 0.55, 0.7)
	st.corner_radius_top_left = 6
	st.corner_radius_bottom_left = 6
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 10
	st.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", st)
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.offset_left = -300.0
	_panel.offset_top = 82.0
	_panel.offset_right = -8.0
	# Stretch to the bottom of the screen — the panel now holds four sections.
	_panel.anchor_bottom = 1.0
	_panel.offset_bottom = -8.0
	_panel.visible = false

	# The whole panel scrolls when the window is short, so no section — or the
	# utility buttons at the bottom — is ever cut off screen.
	var outer_scroll := ScrollContainer.new()
	outer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(outer_scroll)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	outer_scroll.add_child(vbox)

	var title := Label.new()
	title.text = "SANDBOX"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	vbox.add_child(title)

	# ---- Add Card / Add Passive (tabbed, one shared player dropdown) ----
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	vbox.add_child(tab_row)
	_tab_card_btn = Button.new()
	_tab_card_btn.text = "Add Card"
	_tab_card_btn.toggle_mode = true
	_tab_card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_card_btn.pressed.connect(func(): _set_tab(0))
	tab_row.add_child(_tab_card_btn)
	_tab_passive_btn = Button.new()
	_tab_passive_btn.text = "Add Passive"
	_tab_passive_btn.toggle_mode = true
	_tab_passive_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_passive_btn.pressed.connect(func(): _set_tab(1))
	tab_row.add_child(_tab_passive_btn)

	# One shared dropdown drives whichever tab is active: card types on the
	# Card tab, characters on the Passive tab (filled by _fill_dropdown).
	_char_dd = OptionButton.new()
	_fill_dropdown()
	_char_dd.item_selected.connect(func(i):
		_tab_pick[_active_tab] = i
		_refresh_active_tab())
	vbox.add_child(_char_dd)

	# Add Card list.
	_card_scroll = ScrollContainer.new()
	_card_scroll.custom_minimum_size = Vector2(0, 180)
	_card_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_card_scroll)
	_card_list = VBoxContainer.new()
	_card_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_list.add_theme_constant_override("separation", 2)
	_card_scroll.add_child(_card_list)

	# Add Passive: the rank to grant at (1-15) — the passive's real level, so
	# the tray, tooltips and the effect itself all read it.
	_passive_rank_row = HBoxContainer.new()
	var rank_lbl := Label.new()
	rank_lbl.text = "Rank"
	rank_lbl.add_theme_font_size_override("font_size", 12)
	_passive_rank_row.add_child(rank_lbl)
	_passive_rank = SpinBox.new()
	_passive_rank.min_value = 1
	_passive_rank.max_value = PlayerStats.PASSIVE_MAX_LEVEL
	_passive_rank.value = 1
	_passive_rank.tooltip_text = "The passive's level when granted (1-%d). Granting again sets it to this rank." % PlayerStats.PASSIVE_MAX_LEVEL
	_passive_rank_row.add_child(_passive_rank)
	vbox.add_child(_passive_rank_row)

	# Add Passive list (same slot, shown when the Passive tab is active).
	_passive_scroll = ScrollContainer.new()
	_passive_scroll.custom_minimum_size = Vector2(0, 180)
	_passive_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_passive_scroll)
	_passive_list = VBoxContainer.new()
	_passive_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_passive_list.add_theme_constant_override("separation", 2)
	_passive_scroll.add_child(_passive_list)

	vbox.add_child(HSeparator.new())

	# ---- Spawn Enemy section ----
	vbox.add_child(_header("Spawn Enemy"))
	_enemy_realm_dd = OptionButton.new()
	for g in _enemy_group_order:
		_enemy_realm_dd.add_item(g)
	_enemy_realm_dd.item_selected.connect(func(_i): _refresh_enemy_list())
	vbox.add_child(_enemy_realm_dd)
	var enemy_scroll := ScrollContainer.new()
	enemy_scroll.custom_minimum_size = Vector2(0, 130)
	enemy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(enemy_scroll)
	_enemy_list = VBoxContainer.new()
	_enemy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_enemy_list.add_theme_constant_override("separation", 2)
	enemy_scroll.add_child(_enemy_list)

	vbox.add_child(HSeparator.new())

	# ---- Add Ally section (for testing ally-targeting cards) ----
	vbox.add_child(_header("Add Ally"))
	var ally_row := HBoxContainer.new()
	ally_row.add_theme_constant_override("separation", 6)
	vbox.add_child(ally_row)
	_ally_dd = OptionButton.new()
	_ally_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for n in CHARACTER_ORDER:
		_ally_dd.add_item(n)
	ally_row.add_child(_ally_dd)
	_ally_btn = Button.new()
	_ally_btn.text = "Spawn"
	_ally_btn.pressed.connect(func():
		add_ally_requested.emit(CHARACTER_ORDER[_ally_dd.selected]))
	ally_row.add_child(_ally_btn)

	vbox.add_child(HSeparator.new())

	# ---- Summon section: any summoned ally, beside the player ----
	vbox.add_child(_header("Summon"))
	var summon_row := HBoxContainer.new()
	summon_row.add_theme_constant_override("separation", 6)
	vbox.add_child(summon_row)
	_summon_dd = OptionButton.new()
	_summon_dd.name = "SummonDropdown"
	_summon_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry in SUMMON_ORDER:
		_summon_dd.add_item(entry[1])
	summon_row.add_child(_summon_dd)
	var summon_btn := Button.new()
	summon_btn.name = "SummonButton"
	summon_btn.text = "Spawn"
	summon_btn.pressed.connect(func():
		spawn_summon_requested.emit(SUMMON_ORDER[_summon_dd.selected][0]))
	summon_row.add_child(summon_btn)

	vbox.add_child(HSeparator.new())

	# ---- Add Item section (helms, boots, gauntlets, weapons, the lot) ----
	vbox.add_child(_header("Add Item"))
	_item_type_dd = OptionButton.new()
	for label in ITEM_TYPE_ORDER:
		_item_type_dd.add_item(label)
	_item_type_dd.item_selected.connect(func(_i): _refresh_item_list())
	vbox.add_child(_item_type_dd)
	var item_scroll := ScrollContainer.new()
	item_scroll.custom_minimum_size = Vector2(0, 150)
	item_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(item_scroll)
	_item_list = VBoxContainer.new()
	_item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_list.add_theme_constant_override("separation", 2)
	item_scroll.add_child(_item_list)
	_refresh_item_list()

	vbox.add_child(HSeparator.new())

	# ---- Boss Fights (the Boss Simulator) ----
	vbox.add_child(_header("Boss Fights"))
	_boss_status = Label.new()
	_boss_status.text = "In the arena."
	_boss_status.add_theme_font_size_override("font_size", 12)
	_boss_status.add_theme_color_override("font_color", Color(0.6, 0.6, 0.66))
	_boss_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_boss_status)
	for room in BOSS_ROOMS:
		var btn := Button.new()
		btn.clip_text = true  # long names never widen the panel
		btn.text = room[1]
		btn.tooltip_text = room[2]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 12)
		btn.add_theme_color_override("font_color", Color(1.0, 0.75, 0.45))
		var rid: String = room[0]
		btn.pressed.connect(func(): enter_boss_room_requested.emit(rid))
		vbox.add_child(btn)
	var boss_row := HBoxContainer.new()
	boss_row.add_theme_constant_override("separation", 6)
	vbox.add_child(boss_row)
	_boss_restart_btn = Button.new()
	_boss_restart_btn.text = "Restart fight"
	_boss_restart_btn.tooltip_text = "Reload this boss room from scratch (your hand, items and stats stay as they are)"
	_boss_restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_restart_btn.pressed.connect(func():
		if _in_boss_room_id != "":
			enter_boss_room_requested.emit(_in_boss_room_id))
	boss_row.add_child(_boss_restart_btn)
	_boss_leave_btn = Button.new()
	_boss_leave_btn.text = "Back to arena"
	_boss_leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_leave_btn.pressed.connect(func(): leave_boss_room_requested.emit())
	boss_row.add_child(_boss_leave_btn)
	_boss_restart_btn.visible = false
	_boss_leave_btn.visible = false
	vbox.add_child(HSeparator.new())

	# ---- Utility buttons ----
	var clear_btn := Button.new()
	clear_btn.text = "Clear All Enemies"
	clear_btn.pressed.connect(func(): clear_enemies_requested.emit())
	vbox.add_child(clear_btn)
	var refill_btn := Button.new()
	refill_btn.text = "Refill Health & Mana"
	refill_btn.pressed.connect(func(): refill_requested.emit())
	vbox.add_child(refill_btn)


func _refresh_item_list() -> void:
	## Rebuild the Add Item list for the selected type. Every discovered item
	## appears; clicking a row gives the item (equips, or stores when full).
	if not _item_list:
		return
	for c in _item_list.get_children():
		c.queue_free()
	var want = ITEM_TYPE_ORDER[_item_type_dd.selected] if _item_type_dd else "Helms"
	var rows: Array = []
	for it in ItemData.get_all_items():
		var bucket := "Other"
		match it.item_type:
			ItemData.ItemType.HELM: bucket = "Helms"
			ItemData.ItemType.CHEST: bucket = "Chests"
			ItemData.ItemType.BELT: bucket = "Belts"
			ItemData.ItemType.BOOTS: bucket = "Boots"
			ItemData.ItemType.GAUNTLETS: bucket = "Gauntlets"
			ItemData.ItemType.WEAPON:
					# Shields get their own shelf — they are a build, not a sidearm.
					bucket = "Shields" if it.weapon_subtype == ItemData.WeaponSubtype.SHIELD else "Weapons"
			ItemData.ItemType.QUIVER: bucket = "Quivers"
			ItemData.ItemType.RING: bucket = "Rings"
		if bucket == want:
			rows.append(it)
	rows.sort_custom(func(a, b):
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		return a.item_name < b.item_name)
	for it in rows:
		var btn := Button.new()
		btn.clip_text = true  # long names never widen the panel
		btn.text = "%s  (%s)" % [it.item_name, ["Common", "Rare", "Legendary", "Mythic"][it.rarity]]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 12)
		btn.add_theme_color_override("font_color", it.get_rarity_color())
		var nm: String = it.item_name
		btn.pressed.connect(func(): add_item_requested.emit(nm))
		_item_list.add_child(btn)

func set_boss_room(interior_id: String, room_name: String) -> void:
	## Called by Main when the sandbox boots inside a boss room: the panel
	## shows which fight this is and offers Restart / Back.
	_in_boss_room_id = interior_id
	if _boss_status:
		_boss_status.text = "In: %s" % room_name if interior_id != "" else "In the arena."
		_boss_status.add_theme_color_override("font_color",
			Color(1.0, 0.85, 0.5) if interior_id != "" else Color(0.6, 0.6, 0.66))
	if _boss_restart_btn:
		_boss_restart_btn.visible = interior_id != ""
	if _boss_leave_btn:
		_boss_leave_btn.visible = interior_id != ""

func is_in_boss_room() -> bool:
	return _in_boss_room_id != ""

func show_boss_picker() -> void:
	## Test > Boss Simulator: a centred "which fight?" card over the arena.
	## Picking a room enters it with every sandbox tool; "Stay here" keeps
	## the arena (the Boss Fights section of the panel does the same later).
	_close_boss_picker()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	_boss_picker = dim
	var card := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.09, 0.09, 0.13, 0.98)
	st.border_width_left = 2
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.border_width_right = 2
	st.border_color = Color(1.0, 0.7, 0.4)
	st.corner_radius_top_left = 8
	st.corner_radius_top_right = 8
	st.corner_radius_bottom_left = 8
	st.corner_radius_bottom_right = 8
	st.content_margin_left = 18
	st.content_margin_right = 18
	st.content_margin_top = 14
	st.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", st)
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.custom_minimum_size = Vector2(460, 0)
	card.offset_left = -230
	card.offset_right = 230
	card.offset_top = -170
	dim.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)
	var title := Label.new()
	title.text = "BOSS SIMULATOR"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1.0, 0.8, 0.5))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var blurb := Label.new()
	blurb.text = "Pick a fight. Every sandbox tool works inside it: add cards, items and passives, edit stats in the character panel (I), spawn an ally. The room is always fresh and nothing is written to a save."
	blurb.add_theme_font_size_override("font_size", 12)
	blurb.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(blurb)
	for room in BOSS_ROOMS:
		var btn := Button.new()
		btn.clip_text = true  # long names never widen the panel
		btn.text = "%s  —  %s" % [room[1], room[2]]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 13)
		btn.add_theme_color_override("font_color", Color(1.0, 0.75, 0.45))
		var rid: String = room[0]
		btn.pressed.connect(func():
			_close_boss_picker()
			enter_boss_room_requested.emit(rid))
		col.add_child(btn)
	var stay := Button.new()
	stay.text = "Stay in the arena"
	stay.add_theme_font_size_override("font_size", 12)
	stay.pressed.connect(_close_boss_picker)
	col.add_child(stay)

func _close_boss_picker() -> void:
	if _boss_picker and is_instance_valid(_boss_picker):
		_boss_picker.queue_free()
	_boss_picker = null

func is_menu_open() -> bool:
	## Main keeps clicks off the battlefield while the boss picker is up.
	return _boss_picker != null and is_instance_valid(_boss_picker)

func mark_ally_added() -> void:
	## Called by Main once an ally is on the field — only one ally is supported.
	if _ally_btn:
		_ally_btn.disabled = true
		_ally_btn.text = "Added"


func _set_tab(tab: int) -> void:
	## Switch between the Add Card and Add Passive tabs (they share the player
	## dropdown and the list slot).
	_active_tab = tab
	_fill_dropdown()
	if _tab_card_btn:
		_tab_card_btn.button_pressed = (tab == 0)
		_tab_card_btn.add_theme_color_override("font_color",
			Color(1.0, 0.95, 0.7) if tab == 0 else Color(0.6, 0.6, 0.66))
	if _tab_passive_btn:
		_tab_passive_btn.button_pressed = (tab == 1)
		_tab_passive_btn.add_theme_color_override("font_color",
			Color(1.0, 0.95, 0.7) if tab == 1 else Color(0.6, 0.6, 0.66))
	if _card_scroll:
		_card_scroll.visible = (tab == 0)
	if _passive_scroll:
		_passive_scroll.visible = (tab == 1)
		if _passive_rank_row:
			_passive_rank_row.visible = (tab == 1)
	_refresh_active_tab()


func _fill_dropdown() -> void:
	if not _char_dd:
		return
	_char_dd.clear()
	for g in (CARD_TYPE_ORDER if _active_tab == 0 else CHARACTER_ORDER):
		_char_dd.add_item(g)
	_char_dd.select(_tab_pick[_active_tab])


func _refresh_active_tab() -> void:
	if _active_tab == 0:
		_refresh_card_list()
	else:
		_refresh_passive_list()


func _refresh_passive_list() -> void:
	if not _passive_list:
		return
	for c in _passive_list.get_children():
		c.queue_free()
	var char_name: String = CHARACTER_ORDER[_char_dd.selected] if _char_dd else "Brad"
	var tree := _tree_for(char_name)
	if tree == null:
		var note := Label.new()
		note.text = "No passives for %s." % char_name
		note.add_theme_font_size_override("font_size", 12)
		note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.66))
		_passive_list.add_child(note)
		return
	var seen := {}
	for row in tree.rows:
		for opt in row.options:
			if opt.option_type != SkillTreeData.OptionType.PASSIVE:
				continue
			if seen.has(opt.name):
				continue
			seen[opt.name] = true
			var btn := Button.new()
			btn.clip_text = true  # long names never widen the panel
			btn.text = "L%d  %s" % [row.level, opt.name]
			btn.tooltip_text = opt.description
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.add_theme_font_size_override("font_size", 12)
			btn.pressed.connect(func(): grant_passive_requested.emit(opt, int(_passive_rank.value) if _passive_rank else 1))
			_passive_list.add_child(btn)


func _header(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.85, 0.82, 0.6))
	return l


func _refresh_card_list() -> void:
	if not _card_list:
		return
	for c in _card_list.get_children():
		c.queue_free()
	var group: String = CARD_TYPE_ORDER[_char_dd.selected]
	for card_id in _cards_of_type(group):
		var btn := Button.new()
		btn.clip_text = true  # long names never widen the panel
		btn.text = _pretty(card_id)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): add_card_requested.emit(card_id))
		_card_list.add_child(btn)


## The pool's cards of one Add Card type, alphabetical by name.
func _cards_of_type(type_name: String) -> Array:
	if _cards_by_type.is_empty():
		for t in CARD_TYPE_ORDER:
			_cards_by_type[t] = []
		for owner in CARD_GROUPS:
			for cid in CARD_GROUPS[owner]:
				var c := Card.create_by_id(cid)
				if c == null:
					continue
				var cat := card_category(c)
				if not _cards_by_type[cat].has(cid):
					_cards_by_type[cat].append(cid)
		for t in _cards_by_type:
			_cards_by_type[t].sort_custom(func(a, b): return _pretty(a) < _pretty(b))
	return _cards_by_type.get(type_name, [])


func _refresh_enemy_list() -> void:
	if not _enemy_list:
		return
	for c in _enemy_list.get_children():
		c.queue_free()
	var realm: String = _enemy_group_order[_enemy_realm_dd.selected]
	for t in _enemy_groups[realm]:
		var btn := Button.new()
		btn.clip_text = true  # long names never widen the panel
		btn.text = _enemy_name(t)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): spawn_enemy_requested.emit(t))
		_enemy_list.add_child(btn)


func _on_toggle() -> void:
	_open = not _open
	_panel.visible = _open
	_toggle.text = "≡ Sandbox ▸" if _open else "≡ Sandbox"


func open() -> void:
	_open = true
	if _panel:
		_panel.visible = true
