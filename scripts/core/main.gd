class_name Main
extends Node3D

## Main game scene - turn-based card ARPG

const MeshUtil = preload("res://scripts/shared/mesh_util.gd")
const CameraPan = preload("res://scripts/shared/camera_pan.gd")
const KeywordBoxes = preload("res://scripts/ui/keyword_boxes.gd")

@onready var deck_manager: DeckManager = $DeckManager
@onready var buff_bar: BuffBarUI = $UI/BuffBar
@onready var draw_timer: DrawTimer = $DrawTimer
@onready var grid_manager: GridManager = $GridManager
@onready var move_dialog: MoveConfirmDialog = $MoveConfirmDialog
@onready var point_to_prove_dialog: PointToProveDialog = $PointToProveDialog
@onready var character_panel: CharacterPanel = $CharacterPanel
@onready var enemy_spawner: EnemySpawner = $EnemySpawner
@onready var gauntlet_skills_container: HBoxContainer = $UI/GauntletSkillsContainer
@onready var aoe_indicator: AOEIndicator = $AOEIndicator
@onready var debuff_bar: DebuffBarUI = $UI/DebuffBar
@onready var hand_container: Control = $UI/HandArea/HandContainer
var draw_label: Label = null     # re-pointed at the pile buttons in _setup_deck_info_vertical
var _draw_count_label: Label = null   # the draw pile's card count, bottom-left of its button
var discard_label: Label = null
var _draw_pile_btn: Button = null       # left draw pile button (for its tooltip)
var _pile_passive_icon: PilePassiveIcon = null  # Cory's gauntlet-mana / Jeremy's ring-double clock beside the pile
var _hand_info_btn: Button = null       # small ⓘ button beside the hand icon
var _hand_info_popup: PanelContainer = null  # hand size / overflow info popup
var _hand_info_vbox: VBoxContainer = null    # popup content (rebuilt on refresh)
var _discard_pile_btn: Button = null    # right discard pile button (for its tooltip)
@onready var peaked_label: Label = $UI/PeakedLabel
@onready var tempo_label: Label = $UI/TempoContainer/TempoLabel
@onready var tempo_bar: ProgressBar = $UI/TempoContainer/TempoBar
@onready var player: Player = $Player
@onready var tempo_manager: TempoManager = $TempoManager
@onready var overflow_manager: OverflowManager = $OverflowManager
@onready var manifest_ui: ManifestUI = $UI/ManifestUI
@onready var overflow_ui: OverflowUI = $UI/OverflowUI
@onready var help_panel: HelpPanel = $HelpPanel
@onready var quiver_ui: QuiverUI = $UI/QuiverUI
@onready var sphere_grid_ui: SphereGridUI = $SphereGridUI
@onready var skill_tree_ui: SkillTreeUI = $SkillTreeUI
@onready var sphere_inventory: SphereInventory = $SphereInventory
@onready var range_indicator: RangeIndicator = $RangeIndicator
var move_path_cursor: MovePathCursor = null  # Hover cursor + route dots for right-click movement

var dungeon_manager: DungeonManager = null
var unit_tracker: UnitTrackerUI = null
var enemy_inspect_ui = null          # EnemyInspectUI (preloaded; untyped to avoid class-cache dependency)
var quest_manager: QuestManager = null
var progression_triggers: ProgressionTriggers = null
var chest_loot_ui: ChestLootUI = null
var olorin: OlorinTutorial = null
var waypoint_mgr: WaypointManager = null
# First-room tutorial: the first rat of the story drops the Bladed Doughnut.
# Olorin points it out; claiming it opens the quest "A Mythic Find" (show it
# to Olorin in town, then have the Blacksmith meld it down).
var _pending_doughnut_drop: bool = false
# Act-mythic pity layer: a mythic rolled on this kill (DropRates), waiting to
# be injected into the enemy's loot pile.
var _pending_mythic_item: ItemData = null
# The Dojo (town's training hall, interior id "dojo"): four dummies to hit
# and heal, a reset button, draggable HP/mana. Nothing done here persists —
# the progression and quest state the player walked in with are handed
# straight back to town on exit (see _setup_dojo / _travel_to_town).
var dojo_mode: bool = false
var _dojo_entry_progression: Dictionary = {}
var _dojo_entry_quest_state: Dictionary = {}
var _dojo_entry_deck_state: Dictionary = {}
var _dojo_allies: Array = []   # ally dummies (Player instances wearing the dog sheet)
var _dojo_bar_drag: String = ""  # "hp" / "mana" while the mouse drags a stat bar
var _summoned_worms: Array = []  # Worm's Armageddon: Alaskan Bull Worm allies
const SummonedWormScript = preload("res://scripts/battle/summoned_worm.gd")
var _frankensteins: Array = []   # ITS ALIVE!!!!!: Frankensteins Monster allies
var _corpses: Array = []         # {cell: Vector2i, position: Vector3} left by dead enemies, for resurrection
var _fire_spots: Array = []      # Elemental Trail Blazers: {cell, tempo, damage, node}
var _bullet_casings: Array = []  # Chewbaccas Bandolier: {cell, tempo, damage, node}
var _berry_bushels: Array = []   # Crops (Shepherds Crook): {cell, node} — last until an ally eats them
var _purge_cycle_accum: int = 0  # Horned Nasal Helm: cycles banked toward the next auto-purge
var _wolves: Array = []          # Gauntlets of Dungeon Mastering: summoned wolves
var _penguin = null              # Nine Ruins of Sanguine: the blood penguin (one at a time)
const PenguinScript = preload("res://scripts/battle/sanguine_penguin.gd")
const WolfScript = preload("res://scripts/battle/summoned_wolf.gd")
const SpecterScript = preload("res://scripts/battle/summoned_specter.gd")
var _specters: Array = []        # Seance: specters raised on empty tiles
var _last_aim_world = null       # the tile a point-targeted card was aimed at
var _resolving_aim = null        # that tile, carried to the point card's resolution (_apply_card_world_effects)
var _smoke_zones: Array = []     # smoke bomb: {position, tempo}
var _skeletons: Array = []       # Sack of Bone Arrows: raised skeletons (cap 3)
const SkeletonScript = preload("res://scripts/battle/summoned_skeleton.gd")
var _spirit_bows: Array = []     # Bow of Budding Blasts: maintained spirit bow + budded turrets
const SpiritBowScript = preload("res://scripts/battle/spirit_bow_summon.gd")
var _mark_zones: Array = []      # Territorial Mark: {cells: Array[Vector2i], tempo, nodes}
var _fire_webs: Array = []       # Magma Spider's Fire Web: {owner, cells, nodes, inside_tempo: {player id: tempo}}
var _flame_zones: Array = []     # Peshtigo's Kiss: {cells: Array[Vector2i], card: Card, nodes}
var _maintain_prompt: CanvasLayer = null  # "Maintain X?" question after a card that may be kept
var _clones: Array = []          # Draupnir: duplicates of the bearer (live until killed — no battle-end cleanup)
const CloneScript = preload("res://scripts/battle/summoned_clone.gd")
var _wraiths: Array = []         # The Precious: the hostile hunters, on the field only during shadow form
var _draupnir_spawn_frame: int = -1  # frame of the last clone spawn (Jeremy's doubled fire lands the same frame)
var _harnessed_reentry: bool = false # guard: the Harnessed Sun's +2 burn must not amplify itself
var _phoenix_singed_this_play: bool = false # Phoenix Feather: backlash fires once per play, not per burn source
var last_poison_bomb_hits: Array = []  # The enemies the last Poison Bomb poisoned (Mad Scientist's poison riders land on them)
var _three_count_cd: int = 0     # Mits of Chingiz: cycles until 3 count can fire again
var _offensive_streak: int = 0   # consecutive offensive cards played (3 count)
var _cuffs_cycle_accum: int = 0  # Cuffs of Current: cycles banked toward the next free draw
var _spiked_armor_accum: int = 0 # Spiked Mitts: armor gained banked toward the next thorns grant
const FrankensteinScript = preload("res://scripts/battle/frankensteins_monster.gd")
var minimap_tab_ui: MinimapTabUI = null
var player2_ui: Player2UI = null
var current_world_level: int = 1

# Interior the player is currently inside ("" = overworld). e.g. "cave_0"
var current_interior_id: String = ""
## Boss rooms (the Rat King's Lair) are entered from inside another interior;
## leaving one returns to that parent interior, at the lair's door.
var parent_interior_id: String = ""
## Boss rules: buffs and debuffs ride into a boss room with the player
## (handed over by _enter_interior, put back by _restore_carried_statuses).
var carried_statuses: Dictionary = {}
var boss_room_mode: bool = false   # inside a boss room (sealed until the boss dies)
var _labyrinth_tempo: int = 0      # the Labyrinth: raw tempo toward the next Lost in the Labyrinth (every 25)
var _labyrinth_lost_shown: bool = false  # whether the hand is currently rendered in the curse's left-to-right order
var _rat_nests: Array = []         # the lair's nest structures (Enemy, RAT_NEST)
var _gravestones: Array = []       # the Boneyard's stones: [{cell: Vector2i, enemy: Enemy or null}]
var _grave_diggers_left: int = 0   # diggers still in the crypt
var _active_digger: Enemy = null   # the one digger out at a time
# When returning from an interior, respawn at that site's entrance
var return_from_interior_id: String = ""

# Global waypoint discovery tracking (persists across world transitions)
# Each entry: { "world": int, "target": String, "display_name": String }
var discovered_waypoints: Array = []

# Chest open state tracking (persists across world transitions)
# Key: "world_<level>_chest_<index>", Value: true
var opened_chests: Dictionary = {}

# Quest state that persists across world transitions
# { "kill_counts": { "Wererat": 3, ... }, "accepted_ids": ["olorin_kill_wererats"], "completed_ids": [] }
var quest_state: Dictionary = {}

# Player progression that persists across world transitions
# Contains: player_stats snapshot, skill_tree object, sphere_grid object, sphere inventory data
var player_progression: Dictionary = {}

# Waypoint teleport menu state
var _waypoint_menu_panel: PanelContainer = null
var _waypoint_menu_visible: bool = false

# Minimap UI
var _minimap_panel: PanelContainer = null
var _minimap_texture_rect: TextureRect = null
var _minimap_image: Image = null
## Left edge of the stat bars and the status rows under them.
const STATUS_LEFT: float = 8.0
const MINIMAP_PIXEL_SCALE: int = 4

# Tab menu (quest log / map)
var _tab_menu_panel: PanelContainer = null
var _tab_menu_visible: bool = false
var _tab_menu_current_tab: int = 0  # 0=map, 1=quest log, 2=card inventory, 3=tutorials
var _tab_tutorials_container: VBoxContainer = null
var _tab_quest_container: VBoxContainer = null
var _tab_map_container: VBoxContainer = null
var _tab_map_texture_rect: TextureRect = null
var _tab_card_inv_container: VBoxContainer = null

# Card animation tracking
var _prev_hand_card_ids: Array[String] = []  # Card IDs from last hand update

# Enemy loot drops lying on the ground, waiting to be picked up.
# Each entry: {"node": Node3D, "cell": Vector2i, "loot": Dictionary}
var _loot_drops: Array = []
var _loot_tooltip: PanelContainer = null
var _loot_tooltip_label: Label = null

# Chest loot modal state
var _chest_modal: PanelContainer = null
var _chest_modal_open: bool = false
var _chest_modal_contents: Dictionary = {}


var battle_log_label: RichTextLabel = null
var battle_log_panel: PanelContainer = null
var _battle_log_toggle_btn: Button = null
var _battle_log_minimized: bool = false
const BATTLE_LOG_MAX_LINES: int = 150

const OnSelfRulesScript = preload("res://scripts/progression/on_self_rules.gd")
const GauntletSkillUIScene = preload("res://scenes/cards/gauntlet_skill_ui.tscn")
const CardUIScene = preload("res://scenes/cards/card_ui.tscn")
# Preloaded so main.gd doesn't depend on these newer class_names being present
# in Godot's global class cache (avoids "Could not find type" on first run).
const SandboxUIScript = preload("res://scripts/ui/sandbox_ui.gd")
const FireTileSpriteScript = preload("res://scripts/effects/fire_tile_sprite.gd")  # fire-tile VFX (preloaded: no class-cache dependency)
const FireWallSpriteScript = preload("res://scripts/effects/fire_wall_sprite.gd")  # the Shaman's own wall strip
const HudIconBarScript = preload("res://scripts/ui/hud_icon_bar.gd")
const EnemyInspectUIScript = preload("res://scripts/ui/enemy_inspect_ui.gd")
const HandSlotsScript = preload("res://scripts/cards/hand_slots.gd")

# Hand cards bind to the number row (1..9, 0) so WASD is free for movement.
const CARD_KEYS = [
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5,
	KEY_6, KEY_7, KEY_8, KEY_9, KEY_0,
]

var selected_card_index: int = -1
var _basic_attack_pending: bool = false  # Attack button armed — next enemy click swings
var _pending_enemy_pick: Dictionary = {}  # a resolved card waiting for the player to choose its enemy (Life Swap)
# Targeted gauntlet skill armed — next click picks its target. Its circle
# shows a green outline while armed.
var _pending_gauntlet_skill: ItemData = null:
	set(value):
		_pending_gauntlet_skill = value
		_refresh_gauntlet_armed_outline()

# Gauntlet skills that need a target picked by clicking (like cards do).
const ENEMY_TARGET_GAUNTLET_SKILLS := ["power_grip", "rage_strike", "worldsplitter",
	"worldsplitter_awakened", "zeet", "slice", "lethal_poke", "fan_save", "coming_in"]
# Melee strikes among them: the clicked enemy must be adjacent (~1.5 tiles).
const MELEE_GAUNTLET_SKILLS := ["power_grip", "rage_strike", "worldsplitter",
	"worldsplitter_awakened", "slice", "lethal_poke"]
const POINT_TARGET_GAUNTLET_SKILLS := ["suck"]
var current_character: CharacterData = null
var starting_character: CharacterData = null
var player2_character: CharacterData = null
var is_multiplayer: bool = false
var sandbox_mode: bool = false      # Free-play arena launched from the Sandbox menu
var boss_sim_pick: bool = false     # Boss Simulator: open the sandbox on the boss-room picker
var sandbox_ui = null                # SandboxUI (preloaded; untyped to avoid class-cache dependency)
# Ally interaction: right-clicking the co-op partner opens a small menu whose
# "Trade" entry opens the two-pane trade window (items + gold, both ways).
var trade_ui = null                  # TradeUI (created lazily on first trade)
var _ally_menu: PopupMenu = null     # right-click context menu on the partner
var _ally_menu_target: Player = null
var hud_icon_bar = null              # HudIconBar — top-right icon bar (character / EXP / quest / help)
var _quest_notify: bool = false      # A quest was added/updated/completed since last opened
var passive_display_container: GridContainer = null  # right-side tray of PassiveBoxUI boxes (3 rows of 4)
var _passive_info: Dictionary = {}   # passive_id -> {name, archetype, description}, built lazily from the skill trees

# Active fire walls (Fire Goblin Shaman). Each: {tiles, damage, burn, moves_left, visuals}.
var _fire_walls: Array = []

# Forest hazards & climbing (see DungeonManager forest features).
const TREE_CANOPY_Y := 2.0          # height the player rests at while up a tree
const BEAR_TRAP_DAMAGE := 7         # to anything that steps on a sprung trap…
const BEAR_TRAP_BEAR_DAMAGE := 10   # …but bears take extra
const DART_TRAP_DAMAGE := 5         # hunters' tripwire dart volley
const WEB_TRAP_DAMAGE := 5          # cave spiked spiderwebs (also snares)
const WALL_DART_DAMAGE := 6         # building wall dart shooters
var _climbed_tree_tile: Vector2i = Vector2i(-1, -1)  # tree the player is currently up, or (-1,-1)

# Player 2 state
var _p2_player: Player = null  # The co-op partner's on-grid character (own stats/figure)
# Co-op control: which character TAB is driving. `player`/`deck_manager` always
# point at the active one; _p1_* hold the original Player 1 references.
var _active_index: int = 0
var _p1_player: Player = null
var _p1_deck_manager: DeckManager = null
var _p2_deck_manager: DeckManager = null
# Co-op "lock in movement": queued moves per player index, executed together by
# the on-screen "Move Players" button so simultaneous movement shares tempo.
var _locked_moves: Dictionary = {}        # index -> {"pos": Vector3, "spaces": int}
var _locked_move_markers: Dictionary = {} # index -> Node3D ghost marker
var _move_players_button: Button = null
var _batch_moving: bool = false           # True while a locked-in batch is moving
var _batch_pending: int = 0               # How many batched movers are still in motion
# Co-op "lock in card": like locked movement, playing a card in co-op offers
# Play Now / Lock In / Cancel. Locked cards wait (no tempo, still in hand) until
# the on-screen "Play Cards" button fires them all together.
var _locked_cards: Array = []             # [{"card": Card, "target", "owner": int}]
var _play_cards_button: Button = null
var _card_confirm_panel: PanelContainer = null
var _card_confirm_label: Label = null
var _pending_card_target = null           # target captured while the dialog is up
var _pending_card: Card = null
var _pending_card_aim = null              # a point card's tile, locked at the aiming click
var _card_play_confirmed: bool = false    # bypass flag: dialog already answered
# Co-op defeat: a player at 0 HP is "downed" but the fight continues; only when
# BOTH are downed is it a defeat. A downed player can be revived by healing.
var _downed: Dictionary = {0: false, 1: false}
var _co_op_defeated: bool = false
var _downed_markers: Dictionary = {}      # index -> Label3D "DOWNED" tag
# These four are created by Player2UI but stored on Main so its hover/preview
# handlers can reach them. The hand/deck open-state and list containers live in
# Player2UI itself (do not re-add them here).
var _p2_hand_panel: PanelContainer = null
var _p2_hand_card_preview: PanelContainer = null
var _p2_deck_panel: PanelContainer = null
var _p2_deck_card_preview: PanelContainer = null

# Deck list + Manage Deck panels. Built here so the HUD deck button can bind
# to it before _ready adds it under Main.
var _deck_panels: DeckPanels = DeckPanels.new()

# The maintained-cards panel. Built here so the status-row icon can bind to
# it before _ready adds it under Main.
var _maintained_list: MaintainedList = MaintainedList.new()

## Menu windows (pile viewers, the maintained list, deck panels, loot, the
## card-confirm box...) live on their own canvas layer ABOVE the HUD, so no
## HUD piece added later — the passive tray, the status rows — can sit over
## a window the player is using. The character panel is its own layer (100)
## and stays above these.
const WINDOW_LAYER := 50
var _window_layer: CanvasLayer = null

func window_layer() -> CanvasLayer:
	if _window_layer == null or not is_instance_valid(_window_layer):
		_window_layer = CanvasLayer.new()
		_window_layer.name = "Windows"
		_window_layer.layer = WINDOW_LAYER
		EmeraldTheme.dress_layer(_window_layer)  # its windows wear Emerald Sanctum
		add_child(_window_layer)
	return _window_layer
var maintained_icon: MaintainedIconUI = null
var jailed_icon: JailedIconUI = null
var soul_mourning_icon: SoulMourningIconUI = null
var _mana_reserve_tip: ManaReserveTooltip = null

# Shared Draw / Discard / Jail pile contents popup. Built here so the pile
# buttons can bind to it before _ready adds it under Main.
var _pile_popup: PilePopup = PilePopup.new()
var hand_card_preview: PanelContainer = null
var _hand_hover_id: int = 0
var pending_sky_falls: Array = []  # [{position: Vector3, damage: int, tempo_remaining: int}]
var pending_absorb_essences: Array = []  # [{total_damage: int, tempo_remaining: int}]
# Generic delayed-effect scheduler (per-tempo). Cards that fire after a delay
# (spark, patience, succumb, adrenaline_shot, …) push a captured Callable here.
var _delayed_effects: Array = []  # [{remaining: int, callback: Callable, label: String}]
var _misery_active: bool = false  # Misery Loves Company: next AOE spreads debuffs
var _friendship_linked: bool = false  # Friendship: P1/P2 share healing and split damage
var glut_tempo_remaining: int = 0  # When > 0, player cannot play cards

# Ticked tempo system state
var _pending_resolve_queue: Array[Dictionary] = []  # [{card, target, data}] — sequential card queue

# Tick tempo bar UI (20 vertical bars showing tick progress)
var _tick_bar_rects: Array[ColorRect] = []    # The 20 vertical bar ColorRects
var _tick_bar_label: Label = null             # Label showing "Tick X/Y" text
var _tick_speed_buttons: Array[Button] = []   # Speed-tier arrows on the tempo bar

# Tick speed tiers, selectable right on the tempo counter. Forward (fast
# forward) arrows are faster than normal, rewind arrows slower; one ▶ is
# normal 1.0× speed. "secs" is seconds per tick (TempoManager.tick_speed).
const TICK_SPEED_TIERS := [
	{"label": "◀◀", "mult": 0.5, "secs": 3.0},
	{"label": "◀", "mult": 0.75, "secs": 2.0},
	{"label": "▶", "mult": 1.0, "secs": 1.5},
	{"label": "▶▶", "mult": 2.0, "secs": 0.75},
	{"label": "▶▶▶", "mult": 4.0, "secs": 0.375},
]
var _tick_bar_card_name_label: Label = null   # Label showing current card name

# Action queue dropdown (▾ beside the tick bar label): lists queued actions;
# entries whose ticks haven't started carry a red ✕ to cancel them.
const ACTION_QUEUE_MAX_ROWS: int = 15
var _queue_toggle_btn: Button = null
var _queue_panel: PanelContainer = null
var _queue_list: VBoxContainer = null
var _queue_open: bool = false

# Pause system
var _is_paused: bool = false
var _pause_button: Button = null

var barricade_obstacles: Array = []  # [{node: Node3D, health: int}] (the pack's fallen log)
var active_pillars: Array = []  # [{node: Node3D, position: Vector3, tempo_remaining: int}]
var _card_ui_instances: Array = []  # one CardUI per hand group (parallel to _hand_groups)
var _current_hand_hover_index: int = -1

# Persistent hand-slot layer: identical cards stack under one lettered play
# button, and a slot keeps its letter until the last copy leaves hand — playing
# a card never re-letters the others (see HandSlots). _hand_groups is the
# rendered view, one entry per occupied slot:
#   {slot:int, cards:Array[Card], rep:Card, card_ui:CardUI}
var _hand_slots = HandSlotsScript.new()
var _hand_groups: Array = []
# Pending quiver card play state
var _block_button: Button = null
var _attack_button: Button = null
var _attack_damage_label: Label = null  # Red basic-attack damage beside the sword
var _attack_tempo_label: Label = null   # "5T (n)" tempo/proc readout
var _rack_button: Button = null         # Brad's War Rack swap (free on cooldown / paid)
# Basic (auto) attack baseline: flat damage before the STR modifier, so early
# swings never feel like pure chip damage. STR still scales on top of this.
var _flash_button: Button = null        # bolt + pool count display (60% of the row)
var _flash_move_button: Button = null   # boots: toggle spending flash on movement
var _flash_move_sparkle: SparkleBorder = null  # gold cycling border while the toggle is on
var _flash_block_button: Button = null  # duck: 3 flash → 2 block
var _flash_proc_button: Button = null   # daggers: 5 flash → 1 attack-speed tick
var _brain_button: Button = null        # brain + pool count display (60% of the row)
var _brain_peek_button: Button = null   # eye: escalating cost → reveal next draw-pile card
var _brain_draw_button: Button = null   # card+: escalating cost → draw a card
var _brain_draw_cost_label: Label = null  # small price badge on the draw button's corner
var _action_vbox: VBoxContainer = null  # bottom-left action column (draw/attack/block + wait|pause row)

# Stat bar UI references
var _hp_bar: Range = null
var _mana_bar: Range = null
var _xp_bar: Range = null
var _hp_bar_label: Label = null
var _mana_bar_label: Label = null
var _carry_bar: Range = null
var _carry_bar_label: Label = null
var _level_badge_label: Label = null  # "Lvl: X" beside the XP bar
var _mana_regen_drop_label: Label = null  # number inside the mana-regen raindrop
var _armor_shield_label: Label = null     # armor value inside the shield beside the HP bar
var _unerring_bar: Range = null      # the grey half-height bar under HP: unerring armor / cap
var _last_hp_ratio: float = 1.0             # previous health fraction (below-50% reactions fire on the crossing)
var _unerring_bar_label: Label = null
var _pending_quiver_card: Card = null
var _pending_quiver_index: int = -1
var _pending_quiver_target_type: String = ""

# Communal Donation UI state
var _donation_panel: PanelContainer = null
var _donation_slider: HSlider = null
var _donation_amount_label: Label = null
var _donation_ally_container: VBoxContainer = null
var _donation_active: bool = false
var _donation_ally_sliders: Array = []  # [{slider: HSlider, label: Label, name: String}]

# Lethal Recall: track the last instant card played and its target for replay
var _last_played_card: Card = null
var _last_played_target = null

# Camera state. The view angle is FIXED (CameraView: top-down three-quarter,
# north up) — the old left-drag orbit is gone because the top-down pack art
# is drawn for one viewpoint. Only the focus and the zoom distance move.
var _camera_focus: Vector3 = Vector3(10, 0, 6)  # Center of the 20x12 grid
var _camera_yaw: float = CameraView.YAW      # Locked; kept for the WASD basis
var _held_move := HeldMoveKeys.new()          # WASD keys held down: keep walking
var _camera_pitch: float = CameraView.PITCH  # Locked
var _camera_distance: float = CameraView.ZOOM_DEFAULT  # Zoom: screen pixels per texel (1..4)
## Player-driven scroll away from the follow focus (left-drag or arrow
## keys). Cleared whenever the camera re-centres on a moving character.
var _camera_pan: Vector3 = Vector3.ZERO
var _camera_panning: bool = false
const CAMERA_ZOOM_MIN: float = CameraView.ZOOM_MIN
const CAMERA_ZOOM_MAX: float = CameraView.ZOOM_MAX
const CAMERA_ZOOM_STEP: float = 1.0
const CAMERA_PAN_KEY_STEP: float = 2.0  # world units per arrow-key tap
const CAMERA_PAN_LIMIT: float = 14.0    # how far the view may scroll from the character

#region LOW-RES WORLD RENDER
# ============================================
# LOW-RES WORLD RENDER (Secret-of-Mana pixel look)
# The 3D battle renders at WORLD_RES inside a SubViewport and is
# nearest-upscaled to the window; UI CanvasLayers stay full resolution.
# ============================================

# The world renders at full resolution: the pack art is scaled by whole
# pixels through the camera's texel scale (CameraView), never by a viewport
# downscale — a half-res world put every texel on 1.4 screen pixels.
const WORLD_SHRINK := 1
var _world_viewport: SubViewport = null
var _world_container: SubViewportContainer = null
var _world_camera: Camera3D = null


#endregion
#region WORLD RENDER VIEWPORT
func _setup_world_viewport() -> void:
	var cam := $Camera3D as Camera3D
	var layer := CanvasLayer.new()
	layer.name = "WorldRenderLayer"
	layer.layer = -100
	add_child(layer)
	var svc := SubViewportContainer.new()
	svc.name = "WorldViewportContainer"
	# stretch + stretch_shrink is the canonical low-res setup: the container
	# sizes the SubViewport to container_size / shrink and scales the result
	# back up. (Setting sv.size manually is futile — stretch overrides it.)
	svc.stretch = true
	svc.stretch_shrink = WORLD_SHRINK
	svc.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(svc)
	var sv := SubViewport.new()
	sv.name = "WorldViewport"
	sv.world_3d = get_viewport().find_world_3d()
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.physics_object_picking = false
	svc.add_child(sv)
	_world_viewport = sv
	_world_container = svc
	# The UI stretches with the window (fractional canvas_items), but the
	# world must not: it renders at the screen's real pixels instead
	# (_fit_world_viewport) and the camera re-frames whenever that changes.
	_fit_world_viewport()
	get_viewport().size_changed.connect(_fit_world_viewport)
	svc.resized.connect(_update_camera, CONNECT_DEFERRED)
	# The scene camera moves into the SubViewport; the root viewport is left
	# without an active 3D camera so the world only renders low-res.
	cam.get_parent().remove_child(cam)
	sv.add_child(cam)
	cam.current = true
	_world_camera = cam
	# World text is mirrored at full resolution (WorldLabelOverlay): the
	# half-res world render would smear every Label3D.
	var labels := WorldLabelOverlay.new()
	labels.name = "WorldLabelOverlay"
	labels.setup(self, world_to_screen)
	add_child(labels)


## Style guide §3: one global light, upper-left 45°, no engine-cast shadows
## (all contact shadows are discrete blob quads).
func _unify_lighting() -> void:
	var light := get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if light:
		light.rotation_degrees = Vector3(-45, -30, 0)
		light.shadow_enabled = false
	# The void beyond the arena reads as a dark olive ground haze instead of
	# pure black — SoM frames are never empty (VERIFY_PASS2 item 9).
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and we.environment:
		we.environment.background_mode = Environment.BG_COLOR
		we.environment.background_color = Color8(26, 28, 20)


## The camera that renders the 3D world (lives inside the world SubViewport).
func get_world_camera() -> Camera3D:
	if _world_camera and is_instance_valid(_world_camera):
		return _world_camera
	return get_viewport().get_camera_3d()


## Size the world render to the screen's real pixels. The root viewport is
## the 1280×720-based UI space, drawn `s` times bigger; the world container
## sits on a layer scaled by 1/s and is s times the UI size, so one world
## pixel lands on exactly one screen pixel at any window size.
func _fit_world_viewport() -> void:
	if _world_container == null:
		return
	# Per axis: with the expanding aspect the two scales can differ by a hair.
	var s := get_viewport().get_final_transform().get_scale()
	if s.x <= 0.0 or s.y <= 0.0:
		s = Vector2.ONE
	var layer := _world_container.get_parent() as CanvasLayer
	if layer:
		layer.scale = Vector2.ONE / s
	_world_container.position = Vector2.ZERO
	_world_container.size = (get_viewport().get_visible_rect().size * s).round()


## Ratio between the world viewport's pixels and root-viewport (UI) pixels:
## the screen scale, since the world renders at real screen pixels.
func _world_scale_ratio() -> Vector2:
	var ui := get_viewport().get_visible_rect().size
	if _world_viewport and _world_viewport.size.x > 0 and ui.x > 0.0 and ui.y > 0.0:
		return Vector2(_world_viewport.size) / ui
	return Vector2.ONE


## Mouse position mapped into the low-res world viewport's coordinates.
## Tests (headless has no real cursor) set this to aim at a world-viewport
## pixel; left at (-1, -1) in play.
var mouse_override := Vector2(-1, -1)

func _world_mouse_position() -> Vector2:
	if mouse_override.x >= 0.0:
		return mouse_override
	return get_viewport().get_mouse_position() * _world_scale_ratio()


## Project a world position to FULL-RES screen coordinates (for UI overlays).
func world_to_screen(world_pos: Vector3) -> Vector2:
	var cam := get_world_camera()
	if cam == null:
		return Vector2.ZERO
	var ratio := _world_scale_ratio()
	var p := cam.unproject_position(world_pos)
	if ratio.x <= 0.0 or ratio.y <= 0.0:
		return p
	return p / ratio


#endregion
#region READY & CORE WIRING
func _ready() -> void:
	# Extracted UI panels: constructed at declaration so buttons can bind to
	# them, wired to Main first thing, added under it where their UI used to
	# be built (so their panels keep their draw order).
	_pile_popup.main = self
	_maintained_list.main = self
	_deck_panels.main = self
	PlayerStats.incoming_mitigation_hook = _cover_mitigation
	call_deferred("_sync_bastion_flag")  # a shield still in flight from the last area
	_setup_world_viewport()
	_unify_lighting()
	# Initialize extracted managers
	progression_triggers = ProgressionTriggers.new()
	progression_triggers.init(self)
	add_child(progression_triggers)

	chest_loot_ui = ChestLootUI.new()
	chest_loot_ui.init(self)
	add_child(chest_loot_ui)

	olorin = OlorinTutorial.new()
	olorin.init(self)
	add_child(olorin)

	waypoint_mgr = WaypointManager.new()
	waypoint_mgr.init(self)
	add_child(waypoint_mgr)

	minimap_tab_ui = MinimapTabUI.new()
	minimap_tab_ui.init(self)
	add_child(minimap_tab_ui)

	player2_ui = Player2UI.new()
	player2_ui.init(self)
	add_child(player2_ui)

	NewCardsB.connect_main(self)  # sheet batch B; ahead of _on_hand_updated on purpose
	Card.elixir_heal_party = _elixir_heal_party  # Elixir: converted poison heals the caster's side
	deck_manager.hand_updated.connect(_on_hand_updated)
	deck_manager.deck_shuffled.connect(_on_deck_shuffled)
	deck_manager.greedy_cheese_added.connect(func(_c): add_battle_log(
		"Your thin discard reshuffled — a Heavy Greedy Cheese joins your discard pile.", Color(1.0, 0.8, 0.3)))
	deck_manager.card_peaked.connect(_on_card_peaked)
	deck_manager.card_discarded.connect(_on_card_discarded)
	deck_manager.non_play_discard.connect(_on_non_play_discard)
	# Visual-only: cards leaving the hand get their exit animations (tube-suck
	# into the discard pile / instant spin) before the hand UI rebuilds.
	deck_manager.card_discarded.connect(_animate_card_discard)
	deck_manager.reaction_triggered.connect(_animate_card_instant)
	deck_manager.reaction_triggered.connect(_arm_lethal_recall)
	deck_manager.reaction_triggered.connect(func(c): progression_triggers._trigger_skill_tree_on_instant(c))
	deck_manager.reaction_triggered.connect(_slotted_instant_fired)  # Boot Holsters
	# Phoenix Feather: an instant firing is a play of its own — its Burn singes anew.
	deck_manager.reaction_triggered.connect(_phoenix_new_play)
	deck_manager.card_drawn.connect(_on_card_drawn_sphere_passive)
	# Endured Tolerance's Erase fuse waits while the player is Glutted.
	deck_manager.glut_active = func() -> bool: return glut_tempo_remaining > 0
	deck_manager.overflow_triggered.connect(_on_overflow_triggered)
	tempo_manager.tempo_threshold_reached.connect(_on_tempo_threshold_reached)
	tempo_manager.tempo_changed.connect(_on_tempo_changed)
	tempo_manager.tempo_advanced.connect(_on_tempo_advanced)
	tempo_manager.card_resolved.connect(_on_card_tick_resolved)
	tempo_manager.card_started.connect(_on_card_ticks_started)
	tempo_manager.ticking_finished.connect(_on_ticking_finished)
	draw_timer.turn_ended.connect(_on_turn_ended)
	manifest_ui.manifest_card_clicked.connect(_on_manifest_card_clicked)
	quiver_ui.quiver_card_targeting_selected.connect(_on_quiver_card_targeting_selected)
	overflow_manager.overcharge_triggered.connect(_on_overcharge_triggered)
	deck_manager.maintained_changed.connect(_sync_maintained_passives)
	overflow_manager.overdraw_processed.connect(_on_overdraw_processed)
	overflow_manager.overflow_effects_changed.connect(func():
		if _hand_info_popup and _hand_info_popup.visible:
			_refresh_hand_info_popup())
	player.move_completed.connect(_on_player_move_completed)
	player.tile_reached.connect(_on_player_tile_reached.bind(player))
	if not is_multiplayer and player.get_stats():
		# Solo: falling sends the character back to the start of the level
		# (co-op uses the downed/revive flow in _setup_co_op_defeat instead).
		player.get_stats().died.connect(_on_solo_player_died)
	player.set_grid_manager(grid_manager)
	player.enemy_spawner = enemy_spawner
	player.ground_y_provider = Callable(self, "_desired_ground_y")

	# Movement hover feedback: brackets on the cell under the mouse, dots
	# along the route the player would walk to it.
	move_path_cursor = MovePathCursor.new()
	move_path_cursor.name = "MovePathCursor"
	move_path_cursor.grid_manager = grid_manager
	move_path_cursor.ground_y_provider = Callable(self, "_desired_ground_y")
	add_child(move_path_cursor)

	move_dialog.confirmed.connect(_on_move_confirmed)
	move_dialog.cancelled.connect(_on_move_cancelled)
	move_dialog.lock_in_requested.connect(_on_move_lock_in)
	# The Yes/No box never sits under the hand or the bottom-left action column.
	move_dialog.avoid_rects_provider = _move_dialog_avoid_rects
	
	# Enemy spawner
	enemy_spawner.initialize(grid_manager, player)
	enemy_spawner.enemy_killed.connect(_on_enemy_killed)
	enemy_spawner.all_enemies_defeated.connect(_on_all_enemies_defeated)
	enemy_spawner.loot_dropped.connect(_on_loot_dropped)
	enemy_spawner.enemy_spawned.connect(_on_enemy_spawned_connect_debuffs)
	# The hero pause: the clock waits while the hero's drawn action plays.
	_wire_hero_pause(player)
	
	# Test UI
	
	help_panel.tick_speed_changed.connect(_on_tick_speed_changed)
	# The ? menu's Save / Quit to Menu / Quit to Desktop row. The sandbox
	# arena holds no saved character, so it only offers the quits.
	help_panel.enable_game_actions(_can_save_here())
	help_panel.save_requested.connect(func(): GameMenuActions.save(self, _build_save_data))
	help_panel.quit_requested.connect(func(to_desktop: bool, save_first: bool):
		GameMenuActions.quit(self, to_desktop, save_first, _build_save_data))

	# Sphere inventory + grid connection
	sphere_grid_ui.connect_sphere_inventory(sphere_inventory)
	sphere_grid_ui.node_unlocked.connect(progression_triggers._on_sphere_grid_node_unlocked)
	sphere_grid_ui.sphere_grid.constellation_completed.connect(progression_triggers._on_constellation_completed)
	sphere_grid_ui.sphere_grid.constellation_replaced.connect(progression_triggers._on_constellation_replaced)

	# Skill tree connection — also link sphere grid into the tabbed panel
	skill_tree_ui.connect_sphere_grid(sphere_grid_ui)
	skill_tree_ui.sphere_inventory = sphere_inventory
	skill_tree_ui.stats_allocated.connect(progression_triggers._on_skill_tree_stats_allocated)
	# Clear the EXP notification dot once points are actually spent (stat
	# allocations signal; passive spends are caught when the panel closes).
	skill_tree_ui.stats_allocated.connect(func(_a): _refresh_hud_notifications())
	skill_tree_ui.closed.connect(_refresh_hud_notifications)
	# Co-op: the screen's P1/P2 tabs swap which hero it shows; closed, it goes
	# back to Player 1 (saves and scene carries read P1 off it).
	skill_tree_ui.hero_switch_requested.connect(_bind_progression)
	skill_tree_ui.visibility_changed.connect(func():
		if not skill_tree_ui.visible and _progression_index != 0:
			_bind_progression(0))

	_setup_action_buttons()
	_setup_tick_bar()
	_setup_stat_bars()
	_setup_deck_info_vertical()
	_setup_battle_log()

	if starting_character:
		select_character(starting_character)
	else:
		select_character(CharacterData.create_ryan())

	# The dojo hands back exactly what the player walked in with: snapshot
	# before anything below restores (and thereby aliases) it.
	if current_interior_id == "dojo":
		dojo_mode = true
		_dojo_entry_progression = dojo_snapshot(player_progression)
		_dojo_entry_quest_state = quest_state.duplicate(true)
	boss_room_mode = DungeonManager.is_boss_room(current_interior_id)

	# Restore player progression from a world transition (level, stats, passives, sphere grid, etc.)
	if not player_progression.is_empty():
		_restore_player_progression(player_progression)
		# The carried stats overwrote the passive list: put every completed
		# constellation's passive back (once).
		progression_triggers.ensure_constellation_passives()
	# Boss rules: whatever was on the player when they stepped through the
	# door is still on them.
	_restore_carried_statuses()

	# Style the hand area with solid background so battlefield doesn't bleed through
	_setup_hand_area_background()
	# (The Deck button now lives in the top-right HUD icon bar; only the popup
	# panel is created here.)
	_deck_panels.name = "DeckPanels"
	add_child(_deck_panels)
	_deck_panels.setup_panel()
	_setup_maintained_icon()
	_maintained_list.name = "MaintainedList"
	add_child(_maintained_list)
	_maintained_list.setup_panel()
	_pile_popup.name = "PilePopup"
	add_child(_pile_popup)
	_pile_popup.setup_panel()
	_setup_hand_card_preview()
	_setup_donation_panel()

	# Multiplayer: initialize P2 deck and UI buttons
	if is_multiplayer and player2_character:
		_p1_player = player
		_p1_deck_manager = deck_manager
		player2_ui._initialize_player2()
		# Route Player 2's per-tile movement through the same handlers (they act on
		# the active player, which is P2 whenever you're controlling it; hazards
		# and Slowed pricing land on the bound stepper either way).
		if _p2_player:
			var p2_inv = _p2_player.get_inventory()
			if p2_inv and not p2_inv.equipment_changed.is_connected(_on_equipment_changed):
				p2_inv.equipment_changed.connect(_on_equipment_changed)   # the shared Block button follows both shields
			_p2_player.tile_reached.connect(_on_player_tile_reached.bind(_p2_player))
			_wire_marvolo_hooks(_p2_player)
			_wire_hero_pause(_p2_player)
			_p2_player.move_completed.connect(_on_player_move_completed)
			# Enemies target the nearest living player; defeat needs both downed.
			enemy_spawner.players = [_p1_player, _p2_player]
			# Cover reactions: each partner can mitigate the other's damage.
			var p2s := _p2_player.get_stats()
			if p2s:
				p2s.damage_taken.connect(_on_ally_damage_taken.bind(_p2_player))
			var p1s := _p1_player.get_stats()
			if p1s:
				p1s.damage_taken.connect(_on_ally_damage_taken.bind(_p1_player))
		# P2's deck gets the same card exit animations (visual-only handlers —
		# they no-op unless that deck's hand is the one on screen).
		if _p2_deck_manager:
			_p2_deck_manager.card_discarded.connect(_animate_card_discard)
			_p2_deck_manager.reaction_triggered.connect(_animate_card_instant)
			_p2_deck_manager.reaction_triggered.connect(_arm_lethal_recall)
			_p2_deck_manager.card_erased.connect(_animate_card_erase)
			_p2_deck_manager.erase_counted.connect(_on_erase_counted.bind(_p2_deck_manager))
		if _p2_player and _p2_player.get_inventory():
			_p2_player.get_inventory().ring_triggered.connect(_on_ring_triggered_visual.bind(_p2_player))
			_setup_co_op_defeat()

	# Unit tracker (left side panel)
	_setup_unit_tracker()

	# HUD icon bar (character / EXP / quest journal / help)
	_setup_hud_icon_bar()

	# Right-side passive tray (skill-tree passives with cooldown state)
	_setup_passive_display_ui()

	# Initialize dungeon
	_setup_dungeon()
	_update_enemy_count()
	_refresh_unit_tracker()
	if dojo_mode:
		_setup_dojo()
	if boss_room_mode:
		_setup_boss_room()

	# Co-op: now that the dungeon has placed Player 1, seat Player 2 beside them.
	if is_multiplayer and _p2_player:
		player2_ui.reposition_beside_p1()

	# Sandbox: open the card/enemy control panel and raise some high ground.
	if sandbox_mode:
		_setup_sandbox()

	# HUD notification wiring: light the EXP dot on level-up, the Quest dot on
	# any quest activity. Initial state reflects any already-pending choices.
	if player and player.get_stats():
		if not player.get_stats().leveled_up.is_connected(_on_leveled_up_notify):
			player.get_stats().leveled_up.connect(_on_leveled_up_notify)
	if quest_manager:
		if not quest_manager.quest_accepted.is_connected(_on_quest_activity_id):
			quest_manager.quest_accepted.connect(_on_quest_activity_id)
			quest_manager.quest_updated.connect(_on_quest_activity_upd)
			quest_manager.quest_completed.connect(_on_quest_activity_id)
	_refresh_hud_notifications()
	# Stepped back through the town-side twin of a Return Scroll portal:
	# restore the player to where they set it (the portal closes behind them).
	if portal_return_position != null:
		call_deferred("_apply_portal_return")

func _apply_portal_return() -> void:
	if portal_return_position == null or not player:
		return
	var back = portal_return_position
	portal_return_position = null
	var cell := grid_manager.world_to_grid(back)
	# Land beside the portal tile, not inside it.
	var land = cell + Vector2i(0, 1)
	if land in player.blocked_tiles:
		land = cell + Vector2i(1, 0)
	var world := grid_manager.grid_to_world(land)
	var y := dungeon_manager.get_elevation_world_y(land) if dungeon_manager else player.position.y
	player.position = Vector3(world.x, y, world.z)
	if "target_position" in player:
		player.target_position = player.position
	_player_last_grid_cell = land
	# The scene opened looking at the level's start, which the player may
	# never have walked (they arrived by waypoint): the screen was solid fog
	# until they moved. Look at where they actually are and clear around it.
	_update_fog_of_war()
	_camera_focus = player.position + Vector3(2, 0, 0)
	_camera_pan = Vector3.ZERO
	_update_camera()
	# The portal is spent: coming back through it closes it (no re-open).
	if is_instance_valid(_town_portal_node):
		_town_portal_node.queue_free()
	_town_portal_node = null
	add_battle_log("You step back through your portal. It closes behind you.", Color(0.8, 0.55, 1.0))

## Raycast from camera through mouse position to the ground plane (Y=0).
## Returns the 3D world position on the ground.
#endregion
#region FRAME LOOP, CAMERA & HOVER
func get_mouse_world_position() -> Vector3:
	var camera := get_world_camera()
	if not camera:
		return Vector3.ZERO
	var mouse_pos := _world_mouse_position()
	var from := camera.project_ray_origin(mouse_pos)
	var dir := camera.project_ray_normal(mouse_pos)
	if abs(dir.y) < 0.001:
		return Vector3.ZERO
	var t := -from.y / dir.y
	if t < 0:
		return Vector3.ZERO
	return from + dir * t

## The swing hold: an enemy's attack swing is on screen for `seconds`, so
## the tick clock waits for it (plus a beat) before the next tick lands.
func _on_enemy_swing_started(_enemy: Enemy, seconds: float) -> void:
	if tempo_manager:
		tempo_manager.hold_for(seconds + TempoManager.SWING_HOLD_BEAT)

## The hero pause (designer, 2026-11-08: "add a pause for the character
## animations so they are cleaner"): every drawn action a hero plays — the
## attack (auto attack, Attack cards, Flash Cut), the block (button and
## cards), the spell cast every Spell card plays — holds the tick clock for
## its whole drawn length plus a beat, as an enemy's swing does, so the
## next tick (and the next action restarting the figure) waits for it.
## The co-op partner's figure is wired the same way. Under the swing hold's
## switch ("Pause for animations" in Settings; hold_for does nothing when
## it is off, and the sim turns it off). A hit wait's own hold (_after_hit)
## is the same length, and holds take the longest, so nothing doubles.
func _wire_hero_pause(hero: Player) -> void:
	if hero and not hero.action_started.is_connected(_on_hero_action_started):
		hero.action_started.connect(_on_hero_action_started)

func _on_hero_action_started(_hero: Player, seconds: float) -> void:
	if tempo_manager:
		tempo_manager.hold_for(seconds + TempoManager.SWING_HOLD_BEAT)

func _on_tick_speed_changed(speed: float) -> void:
	tempo_manager.tick_speed = speed
	TempoManager.remember_tick_speed(speed)  # survives every scene change
	_update_tick_speed_buttons()
	print("[MAIN] Tick speed changed to %.2fs" % speed)

func _update_tick_speed_buttons() -> void:
	## Gold-light the active speed tier's arrows; the rest stay dim.
	for i in range(_tick_speed_buttons.size()):
		var active: bool = absf(float(TICK_SPEED_TIERS[i]["secs"]) - tempo_manager.tick_speed) < 0.01
		_tick_speed_buttons[i].add_theme_color_override("font_color",
			Color(1.0, 0.85, 0.4) if active else Color(0.45, 0.42, 0.38))

## The camera rides with the player, smoothly, every frame, and keeps the
## player wherever on screen they put him: the scroll (_camera_pan) and the
## zoom are the player's, never reset by a step (designer, 2026-10-31: zoom
## in, centre on him, and he stays centred as he walks).
func _follow_camera() -> void:
	if not player or not is_instance_valid(player):
		return
	var want := player.position + Vector3(2, 0, 0)
	if want.is_equal_approx(_camera_focus):
		return
	_camera_focus = want
	_update_camera()

func _update_camera() -> void:
	var camera := get_world_camera()
	if not camera:
		return
	# The angle is not negotiable: anything that poked the yaw/pitch (old
	# harnesses, scripted moments) snaps back to the fixed top-down
	# three-quarter view (CameraView — the same -65° the top-down prototype
	# used). Orthographic projection: SNES perspective has no foreshortening.
	_camera_yaw = CameraView.YAW
	_camera_pitch = CameraView.PITCH
	var focus := _camera_focus + _camera_pan
	# Snap the view to whole screen pixels so sprites and tiles never
	# straddle a pixel boundary (no shimmer as the camera follows).
	var screen := CameraView.screen_scale(get_viewport())
	var upp := CameraView.units_per_pixel(_camera_distance, screen)
	focus.x = snappedf(focus.x, upp)
	focus.z = snappedf(focus.z, upp)
	var vh: float = float(_world_viewport.size.y) if _world_viewport and _world_viewport.size.y > 0 else 720.0
	CameraView.apply(camera, focus, _camera_distance, vh, screen)

var _minimap_refresh_accum: float = 0.0
# The head-up prompt pass (chest / waypoint / site / tree / fountain / shrine /
# trap / rescue prompts, feather and hidden-site checks) is a function of the
# active player's cell and the dungeon's state, so it runs when either moves
# instead of every frame. DungeonManager.prompts_changed and a few main-side
# writes set the flag; the short interval is a safety net so nothing can stay
# stale for more than a tenth of a second if a write is missed.
var _prompt_cell: Vector2i = Vector2i(-99999, -99999)
var _prompts_dirty: bool = true
var _prompt_refresh_accum: float = 0.0
const PROMPT_REFRESH_INTERVAL := 0.1

func _mark_prompts_dirty() -> void:
	_prompts_dirty = true

func _process(delta: float) -> void:
	if dungeon_manager:
		_follow_camera()
	_update_menu_tempo_hold()
	_update_card_closeup()
	_update_hand_hover()
	_update_battlefield_enemy_hover()
	_update_shock_aim()
	_update_status_icon_hover()
	_update_loot_menu_presence()
	_update_self_target_hover()
	_update_target_marks()
	_update_damage_preview()
	_update_loot_hover()
	_update_move_path_cursor()
	_update_held_move()
	# Update chest interact prompts, waypoints, sites, and enemy fog visibility
	if dungeon_manager and grid_manager:
		var pg := grid_manager.world_to_grid(player.position)
		_prompt_refresh_accum += delta
		if pg != _prompt_cell or _prompts_dirty or _prompt_refresh_accum >= PROMPT_REFRESH_INTERVAL:
			_prompt_cell = pg
			_prompts_dirty = false
			_prompt_refresh_accum = 0.0
			dungeon_manager.update_chest_prompts(pg)
			dungeon_manager.update_waypoint_prompts(pg)
			dungeon_manager.update_site_prompts(pg)
			dungeon_manager.update_tree_prompts(pg)
			dungeon_manager.update_fountain_prompts(pg)
			dungeon_manager.update_shrine_prompt(pg)
			_update_trap_prompt(pg)
			_update_rescue_npc_prompts(pg)
			dungeon_manager.update_feather_visibility()
			_check_hidden_site_discovery(pg)
		# Enemies pace on their own clock, so their fog gating stays per frame.
		dungeon_manager.update_enemy_fog_visibility(
			enemy_spawner.get_living_enemies(), grid_manager
		)
		# Throttle minimap redraws — repainting per-frame is wasteful on large worlds
		_minimap_refresh_accum += delta
		if _minimap_refresh_accum >= 0.2:
			_minimap_refresh_accum = 0.0
			minimap_tab_ui._update_minimap()
	# Feed mouse world position to AOE indicator for cone/line direction
	if aoe_indicator and aoe_indicator.visible:
		var mouse_world := get_mouse_world_position()
		# Co-op "Play now?" is up: the aim was locked at the click, so the
		# shape stays on that tile while the mouse goes to the buttons.
		if _pending_card_aim is Vector3 and _card_confirm_panel and _card_confirm_panel.visible:
			mouse_world = _pending_card_aim
		aoe_indicator.set_mouse_world_position(mouse_world)
		# Point-placed circles follow the cursor; everything else (lines,
		# cones, self-centred bursts) stays anchored on the player, who may
		# be walking.
		if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size():
			var card := deck_manager.hand[selected_card_index]
			if card.is_aoe:
				if _aoe_follows_cursor(card):
					if mouse_world != Vector3.ZERO:
						aoe_indicator.position = grid_manager.snap_to_grid(mouse_world)
				else:
					aoe_indicator.position = player.position

func _update_move_path_cursor() -> void:
	## Hover feedback for right-click movement: bracket the cell under the
	## mouse and dot every tile of the route the active character would walk
	## to reach it. Hidden whenever a right-click could not start a move — mid-
	## move, a card or attack armed, a window open, the mouse over the hand,
	## or the character committed to a ticking action.
	if move_path_cursor == null or grid_manager == null or player == null:
		return
	if player.is_moving or _movement_locked() or _is_ui_window_open() \
			or selected_card_index >= 0 or _pending_quiver_card != null \
			or _basic_attack_pending or _pending_gauntlet_skill != null \
			or _current_hand_hover_index != -1:
		move_path_cursor.hide_cursor()
		return

	var target_world: Vector3
	if move_dialog and move_dialog.panel and move_dialog.panel.visible:
		# "Move N spaces?" is up: freeze the preview on the route being confirmed.
		target_world = move_dialog.pending_position
	else:
		target_world = get_mouse_world_position()
		if target_world == Vector3.ZERO:
			move_path_cursor.hide_cursor()
			return

	var target_cell := grid_manager.world_to_grid(target_world)
	if target_cell.x < 0 or target_cell.x >= grid_manager.grid_width \
			or target_cell.y < 0 or target_cell.y >= grid_manager.grid_height \
			or target_cell == grid_manager.world_to_grid(player.position):
		move_path_cursor.hide_cursor()
		return

	# The whole route: a move order walks every tile of it (see the
	# right-click handler), so the preview never stops short of the cursor.
	# The box reads the spaces and the tempo that walk would cost.
	var route := player.preview_path_cells(target_world, ROUTE_BUDGET)
	move_path_cursor.show_path(target_cell, route, preview_move_tempo(route))

## An Air Totem's vortex (designer, 2026-11-06: "enemies of the Air Mage
## have their movement decreased by 4 - N where N equals the number of spaces
## away from the vortex"): the extra tempo a tile moved from `cell` costs —
## a step is 1 tempo, so -1 movement is +1 tempo a tile — 3 beside a totem,
## 2 at two squares, 1 at three. The strongest totem counts, not their sum.
## Paid like climbing: on top of the step, flash and free tiles or not.
func vortex_drag(cell: Vector2i) -> int:
	if enemy_spawner == null or grid_manager == null:
		return 0
	var best := 0
	for e in enemy_spawner.get_living_enemies():
		if e.enemy_type == Enemy.EnemyType.AIR_TOTEM:
			var n: int = grid_manager.get_distance_in_cells(grid_manager.grid_to_world(cell), e.position)
			best = maxi(best, Enemy.TOTEM_VORTEX - n)
	return best

## The tempo a walk along `route` would cost the active character, tile by
## tile as the move itself charges it (_on_player_tile_reached and
## TempoManager.add_movement_tempo): squeezing past an enemy +2, climbing
## +1 per level up, then the step — free on a Shadow Cowl shift tile or,
## with flash movement toggled on, while flash points last; otherwise 1
## (Slowed: SLOWED_TEMPO_PER_TILE) plus any heavy-armour surcharge.
func preview_move_tempo(route: Array) -> int:
	var stats := player.get_stats()
	if stats == null:
		return route.size()
	var dm := player.get_debuff_manager()
	var free_tiles: int = stats.free_move_tiles
	var flash: int = stats.current_flash_points
	var flash_cost: int = maxi(1, PlayerStats.FLASH_COST_MOVE - stats.equipment_movement_flash_discount)
	var step_cost: int = (Debuff.SLOWED_TEMPO_PER_TILE if dm and dm.is_slowed() else 1) \
		+ maxi(0, stats.movement_tempo_surcharge)
	var occupied := {}
	if enemy_spawner:
		for e in enemy_spawner.get_living_enemies():
			if not e.is_structure:
				occupied[grid_manager.world_to_grid(e.position)] = true
	var prev := grid_manager.world_to_grid(player.position)
	var total := 0
	for cell in route:
		if occupied.has(cell):
			total += 2
		if dungeon_manager:
			total += maxi(0, dungeon_manager.get_elevation(cell) - dungeon_manager.get_elevation(prev))
		total += vortex_drag(prev)
		if free_tiles > 0:
			free_tiles -= 1
		elif stats.flash_movement_enabled and flash >= flash_cost:
			flash -= flash_cost
		else:
			total += step_cost
		prev = cell
	return total

func _update_hand_hover() -> void:
	if _card_ui_instances.is_empty():
		if _current_hand_hover_index != -1:
			_set_hand_hover(-1)
		return

	var mouse_pos := hand_container.get_local_mouse_position()

	# Hover hitbox matches the card's visible footprint: the cards rest with
	# their top at the band top and run down to (and below) the band bottom, so
	# the trigger is the band's own height — no tall padding above it.
	var in_bounds := (
		mouse_pos.y >= -4.0 and
		mouse_pos.y <= hand_container.size.y and
		mouse_pos.x >= -10.0 and
		mouse_pos.x <= hand_container.size.x + 10.0
	)

	if not in_bounds:
		if _current_hand_hover_index != -1:
			_set_hand_hover(-1)
		return

	# Find closest card by center X position
	var best_index = -1
	var best_dist = INF
	var card_half_width := 75.0  # 150 / 2

	for i in range(_card_ui_instances.size()):
		var card_ui = _card_ui_instances[i]
		if not is_instance_valid(card_ui):
			continue
		var center_x = card_ui.position.x + card_half_width
		var dist = abs(mouse_pos.x - center_x)
		if dist < best_dist:
			best_dist = dist
			best_index = i

	# Don't hover if mouse is too far from any card
	if best_dist > card_half_width + 30.0:
		if _current_hand_hover_index != -1:
			_set_hand_hover(-1)
		return

	if best_index != _current_hand_hover_index:
		_set_hand_hover(best_index)

func _set_hand_hover(new_index: int) -> void:
	# Unhover previous card
	if _current_hand_hover_index >= 0 and _current_hand_hover_index < _card_ui_instances.size():
		var old_ui = _card_ui_instances[_current_hand_hover_index]
		if is_instance_valid(old_ui):
			old_ui.set_hovered_external(false)

	# Always trigger unhover callback when changing cards
	if _current_hand_hover_index != -1:
		_on_hand_card_unhovered()

	_current_hand_hover_index = new_index

	# Hover new card
	if new_index >= 0 and new_index < _card_ui_instances.size():
		var new_ui = _card_ui_instances[new_index]
		if is_instance_valid(new_ui) and new_index < _hand_groups.size():
			new_ui.set_hovered_external(true)
			_on_hand_card_hovered(_hand_groups[new_index]["rep"], new_ui)

var _prev_battlefield_hover: Enemy = null
var _damage_preview_enemy: Enemy = null
var _sidebar_hover_active: bool = false  # True while sidebar portrait is driving hover

func _update_damage_preview() -> void:
	## The damage number over every enemy the armed card or attack would hit:
	## the enemy under the cursor for a single-target card, the basic attack
	## or a quiver shot; every enemy inside the shape for an area card. A
	## killing hit adds the skull and a slow red blink, a crit the d20 and a
	## slow yellow blink (preview_card_on_enemy).
	var shown := {}
	for pair in _damage_preview_targets():
		var e: Enemy = pair[1]
		if shown.has(e):
			continue
		var p: Dictionary = preview_card_on_enemy(pair[0], e)
		if p.is_empty():
			continue
		e.show_damage_preview(p["health"], p["armor"], p["lethal"], p["crit"])
		shown[e] = true
	for e in _damage_preview_enemies:
		if is_instance_valid(e) and not shown.has(e):
			e.hide_damage_preview()
	_damage_preview_enemies = shown.keys()
	_damage_preview_enemy = _damage_preview_enemies[0] if _damage_preview_enemies.size() == 1 else null

var _damage_preview_enemies: Array = []

## [card, enemy] pairs the preview should read (card null = the basic
## attack). Mirrors what _update_target_marks outlines.
func _damage_preview_targets() -> Array:
	var out: Array = []
	if enemy_spawner == null or deck_manager == null:
		return out
	var card: Card = null
	if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size():
		card = deck_manager.hand[selected_card_index]
	elif _pending_quiver_card != null and _pending_quiver_target_type == "enemy":
		card = _pending_quiver_card
	if card and card.is_aoe and aoe_indicator and aoe_indicator.visible:
		for e in enemy_spawner.get_living_enemies():
			if is_instance_valid(e) and not e.is_hidden() and aoe_indicator._is_enemy_in_aoe(e):
				out.append([card, e])
		return out
	var hovered := _prev_battlefield_hover
	if hovered == null or not is_instance_valid(hovered) or not hovered.is_alive() or hovered.is_hidden():
		return out
	if card:
		if "enemy" in card.target_types:
			out.append([card, hovered])
	elif _basic_attack_pending:
		out.append([null, hovered])
	return out

# Hovering a status circle above an enemy opens the same hover window the
# HUD badges use: what the effect does and how long is left (live).
var _status_hover_anchor: Control = null
var _status_hover_key: String = ""

func _update_status_icon_hover() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or enemy_spawner == null:
		return
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var best_enemy: Enemy = null
	var best_name := ""
	var best_sp := Vector2.ZERO
	var best_d := 14.0  # px from the circle's centre
	for e in enemy_spawner.get_living_enemies():
		if not is_instance_valid(e) or not e.has_method("get_status_hover_targets"):
			continue
		for t in e.get_status_hover_targets():
			var wp: Vector3 = t["pos"]
			if cam.is_position_behind(wp):
				continue
			var sp: Vector2 = world_to_screen(wp)
			var d: float = sp.distance_to(mouse)
			if d < best_d:
				best_d = d
				best_enemy = e
				best_name = t["name"]
				best_sp = sp
	var key := "" if best_enemy == null else "%d:%s" % [best_enemy.get_instance_id(), best_name]
	if key == _status_hover_key:
		if best_enemy and _status_hover_anchor:
			_status_hover_anchor.global_position = best_sp - Vector2(10, 10)
		return
	if _status_hover_anchor and is_instance_valid(_status_hover_anchor):
		StatusHoverPopup.hide_for(_status_hover_anchor)
	_status_hover_key = key
	if best_enemy == null:
		return
	if _status_hover_anchor == null or not is_instance_valid(_status_hover_anchor):
		_status_hover_anchor = Control.new()
		_status_hover_anchor.name = "StatusHoverAnchor"
		_status_hover_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_status_hover_anchor.size = Vector2(20, 20)
		$UI.add_child(_status_hover_anchor)
	_status_hover_anchor.global_position = best_sp - Vector2(10, 10)
	var tip: Dictionary = best_enemy.get_effect_tooltip(best_name)
	var en := best_enemy
	var nm := best_name
	StatusHoverPopup.show_for(_status_hover_anchor, "%s — %s" % [nm, en.enemy_name], tip.get("color", Color.WHITE),
		str(tip.get("desc", "")),
		func() -> String:
			if not is_instance_valid(en):
				return ""
			return str(en.get_effect_tooltip(nm).get("remaining", "")),
		"", StatusIcons.get_icon(nm))

## The enemy under the cursor — ONE pick for the hover glow, the target
## marks and every click that aims at an enemy, so what lights up is what
## gets hit. On screen first: the cursor inside an enemy's drawn body (a tall
## boss is picked by pointing at it, not only at its feet; the nearest body
## wins where they overlap). Else the nearest enemy within a tile of the
## ground point under the cursor. Unseen enemies are never picked.
var _body_extent_cache := {}

func enemy_under_mouse() -> Enemy:
	if enemy_spawner == null:
		return null
	var cam := get_world_camera()
	var mouse := _world_mouse_position()
	var best: Enemy = null
	var best_score := INF
	if cam:
		var right: Vector3 = cam.global_transform.basis.x
		for e in enemy_spawner.get_living_enemies():
			if not is_instance_valid(e) or e.is_hidden() or not e.visible:
				continue
			var ext: Vector2 = _enemy_body_extent(e)
			var feet: Vector3 = e.global_position
			if cam.is_position_behind(feet):
				continue
			var f2 := cam.unproject_position(feet)
			var h2 := cam.unproject_position(feet + Vector3(0, ext.y, 0))
			var w2: float = absf(cam.unproject_position(feet + right * (ext.x * 0.5)).x - f2.x)
			var top: float = minf(h2.y, f2.y)
			var bottom: float = maxf(h2.y, f2.y) + 4.0
			if mouse.x >= f2.x - w2 and mouse.x <= f2.x + w2 and mouse.y >= top and mouse.y <= bottom:
				var centre := Vector2(f2.x, (top + bottom) * 0.5)
				var score := centre.distance_to(mouse)
				if score < best_score:
					best_score = score
					best = e
	if best:
		return best
	var mouse_pos := get_mouse_world_position()
	var closest_dist: float = 1.0 * (grid_manager.grid_size if grid_manager else 1.0)
	for e in enemy_spawner.get_living_enemies():
		if not is_instance_valid(e) or e.is_hidden():
			continue
		var diff: Vector3 = mouse_pos - e.position
		var dist := Vector3(diff.x, 0, diff.z).length()
		if dist <= closest_dist:
			closest_dist = dist
			best = e
	return best

## An enemy's drawn size in world units (width, height), measured once.
func _enemy_body_extent(e: Enemy) -> Vector2:
	var id := e.get_instance_id()
	if _body_extent_cache.has(id):
		return _body_extent_cache[id]
	var ext := Vector2(0.9, 1.4)
	var fig = e._enemy_figure if "_enemy_figure" in e else null
	if fig and fig.has_method("portrait_extent"):
		ext = fig.portrait_extent()
		ext.x = maxf(ext.x, 0.6)
		ext.y = maxf(ext.y, 0.6)
	_body_extent_cache[id] = ext
	return ext

## Outline what the armed card or attack will hit (Enemy.set_target_mark):
## every enemy inside an area card's shape, or the enemy under the cursor for
## a single-target card, the auto attack, a quiver shot, a gauntlet skill or
## a pending enemy pick. Green when it will land and its pre-rolled chance
## goes the player's way (the same roll the chance tiles show), red when it
## won't: out of range, or the roll fails.
func _update_target_marks() -> void:
	if enemy_spawner == null:
		return
	var marks := {}
	var card: Card = null
	if selected_card_index >= 0 and deck_manager and selected_card_index < deck_manager.hand.size():
		card = deck_manager.hand[selected_card_index]
	if card and card.is_aoe and aoe_indicator and aoe_indicator.visible:
		for e in enemy_spawner.get_living_enemies():
			if is_instance_valid(e) and not e.is_hidden() and aoe_indicator._is_enemy_in_aoe(e):
				var lands := true
				if card.chance_effect_percent > 0.0:
					lands = card.get_rng_outcome(e)
				marks[e] = 1 if lands else 2
	else:
		var aims_enemy := false
		if card:
			aims_enemy = "enemy" in card.target_types \
				or (card.heal_amount > 0 and player.get_buff_manager() and player.get_buff_manager().has_poisoned_blood())
		aims_enemy = aims_enemy or _basic_attack_pending \
			or (_pending_quiver_card != null and _pending_quiver_target_type == "enemy") \
			or (_pending_gauntlet_skill != null and not (_pending_gauntlet_skill.gauntlet_skill_effect_id in POINT_TARGET_GAUNTLET_SKILLS)) \
			or not _pending_enemy_pick.is_empty()
		if aims_enemy and not _is_ui_window_open():
			var e := enemy_under_mouse()
			if e:
				var ok := true
				if not _pending_enemy_pick.is_empty():
					ok = e in _pending_enemy_pick.get("allowed", [])
				elif card:
					ok = _is_target_in_card_range(card, e) and _card_roll_favours_player(card, e)
				elif _basic_attack_pending:
					ok = _get_distance_to_target(e) <= _basic_attack_reach()
				marks[e] = 1 if ok else 2
	for e in enemy_spawner.get_living_enemies():
		if is_instance_valid(e) and e.has_method("set_target_mark"):
			e.set_target_mark(int(marks.get(e, 0)))

## Whether a chance card's pre-rolled outcome goes the player's way against
## `e`: per-enemy chance cards read their roll for that enemy; a binary card
## roll (one outcome) fails on -2 — inverted when the chance is a downside
## (Try This's backfire). Cards with no chance, or several outcomes, pass.
func _card_roll_favours_player(card: Card, e) -> bool:
	if card.chance_effect_percent > 0.0:
		return card.get_rng_outcome(e)
	if card.rng_outcomes_data.size() == 1 and card.rng_selected_index != -1:
		var hit: bool = card.rng_selected_index == 0
		return hit != card.chance_is_downside
	return true

## A selected card whose numbers read its target's Shock (Overload, Generator,
## Energizer) shows them on its face for the enemy under the cursor, and goes
## back to its printed numbers when the cursor leaves or the card is put down.
var _shock_aim_sig: Array = []
var _shock_aim_ui = null

func _update_shock_aim() -> void:
	var card: Card = null
	if deck_manager and selected_card_index >= 0 and selected_card_index < deck_manager.hand.size():
		card = deck_manager.hand[selected_card_index]
	if not NewCardsF.reads_target(card):
		card = null
	var e = null
	if card and _prev_battlefield_hover and is_instance_valid(_prev_battlefield_hover) \
			and not _prev_battlefield_hover.is_dead and not _is_ui_window_open():
		e = _prev_battlefield_hover
	var ui = _hand_ui_for_card(card) if card else null
	var sig: Array = [card, e, NewCardsF.shock_on(e), ui]
	if sig == _shock_aim_sig:
		return
	_shock_aim_sig = sig
	NewCardsF.aim_target = e
	if _shock_aim_ui != null and is_instance_valid(_shock_aim_ui) and _shock_aim_ui != ui:
		_shock_aim_ui.set_aim_delta(0, 0)
	_shock_aim_ui = ui
	if ui:
		ui.set_aim_delta(NewCardsF.mana_cut(card, e), NewCardsF.tempo_delta(card, e))

func _update_battlefield_enemy_hover() -> void:
	## Check if mouse is hovering over a battlefield enemy and highlight its panel entry.
	# Skip raycast when the sidebar portrait is driving the hover
	if _sidebar_hover_active:
		return

	# The same pick a click makes, so the glow is always the one you'd hit.
	var closest: Enemy = enemy_under_mouse()

	if closest != _prev_battlefield_hover:
		# Unhighlight previous
		if _prev_battlefield_hover and is_instance_valid(_prev_battlefield_hover):
			_set_enemy_highlight(_prev_battlefield_hover, false)
		if unit_tracker:
			unit_tracker.clear_highlight()

		# Highlight new
		if closest:
			_set_enemy_highlight(closest, true)
			if unit_tracker:
				unit_tracker.highlight_enemy(closest)

		_prev_battlefield_hover = closest

var _self_hover_active: bool = false

func _update_self_target_hover() -> void:
	## When a self-targetable card is selected, glow the player figure while the
	## cursor is over them — the same feedback enemies get as valid targets.
	var want := false
	if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size() and player:
		var card := deck_manager.hand[selected_card_index]
		if "self" in card.target_types or "ally" in card.target_types:
			var mouse_pos := get_mouse_world_position()
			# Prefer an explicit hit on a player figure (co-op aware); fall back to
			# proximity to this player.
			var tgt = _player_at_position(mouse_pos) if has_method("_player_at_position") else null
			if tgt == null:
				var diff := mouse_pos - player.position
				if Vector3(diff.x, 0, diff.z).length() < 1.2:
					tgt = player
			want = tgt != null
	if want != _self_hover_active:
		_self_hover_active = want
		if player and player.has_method("set_hover_highlight"):
			player.set_hover_highlight(want)

#endregion
#region HAND AREA & ACTION BUTTONS
func _setup_hand_area_background() -> void:
	var hand_area := $UI/HandArea as PanelContainer
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_width_top = 0
	style.border_color = Color(0, 0, 0, 0)
	hand_area.add_theme_stylebox_override("panel", style)
	# Do NOT clip - cards need to pop up above the hand area on hover
	hand_area.clip_contents = false

## The designer's action panel (tools/cut_hud_panels.py, 2026-10-29; was
## flat dark buttons with drawn glyphs): every button wears its mossy stone
## face, icon painted in; the live number sits where the board painted one.
## [face size, number centre (or none)] in screen px, as the cutter prints.
const HUD_FACES := {
	"draw": [Vector2(71, 55), Vector2(51, 17)], "info": [Vector2(23, 22), null],
	"flash": [Vector2(118, 34), Vector2(85, 18)], "boots": [Vector2(31, 34), null],
	"sidestep": [Vector2(29, 34), null], "quick": [Vector2(34, 34), null],
	"brain": [Vector2(118, 33), Vector2(85, 17)], "peek": [Vector2(42, 33), null],
	"buy": [Vector2(40, 33), Vector2(30, 10)], "attack_slim": [Vector2(125, 34), Vector2(49, 18)],
	"block_slim": [Vector2(60, 34), Vector2(42, 18)], "wait_slim": [Vector2(25, 34), null],
	"discard": [Vector2(79, 79), Vector2(53, 59)],
}

func _hud_face(face: String, tint: Color = Color(1, 1, 1)) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(HUD_ART + "act_%s.png" % face)
	sb.modulate_color = tint
	var spec: Array = HUD_FACES[face]
	var sz: Vector2 = spec[0]
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	if spec[1] != null:
		# Centre the button's text on the painted number's spot.
		var c: Vector2 = spec[1]
		var dx := 2.0 * c.x - sz.x
		if dx >= 0.0:
			sb.content_margin_left = dx
		else:
			sb.content_margin_right = -dx
		var dy := 2.0 * c.y - sz.y
		if dy >= 0.0:
			sb.content_margin_top = dy
		else:
			sb.content_margin_bottom = -dy
	return sb

func _skin_hud_button(btn: Button, face: String) -> void:
	## Dress a HUD button in its stone face: brighter under the mouse, darker
	## pressed, gold while toggled on, grey when disabled.
	btn.icon = null
	btn.expand_icon = false
	btn.custom_minimum_size = HUD_FACES[face][0]
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_stylebox_override("normal", _hud_face(face))
	btn.add_theme_stylebox_override("hover", _hud_face(face, Color(1.22, 1.22, 1.12)))
	btn.add_theme_stylebox_override("pressed", _hud_face(face, Color(1.3, 1.15, 0.7) if btn.toggle_mode else Color(0.82, 0.82, 0.82)))
	btn.add_theme_stylebox_override("hover_pressed", _hud_face(face, Color(1.4, 1.25, 0.8)))
	btn.add_theme_stylebox_override("disabled", _hud_face(face, Color(0.55, 0.55, 0.55, 0.85)))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_font_size_override("font_size", 15)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(c, Color(1.0, 0.96, 0.86))
	btn.add_theme_color_override("font_disabled_color", Color(0.7, 0.7, 0.68))
	btn.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.03))
	btn.add_theme_constant_override("outline_size", 4)

## The Flash and Brain counters take the shield button's width.
func _match_counters_to_shield() -> void:
	if _block_button == null:
		return
	var w: float = _block_button.size.x
	for count_btn in [_flash_button, _brain_button]:
		if count_btn and absf(count_btn.custom_minimum_size.x - w) > 0.5:
			count_btn.custom_minimum_size.x = w

func _setup_action_buttons() -> void:
	var ui := $UI as CanvasLayer

	# The action column shrink-wraps to its widest button (the Attack button, at
	# its natural content width). Anchored bottom-left, it grows up and to the
	# right, so the Wait+Pause row below matches the Attack width automatically.
	var vbox := VBoxContainer.new()
	vbox.name = "ActionButtons"
	ui.add_child(vbox)
	vbox.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	vbox.grow_horizontal = Control.GROW_DIRECTION_END
	vbox.grow_vertical = Control.GROW_DIRECTION_BEGIN
	vbox.offset_left = 8.0
	vbox.offset_right = 8.0
	vbox.offset_top = -8.0
	vbox.offset_bottom = -8.0
	vbox.add_theme_constant_override("separation", 0)   # the stone faces tile as painted
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_vbox = vbox

	# Compact icon buttons: a glyph carries the meaning (sword = attack,
	# hand = wait, stop sign = pause) so only the numbers need text, keeping
	# the stack small and the battlefield clear. The Draw pile button is
	# inserted at the top of this column by _setup_deck_info_vertical.

	# Flash row (above Attack). Left 60%: bolt + pool count (display only).
	# Right 40%: three spend buttons — boots toggles flash movement, the
	# ducking figure buys block, the crossed daggers buy an attack-speed tick.
	# Spend buttons fade while the pool can't afford them.
	var flash_row := HBoxContainer.new()
	flash_row.name = "FlashRow"
	flash_row.add_theme_constant_override("separation", 0)
	vbox.add_child(flash_row)

	_flash_button = Button.new()
	_flash_button.name = "FlashCount"
	_flash_button.icon = UIGlyphs.get_glyph("flash_bolt")
	_flash_button.text = "0"
	_flash_button.custom_minimum_size = Vector2(0, 36)
	_flash_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flash_button.size_flags_stretch_ratio = 6.0
	_flash_button.focus_mode = Control.FOCUS_NONE
	flash_row.add_child(_flash_button)

	_flash_move_button = Button.new()
	_flash_move_button.name = "FlashMoveToggle"
	_flash_move_button.icon = UIGlyphs.get_glyph("boots")
	_flash_move_button.toggle_mode = true
	_flash_move_button.expand_icon = true
	_flash_move_button.custom_minimum_size = Vector2(26, 36)
	_flash_move_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flash_move_button.size_flags_stretch_ratio = 4.0 / 3.0
	_flash_move_button.toggled.connect(_on_flash_move_toggled)
	flash_row.add_child(_flash_move_button)
	# Sparkling gold border cycling the boots button while auto-spend is on.
	_flash_move_sparkle = SparkleBorder.new()
	_flash_move_button.add_child(_flash_move_sparkle)

	_flash_block_button = Button.new()
	_flash_block_button.name = "FlashBlockButton"
	_flash_block_button.icon = UIGlyphs.get_glyph("duck")
	_flash_block_button.expand_icon = true
	_flash_block_button.custom_minimum_size = Vector2(26, 36)
	_flash_block_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flash_block_button.size_flags_stretch_ratio = 4.0 / 3.0
	_flash_block_button.pressed.connect(_on_flash_block_pressed)
	flash_row.add_child(_flash_block_button)

	_flash_proc_button = Button.new()
	_flash_proc_button.name = "FlashProcButton"
	_flash_proc_button.icon = UIGlyphs.get_glyph("dual_daggers")
	_flash_proc_button.expand_icon = true
	_flash_proc_button.custom_minimum_size = Vector2(26, 36)
	_flash_proc_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flash_proc_button.size_flags_stretch_ratio = 4.0 / 3.0
	_flash_proc_button.pressed.connect(_on_flash_proc_pressed)
	flash_row.add_child(_flash_proc_button)
	_skin_hud_button(_flash_button, "flash")
	_skin_hud_button(_flash_move_button, "boots")
	_skin_hud_button(_flash_block_button, "sidestep")
	_skin_hud_button(_flash_proc_button, "quick")

	# Brain row (below Flash, above Attack): Wisdom's pool. Same layout —
	# left 60%: brain + pool count (display only). Right 40%: two spend
	# buttons — the eye peeks the next draw-pile card, the card+ buys a draw.
	# Both prices escalate within each refresh window. Flash and Brain are
	# independent pools under the shared ACTION POINTS category.
	var brain_row := HBoxContainer.new()
	brain_row.name = "BrainRow"
	brain_row.add_theme_constant_override("separation", 0)
	vbox.add_child(brain_row)

	_brain_button = Button.new()
	_brain_button.name = "BrainCount"
	_brain_button.icon = UIGlyphs.get_glyph("brain")
	_brain_button.text = "0"
	_brain_button.custom_minimum_size = Vector2(0, 36)
	_brain_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brain_button.size_flags_stretch_ratio = 6.0
	_brain_button.focus_mode = Control.FOCUS_NONE
	brain_row.add_child(_brain_button)

	# The two spend buttons mirror the flash row's THREE in total footprint
	# (2 × 39 min = 3 × 26, 2 × 2.0 ratio = 3 × 4/3), so both rows resolve to
	# identical count-button widths — the brain square matches the bolt square.
	_brain_peek_button = Button.new()
	_brain_peek_button.name = "BrainPeekButton"
	_brain_peek_button.icon = UIGlyphs.get_glyph("eye")
	_brain_peek_button.expand_icon = true
	_brain_peek_button.custom_minimum_size = Vector2(39, 36)
	_brain_peek_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brain_peek_button.size_flags_stretch_ratio = 2.0
	_brain_peek_button.pressed.connect(_on_brain_peek_pressed)
	brain_row.add_child(_brain_peek_button)

	_brain_draw_button = Button.new()
	_brain_draw_button.name = "BrainDrawButton"
	_brain_draw_button.icon = UIGlyphs.get_glyph("card_plus")
	_brain_draw_button.expand_icon = true
	_brain_draw_button.custom_minimum_size = Vector2(39, 36)
	_brain_draw_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brain_draw_button.size_flags_stretch_ratio = 2.0
	_brain_draw_button.pressed.connect(_on_brain_draw_pressed)
	brain_row.add_child(_brain_draw_button)
	# The next draw's price rides the button's top-right corner as a small
	# badge, leaving the card+ glyph full-size underneath.
	_brain_draw_cost_label = Label.new()
	_brain_draw_cost_label.add_theme_font_size_override("font_size", 9)
	_brain_draw_cost_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	_brain_draw_cost_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_brain_draw_cost_label.add_theme_constant_override("outline_size", 4)
	_brain_draw_cost_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_brain_draw_cost_label.offset_left = -18.0
	_brain_draw_cost_label.offset_right = -2.0
	_brain_draw_cost_label.offset_top = 1.0
	_brain_draw_cost_label.offset_bottom = 12.0
	_brain_draw_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_brain_draw_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brain_draw_button.add_child(_brain_draw_cost_label)
	_skin_hud_button(_brain_button, "brain")
	_skin_hud_button(_brain_peek_button, "peek")
	_skin_hud_button(_brain_draw_button, "buy")
	# The price sits where the board painted its little gold number.
	_brain_draw_cost_label.add_theme_font_size_override("font_size", 10)
	_brain_draw_cost_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_brain_draw_cost_label.position = Vector2(24, 2)
	_brain_draw_cost_label.size = Vector2(13, 13)
	_brain_draw_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Attack button (top): sword + damage + tempo cost + attacks until the
	# speed proc. Damage renders red beside the sword, so the button hosts an
	# HBox of labels instead of the single-colour built-in text.
	# Space is its only hotkey (designer, 2026-12-10): the tooltip heads with
	# a space-bar keycap, and says how many swings until the speed proc.
	var atk_btn := IconTooltipButton.new()
	atk_btn.tooltip_key = "Space"
	atk_btn.tooltip_title = "Auto attack"
	_attack_button = atk_btn
	_attack_button.name = "AttackButton"
	_attack_button.custom_minimum_size = Vector2(0, 36)
	_attack_button.size_flags_horizontal = Control.SIZE_FILL
	_attack_button.tooltip_text = _attack_tooltip(5, 1, 0, false)
	_attack_button.pressed.connect(_on_attack_pressed)
	# Hotkey badge in the top-left corner: a small space-bar keycap.
	var atk_key := IconTooltip.key_cap("Space", 0.0, 7)
	atk_key.name = "HotkeyBadge"
	atk_key.set_anchors_preset(Control.PRESET_TOP_LEFT)
	atk_key.position = Vector2(5, 3)
	_attack_button.add_child(atk_key)
	var atk_row := HBoxContainer.new()
	atk_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	atk_row.alignment = BoxContainer.ALIGNMENT_CENTER
	atk_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_row.add_theme_constant_override("separation", 5)
	# The sword is painted on the face: the numbers start just past it.
	atk_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	atk_row.offset_left = 44.0
	var atk_icon := TextureRect.new()
	atk_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST  # pixel art stays crisp under the linear canvas default
	atk_icon.texture = UIGlyphs.get_glyph("sword")
	atk_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	atk_icon.custom_minimum_size = Vector2(22, 22)
	atk_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	atk_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_row.add_child(atk_icon)
	atk_icon.visible = false
	_attack_damage_label = Label.new()
	_attack_damage_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	_attack_damage_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_row.add_child(_attack_damage_label)
	_attack_tempo_label = Label.new()
	_attack_tempo_label.text = "5T (0)"
	for l in [_attack_damage_label, _attack_tempo_label]:
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.03))
		l.add_theme_constant_override("outline_size", 4)
	_attack_tempo_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
	_attack_tempo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_row.add_child(_attack_tempo_label)
	_attack_button.add_child(atk_row)
	_skin_hud_button(_attack_button, "attack_slim")
	# Auto attack and Raise Shield share one row: the two basic actions side
	# by side, the shield showing the armor it gives beside its tempo.
	var attack_row := HBoxContainer.new()
	attack_row.name = "AttackRow"
	attack_row.add_theme_constant_override("separation", 0)
	attack_row.size_flags_horizontal = Control.SIZE_FILL
	vbox.add_child(attack_row)
	attack_row.add_child(_attack_button)

	# Raise Shield: always on the bar, greyed out without a shield
	_block_button = Button.new()
	_block_button.name = "BlockButton"
	_block_button.icon = UIGlyphs.get_glyph("shield")
	_block_button.text = "%dT" % BASIC_BLOCK_TEMPO
	_block_button.custom_minimum_size = Vector2(0, 36)
	_block_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_block_button.tooltip_text = "Equip a shield to activate button"
	_block_button.disabled = true
	_block_button.pressed.connect(_on_block_pressed)
	attack_row.add_child(_block_button)
	_skin_hud_button(_block_button, "block_slim")
	_block_button.add_theme_font_size_override("font_size", 14)
	# The Flash and Brain counters are exactly the shield button's width
	# (designer, 2026-10-31); their spend buttons share the rest of the row.
	for count_btn in [_flash_button, _brain_button]:
		count_btn.size_flags_horizontal = Control.SIZE_FILL
		count_btn.size_flags_stretch_ratio = 1.0
	for spend_btn in [_flash_move_button, _flash_block_button, _flash_proc_button,
			_brain_peek_button, _brain_draw_button]:
		spend_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spend_btn.size_flags_stretch_ratio = 1.0
	_block_button.resized.connect(_match_counters_to_shield)
	_match_counters_to_shield.call_deferred()

	# War Rack button (Brad only): swap hands with the gear on his back.
	_rack_button = Button.new()
	_rack_button.name = "RackButton"
	_rack_button.text = "Rack"
	_rack_button.custom_minimum_size = Vector2(0, 36)
	_rack_button.size_flags_horizontal = Control.SIZE_FILL
	_rack_button.pressed.connect(_on_rack_button_pressed)
	_rack_button.visible = false
	vbox.add_child(_rack_button)

	# Wait closes the attack row (designer, 2026-10-30: attack and shield take
	# 90% of a row as wide as the others, wait the last 10%): the raised hand
	# in a narrow frame, its 1 tempo in the tooltip.
	var wait_btn := Button.new()
	wait_btn.name = "WaitButton"
	wait_btn.tooltip_text = "Wait: advance the tempo clock by 1 without playing a card"
	wait_btn.pressed.connect(_on_wait_pressed)
	attack_row.add_child(wait_btn)
	_skin_hud_button(wait_btn, "wait_slim")

#endregion
#region TICK BAR & ACTION QUEUE
const TICK_SPEED_ROW_H := 22.0  # the row above the ticks ("Ready" sets its height, 21) plus the 1px separation

func _setup_tick_bar() -> void:
	## Build the 20-tick global tempo bar centered at the top of the screen,
	## framed like a little bookshelf (dark walnut box, gold trim, and a shelf
	## plank the tick "books" stand on) so it stands out.
	var ui := $UI as CanvasLayer

	# Outer frame: a wooden box with a thin gold line running the whole border.
	var frame := PanelContainer.new()
	frame.name = "TickBarFrame"
	ui.add_child(frame)
	# Anchored top-centre and shrink-wrapped to its contents so the wooden box
	# hugs the tick bars instead of leaving wide empty margins.
	frame.set_anchors_preset(Control.PRESET_CENTER_TOP)
	frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	frame.grow_vertical = Control.GROW_DIRECTION_END
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.offset_left = 0.0
	frame.offset_top = 32.0 - TICK_SPEED_ROW_H  # the speed row above the ticks; ticks stay put
	frame.offset_right = 0.0
	frame.offset_bottom = 0.0
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.16, 0.11, 0.07)          # dark walnut
	frame_style.set_border_width_all(2)
	frame_style.border_color = Color(0.82, 0.66, 0.28)      # thin gold line
	frame_style.set_corner_radius_all(5)
	frame_style.content_margin_left = 6
	frame_style.content_margin_right = 6
	frame_style.content_margin_top = 2
	frame_style.content_margin_bottom = 2
	frame_style.shadow_color = Color(0, 0, 0, 0.45)
	frame_style.shadow_size = 4
	frame.add_theme_stylebox_override("panel", frame_style)

	var tick_container := VBoxContainer.new()
	tick_container.name = "TickBarContainer"
	tick_container.add_theme_constant_override("separation", 1)
	frame.add_child(tick_container)

	# "Ready", the queue arrow, the speed tiers and pause sit on one row
	# ABOVE the ticks (designer, 2026-11-04); the frame starts higher by
	# that row so the ticks themselves stay where they were.
	var speed_row := HBoxContainer.new()
	speed_row.name = "TickSpeedRow"
	speed_row.alignment = BoxContainer.ALIGNMENT_CENTER
	speed_row.add_theme_constant_override("separation", 4)
	tick_container.add_child(speed_row)

	# Card name label
	_tick_bar_card_name_label = Label.new()
	_tick_bar_card_name_label.name = "TickBarCardName"
	_tick_bar_card_name_label.text = ""
	_tick_bar_card_name_label.visible = false  # only takes a line while a card is queued
	_tick_bar_card_name_label.add_theme_font_size_override("font_size", 11)
	_tick_bar_card_name_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_tick_bar_card_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tick_container.add_child(_tick_bar_card_name_label)

	# Bar row — the "books" standing on the shelf.
	var bar_hbox := HBoxContainer.new()
	bar_hbox.name = "TickBars"
	bar_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	bar_hbox.add_theme_constant_override("separation", 3)
	tick_container.add_child(bar_hbox)

	_tick_bar_rects.clear()
	for i in range(20):
		var bar := ColorRect.new()
		bar.custom_minimum_size = Vector2(13, 18)  # wide, short tick "books"
		bar.color = Color(0.15, 0.15, 0.2)  # Dim/inactive
		bar_hbox.add_child(bar)
		_tick_bar_rects.append(bar)

	# Shelf plank the tick books rest on: a wood strip capped with a gold edge.
	var shelf := Panel.new()
	shelf.name = "TickBarShelf"
	shelf.custom_minimum_size = Vector2(0, 4)
	shelf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shelf_style := StyleBoxFlat.new()
	shelf_style.bg_color = Color(0.28, 0.19, 0.11)          # lighter plank wood
	shelf_style.border_width_top = 1
	shelf_style.border_color = Color(0.82, 0.66, 0.28)      # gold shelf edge
	shelf_style.set_corner_radius_all(1)
	shelf.add_theme_stylebox_override("panel", shelf_style)
	tick_container.add_child(shelf)

	# Status label + queue dropdown arrow lead the row above the ticks, the
	# speed tiers after them (designer, 2026-11-04: all of it above).
	var label_row := speed_row

	_tick_bar_label = Label.new()
	_tick_bar_label.name = "TickBarLabel"
	_tick_bar_label.text = "Ready"
	_tick_bar_label.add_theme_font_size_override("font_size", 11)
	_tick_bar_label.add_theme_color_override("font_color", Color(0.7, 0.6, 0.4))
	_tick_bar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label_row.add_child(_tick_bar_label)

	_queue_toggle_btn = Button.new()
	_queue_toggle_btn.name = "QueueToggle"
	_queue_toggle_btn.text = "▾"
	_queue_toggle_btn.tooltip_text = "Show the action queue — cancel queued actions before their tempo starts"
	_queue_toggle_btn.custom_minimum_size = Vector2(22, 16)
	_queue_toggle_btn.add_theme_font_size_override("font_size", 11)
	_queue_toggle_btn.flat = true
	_queue_toggle_btn.pressed.connect(_toggle_action_queue)
	# The queue stays reachable while the game is paused: pause, open it,
	# pull a queued action — the pause button itself works the same way.
	_queue_toggle_btn.process_mode = Node.PROCESS_MODE_ALWAYS
	label_row.add_child(_queue_toggle_btn)

	# Speed tiers on the row above the ticks: tap an arrow to change the tick
	# speed in real time. ▶ is normal; more forward arrows are faster, rewind
	# arrows slower.
	var speed_gap := Control.new()
	speed_gap.custom_minimum_size.x = 10
	speed_row.add_child(speed_gap)
	_tick_speed_buttons.clear()
	for tier in TICK_SPEED_TIERS:
		var sbtn := Button.new()
		sbtn.text = tier["label"]
		sbtn.tooltip_text = "%.2f× speed (%.2fs per tick)" % [tier["mult"], tier["secs"]]
		sbtn.flat = true
		sbtn.custom_minimum_size = Vector2(24, 16)
		sbtn.add_theme_font_size_override("font_size", 10)
		sbtn.pressed.connect(_on_tick_speed_changed.bind(float(tier["secs"])))
		speed_row.add_child(sbtn)
		_tick_speed_buttons.append(sbtn)
		if is_equal_approx(float(tier["mult"]), 1.0):
			# Pause sits right beside the normal-speed ▶ on the counter: a
			# red stop sign that becomes a green play triangle while paused.
			speed_row.add_child(_build_pause_button())
	_update_tick_speed_buttons()

	# The dropdown itself: hangs below the tick bar, hidden until opened.
	_queue_panel = PanelContainer.new()
	_queue_panel.name = "ActionQueuePanel"
	_queue_panel.visible = false
	_queue_panel.process_mode = Node.PROCESS_MODE_ALWAYS  # its rows and ✕ buttons inherit this
	var q_style := StyleBoxFlat.new()
	q_style.bg_color = Color(0.09, 0.07, 0.05, 0.95)
	q_style.border_color = Color(0.82, 0.66, 0.28)
	q_style.set_border_width_all(1)
	q_style.set_corner_radius_all(4)
	q_style.content_margin_left = 8
	q_style.content_margin_right = 8
	q_style.content_margin_top = 6
	q_style.content_margin_bottom = 6
	_queue_panel.add_theme_stylebox_override("panel", q_style)
	tick_container.add_child(_queue_panel)

	_queue_list = VBoxContainer.new()
	_queue_list.add_theme_constant_override("separation", 2)
	_queue_panel.add_child(_queue_list)

func _build_pause_button() -> Button:
	## The pause toggle on the tempo ticker. Sized to the speed-tier arrows
	## (the glyph scales down to the row height) so the counter row reads as
	## one transport strip: ◀◀ ◀ ▶ ⏸ ▶▶ ▶▶▶.
	_pause_button = Button.new()
	_pause_button.name = "PauseButton"
	_pause_button.icon = UIGlyphs.get_glyph("stop_sign")
	_pause_button.expand_icon = true
	_pause_button.custom_minimum_size = Vector2(22, 16)
	_pause_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_button.tooltip_text = "Pause gameplay. Useful during tick resolution or multiplayer coordination."
	_pause_button.pressed.connect(_on_pause_pressed)
	var pause_normal := StyleBoxFlat.new()
	pause_normal.bg_color = Color(0.35, 0.25, 0.1)
	pause_normal.set_corner_radius_all(3)
	pause_normal.content_margin_left = 3
	pause_normal.content_margin_right = 3
	pause_normal.content_margin_top = 1
	pause_normal.content_margin_bottom = 1
	_pause_button.add_theme_stylebox_override("normal", pause_normal)
	var pause_hover := pause_normal.duplicate() as StyleBoxFlat
	pause_hover.bg_color = Color(0.45, 0.35, 0.15)
	_pause_button.add_theme_stylebox_override("hover", pause_hover)
	_pause_button.add_theme_stylebox_override("pressed", pause_hover)
	_pause_button.process_mode = Node.PROCESS_MODE_ALWAYS  # Works while tree is paused
	return _pause_button

func _update_tick_bar(ticks_elapsed: int, total_ticks: int, resolve_tick: int, card_name: String = "") -> void:
	## Update the 20-tick global tempo bar. This is a rolling counter that fills
	## on ALL tempo sources (cards, movement, attack, wait, block) and resets at 20.

	# Co-op: what is locked in and waiting on everyone's decision shows blue.
	var held: Array = _held_actions() if is_multiplayer else []
	if _tick_bar_card_name_label:
		if card_name == "" and not held.is_empty():
			_tick_bar_card_name_label.text = _held_summary(held)
			_tick_bar_card_name_label.add_theme_color_override("font_color", HOLD_COLOR)
			_tick_bar_card_name_label.visible = true
		else:
			_tick_bar_card_name_label.text = card_name
			_tick_bar_card_name_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
			_tick_bar_card_name_label.visible = card_name != ""

	var filled := tempo_manager.get_global_tempo() % 20
	var dim_color := Color(0.15, 0.15, 0.2)        # Empty / unfilled
	var filled_color := Color(0.4, 0.4, 0.55)      # Filled tick
	var resolve_color := Color(1.0, 0.85, 0.3)     # Resolve tick marker (upcoming)
	var active_card_color := Color(0.3, 0.8, 0.4)  # Ticks the active card will consume

	# Calculate resolve marker position (where in the 20-bar the card resolves)
	var resolve_bar_index: int = -1
	var card_end_bar_index: int = -1
	if total_ticks > 0 and ticks_elapsed < total_ticks:
		var ticks_until_resolve = resolve_tick - ticks_elapsed
		if ticks_until_resolve > 0:
			resolve_bar_index = (filled + ticks_until_resolve - 1) % 20
		var ticks_remaining = total_ticks - ticks_elapsed
		card_end_bar_index = (filled + ticks_remaining - 1) % 20

	for i in range(20):
		if i < filled:
			_tick_bar_rects[i].color = filled_color
		else:
			_tick_bar_rects[i].color = dim_color

	# Overlay card tempo markers if a card is active
	if total_ticks > 0 and ticks_elapsed < total_ticks:
		var ticks_remaining = total_ticks - ticks_elapsed
		var ticks_until_resolve = max(0, resolve_tick - ticks_elapsed)
		for t in range(ticks_remaining):
			var bar_idx := (filled + t) % 20
			if ticks_until_resolve > 0 and t == ticks_until_resolve - 1:
				_tick_bar_rects[bar_idx].color = resolve_color
			else:
				_tick_bar_rects[bar_idx].color = active_card_color

	# Held actions: the ticks they would take once released, in blue, after
	# whatever is already running (never past one lap of the bar).
	if not held.is_empty():
		var running: int = maxi(0, total_ticks - ticks_elapsed) if total_ticks > 0 else 0
		var held_ticks: int = mini(_held_tempo(held), 20 - mini(running, 20))
		for t in range(held_ticks):
			_tick_bar_rects[(filled + running + t) % 20].color = HOLD_COLOR

	if _tick_bar_label:
		var gt := tempo_manager.get_global_tempo()
		var idle := false
		if total_ticks > 0 and ticks_elapsed < total_ticks:
			_tick_bar_label.text = "(%d) Tick %d/%d (resolves tick %d)" % [gt, ticks_elapsed, total_ticks, resolve_tick]
		elif total_ticks > 0 and ticks_elapsed >= total_ticks:
			_tick_bar_label.text = "(%d) Complete" % gt
		else:
			idle = true
			_tick_bar_label.text = "(%d) %d / 20" % [gt, filled]
		if idle and not held.is_empty():
			_tick_bar_label.text += "  ·  %d on hold" % held.size()
			_tick_bar_label.add_theme_color_override("font_color", HOLD_COLOR)
		else:
			_tick_bar_label.add_theme_color_override("font_color", Color(0.7, 0.6, 0.4))

	_refresh_action_queue()

func _toggle_action_queue() -> void:
	_queue_open = not _queue_open
	if _queue_panel:
		_queue_panel.visible = _queue_open
	if _queue_toggle_btn:
		_queue_toggle_btn.text = "▴" if _queue_open else "▾"
	_refresh_action_queue()

func _refresh_action_queue() -> void:
	## Rebuild the dropdown rows from _pending_resolve_queue (latest
	## ACTION_QUEUE_MAX_ROWS). An action whose ticks have started is locked
	## ("ticking…"); anything still waiting carries a red ✕ to cancel it.
	if not _queue_open or _queue_list == null:
		return
	for child in _queue_list.get_children():
		child.queue_free()

	var held: Array = _held_actions() if is_multiplayer else []
	if _pending_resolve_queue.is_empty() and held.is_empty():
		var empty := Label.new()
		empty.text = "Nothing queued."
		empty.add_theme_font_size_override("font_size", 11)
		empty.add_theme_color_override("font_color", Color(0.5, 0.45, 0.4))
		_queue_list.add_child(empty)
		return

	var start: int = maxi(0, _pending_resolve_queue.size() - ACTION_QUEUE_MAX_ROWS)
	for i in range(start, _pending_resolve_queue.size()):
		var entry: Dictionary = _pending_resolve_queue[i]
		var card: Card = entry["card"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var name_lbl := Label.new()
		var action_name: String = card.card_name
		if is_multiplayer and entry.get("owner_index", 0) == 1:
			action_name += "  (P2)"
		name_lbl.text = action_name
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.custom_minimum_size = Vector2(140, 0)
		row.add_child(name_lbl)

		if tempo_manager.is_card_started(card):
			var ticking := Label.new()
			ticking.text = "ticking…"
			ticking.add_theme_font_size_override("font_size", 11)
			ticking.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
			row.add_child(ticking)
		else:
			var cancel_btn := Button.new()
			cancel_btn.text = "✕"
			cancel_btn.tooltip_text = "Cancel this action (it hasn't started ticking yet)"
			cancel_btn.custom_minimum_size = Vector2(22, 18)
			cancel_btn.add_theme_font_size_override("font_size", 12)
			cancel_btn.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3))
			cancel_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.55, 0.5))
			cancel_btn.pressed.connect(_cancel_queued_action.bind(card))
			row.add_child(cancel_btn)

		_queue_list.add_child(row)

	# Co-op: the actions on hold, in blue — put in, waiting on everyone's
	# decision. Their ✕ takes them back off hold.
	for h in held:
		var hrow := HBoxContainer.new()
		hrow.name = "HeldRow"
		hrow.add_theme_constant_override("separation", 6)
		var hname := Label.new()
		hname.text = "%s  (%s)" % [h["name"], _owner_tag(h["owner"])]
		hname.add_theme_font_size_override("font_size", 12)
		hname.add_theme_color_override("font_color", HOLD_COLOR)
		hname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hname.custom_minimum_size = Vector2(140, 0)
		hrow.add_child(hname)
		var hstate := Label.new()
		hstate.text = "on hold"
		hstate.add_theme_font_size_override("font_size", 11)
		hstate.add_theme_color_override("font_color", HOLD_COLOR)
		hrow.add_child(hstate)
		var release_btn := Button.new()
		release_btn.text = "✕"
		release_btn.tooltip_text = "Take this off hold (nothing has been spent)"
		release_btn.custom_minimum_size = Vector2(22, 18)
		release_btn.add_theme_font_size_override("font_size", 12)
		release_btn.add_theme_color_override("font_color", HOLD_COLOR)
		release_btn.pressed.connect(_release_held_action.bind(h["kind"], h["owner"], h["card"]))
		hrow.add_child(release_btn)
		_queue_list.add_child(hrow)

func _cancel_queued_action(card: Card) -> void:
	## Red ✕: pull a queued action before its tempo starts. Once its ticks
	## begin the player is locked in and this refuses.
	if tempo_manager.is_card_started(card):
		add_battle_log("Too late — that action's tempo is already ticking!", Color(1.0, 0.5, 0.4))
		_refresh_action_queue()
		return
	for i in range(_pending_resolve_queue.size()):
		var entry: Dictionary = _pending_resolve_queue[i]
		if entry["card"] != card:
			continue
		_pending_resolve_queue.remove_at(i)
		# Co-op: return the card to its OWNER's hand, not the active player's.
		var owner_idx: int = entry.get("owner_index", 0)
		if is_multiplayer and owner_idx != _active_index:
			var prev_p := player
			var prev_d := deck_manager
			player = _p1_player if owner_idx == 0 else _p2_player
			deck_manager = _p1_deck_manager if owner_idx == 0 else _p2_deck_manager
			_return_dead_target_card(card, entry["data"], "cancelled")
			_refund_cancelled_action_cost(player, entry["data"])
			player = prev_p
			deck_manager = prev_d
		else:
			_return_dead_target_card(card, entry["data"], "cancelled")
			_refund_cancelled_action_cost(player, entry["data"])
		_on_hand_updated()
		update_deck_info()
		_refresh_action_queue()
		return

func _refund_cancelled_action_cost(p, data: Dictionary) -> void:
	## A voluntary cancel gives back exactly what the play cost — the mana
	## spent (or health, when Demonic Rage paid). Dead-target returns keep
	## their existing behavior; this runs only from the queue's red ✕.
	var mana_spent: int = data.get("mana_spent", 0)
	var health_spent: int = data.get("health_spent", 0)
	if mana_spent <= 0 and health_spent <= 0:
		return
	var stats = p.get_stats() if p else null
	if not stats:
		return
	stats.refund_action_cost(mana_spent, health_spent)
	var parts: Array[String] = []
	if mana_spent > 0:
		parts.append("%d mana" % mana_spent)
	if health_spent > 0:
		parts.append("%d health" % health_spent)
	add_battle_log("Refunded %s." % " and ".join(parts), Color(0.5, 0.8, 1.0))

## Redraw the tempo ticker from where things stand now: the ticking card's
## progress if one is running, the idle counter otherwise. (Held co-op
## actions are painted by _update_tick_bar either way.)
func _refresh_tick_bar() -> void:
	if tempo_manager == null or _tick_bar_rects.is_empty():
		return
	if tempo_manager.is_ticking():
		var progress := tempo_manager.get_active_card_progress()
		if not progress.is_empty():
			var card_name = ""
			# Get card name from the pending resolve queue
			for qe in _pending_resolve_queue:
				if qe["card"] and qe["card"].card_name:
					card_name = qe["card"].card_name
					break
			_update_tick_bar(progress["ticks_elapsed"], progress["total_ticks"], progress["resolve_tick"], card_name)
			return
	_update_tick_bar(0, 0, 0, "")

# ---- Co-op: actions on hold in the tempo ticker (designer, 2026-12-21) ----

## A locked-in card or move is put in but not yet running: it waits for
## everyone's decision (Play Cards / Move Players). The ticker shows it blue.
const HOLD_COLOR := Color(0.35, 0.65, 1.0)

func _owner_tag(owner_idx: int) -> String:
	return "P2" if owner_idx == 1 else "P1"

## Every action on hold, cards first: [{"kind": "card"|"move", "owner": int,
## "name": String, "tempo": int, "card": Card or null}]. A card's tempo is
## its printed cost (what it will really cost is settled when it is played).
func _held_actions() -> Array:
	var out: Array = []
	for e in _locked_cards:
		var c: Card = e["card"]
		if c == null:
			continue
		out.append({"kind": "card", "owner": int(e["owner"]), "name": c.card_name,
			"tempo": maxi(0, c.get_burden_tempo_cost()), "card": c})
	for idx in _locked_moves:
		var spaces: int = int(_locked_moves[idx]["spaces"])
		out.append({"kind": "move", "owner": int(idx), "name": "Move %d" % spaces, "tempo": spaces, "card": null})
	return out

## The tempo the held actions would take once released. Each hero's cards run
## one after another while the heroes run side by side, so it is the longest
## hero's total; locked moves step together, so theirs is the longest move.
func _held_tempo(held: Array) -> int:
	var per_owner: Dictionary = {}
	var longest_move := 0
	for h in held:
		if h["kind"] == "move":
			longest_move = maxi(longest_move, int(h["tempo"]))
		else:
			per_owner[h["owner"]] = int(per_owner.get(h["owner"], 0)) + int(h["tempo"])
	var cards_tempo := 0
	for o in per_owner:
		cards_tempo = maxi(cards_tempo, int(per_owner[o]))
	return cards_tempo + longest_move

## The ticker's one-line summary of what is on hold.
func _held_summary(held: Array) -> String:
	var names: PackedStringArray = []
	for h in held:
		names.append("%s (%s)" % [h["name"], _owner_tag(h["owner"])])
	return "On hold: " + ", ".join(names)

## Take a held action back off hold (the queue's ✕): nothing was spent, so
## nothing is refunded — the card never left the hand, the hero never moved.
func _release_held_action(kind: String, owner_idx: int, card: Card) -> void:
	if kind == "card":
		for i in range(_locked_cards.size()):
			if _locked_cards[i]["card"] == card:
				_locked_cards.remove_at(i)
				add_battle_log("%s taken off hold." % card.card_name, HOLD_COLOR)
				break
		if _play_cards_button:
			_play_cards_button.text = "▶ Play Cards (%d)" % _locked_cards.size()
			_play_cards_button.visible = not _locked_cards.is_empty()
		update_card_highlights()
	elif _locked_moves.has(owner_idx):
		_locked_moves.erase(owner_idx)
		_remove_locked_marker(owner_idx)
		if _move_players_button:
			_move_players_button.visible = not _locked_moves.is_empty()
		add_battle_log("%s movement taken off hold." % _owner_tag(owner_idx), HOLD_COLOR)
	_refresh_tick_bar()

func _reset_tick_bar() -> void:
	## Reset the tick bar to idle state but still show global tempo progress.
	if _tick_bar_card_name_label:
		_tick_bar_card_name_label.text = ""
		_tick_bar_card_name_label.visible = false
	# Show the global counter even when no card is active
	_update_tick_bar(0, 0, 0, "")

#endregion
#region STAT BARS & HUD GAUGES
## The designer's stat block (tools/cut_hud_panels.py, 2026-10-29; was flat
## coloured bars): each bar is a TextureProgressBar (the empty track under,
## the painted fill clipped to the value) under its frame (the vine-wrapped
## health bar, the gem-capped unerring bar, the crystal-ended mana bar, the
## leather carry bar with its backpack, the gold XP track), with the shield
## badge, the mana-regen flame and the level's gold diamonds beside them.
## Positions are the art's own (screen px; the cutter prints them).
const HUD_ART := "res://assets/textures/ui/hud/"
const STAT_ORIGIN := Vector2(5, 11)   # the block's top-left in the cut art's px
const STAT_BARS := {
	# name: [frame rect, fill rect, label font size (0: none)]
	"hp": [Rect2(8, 11, 306, 36), Rect2(38, 24, 253, 17), 12],
	"unerring": [Rect2(19, 45, 285, 21), Rect2(30, 48, 262, 15), 10],
	"mana": [Rect2(5, 64, 308, 30), Rect2(38, 72, 252, 16), 12],
	"carry": [Rect2(10, 93, 289, 22), Rect2(38, 99, 248, 13), 10],
	"xp": [Rect2(28, 116, 276, 11), Rect2(38, 119, 259, 5), 0],
}
const STAT_BLOCK_H := 116.0   # the block's height (to the XP track's foot)

func _setup_stat_bars() -> void:
	## Create the stacked HP / Unerring / Mana / Carry / XP bars top-left.
	var ui := $UI as CanvasLayer
	var stat_container := Control.new()
	stat_container.name = "StatBarsContainer"
	ui.add_child(stat_container)
	stat_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# Top-left corner (there is no minimap beside it any more).
	stat_container.offset_left = STATUS_LEFT
	stat_container.offset_top = 8.0
	stat_container.offset_right = STATUS_LEFT + 372.0
	stat_container.offset_bottom = 8.0 + STAT_BLOCK_H
	# The block must not swallow the status rows' hover beneath it; the bars
	# themselves still get their own input.
	stat_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var hp_pair := _create_stat_bar_with_label(stat_container, "HPBar", "hp")
	_hp_bar = hp_pair[0]
	_hp_bar_label = hp_pair[1]
	_setup_temp_hp_layer()
	_setup_armor_shield()

	var un_pair := _create_stat_bar_with_label(stat_container, "UnerringBar", "unerring")
	_unerring_bar = un_pair[0]
	_unerring_bar_label = un_pair[1]
	_unerring_bar.tooltip_text = "Unerring armor: the capped shell your periodic-armor items and Arm/Cyc nodes regrow. Hits and decay eat it first."

	var mana_pair := _create_stat_bar_with_label(stat_container, "ManaBar", "mana")
	_mana_bar = mana_pair[0]
	_mana_bar_label = mana_pair[1]
	# Hovering the mana bar lists how much mana each maintained card reserves.
	_mana_reserve_tip = ManaReserveTooltip.new()
	_mana_reserve_tip.name = "ManaReserveTooltip"
	_mana_bar.get_parent().add_child(_mana_reserve_tip)
	_setup_mana_regen_drop()

	var carry_pair := _create_stat_bar_with_label(stat_container, "CarryBar", "carry")
	_carry_bar = carry_pair[0]
	_carry_bar_label = carry_pair[1]

	# The XP track is too thin for a number; the level sits between the gold
	# diamonds to its right.
	var xp_pair := _create_stat_bar_with_label(stat_container, "XPBar", "xp")
	_xp_bar = xp_pair[0]
	var xp_wrap: Control = _xp_bar.get_parent()
	var xp_fill: Rect2 = STAT_BARS["xp"][1]
	for d in [["lvl_left", Vector2(308, 116)], ["lvl_right", Vector2(357, 116)]]:
		var gem := TextureRect.new()
		gem.texture = load(HUD_ART + d[0] + ".png")
		gem.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gem.position = d[1] - xp_fill.position + Vector2(0, -3)
		xp_wrap.add_child(gem)
	_level_badge_label = Label.new()
	_level_badge_label.name = "LevelBadge"
	_level_badge_label.text = "Lvl: 1"
	_level_badge_label.tooltip_text = "Character level"
	_level_badge_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_level_badge_label.add_theme_font_size_override("font_size", 13)
	_level_badge_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.2))
	_level_badge_label.add_theme_color_override("font_outline_color", Color(0.12, 0.07, 0.0, 0.95))
	_level_badge_label.add_theme_constant_override("outline_size", 4)
	_level_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_level_badge_label.position = Vector2(320, 110) - xp_fill.position
	_level_badge_label.size = Vector2(37, 18)
	xp_wrap.add_child(_level_badge_label)

	# Buffs and debuffs sit directly under the stat block.
	_reposition_status_bars()

func _create_stat_bar_with_label(parent: Control, bar_name: String, art: String) -> Array:
	## One painted bar: the track and fill as a TextureProgressBar in the
	## bar's interior, its frame over them, the live number centred on top.
	## Returns [bar, label] (label null for the XP track).
	var spec: Array = STAT_BARS[art]
	var frame_rect: Rect2 = spec[0]
	var fill_rect: Rect2 = spec[1]
	var wrapper := Control.new()
	wrapper.name = bar_name + "Wrapper"
	wrapper.position = fill_rect.position - STAT_ORIGIN
	wrapper.size = fill_rect.size
	wrapper.custom_minimum_size = fill_rect.size
	wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(wrapper)

	var bar := TextureProgressBar.new()
	bar.name = bar_name
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.texture_under = load(HUD_ART + "bar_%s_under.png" % art)
	bar.texture_progress = load(HUD_ART + "bar_%s_fill.png" % art)
	bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bar.fill_mode = TextureProgressBar.FILL_LEFT_TO_RIGHT
	bar.max_value = 100
	bar.value = 0
	wrapper.add_child(bar)

	var frame := TextureRect.new()
	frame.name = bar_name + "Frame"
	frame.texture = load(HUD_ART + "bar_%s_frame.png" % art)
	frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = frame_rect.position - fill_rect.position
	wrapper.add_child(frame)

	var lbl: Label = null
	if int(spec[2]) > 0:
		lbl = Label.new()
		lbl.name = bar_name + "Label"
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.add_theme_font_size_override("font_size", int(spec[2]))
		lbl.add_theme_color_override("font_color", Color(1.0, 0.97, 0.9))
		lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03))
		lbl.add_theme_constant_override("outline_size", 4)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrapper.add_child(lbl)
	return [bar, lbl]

func _setup_mana_regen_drop() -> void:
	## The designer's blue flame right of the mana bar. The number in it is the
	## tempo remaining until the next mana-regen tick.
	if not _mana_bar:
		return
	var wrapper := _mana_bar.get_parent()
	var drop := Control.new()
	drop.name = "ManaRegenDrop"
	drop.mouse_filter = Control.MOUSE_FILTER_STOP
	drop.tooltip_text = "Tempo until your next mana regen"
	drop.position = Vector2(332, 70) - (STAT_BARS["mana"][1] as Rect2).position
	drop.size = Vector2(30, 34)
	wrapper.add_child(drop)

	var tex := TextureRect.new()
	tex.texture = load(HUD_ART + "mana_flame.png")
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drop.add_child(tex)

	_mana_regen_drop_label = Label.new()
	_mana_regen_drop_label.add_theme_font_size_override("font_size", 12)
	_mana_regen_drop_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_mana_regen_drop_label.add_theme_color_override("font_outline_color", Color(0.05, 0.15, 0.35))
	_mana_regen_drop_label.add_theme_constant_override("outline_size", 4)
	_mana_regen_drop_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mana_regen_drop_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Centred over the round (lower) part of the flame.
	_mana_regen_drop_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mana_regen_drop_label.offset_top = 9.0
	_mana_regen_drop_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drop.add_child(_mana_regen_drop_label)

func _update_mana_regen_indicator() -> void:
	if not _mana_regen_drop_label or not player:
		return
	var stats := player.get_stats()
	if stats:
		_mana_regen_drop_label.text = "%d" % stats.get_tempo_until_mana_regen()

## Temp HP on the health bar (designer, 2026-12-03): a light-pink fill
## under the health fill reaching current + temp health, so the bar extends
## past your health by the temp health. When current + temp is more than max
## the whole bar is scaled to it. The pink fill is the bar's own fill art
## recoloured light pink (its shading kept, lightly), and the track moves
## under it.
const TEMP_HP_PINK := Color(1.0, 0.72, 0.84)
var _temp_hp_bar: TextureProgressBar = null

func _setup_temp_hp_layer() -> void:
	if not (_hp_bar is TextureProgressBar):
		return
	var hp := _hp_bar as TextureProgressBar
	var pink := TextureProgressBar.new()
	pink.name = "TempHPBar"
	pink.set_anchors_preset(Control.PRESET_FULL_RECT)
	pink.texture_under = hp.texture_under
	pink.texture_progress = _pinked(hp.texture_progress)
	pink.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pink.fill_mode = hp.fill_mode
	pink.max_value = 100
	pink.value = 0
	pink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp.get_parent().add_child(pink)
	hp.get_parent().move_child(pink, hp.get_index())  # beneath the health fill
	hp.texture_under = null  # the track is drawn once, under the pink
	_temp_hp_bar = pink

## The fill art in light pink: each texel's brightness, its alpha kept.
static func _pinked(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			# Light throughout: the art's shading only moves it between 80%
			# and 100% of the pink, so the dark red fill reads light pink.
			var lum: float = clampf(maxf(c.r, maxf(c.g, c.b)) * 1.4, 0.0, 1.0)
			var k: float = lerpf(0.8, 1.0, lum)
			img.set_pixel(x, y, Color(TEMP_HP_PINK.r * k, TEMP_HP_PINK.g * k, TEMP_HP_PINK.b * k, c.a))
	return ImageTexture.create_from_image(img)

## Health, temp health and max on the bar and its label.
func _draw_hp_bar(current: int, max_hp: int) -> void:
	var temp: int = 0
	var st = player.get_stats() if player else null
	if st:
		temp = maxi(0, int(st.current_temp_health))
	var scale: int = maxi(max_hp, current + temp)
	if _hp_bar:
		_hp_bar.max_value = scale
		_hp_bar.value = current
	if _temp_hp_bar:
		_temp_hp_bar.max_value = scale
		_temp_hp_bar.value = current + temp
		_temp_hp_bar.visible = temp > 0
	if _hp_bar_label:
		var pct := int(float(current) / float(max_hp) * 100.0) if max_hp > 0 else 0
		if temp > 0:
			_hp_bar_label.text = "%d +%d/%d (%d%%)" % [current, temp, max_hp, pct]  # the + is the temp health
		else:
			_hp_bar_label.text = "%d/%d (%d%%)" % [current, max_hp, pct]

func _setup_armor_shield() -> void:
	## The designer's vine-hung shield right of the HP bar, showing armour.
	if not _hp_bar:
		return
	var wrapper := _hp_bar.get_parent()
	var badge := Control.new()
	badge.name = "ArmorShield"
	badge.mouse_filter = Control.MOUSE_FILTER_STOP
	badge.tooltip_text = "Armor: regular + unerring. Hits and decay eat the unerring shell first."
	badge.position = Vector2(319, 16) - (STAT_BARS["hp"][1] as Rect2).position
	badge.size = Vector2(54, 51)
	wrapper.add_child(badge)

	var tex := TextureRect.new()
	tex.texture = load(HUD_ART + "armor_shield.png")
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(tex)

	_armor_shield_label = Label.new()
	_armor_shield_label.add_theme_font_size_override("font_size", 16)
	_armor_shield_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_armor_shield_label.add_theme_color_override("font_outline_color", Color(0.06, 0.08, 0.14))
	_armor_shield_label.add_theme_constant_override("outline_size", 5)
	_armor_shield_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_armor_shield_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_armor_shield_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_armor_shield_label.offset_top = 2.0
	_armor_shield_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(_armor_shield_label)

func _reposition_status_bars() -> void:
	## Stack the debuff and buff rows directly beneath the stat block.
	var left := STATUS_LEFT
	var right := STATUS_LEFT + 360.0
	var top := 8.0 + STAT_BLOCK_H + 4.0
	if debuff_bar:
		debuff_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
		debuff_bar.offset_left = left
		debuff_bar.offset_top = top
		debuff_bar.offset_right = right
		debuff_bar.offset_bottom = top + 30.0
	if buff_bar:
		buff_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
		buff_bar.offset_left = left
		buff_bar.offset_top = top + 32.0
		buff_bar.offset_right = right
		buff_bar.offset_bottom = top + 62.0

#endregion
#region PILE BUTTONS & DECK INFO
func _setup_deck_info_vertical() -> void:
	## Draw and Discard piles become card-stack buttons on opposite edges:
	## Draw on the left (green up-arrow + turns-until-draw), Discard on the
	## right (yellow down-arrow + count). The Deck box lives in the top HUD bar.
	var ui := $UI as CanvasLayer

	# Draw pile — sits at the TOP of the left-side action column (above Attack),
	# so it moves down to fill space along with the rest of the cluster.
	var draw_pair := _create_pile_button("DrawButton", true, Color(0.5, 0.95, 0.5))
	_draw_pile_btn = draw_pair[0]
	draw_label = draw_pair[1]
	_draw_pile_btn.pressed.connect(_pile_popup.toggle.bind("draw"))
	# The cards left in the draw pile, yellow, in the face's bottom-left
	# corner (designer, 2026-12-09) — the green number is the tempo to the
	# next draw, this one the pile itself.
	_draw_count_label = Label.new()
	_draw_count_label.name = "DrawButtonCount"
	_draw_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_count_label.add_theme_font_size_override("font_size", 14)
	_draw_count_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	_draw_count_label.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.03))
	_draw_count_label.add_theme_constant_override("outline_size", 5)
	_draw_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_draw_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_draw_count_label.position = Vector2(4, 33)
	_draw_count_label.size = Vector2(24, 18)
	_draw_pile_btn.add_child(_draw_count_label)

	# The draw pile sits in a row with a small ⓘ button beside it. Clicking ⓘ
	# opens a small popup with max/current hand size and any active overflow
	# effects.
	var draw_row := HBoxContainer.new()
	draw_row.name = "DrawRow"
	draw_row.add_theme_constant_override("separation", 0)
	draw_row.add_child(_draw_pile_btn)
	_hand_info_btn = Button.new()
	_hand_info_btn.name = "HandInfoButton"
	_hand_info_btn.focus_mode = Control.FOCUS_NONE
	_skin_hud_button(_hand_info_btn, "info")
	_hand_info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hand_info_btn.tooltip_text = "Hand size and overflow info"
	_hand_info_btn.pressed.connect(_toggle_hand_info_popup)
	draw_row.add_child(_hand_info_btn)
	# Cory's gauntlet-mana / Jeremy's ring-double clock: a small gauntlet or
	# ring beside the pile whose three bands light as the passive nears its
	# next trigger. Hidden for everyone else (refreshed once the character
	# is known, then with the gauntlet skill circles).
	_pile_passive_icon = PilePassiveIcon.new()
	_pile_passive_icon.name = "PilePassiveIcon"
	_pile_passive_icon.visible = false
	_pile_passive_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	draw_row.add_child(_pile_passive_icon)
	if _action_vbox:
		_action_vbox.add_child(draw_row)
		_action_vbox.move_child(draw_row, 0)  # top of the column

	# The popup itself lives on the UI layer, hidden until asked for.
	_hand_info_popup = PanelContainer.new()
	_hand_info_popup.name = "HandInfoPopup"
	_hand_info_popup.visible = false
	var hip_style := StyleBoxFlat.new()
	hip_style.bg_color = Color(0.1, 0.1, 0.15, 0.96)
	hip_style.border_color = Color(0.45, 0.7, 1.0)
	hip_style.set_border_width_all(1)
	hip_style.set_corner_radius_all(6)
	hip_style.content_margin_left = 10
	hip_style.content_margin_right = 10
	hip_style.content_margin_top = 8
	hip_style.content_margin_bottom = 8
	_hand_info_popup.add_theme_stylebox_override("panel", hip_style)
	_hand_info_vbox = VBoxContainer.new()
	_hand_info_vbox.add_theme_constant_override("separation", 3)
	_hand_info_popup.add_child(_hand_info_vbox)
	window_layer().add_child(_hand_info_popup)

	# Discard pile — right edge.
	var disc_wrap := Control.new()
	disc_wrap.name = "DiscardButtonContainer"
	ui.add_child(disc_wrap)
	disc_wrap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	disc_wrap.offset_left = -8.0 - 79.0    # the designer's stone face
	disc_wrap.offset_top = -132.0 - 79.0
	disc_wrap.offset_right = -8.0
	disc_wrap.offset_bottom = -132.0
	var disc_pair := _create_pile_button("DiscardButton", false, Color(1.0, 0.85, 0.25))
	_discard_pile_btn = disc_pair[0]
	discard_label = disc_pair[1]
	_discard_pile_btn.pressed.connect(_pile_popup.toggle.bind("discard"))
	_discard_pile_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	disc_wrap.add_child(_discard_pile_btn)


func _create_pile_button(btn_name: String, is_draw: bool, number_color: Color) -> Array:
	## A pile button in the designer's stone face (the card stack with its
	## green up-arrow for Draw, gold down-arrow for Discard), the live count
	## where the board painted its number. Returns [button, number_label].
	var face := "draw" if is_draw else "discard"
	var btn := Button.new()
	btn.name = btn_name
	_skin_hud_button(btn, face)
	var num := Label.new()
	num.name = btn_name + "Number"
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	num.add_theme_font_size_override("font_size", 15)
	num.add_theme_color_override("font_color", number_color)
	num.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.03))
	num.add_theme_constant_override("outline_size", 5)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var c: Vector2 = HUD_FACES[face][1]
	num.position = c - Vector2(14, 10)
	num.size = Vector2(28, 20)
	btn.add_child(num)
	return [btn, num]

func _on_pause_pressed() -> void:
	_is_paused = not _is_paused
	if _is_paused:
		get_tree().paused = true
		_pause_button.icon = UIGlyphs.get_glyph("play")
		_pause_button.tooltip_text = "Resume gameplay."
		add_battle_log("PAUSED", Color(1.0, 0.85, 0.3))
		print("[MAIN] Game paused")
	else:
		get_tree().paused = false
		_pause_button.icon = UIGlyphs.get_glyph("stop_sign")
		_pause_button.tooltip_text = "Pause gameplay. Useful during tick resolution or multiplayer coordination."
		print("[MAIN] Game resumed")

#endregion
#region BATTLE LOG
func _setup_battle_log() -> void:
	var ui := $UI as CanvasLayer

	# Outer container to hold toggle button + log panel vertically, tucked
	# directly under the HUD icon bar (which ends at y = 60).
	var outer := VBoxContainer.new()
	outer.name = "BattleLogOuter"
	ui.add_child(outer)
	outer.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	outer.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	outer.grow_vertical = Control.GROW_DIRECTION_END
	outer.offset_left = -200.0
	outer.offset_top = 66.0
	outer.offset_right = -8.0
	outer.offset_bottom = 306.0
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Minimize / expand toggle button
	_battle_log_toggle_btn = Button.new()
	_battle_log_toggle_btn.name = "BattleLogToggle"
	_battle_log_toggle_btn.text = "Log"
	_battle_log_toggle_btn.custom_minimum_size = Vector2(60, 22)
	_battle_log_toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_battle_log_toggle_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.12, 0.12, 0.18, 0.9)
	btn_style.border_color = Color(0.3, 0.3, 0.45, 0.6)
	btn_style.border_width_bottom = 1
	btn_style.border_width_top = 1
	btn_style.border_width_left = 1
	btn_style.border_width_right = 1
	btn_style.corner_radius_top_left = 3
	btn_style.corner_radius_top_right = 3
	btn_style.corner_radius_bottom_left = 0
	btn_style.corner_radius_bottom_right = 0
	_battle_log_toggle_btn.add_theme_stylebox_override("normal", btn_style)
	_battle_log_toggle_btn.add_theme_font_size_override("font_size", 11)
	_battle_log_toggle_btn.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_battle_log_toggle_btn.pressed.connect(_on_battle_log_toggle)
	outer.add_child(_battle_log_toggle_btn)

	battle_log_panel = PanelContainer.new()
	battle_log_panel.name = "BattleLogPanel"
	battle_log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	battle_log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(battle_log_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.1, 0.85)
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.3, 0.3, 0.45, 0.6)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	battle_log_panel.add_theme_stylebox_override("panel", style)
	EmeraldTheme.apply_in_game(outer)  # the log and its toggle, in Emerald Sanctum

	battle_log_label = RichTextLabel.new()
	battle_log_label.name = "BattleLogLabel"
	battle_log_label.bbcode_enabled = true
	battle_log_label.scroll_following = true
	# The mouse wheel scrolls the log back over what happened (it stops
	# following new lines while scrolled up, and resumes at the bottom).
	battle_log_label.scroll_active = true
	battle_log_label.mouse_filter = Control.MOUSE_FILTER_STOP
	battle_log_label.add_theme_font_size_override("normal_font_size", 13)
	battle_log_label.add_theme_color_override("default_color", Color(0.8, 0.8, 0.85))
	battle_log_panel.add_child(battle_log_label)

func _on_battle_log_toggle() -> void:
	_battle_log_minimized = not _battle_log_minimized
	battle_log_panel.visible = not _battle_log_minimized

## Every battle-log line, for anything that reads the fight without a UI
## (the headless sim counts passive triggers from it).
signal battle_logged(msg: String)

func add_battle_log(msg: String, color: Color = Color(0.8, 0.8, 0.85)) -> void:
	battle_logged.emit(msg)
	if not battle_log_label:
		return
	var hex := color.to_html(false)
	battle_log_label.append_text("[color=#%s]%s[/color]\n" % [hex, msg])
	# Trim the oldest lines one paragraph at a time, so the kept lines hold
	# their colours and a player scrolled back through the log stays put.
	while battle_log_label.get_paragraph_count() > BATTLE_LOG_MAX_LINES + 1:
		battle_log_label.remove_paragraph(0)

#endregion
#region BASIC ATTACK
## Stun stops everything (designer's ruling): every player-initiated action —
## attack, block, Sidestep / Flash Cut, Quick hands, gauntlet skills, Brain
## draw / peek, gear swaps, Quiver and Manifest plays — asks this first and
## spends nothing when it refuses. Wait is the one action left open, or a
## stun could never tick off. Card plays and movement are refused by
## DebuffManager.can_play_cards / can_move already.
func _stun_refuses(action: String) -> bool:
	var dm := player.get_debuff_manager() if player else null
	if dm and not dm.can_act():
		add_battle_log("Cannot %s — Stunned!" % action, Color(1.0, 0.4, 0.4))
		print("[MAIN] %s refused — Stunned" % action)
		return true
	return false

## Blind's miss roll for a swing that is not a card (the auto attack, Flash
## Cut) — the same chance an Attack card rolls. Costs were already paid; a
## miss only loses the hit, as a blinded card does.
func _blind_misses(what: String, target) -> bool:
	var dm := player.get_debuff_manager() if player else null
	if dm == null or not dm.roll_blind_miss():
		return false
	var victim: String = target.enemy_name if target is Enemy and is_instance_valid(target) else "the target"
	add_battle_log("%s missed %s — Blinded!" % [what, victim], Color(0.85, 0.85, 0.4))
	print("[MAIN] %s missed — blinded!" % what)
	return true

func _on_attack_pressed() -> void:
	## The button works like selecting a card: it arms the attack, and the
	## player then clicks the enemy they want to hit (see _unhandled_input).
	## Pressing again disarms it.
	if _basic_attack_pending:
		_set_basic_attack_pending(false)
		return

	var stats := player.get_stats()
	if not stats:
		return

	if _stun_refuses("attack"):
		return
	var debuff_mgr := player.get_debuff_manager()
	if debuff_mgr:
		if not debuff_mgr.can_play_cards():
			add_battle_log("Cannot attack — Stunned or Frozen!", Color(1.0, 0.4, 0.4))
			print("[MAIN] Basic Attack - Cannot attack while Stunned or Frozen!")
			return
		if not debuff_mgr.can_play_attack_cards():
			add_battle_log("Cannot attack — Disarmed!", Color(1.0, 0.4, 0.4))
			print("[MAIN] Basic Attack - Cannot attack while Disarmed!")
			return

	# Arm the attack; deselect any card so the targeting modes never overlap.
	_pending_gauntlet_skill = null
	if selected_card_index >= 0:
		selected_card_index = -1
		if range_indicator:
			range_indicator.hide_range()
		if aoe_indicator:
			aoe_indicator.hide_indicator()
		update_card_highlights()
	_set_basic_attack_pending(true)
	add_battle_log("Attack armed — click an enemy within reach.", Color(1.0, 0.85, 0.4))

## Life Swap's chosen enemy takes the swapped HP as the player's own hit.
func _life_swap_strike(enemy: Enemy, amount: int) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead:
		return
	PlayerStats.hit_source_direct = true
	enemy.take_damage(amount, true)
	PlayerStats.hit_source_direct = false
	add_battle_log("Life Swap: %d damage to %s." % [amount, enemy.enemy_name], Color(0.8, 0.4, 0.5))

func _set_basic_attack_pending(pending: bool) -> void:
	_basic_attack_pending = pending
	# Tint the button while armed so the mode is visible.
	if _attack_button:
		_attack_button.modulate = Color(1.0, 0.75, 0.55) if pending else Color(1, 1, 1)

## The armed basic attack fires at the clicked enemy. The range check happens
## HERE, against the enemy the player chose — never auto-picked, and never
## walking the player into range.
## `free`: a passive's free auto attack (Lethal Resourcefulness) — lands at
## once for no tempo, like Steady, through the same pipeline otherwise.
func _execute_basic_attack(target: Enemy, free: bool = false) -> void:
	var stats := player.get_stats()
	if not stats:
		return

	# A passive's free swing (Lethal Resourcefulness) is still the stunned
	# character swinging, so the stun stops it too.
	if _stun_refuses("attack"):
		_set_basic_attack_pending(false)
		return
	var debuff_mgr := player.get_debuff_manager()
	if debuff_mgr:
		if not debuff_mgr.can_play_cards():
			add_battle_log("Cannot attack — Stunned or Frozen!", Color(1.0, 0.4, 0.4))
			return
		if not debuff_mgr.can_play_attack_cards():
			add_battle_log("Cannot attack — Disarmed!", Color(1.0, 0.4, 0.4))
			return

	# Reach: the next tile with a melee weapon; a bow shoots the auto attack
	# out to 5 tiles (the Attack card's Conditional rule), paying a tempo
	# for the draw. Out of range = the swing simply doesn't happen.
	var reach := _basic_attack_reach()
	var tiles := _get_distance_to_target(target)
	if tiles > reach:
		if _basic_attack_is_ranged():
			add_battle_log("Out of range! %s is %d tiles away (bow reaches %d)" % [target.enemy_name, tiles, reach], Color(1.0, 0.4, 0.4))
		elif reach > 1:
			add_battle_log("Out of melee range! %s is %d tiles away (Reach: %d)" % [target.enemy_name, tiles, reach], Color(1.0, 0.4, 0.4))
		else:
			add_battle_log("Out of melee range! %s is %d tiles away (need adjacent)" % [target.enemy_name, tiles], Color(1.0, 0.4, 0.4))
		print("[MAIN] Basic Attack - %s out of reach (%d > %d)" % [target.enemy_name, tiles, reach])
		return

	_set_basic_attack_pending(false)

	# NOTE: the swing animation plays when the attack RESOLVES (immediately for
	# Steady/zero-tempo below, otherwise on its resolve tick in
	# _resolve_queued_card) so the motion lines up with the hit.

	# Damage: flat baseline + strength modifier (get_effective_physical_damage
	# already applies Flurry Form's per-hit penalty). Killing Rhythm's armed
	# bonus, if any, is spent on this swing.
	var damage = stats.get_basic_attack_damage()
	damage += stats.consume_pending_dex_bonus_damage()
	# Weighted Strikes: a heavy one-handed weapon's heft adds to the basic swing.
	if stats.keystone_str_weight_basic:
		var ba_inv = player.get_inventory()
		if ba_inv:
			damage += ba_inv.get_single_hand_weight_damage_bonus()

	# Deadly (Stephen): the auto attack is damage too — flat bonus and crit
	# damage vs an isolated target; the roll counts as an Attack's.
	damage += progression_triggers.deadly_flat_bonus(target)
	progression_triggers.arm_basic_attack_roll(target)
	var buff_mgr := player.get_buff_manager()
	if buff_mgr:
		damage += buff_mgr.consume_strengthen()
		if buff_mgr.roll_crit():
			damage = Card.crit_multiply(damage, stats, target)
	progression_triggers.clear_pre_attack_passives()

	# Debuff damage reduction
	if debuff_mgr:
		var reduction := debuff_mgr.get_damage_reduction_percent()
		if reduction > 0.0:
			damage = max(1, floori(damage * (1.0 - reduction)))

	# Tempo cost (a bow's draw adds one, like the Attack card when ranged).
	# No Weighted surcharge: Weighted taxes card plays (and burns a stack per
	# card), and the auto attack is not a card.
	var tempo_cost = _basic_attack_tempo()

	# Dex proc: halve basic attack tempo (a free passive swing costs no
	# tempo, so it leaves the proc for a real swing)
	var basic_attack_proc := deck_manager.next_attack_half_tempo and not free
	if basic_attack_proc:
		tempo_cost = tempo_cost / 2
		deck_manager.next_attack_half_tempo = false
		deck_manager.next_attack_mana_discount = 0
		# Flurry Form: the proc-empowered basic attack lands twice. A basic swing
		# has no per-hit card effects, so a doubled hit is equivalent to two.
		if stats.keystone_dex_twin_strike:
			damage *= 2
			print("[MAIN] Flurry Form: basic attack strikes twice!")
		# Pocket Knife: -2 additional tempo
		var ba_inv = player.get_inventory()
		if ba_inv and ba_inv.has_pocket_knife_equipped():
			tempo_cost = maxi(0, tempo_cost - 2)
			print("[MAIN] Pocket Knife! Basic attack tempo reduced to %d" % tempo_cost)
		print("[MAIN] Dex proc on basic attack! Tempo halved to %d" % tempo_cost)
		_on_hand_updated()
		_update_attack_button_text()

	if free or (buff_mgr and buff_mgr.consume_steady()):
		# Steady (or a passive's free swing): resolve immediately with no tempo
		if player.has_method("play_animation"):
			player.play_animation("basic_attack", _facing_dir_toward(target))
		# The blow lands on the animation's hit frame (the swing hold waits).
		var land := func() -> void:
			if not is_instance_valid(target) or (target is Enemy and target.is_dead):
				return
			if _blind_misses("Attack", target):
				_basic_attack_whiff(stats, buff_mgr, not basic_attack_proc)
				return
			target.take_damage(damage, true)
			progression_triggers.brad_life_steal(damage)
			_basic_attack_armor_shred(target)
			if buff_mgr.last_crit_hit:
				buff_mgr.last_crit_hit = false
				progression_triggers._trigger_skill_tree_on_crit(target)
			# Proc-bonus attacks don't count towards the next cycle
			if not basic_attack_proc:
				stats.register_attack()
				if stats.consume_free_hand_echo() and is_instance_valid(target):
					target.take_damage(damage, true)
					progression_triggers.brad_life_steal(damage)
					_basic_attack_armor_shred(target)
					add_battle_log("Free hand echo! The strike lands twice.", Color(1.0, 0.9, 0.4))
			add_battle_log("Attack: %d damage to %s (Steady!)" % [damage, target.enemy_name], Color(0.4, 1.0, 0.5))
			print("[MAIN] Basic Attack (Steady): dealt %d damage to %s — no tempo" % [damage, target.enemy_name])
			_ring_note_big_hit(damage)
			_belthronding_share(player.position, damage, player)
			PlayerStats.hit_source_offensive = false
			PlayerStats.hit_source_direct = false
		_after_hit(_hit_wait("basic_attack", target), land, _swing_time("basic_attack", target))
	elif tempo_cost <= 0:
		# Dex proc reduced tempo to 0: resolve immediately
		if player.has_method("play_animation"):
			player.play_animation("basic_attack", _facing_dir_toward(target))
		# The blow lands on the animation's hit frame (the swing hold waits).
		var land := func() -> void:
			if not is_instance_valid(target) or (target is Enemy and target.is_dead):
				return
			if _blind_misses("Attack", target):
				_basic_attack_whiff(stats, buff_mgr, false)
				return
			target.take_damage(damage, true)
			progression_triggers.brad_life_steal(damage)
			_basic_attack_armor_shred(target)
			if buff_mgr and buff_mgr.last_crit_hit:
				buff_mgr.last_crit_hit = false
				progression_triggers._trigger_skill_tree_on_crit(target)
			# Proc-bonus attack: don't count towards next cycle
			add_battle_log("Attack: %d damage to %s (Proc!)" % [damage, target.enemy_name], Color(1.0, 0.3, 0.3))
			print("[MAIN] Basic Attack (Dex Proc): dealt %d damage to %s — no tempo" % [damage, target.enemy_name])
			_ring_note_big_hit(damage)
			_belthronding_share(player.position, damage, player)
			PlayerStats.hit_source_offensive = false
			PlayerStats.hit_source_direct = false
		_after_hit(_hit_wait("basic_attack", target), land, _swing_time("basic_attack", target))
	else:
		# Queue basic attack through the ticked tempo system (the resolve
		# raises the hit-source flags again when the swing lands).
		PlayerStats.hit_source_offensive = false
		PlayerStats.hit_source_direct = false
		# Damage resolves on tick 1; remaining ticks are cooldown.
		# The swing rides the ticker as an Attack card (no separate "Basic
		# Attack" card exists any more): the queue only needs a carrier with
		# the swing's damage; the data dict below drives the resolution.
		var basic_card := Card.create_by_id("slash")
		basic_card.mana_cost = 0
		basic_card.tempo_cost = tempo_cost
		basic_card.damage = damage
		basic_card.base_damage = damage
		basic_card.resolve_tick = 1
		var resolve_tick := 1

		# Store in the pending resolve queue (same as regular cards)
		var resolve_entry := {
			"card": basic_card,
			"target": target,
			"owner_index": _active_index,
			"data": {
				"is_basic_attack": true,
				"basic_attack_damage": damage,
				"basic_attack_crit": buff_mgr.last_crit_hit if buff_mgr else false,
				"basic_attack_proc": basic_attack_proc,
			},
		}
		_pending_resolve_queue.append(resolve_entry)

		# Start ticked tempo
		_update_tick_bar(0, tempo_cost, resolve_tick, "Attack")
		tempo_manager.add_card_tempo(tempo_cost, basic_card, resolve_tick, _active_index)

		add_battle_log("Winding up Attack on %s (resolves tick %d/%d)" % [target.enemy_name, resolve_tick, tempo_cost], Color(1.0, 0.85, 0.4))
		print("[MAIN] Basic Attack queued: %d damage to %s (%d tempo, resolve tick %d)" % [damage, target.enemy_name, tempo_cost, resolve_tick])

## The hit wait (designer, 2026-10-31): a hero's drawn attack lands its
## blow partway through (the hit frame, SpriteFigure "hit"), so the damage
## waits for it: seconds from the swing's start to the blow, 0 when the
## figure draws nothing that way or the swing hold is off in Settings.
func _hit_wait(action: String, target) -> float:
	if not TempoManager.swing_hold_enabled() or not player or not player.has_method("hit_delay"):
		return 0.0
	return player.hit_delay(action, _facing_dir_toward(target))

## Seconds the whole drawn swing runs (wind-up, blow, follow-through and
## play back); 0 when nothing is drawn or the swing hold is off.
func _swing_time(action: String, target) -> float:
	if not TempoManager.swing_hold_enabled() or not player or not player.has_method("action_time"):
		return 0.0
	return player.action_time(action, _facing_dir_toward(target))

## Run `land` after `seconds` (now when 0). The tick clock is held for the
## whole swing (`total`, when longer than the wait for the blow), so a kill
## on the hit frame never cuts the follow-through short: nothing else
## resolves — no next action restarting the hero's animation — until the
## swing has played out (designer, 2026-11-03).
func _after_hit(seconds: float, land: Callable, total: float = 0.0) -> void:
	if tempo_manager and total > 0.0:
		tempo_manager.hold_for(maxf(seconds, total) + TempoManager.SWING_HOLD_BEAT)
	if seconds <= 0.0:
		land.call()
		return
	if tempo_manager:
		tempo_manager.hold_for(seconds + TempoManager.SWING_HOLD_BEAT)
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if is_instance_valid(player):
			land.call())

## A blinded swing that missed: like a blinded Attack card it still counts
## as an attack swung (the DEX counter) and keeps
## the tempo it cost — it only loses the hit and everything riding the hit
## (crit triggers, life steal, armor shred, the free-hand echo).
func _basic_attack_whiff(stats, buff_mgr, counts_for_cycle: bool) -> void:
	if buff_mgr:
		buff_mgr.last_crit_hit = false
	if stats and counts_for_cycle:
		stats.register_attack()
	PlayerStats.hit_source_offensive = false
	PlayerStats.hit_source_direct = false

#endregion
#region BLOCK, WAIT & WAR RACK
## Raising a worn shield (the Block button beside the auto attack).
const BASIC_BLOCK_TEMPO := 4

func _on_block_pressed() -> void:
	var stats := player.get_stats()
	if not stats:
		return

	if _stun_refuses("block"):
		return
	var debuff_mgr := player.get_debuff_manager()
	if debuff_mgr and not debuff_mgr.can_play_cards():
		add_battle_log("Cannot block — Stunned or Frozen!", Color(1.0, 0.4, 0.4))
		print("[MAIN] Basic Block - Cannot block while Stunned or Frozen!")
		return

	var inventory := player.get_inventory()
	if not inventory:
		return

	var shield := inventory.get_equipped_shield()
	if not shield or not _all_players_shielded():
		print("[MAIN] Basic Block - No shield equipped (on every hero)!")
		return

	var block_amount = shield.armor_bonus
	if block_amount <= 0:
		block_amount = 3  # Fallback for shields without armor_bonus
	# Bracing the shield with both hands adds block from its original weight
	block_amount += inventory.get_two_hand_block_bonus(shield)

	stats.add_armor(block_amount)

	# Pound the chest + raise the shield icon.
	if player.has_method("play_animation"):
		# Blocks the way he faces, not always toward the camera.
		player.play_animation("basic_block", player.get_facing() if player.has_method("get_facing") else CharacterAnimator.Direction.SOUTH)

	# No Weighted surcharge: Weighted taxes card plays, and Block is not one.
	var tempo_cost := BASIC_BLOCK_TEMPO

	tempo_manager.add_tempo(tempo_cost)

	print("[MAIN] Basic Block: gained %d armor from %s (%d tempo)" % [block_amount, shield.item_name, tempo_cost])

func _on_wait_pressed() -> void:
	# Never gated: under Stun, passing time is the only action left, and the
	# only way the stun ticks off.
	print("[MAIN] Wait - advancing tempo by 1")
	tempo_manager.add_tempo(1)

func _is_in_combat() -> bool:
	## Equipment swaps only cost tempo when something can punish them: any
	## living enemy close enough to aggro.
	if not enemy_spawner or not player:
		return false
	for enemy in enemy_spawner.get_living_enemies():
		if enemy.global_position.distance_to(player.global_position) <= enemy.aggro_range:
			return true
	return false

func _on_swap_tempo_spent(cost: int, action: String, item_type: int = -1) -> void:
	## Changing gear mid-fight advances the clock like Basic Block / Wait does
	## and costs half the character's mana. The character panel emits this for
	## every swap; free out of combat. The swap's tempo never moves the mana
	## regen countdown, so a swap cannot buy a regen tick. The weapon portion
	## of Stephen's build switch (Inventory.SWAP_TEMPO_ONLY) is tempo only.
	if cost <= 0 or not _is_in_combat():
		return
	var stats := player.get_stats() if player else null
	var inv := player.get_inventory() if player else null
	var mana := 0
	if stats and inv and inv.swap_costs_mana(item_type):
		mana = inv.get_swap_mana_cost()
		if mana > 0:
			stats.spend_mana(mana)
	if stats:
		stats.regen_frozen_tempo += cost
	tempo_manager.add_tempo(cost)
	if mana > 0:
		add_battle_log("%s — %d tempo, %d mana" % [action, cost, mana], Color(0.85, 0.75, 0.5))
	else:
		add_battle_log("%s — %d tempo" % [action, cost], Color(0.85, 0.75, 0.5))

func _on_rack_button_pressed() -> void:
	## Brad's War Rack: draw its weapon (free, two-handed, cards to hand) —
	## or, while it is out, send it back up early.
	var inv := player.get_inventory() if player else null
	if not inv or not inv.has_back_rack:
		return
	if _stun_refuses("swap gear"):
		return
	if inv.rack_is_deployed():
		var back: Dictionary = inv.rack_return()
		if back["success"]:
			add_battle_log("War Rack: weapon back on the rack — your usual gear returns.", Color(1.0, 0.85, 0.4))
	else:
		var result: Dictionary = inv.rack_deploy()
		if result["success"]:
			add_battle_log("War Rack: %s drawn two-handed — cards to hand! (%d tempo)" % [
				inv.equipped_weapons[0].item_name if inv.equipped_weapons[0] else "weapon", Inventory.RACK_DEPLOY_TEMPO], Color(1.0, 0.85, 0.4))
		else:
			add_battle_log("War Rack: %s" % result["reason"], Color(1.0, 0.5, 0.4))
	_update_rack_button()
	_update_block_button_visibility()
	_on_hand_updated()

func _update_rack_button() -> void:
	if not _rack_button:
		return
	var inv := player.get_inventory() if player else null
	if not inv or not inv.has_back_rack:
		_rack_button.visible = false
		return
	_rack_button.visible = true
	var rack_names: String = inv._rack_names(inv.rack_items)
	if inv.rack_is_deployed():
		_rack_button.text = "Rack ↩ %dT" % inv.rack_deploy_tempo
		_rack_button.tooltip_text = "War Rack: %s in hand, held two-handed.\nYour usual gear (%s) returns in %d tempo — its cards rejoin the deck, not your hand.\nClick to return now." % [
			inv._rack_names(inv.get_rack_hand_items()), inv._rack_names(Inventory._non_null(inv.rack_parked)), inv.rack_deploy_tempo]
	elif inv.rack_cooldown_tempo <= 0:
		_rack_button.text = "Rack READY"
		_rack_button.tooltip_text = "War Rack: draw the weapon on your back for FREE, held two-handed, its cards straight to your hand.\nOn the rack: %s\nAfter %d tempo your usual gear returns on its own. Next draw %d tempo after this one." % [
			rack_names, Inventory.RACK_DEPLOY_TEMPO, Inventory.RACK_COOLDOWN]
	else:
		_rack_button.text = "Rack %dT" % inv.rack_cooldown_tempo
		_rack_button.tooltip_text = "War Rack recharging: ready in %d tempo.\nOn the rack: %s" % [inv.rack_cooldown_tempo, rack_names]

## Co-op: the basic Block is a shared action, so the button lights only
## when BOTH heroes wear a shield (designer, 2026-11-01); solo, the one.
func _all_players_shielded() -> bool:
	var inv := player.get_inventory() if player else null
	if inv == null or not inv.has_shield_equipped():
		return false
	if is_multiplayer and _p2_player and is_instance_valid(_p2_player):
		var inv2 = _p2_player.get_inventory()
		if inv2 == null or not inv2.has_shield_equipped():
			return false
	return true

func _update_block_button_visibility() -> void:
	if not _block_button:
		return
	var inventory := player.get_inventory()
	if inventory and _all_players_shielded():
		var shield := inventory.get_equipped_shield()
		var block_val = shield.armor_bonus if shield.armor_bonus > 0 else 3
		block_val += inventory.get_two_hand_block_bonus(shield)
		_block_button.text = "+%d  %dT" % [block_val, BASIC_BLOCK_TEMPO]
		_block_button.tooltip_text = "Raise %s: +%d Armor. Costs %d tempo." % [shield.item_name, block_val, BASIC_BLOCK_TEMPO]
		_block_button.disabled = false
	else:
		# Always on the bar; greyed out (a disabled button still shows its
		# tooltip) until a shield is worn.
		_block_button.text = "%dT" % BASIC_BLOCK_TEMPO
		_block_button.tooltip_text = "Both heroes must wear a shield to activate button" \
			if (is_multiplayer and _p2_player) else "Equip a shield to activate button"
		_block_button.disabled = true
	_block_button.visible = true

#endregion

#region STATUS ROW ICONS (maintained / jailed)
func _setup_maintained_icon() -> void:
	## Maintained cards show as one card icon (xN) in the top status row with
	## the other buffs; hover lists each card, click opens the manage panel.
	maintained_icon = MaintainedIconUI.new()
	maintained_icon.name = "MaintainedIcon"
	maintained_icon.visible = false
	maintained_icon.pressed.connect(_maintained_list.toggle)
	buff_bar.pin_front(maintained_icon)

	# Jailed cards show as one cage icon (xN) in the debuff row; hover lists
	# each jailed card, click opens the jail pile popup.
	jailed_icon = JailedIconUI.new()
	jailed_icon.name = "JailedIcon"
	jailed_icon.visible = false
	jailed_icon.pressed.connect(_pile_popup.toggle.bind("jail"))
	debuff_bar.pin_front(jailed_icon)

	# Soul Mourning: one badge (xN) in the debuff row while any are carried.
	soul_mourning_icon = SoulMourningIconUI.new()
	soul_mourning_icon.name = "SoulMourningIcon"
	soul_mourning_icon.visible = false
	debuff_bar.pin_front(soul_mourning_icon)
	soul_mourning_icon.set_stats(player.get_stats() if player else null)

#endregion


#region HAND CARD PREVIEW
func _setup_hand_card_preview() -> void:
	var ui := $UI
	hand_card_preview = PanelContainer.new()
	hand_card_preview.name = "HandCardPreview"
	ui.add_child(hand_card_preview)
	# Hug the compact content: no wider than the card below it unless the
	# text itself needs more (the container grows to fit).
	hand_card_preview.custom_minimum_size = Vector2(CardUI.CARD_W, 0)
	var preview_style := StyleBoxFlat.new()
	preview_style.bg_color = Color(0.15, 0.15, 0.2, 0.98)
	preview_style.border_width_left = 2
	preview_style.border_width_right = 2
	preview_style.border_width_top = 2
	preview_style.border_width_bottom = 2
	preview_style.border_color = Color(0.5, 0.5, 0.6)
	preview_style.corner_radius_top_left = 4
	preview_style.corner_radius_top_right = 4
	preview_style.corner_radius_bottom_left = 4
	preview_style.corner_radius_bottom_right = 4
	preview_style.content_margin_left = 10.0
	preview_style.content_margin_right = 10.0
	preview_style.content_margin_top = 10.0
	preview_style.content_margin_bottom = 10.0
	hand_card_preview.add_theme_stylebox_override("panel", preview_style)
	EmeraldTheme.apply_in_game(hand_card_preview)
	hand_card_preview.visible = false
	hand_card_preview.z_index = 200
	hand_card_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _on_hand_card_hovered(card: Card, card_ui: CardUI) -> void:
	_hand_hover_id += 1
	var my_hover_id := _hand_hover_id

	# Clear previous preview content
	for child in hand_card_preview.get_children():
		child.queue_free()

	var vbox := VBoxContainer.new()
	hand_card_preview.add_child(vbox)

	# Card name (gold)
	var name_lbl := Label.new()
	name_lbl.text = card.card_name
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.0))
	vbox.add_child(name_lbl)

	# One compact info line: type · cost · melee/range (dex-proc aware).
	if card.card_id == DeckManager.GREEDY_CHEESE_ID:
		card.mana_cost = deck_manager.greedy_cheese_mana()
	var preview_mana = card.mana_cost + int(deck_manager.greedy_tax(card)["mana"])
	var preview_tempo = card.tempo_cost + int(deck_manager.greedy_tax(card)["tempo"])
	var preview_proc := deck_manager.next_attack_half_tempo and card.is_attack()
	if preview_proc:
		preview_mana = max(0, preview_mana - deck_manager.next_attack_mana_discount)
		preview_tempo = preview_tempo / 2
		# Pocket Knife: additional -2 tempo
		var tip_inv := player.get_inventory()
		if tip_inv and tip_inv.has_pocket_knife_equipped():
			preview_tempo = maxi(0, preview_tempo - 2)

	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 8)
	vbox.add_child(info_row)

	var type_lbl := Label.new()
	type_lbl.text = card.card_type_name
	type_lbl.add_theme_font_size_override("font_size", 11)
	match card.card_type:
		Card.CardType.ATTACK:
			type_lbl.add_theme_color_override("font_color", Color(1, 0.3, 0.3))
		Card.CardType.DEFENSE:
			type_lbl.add_theme_color_override("font_color", Color(0.3, 0.5, 1))
		Card.CardType.UTILITY:
			type_lbl.add_theme_color_override("font_color", Color(0.3, 1, 0.3))
		Card.CardType.ENCHANTMENT:
			type_lbl.add_theme_color_override("font_color", Color(0.2, 0.9, 0.8))
	info_row.add_child(type_lbl)

	var cost_lbl := Label.new()
	if card.maintain_cost > 0:
		cost_lbl.text = "%dM %dT · Maint %dM" % [preview_mana, preview_tempo, card.maintain_cost]
	else:
		cost_lbl.text = "%dM %dT" % [preview_mana, preview_tempo]
	cost_lbl.add_theme_font_size_override("font_size", 11)
	if preview_proc:
		cost_lbl.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	else:
		cost_lbl.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	info_row.add_child(cost_lbl)

	var range_lbl := Label.new()
	range_lbl.add_theme_font_size_override("font_size", 11)
	if card.is_ranged:
		range_lbl.text = card.get_range_display()
		range_lbl.add_theme_color_override("font_color", Color(0.3, 0.8, 0.9))
	else:
		range_lbl.text = "Melee"
		range_lbl.add_theme_color_override("font_color", Color(0.8, 0.6, 0.3))
	info_row.add_child(range_lbl)

	var rarity_lbl := Label.new()
	rarity_lbl.text = card.get_rarity_name()
	rarity_lbl.add_theme_font_size_override("font_size", 11)
	rarity_lbl.add_theme_color_override("font_color", card.get_rarity_color())
	info_row.add_child(rarity_lbl)

	# Separator
	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Description
	var desc_lbl := RichTextLabel.new()
	desc_lbl.bbcode_enabled = true
	if card.rng_outcomes_data.size() > 0 and card.has_been_rolled():
		desc_lbl.text = card.live_erase_text(card.live_sticky_text(card.get_colored_description()))
	else:
		desc_lbl.text = card.live_erase_text(card.live_sticky_text(card.description))
	desc_lbl.fit_content = true
	desc_lbl.scroll_active = false
	desc_lbl.custom_minimum_size = Vector2(180, 0)
	desc_lbl.add_theme_font_size_override("normal_font_size", 13)
	vbox.add_child(desc_lbl)
	if card.hover_note != "":
		var note_lbl := Label.new()
		note_lbl.text = card.hover_note
		note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note_lbl.custom_minimum_size = Vector2(180, 0)
		note_lbl.add_theme_font_size_override("font_size", 11)
		note_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		vbox.add_child(note_lbl)

	# Sticky indicator
	if card.sticky > 0:
		var sticky_lbl := Label.new()
		sticky_lbl.text = "Sticky %d" % card.sticky_uses_left()
		sticky_lbl.add_theme_font_size_override("font_size", 12)
		sticky_lbl.add_theme_color_override("font_color", Color(0.9, 0.7, 0.2))
		vbox.add_child(sticky_lbl)

	_append_keyword_tooltips(vbox, card)

	# On Self section for slotted cards: every rider the slot grants, each
	# marked live or not for THIS card with the kind of card it needs
	# (OnSelfRules — the same table the item audit reads).
	if card.is_slotted():
		var on_self := card.get_on_self_bonus()
		var riders: Array = OnSelfRulesScript.describe(on_self, card)
		var on_self_sep := HSeparator.new()
		vbox.add_child(on_self_sep)
		var on_self_header := Label.new()
		var in_vanilla: bool = card.slotted_in_item.is_vanilla_slot(card)
		on_self_header.text = "\u2234 On Self" + (": vanilla slot" if in_vanilla else "")
		on_self_header.add_theme_font_size_override("font_size", 13)
		on_self_header.add_theme_color_override("font_color", Color(0.9, 0.7, 0.2))
		vbox.add_child(on_self_header)
		# A vanilla slot says so in the header and nothing more.
		if riders.is_empty() and not in_vanilla:
			var none_lbl := Label.new()
			none_lbl.text = "No bonuses"
			none_lbl.add_theme_font_size_override("font_size", 12)
			none_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
			vbox.add_child(none_lbl)
		for rd in riders:
			var rl := Label.new()
			if rd["applies"]:
				rl.text = "\u2713 " + str(rd["text"])
				rl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
			else:
				rl.text = "\u2717 %s — needs %s" % [rd["text"], OnSelfRulesScript.KIND_TEXT.get(rd["wants"], rd["wants"])]
				rl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.62))
			rl.add_theme_font_size_override("font_size", 12)
			rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rl.custom_minimum_size.x = 180
			vbox.add_child(rl)
		var item_lbl := Label.new()
		item_lbl.text = "Slotted in: %s" % card.slotted_in_item.item_name
		item_lbl.add_theme_font_size_override("font_size", 11)
		item_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		vbox.add_child(item_lbl)

	# Instant stack: every ready instant piles under this one card, so list
	# what's actually inside the stack.
	for g in _hand_groups:
		if g["rep"] != card or g["slot"] != HandSlotsScript.INSTANT_SLOT:
			continue
		var stack: Array = g["cards"]
		if stack.size() <= 1:
			break
		var inst_sep := HSeparator.new()
		vbox.add_child(inst_sep)
		var inst_header := Label.new()
		inst_header.text = "In this stack (trigger automatically):"
		inst_header.add_theme_font_size_override("font_size", 12)
		inst_header.add_theme_color_override("font_color", Color(1.0, 0.85, 0.0))
		vbox.add_child(inst_header)
		# Collapse duplicates: one line per distinct instant, with its count.
		var by_name := {}
		var name_order: Array = []
		for icard in stack:
			if not by_name.has(icard.card_name):
				by_name[icard.card_name] = {"card": icard, "count": 0}
				name_order.append(icard.card_name)
			by_name[icard.card_name]["count"] += 1
		for iname in name_order:
			var entry: Dictionary = by_name[iname]
			var line := RichTextLabel.new()
			line.bbcode_enabled = true
			line.fit_content = true
			line.scroll_active = false
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.custom_minimum_size = Vector2(180, 0)
			line.add_theme_font_size_override("normal_font_size", 12)
			line.add_theme_font_size_override("bold_italics_font_size", 12)
			var count_txt: String = (" x%d" % entry["count"]) if entry["count"] > 1 else ""
			line.text = "[b][i]%s[/i][/b]%s: %s" % [iname, count_txt, entry["card"].description]
			vbox.add_child(line)
		break

	# Position popup above the hand area, centered on the hovered card
	var hand_area := $UI/HandArea as PanelContainer
	var card_global_rect := card_ui.get_global_rect()
	var card_center_x := card_global_rect.position.x + card_global_rect.size.x / 2.0

	# Wait a frame for the preview to calculate its size, then position
	await get_tree().process_frame

	# If hover changed while we waited, abort (fixes flickering when scrolling across cards)
	if my_hover_id != _hand_hover_id:
		return

	# RichTextLabel fit_content heights settle a frame late, and the shared
	# panel never shrinks on its own — wait one more frame, then snap the
	# panel to the new content's minimum size before measuring.
	await get_tree().process_frame
	if my_hover_id != _hand_hover_id:
		return
	hand_card_preview.reset_size()

	var preview_width := hand_card_preview.size.x
	var popup_x = card_center_x - preview_width / 2.0

	# Clamp to screen bounds
	var screen_width := get_viewport().get_visible_rect().size.x
	popup_x = clamp(popup_x, 4.0, screen_width - preview_width - 4.0)

	# Place above the HOVERED card's lifted position (hovering raises the card
	# by HOVER_LIFT), not just above the hand area — so the popup never sits
	# on top of the card being read.
	var lifted_card_top := card_global_rect.position.y - CardUI.HOVER_LIFT
	var popup_y = minf(hand_area.global_position.y, lifted_card_top) - hand_card_preview.size.y - 10.0
	popup_y = maxf(popup_y, 4.0)
	hand_card_preview.global_position = Vector2(popup_x, popup_y)
	hand_card_preview.visible = true

func _on_hand_card_unhovered() -> void:
	_hand_hover_id += 1
	hand_card_preview.visible = false

#endregion
#region GAUNTLET SKILLS UI
func _setup_gauntlet_skills_ui() -> void:
	# Clear existing
	for child in gauntlet_skills_container.get_children():
		child.queue_free()
	
	var inventory := player.get_inventory()
	if not inventory:
		return
	
	var skills := inventory.get_available_gauntlet_skills()
	for gauntlet in skills:
		# Passive skills (3 count) show too — non-clickable, but their icon
		# and recharge counter keep the player informed.
		if gauntlet.gauntlet_skill_type != ItemData.GauntletSkillType.NONE:
			var skill_ui := GauntletSkillUIScene.instantiate() as GauntletSkillUI
			gauntlet_skills_container.add_child(skill_ui)
			skill_ui.tempo_manager = tempo_manager
			skill_ui.setup(gauntlet)
			skill_ui.skill_activated.connect(_on_gauntlet_skill_activated)

func _update_gauntlet_skills_ui() -> void:
	for child in gauntlet_skills_container.get_children():
		if child is GauntletSkillUI:
			child.update_display()
	_update_pile_passive_icon()

func _refresh_gauntlet_armed_outline() -> void:
	if gauntlet_skills_container == null or not is_instance_valid(gauntlet_skills_container):
		return
	for child in gauntlet_skills_container.get_children():
		if child is GauntletSkillUI:
			child.set_armed(_pending_gauntlet_skill != null and child.gauntlet == _pending_gauntlet_skill)

func _update_pile_passive_icon() -> void:
	## The clock icon beside the Draw pile (Cory's gauntlet mana, Jeremy's
	## ring double) follows the active player's inventory.
	if _pile_passive_icon == null or not is_instance_valid(_pile_passive_icon):
		return
	var inv = player.get_inventory() if (player and is_instance_valid(player)) else null
	_pile_passive_icon.refresh(inv, tempo_manager)

func _on_gauntlet_skill_activated(gauntlet: ItemData) -> void:
	var inventory := player.get_inventory()
	if not inventory or not inventory.can_use_gauntlet_skill(gauntlet):
		return
	if _stun_refuses("use %s" % gauntlet.gauntlet_skill_name):
		_pending_gauntlet_skill = null
		return
	var fx: String = gauntlet.gauntlet_skill_effect_id

	# House Rule: pick the discard card FIRST — mana/cooldown are only paid
	# once a card is actually chosen (Cancel costs nothing).
	if fx == "house_rule":
		if deck_manager.discard_pile.is_empty():
			add_battle_log("House Rule: the discard pile is empty.", Color(1.0, 0.6, 0.3))
			return
		show_card_list_picker("House Rule — take which card?", deck_manager.discard_pile.duplicate(),
			func(chosen):
				if chosen != null:
					_fire_gauntlet_skill(gauntlet, chosen))
		return

	# Targeted skills arm like selecting a card: the next click picks the
	# target (see _unhandled_input). Pressing the button again disarms.
	if fx in ENEMY_TARGET_GAUNTLET_SKILLS or fx in POINT_TARGET_GAUNTLET_SKILLS:
		if _pending_gauntlet_skill == gauntlet:
			_pending_gauntlet_skill = null
			return
		_set_basic_attack_pending(false)
		if selected_card_index >= 0:
			select_card(-1)
		_pending_gauntlet_skill = gauntlet
		var what: String = "an enemy" if fx in ENEMY_TARGET_GAUNTLET_SKILLS else "a target point"
		add_battle_log("%s armed — click %s." % [gauntlet.gauntlet_skill_name, what], Color(1.0, 0.85, 0.4))
		return

	_fire_gauntlet_skill(gauntlet, null)

## Pay the skill's costs and run it. Callers have already validated the target,
## so a no-op can no longer eat the cooldown.
func _fire_gauntlet_skill(gauntlet: ItemData, target) -> void:
	# Re-checked here: an armed skill (or House Rule's picker) can be fired
	# after a stun lands in between.
	if _stun_refuses("use %s" % gauntlet.gauntlet_skill_name):
		_pending_gauntlet_skill = null
		return
	PlayerStats.hit_source_offensive = false  # a skill is not an offensive card
	PlayerStats.hit_source_direct = true      # ...but it is the player's own action (Eat)
	var inventory := player.get_inventory()
	var skill_used: bool = inventory != null and inventory.use_gauntlet_skill(gauntlet, target)
	PlayerStats.hit_source_direct = false
	if skill_used:
		tempo_manager.add_tempo(1)  # Skills cost 1 tempo
		# A little gauntlet pops over the user's head (like the heal heart).
		player.show_gauntlet_skill()
		_update_gauntlet_skills_ui()

## Range prechecks BEFORE any cost is paid — an invalid target must not burn
## the skill's cooldown, mana, or tempo.
func _validate_gauntlet_skill_target(gauntlet: ItemData, target) -> bool:
	var fx: String = gauntlet.gauntlet_skill_effect_id
	if fx in MELEE_GAUNTLET_SKILLS:
		var diff = player.position - target.position
		if Vector3(diff.x, 0, diff.z).length() > 1.5:
			var tiles := _get_distance_to_target(target)
			add_battle_log("Out of melee range! %s is %d tiles away (need adjacent)" % [target.enemy_name, tiles], Color(1.0, 0.4, 0.4))
			return false
	if fx == "coming_in":
		if grid_manager.get_distance_in_cells(player.position, target.position) > 5:
			add_battle_log("Coming in!: too far — 5 squares max", Color(1.0, 0.4, 0.4))
			return false
		var tcell := grid_manager.world_to_grid(target.position)
		var has_free := false
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var c = tcell + off
			if not (c in player.blocked_tiles) and not (c in _living_enemy_cells()):
				has_free = true
				break
		if not has_free:
			add_battle_log("Coming in!: no open square beside %s." % target.enemy_name, Color(1.0, 0.4, 0.4))
			return false
	return true

func _on_gauntlet_skill_ready(_gauntlet: ItemData) -> void:
	_update_gauntlet_skills_ui()

func _on_ring_triggered_visual(_ring: ItemData, _effect: String, owner_player: Player) -> void:
	## Visual-only: a small ring pops over the head of whichever character's
	## ring just triggered.
	if owner_player and is_instance_valid(owner_player):
		owner_player.show_ring_trigger()
	if owner_player == player:
		_update_pile_passive_icon()

func _on_equipment_changed() -> void:
	_update_passive_display_ui()
	_setup_gauntlet_skills_ui()
	_update_pile_passive_icon()
	_update_block_button_visibility()
	_update_attack_button_text()
	_sync_figure_weapons()

func _sync_figure_weapons() -> void:
	## Each figure carries the weapon category it holds (layer + animation).
	for p in _all_players():
		if not is_instance_valid(p) or not p.has_method("set_weapon_kind"):
			continue
		var inv = p.get_inventory() if p.has_method("get_inventory") else null
		if inv:
			var held = inv.get_held_weapon()
			var art: Texture2D = held.get_appearance_texture() if held and held.has_appearance_art() else null
			p.set_weapon_kind(inv.held_weapon_kind(), inv.has_shield_equipped(), art)

#endregion
#region PASSIVE TRAY
func _setup_passive_display_ui() -> void:
	## Compact passive tray: one small gold-trimmed PassiveBoxUI per active
	## skill-tree passive, 4 per row, tucked in beside the discard pile icon
	## at the bottom-right. Cooldown passives fade while recharging like the
	## gauntlet skill circles; always-on passives stay solid. Level and
	## recharge numbers live in each box's tooltip.
	var ui := $UI as CanvasLayer
	passive_display_container = GridContainer.new()
	passive_display_container.name = "PassiveDisplay"
	passive_display_container.columns = 4
	ui.add_child(passive_display_container)
	# Bottom-right corner pinned just left of the discard icon (which spans
	# x -62..-8, y -190..-132 from the corner); the tray grows up and left
	# from there as passives are allocated.
	passive_display_container.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	passive_display_container.offset_left = -68.0
	passive_display_container.offset_right = -68.0
	passive_display_container.offset_top = -132.0
	passive_display_container.offset_bottom = -132.0
	passive_display_container.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	passive_display_container.grow_vertical = Control.GROW_DIRECTION_BEGIN
	passive_display_container.add_theme_constant_override("h_separation", 3)
	passive_display_container.add_theme_constant_override("v_separation", 3)
	# Allocating a passive point happens inside the skill tree panel, so the
	# tray re-checks whenever that panel opens or closes.
	skill_tree_ui.visibility_changed.connect(_update_passive_display_ui)
	_update_passive_display_ui()

func _update_passive_display_ui() -> void:
	if not passive_display_container or not player:
		return
	var stats := player.get_stats()
	if not stats:
		return
	# Rebuild when the set of active passives changes (allocation, save
	# load, a ring equipped); otherwise just refresh each box's state. Ring
	# passives that build toward a proc (Heal Stone's "every 5 healing")
	# sit in the same tray with their tally on the box.
	var inv := player.get_inventory()
	var ring_boxes: Array = inv.get_ring_counter_boxes() if inv else []
	var wanted: Array = Array(stats.skill_tree_passives).duplicate()
	for rb in ring_boxes:
		wanted.append(rb["id"])
	var built: Array = []
	for child in passive_display_container.get_children():
		built.append(child.passive_id)
	if built != wanted:
		for child in passive_display_container.get_children():
			passive_display_container.remove_child(child)
			child.queue_free()
		for pid in stats.skill_tree_passives:
			var box := PassiveBoxUI.new()
			var info: Dictionary = _get_passive_info(pid)
			passive_display_container.add_child(box)
			box.setup(pid, info.get("name", ""), info.get("description", ""), stats, tempo_manager)
		for rb in ring_boxes:
			var rbox := PassiveBoxUI.new()
			passive_display_container.add_child(rbox)
			var item = rb["item"]
			var icon: Texture2D = null
			if item and item.has_method("get_icon_texture"):
				icon = item.get_icon_texture()
			rbox.setup_counter(rb["id"], rb["name"], rb["description"],
				_ring_counter_provider.bind(item, rb["name"]), icon)
	else:
		for child in passive_display_container.get_children():
			child.update_display()

## The live tally for one ring's tray box.
func _ring_counter_provider(item, ring_name: String) -> Dictionary:
	if item == null or not Inventory.RING_COUNTER_RULES.has(ring_name):
		return {"count": 0, "total": 0}
	var rule: Dictionary = Inventory.RING_COUNTER_RULES[ring_name]
	var raw = item.ring_counters.get(rule["key"], 0)
	return {"count": raw.size() if raw is Dictionary else int(raw), "total": int(rule["total"])}

## Name/description lookup for a skill-tree passive, built once from every
## character's tree (ids are unique across characters, and the union keeps the
## tray working in sandbox mode too).
func _get_passive_info(passive_id: String) -> Dictionary:
	if _passive_info.is_empty():
		for tree in [SkillTreeData.create_brad_tree(), SkillTreeData.create_stephen_tree(),
				SkillTreeData.create_ryan_tree(), SkillTreeData.create_cory_tree(),
				SkillTreeData.create_jeremy_tree()]:
			for row in tree.rows:
				for opt in row.options:
					if opt.option_type != SkillTreeData.OptionType.PASSIVE or opt.passive_id == "":
						continue
					if _passive_info.has(opt.passive_id):
						continue
					# Tree descriptions are prefixed "Name (Archetype): ..." —
					# strip that so tooltips don't say the name twice.
					var desc: String = opt.description
					var prefix := "%s (%s): " % [opt.name, opt.archetype]
					if desc.begins_with(prefix):
						desc = desc.trim_prefix(prefix)
					_passive_info[opt.passive_id] = {
						"name": opt.name, "archetype": opt.archetype, "description": desc}
	return _passive_info.get(passive_id, {})

#endregion
#region HUD ICON BAR & NOTIFICATIONS
func _setup_hud_icon_bar() -> void:
	## Top-right icon bar replacing the old I/L/H text hints. Buttons open the
	## same windows the keyboard shortcuts do; the EXP and Quest icons carry a
	## yellow dot when there's something to attend to.
	var ui := $UI as CanvasLayer
	hud_icon_bar = HudIconBarScript.new()
	hud_icon_bar.name = "HudIconBar"
	ui.add_child(hud_icon_bar)
	hud_icon_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hud_icon_bar.offset_left = -360.0
	hud_icon_bar.offset_top = 8.0
	hud_icon_bar.offset_right = -8.0
	hud_icon_bar.offset_bottom = 60.0   # the designer's stone bar is 52 px tall
	hud_icon_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud_icon_bar.alignment = BoxContainer.ALIGNMENT_END
	hud_icon_bar.character_pressed.connect(func(): character_panel.toggle_panel())
	hud_icon_bar.level_pressed.connect(func():
		if _dojo_blocks_progression():
			return
		_open_progression_screen())
	hud_icon_bar.quest_pressed.connect(_on_hud_quest_pressed)
	hud_icon_bar.help_pressed.connect(_on_hud_help_pressed)
	hud_icon_bar.deck_pressed.connect(_deck_panels.toggle)

func _on_hud_quest_pressed() -> void:
	minimap_tab_ui.open_quest_log()
	_quest_notify = false
	_refresh_hud_notifications()

func _on_hud_help_pressed() -> void:
	if help_panel.visible:
		help_panel.visible = false
		help_panel.closed.emit()
	else:
		help_panel.show_panel(0)

func _skill_tree_has_pending() -> bool:
	## True when the player has banked stat or passive points waiting to be
	## spent from the passives screen.
	if not skill_tree_ui or not player:
		return false
	var stats := player.get_stats()
	if not stats:
		return false
	return stats.unspent_stat_points > 0 or stats.unspent_passive_points > 0

func _refresh_hud_notifications() -> void:
	if not hud_icon_bar:
		return
	hud_icon_bar.set_level_notify(_skill_tree_has_pending())
	hud_icon_bar.set_quest_notify(_quest_notify)

func _on_quest_activity() -> void:
	## A quest was accepted/updated/completed — flag the journal icon.
	_quest_notify = true
	_refresh_hud_notifications()

# Signal-shape adapters (quest signals carry args; the level one carries a level).
func _on_quest_activity_id(_id: String) -> void:
	_on_quest_activity()

func _on_quest_activity_upd(_id: String, _cur: int, _req: int) -> void:
	_on_quest_activity()

func _on_leveled_up_notify(_new_level: int) -> void:
	if skill_tree_ui:
		skill_tree_ui.set_player_level(_new_level)
	_refresh_hud_notifications()

#endregion
#region UNIT TRACKER
func _setup_unit_tracker() -> void:
	var ui := $UI as CanvasLayer
	# Hover windows for the buff / debuff dots over enemies' heads.
	var status_hover := EnemyStatusHover.new()
	status_hover.name = "EnemyStatusHover"
	status_hover.main = self
	ui.add_child(status_hover)
	unit_tracker = UnitTrackerUI.new()
	unit_tracker.name = "UnitTracker"
	ui.add_child(unit_tracker)
	unit_tracker.initialize(enemy_spawner)
	unit_tracker.ally_source = _tracker_allies

	# Anchor to left side, vertically centered
	unit_tracker.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	unit_tracker.offset_left = 8.0
	unit_tracker.offset_top = -150.0
	unit_tracker.offset_right = 250.0
	unit_tracker.offset_bottom = 250.0

	# Inspect panel: opens beside the tracker when an enemy square is clicked.
	enemy_inspect_ui = EnemyInspectUIScript.new()
	enemy_inspect_ui.name = "EnemyInspect"
	ui.add_child(enemy_inspect_ui)
	enemy_inspect_ui.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	enemy_inspect_ui.offset_left = 258.0
	enemy_inspect_ui.offset_top = -200.0
	unit_tracker.enemy_clicked.connect(_on_tracker_enemy_clicked)
	unit_tracker.ally_clicked.connect(func(u):
		if enemy_inspect_ui:
			enemy_inspect_ui.show_ally(u))

	# Connect hover signals for bidirectional highlighting
	unit_tracker.enemy_hovered.connect(_on_tracker_enemy_hovered)
	unit_tracker.enemy_unhovered.connect(_on_tracker_enemy_unhovered)

## Right-click on the map: the enemy under the cursor (the same pick the
## hover glow and every aimed click use) opens its side window. True when
## one was there.
func _inspect_enemy_under_mouse() -> bool:
	var e := enemy_under_mouse()
	if e == null or not is_instance_valid(e) or not e.is_alive():
		return false
	_on_tracker_enemy_clicked(e)
	return true

func _on_tracker_enemy_clicked(enemy: Enemy) -> void:
	if enemy_inspect_ui:
		enemy_inspect_ui.show_enemy(enemy)

var _battlefield_hovered_enemy: Enemy = null

func _on_tracker_enemy_hovered(enemy: Enemy) -> void:
	## Panel portrait hovered → highlight enemy on battlefield + show damage preview
	if is_instance_valid(enemy):
		_sidebar_hover_active = true
		# Clear previous battlefield hover so it doesn't conflict
		if _prev_battlefield_hover and _prev_battlefield_hover != enemy and is_instance_valid(_prev_battlefield_hover):
			_set_enemy_highlight(_prev_battlefield_hover, false)
		_set_enemy_highlight(enemy, true)
		# Set as hovered so damage preview picks it up
		_prev_battlefield_hover = enemy

func _on_tracker_enemy_unhovered() -> void:
	## Panel portrait unhovered → clear battlefield highlight + damage preview
	_sidebar_hover_active = false
	if _battlefield_hovered_enemy and is_instance_valid(_battlefield_hovered_enemy):
		_set_enemy_highlight(_battlefield_hovered_enemy, false)
		_battlefield_hovered_enemy = null
	# Clear all highlights
	for enemy in enemy_spawner.get_living_enemies():
		_set_enemy_highlight(enemy, false)
	# Clear sidebar-triggered hover so damage preview hides
	_prev_battlefield_hover = null

func _set_enemy_highlight(enemy: Enemy, highlighted: bool) -> void:
	## Toggle the hover highlight on a battlefield enemy. Enemies with a sprite/
	## figure glow the model itself; box-mesh enemies use the outline box.
	if not enemy or not is_instance_valid(enemy):
		return
	enemy.set_hover_highlight(highlighted)
	if highlighted:
		_battlefield_hovered_enemy = enemy

## Who the Allies & Summons tab lists: the other hero (co-op, or the one not
## being steered), ally dummies, and every summon on the field.
func _tracker_allies() -> Array:
	var out: Array = []
	for p in _all_players():
		if is_instance_valid(p) and p != player:
			out.append(p)
	for a in _dojo_allies:
		if is_instance_valid(a):
			out.append(a)
	for u in _all_summon_nodes():
		if is_instance_valid(u) and not u.get("is_dead") == true and not (u in out):
			out.append(u)
	return out

func _refresh_unit_tracker() -> void:
	if unit_tracker:
		unit_tracker.refresh()

func _refresh_hand_card_values() -> void:
	## Re-print the stat-adjusted numbers on the hand's card faces (see
	## get_card_vacuum_values) after a buff/stat shift.
	if not hand_container:
		return
	for child in hand_container.get_children():
		if child is CardUI:
			child.update_chance_display()

## Erase fuses fall with every tempo: re-print the faces of hand cards
## carrying one, so "Erase N" on the card counts down as it burns.
func _refresh_erase_countdowns() -> void:
	if not hand_container:
		return
	for child in hand_container.get_children():
		if child is CardUI and child.get_card() != null and child.get_card().erase_tempo > 0:
			child.update_chance_display()

#endregion
#region CHARACTER SELECT & SIGNAL WIRING
func select_character(character: CharacterData) -> void:
	current_character = character
	
	player.initialize_character(character)
	deck_manager.connect_player_stats(player.get_stats())
	# Card faces print stat-adjusted numbers for this character (see
	# get_card_vacuum_values); the provider is polled on every card refresh.
	CardUI.value_provider = get_card_vacuum_values

	debuff_bar.connect_manager(player.get_debuff_manager())
	deck_manager.connect_debuff_manager(player.get_debuff_manager())
	player.get_debuff_manager().point_to_prove_triggered.connect(progression_triggers._on_point_to_prove_triggered)
	deck_manager.connect_inventory(player.get_inventory())
	player.connect_deck_to_inventory(deck_manager)
	tempo_manager.initialize(player.get_stats())
	_update_tick_speed_buttons()  # the bar lights the remembered speed
	tempo_manager.debuff_manager = player.get_debuff_manager()
	update_tempo_display()
	draw_timer.initialize(player.get_stats(), deck_manager)
	overflow_manager.initialize(player.get_stats())
	deck_manager.connect_overflow_manager(overflow_manager)
	buff_bar.connect_manager(player.get_buff_manager())
	# Standing buffs (strengthen, empower, …) move the numbers printed on the
	# card faces — re-render hand descriptions whenever they shift.
	player.get_buff_manager().buffs_changed.connect(_refresh_hand_card_values)
	manifest_ui.connect_overflow_manager(overflow_manager)
	overflow_ui.connect_overflow_manager(overflow_manager)
	quiver_ui.connect_overflow_manager(overflow_manager)
	player.get_stats().health_changed.connect(_on_player_health_changed)
	player.get_stats().mana_changed.connect(_on_player_mana_changed)
	player.get_stats().carry_changed.connect(_on_player_carry_changed)
	player.get_stats().stats_updated.connect(_refresh_carry_bar)
	_refresh_carry_bar()
	player.get_stats().armor_changed.connect(_on_player_armor_changed)
	player.get_stats().unerring_changed.connect(_on_player_unerring_changed)
	player.get_stats().dexterity_proc.connect(_on_dexterity_proc)
	player.get_stats().flash_points_changed.connect(_on_flash_points_changed)
	player.get_stats().brain_points_changed.connect(_on_brain_points_changed)
	player.get_stats().action_points_spent.connect(_on_action_points_spent)
	player.get_stats().movement_flash_threshold_reached.connect(_on_movement_flash_threshold)
	player.get_stats().consecutive_attacks_reached.connect(_on_consecutive_attacks_reached)
	player.get_stats().attack_fully_blocked.connect(_on_attack_fully_blocked)
	player.get_debuff_manager().debuff_removed.connect(_on_player_debuff_removed)
	player.get_stats().armor_broken.connect(_on_player_armor_broken)
	player.get_stats().armor_broken_through.connect(_on_player_armor_broken_through)
	player.get_stats().armor_gained.connect(_on_armor_gained_spiked)
	player.get_stats().curse_of_the_living_shared.connect(_on_curse_of_the_living_shared)
	if player.get_inventory():
		player.get_inventory().gauntlet_world_skill.connect(_on_gauntlet_world_skill)
	_update_flash_button()
	_update_brain_button()
	_update_attack_button_text()
	# The skill tree screen spends the banked level-up stat points.
	skill_tree_ui.player_stats = player.get_stats()
	# The sphere grid checks stat-gated node requirements against the player.
	sphere_grid_ui.player_stats = player.get_stats()
	player.get_stats().damage_taken.connect(_on_player_damage_taken)
	player.get_stats().maintained_cards_broken.connect(_on_maintained_cards_broken)
	player.get_stats().health_damage_taken.connect(_on_player_health_damage_taken)
	player.get_stats().healed.connect(_on_player_healed)
	player.get_stats().mana_gained.connect(_on_player_mana_gained)
	player.get_stats().mana_spent.connect(_on_player_mana_spent)
	player.get_stats().shepherds_mark_triggered.connect(_on_shepherds_mark_triggered)
	deck_manager.on_draw_triggered.connect(_on_card_on_draw_triggered)
	deck_manager.card_erased.connect(_on_card_erased)
	deck_manager.erase_counted.connect(_on_erase_counted.bind(deck_manager))
	tempo_manager.tempo_step_began.connect(func():
		for sdm in [deck_manager, _p2_deck_manager]:
			if sdm != null and is_instance_valid(sdm):
				sdm.begin_tempo_step())  # a card conjured mid-step starts its Erase on the next
	# Ring procs pop a ring icon over the owner's head (like the heal heart).
	if player.get_inventory():
		player.get_inventory().ring_triggered.connect(_on_ring_triggered_visual.bind(player))
	# Ring pass 1: bespoke ring procs, counters, and their world-side payloads.
	if player.get_inventory():
		player.get_inventory().custom_ring_fired.connect(_on_custom_ring_fired)
	player.get_stats().shadow_form_ended.connect(_on_shadow_form_ended)
	player.get_buff_manager().buff_applied.connect(_on_player_buff_applied_ring)
	player.get_buff_manager().invisibility_entered.connect(_on_player_entered_invisibility)
	player.get_buff_manager().buffs_changed.connect(_restore_player_visibility_if_seen)
	# Marvolo Gaunt: the save's Misunderstanding and its expiry, plus the DoT
	# log. (Only Player 2 was wired for marvolo_triggered, so a solo hero's
	# save never applied "deals 25 damage after 7 tempo unless purged".)
	_wire_marvolo_hooks(player)

	character_panel.connect_stats(player.get_stats(), player.get_inventory(), deck_manager, player.get_buff_manager(), player.get_debuff_manager())
	character_panel.swap_tempo_spent.connect(_on_swap_tempo_spent)
	# Only swaps that are charged (an enemy in aggro range) count toward
	# Stephen's build-switch window.
	if player.get_inventory():
		player.get_inventory().combat_check = _is_in_combat
	# Every adventurer carries a Return Scroll (right-click it to portal home).
	if player.get_inventory():
		player.get_inventory().ensure_return_scroll()
	# War Rack (Brad): show the swap button and keep its cooldown display live.
	var rack_inv := player.get_inventory()
	if rack_inv:
		rack_inv.rack_changed.connect(_update_rack_button)
	_update_rack_button()
	# Ally paging: the panel's arrows page through everyone currently in play.
	character_panel.set_page_provider(_all_players)


	deck_manager.initialize_deck(character)
	player.get_inventory().apply_equipped_item_card_effects()
	_setup_gauntlet_skills_ui()
	_update_pile_passive_icon()
	# Connect gauntlet cooldown signal so UI updates when skills come off cooldown
	var inventory := player.get_inventory()
	if inventory and not inventory.gauntlet_skill_ready.is_connected(_on_gauntlet_skill_ready):
		inventory.gauntlet_skill_ready.connect(_on_gauntlet_skill_ready)
	# Rebuild gauntlet skill UI whenever equipment changes (e.g. equipping from side panel)
	if inventory and not inventory.equipment_changed.is_connected(_on_equipment_changed):
		inventory.equipment_changed.connect(_on_equipment_changed)
	_sync_figure_weapons()
	_on_hand_updated()
	update_deck_info()
	update_peaked_display()
	_on_player_health_changed(player.get_stats().current_health, player.get_stats().max_health)
	_on_player_mana_changed(player.get_stats().current_mana, player.get_stats().max_mana)
	_on_player_armor_changed(player.get_stats().current_armor)
	_update_block_button_visibility()

	# XP / Leveling
	player.get_stats().leveled_up.connect(_on_player_leveled_up)
	player.get_stats().xp_changed.connect(_on_player_xp_changed)
	_update_xp_display()

	# Give starting spheres (level 1 rewards)
	var starting_rewards := SphereInventory.get_level_rewards(1)
	for reward in starting_rewards:
		sphere_inventory.add_sphere(reward[0], reward[1])
	print("[MAIN] Granted starting spheres for level 1")

	# Apply any already-unlocked sphere grid nodes to the character
	progression_triggers._apply_all_unlocked_sphere_nodes()

	# Check and apply any already-completed constellations
	sphere_grid_ui.sphere_grid.check_constellation_completion()
	progression_triggers._apply_all_constellation_bonuses()


	# Initialize character skill tree (use character-specific tree if available).
	# Keyed off the preset identity so a renamed character keeps their tree.
	var skill_tree := _create_skill_tree_for(character)

	skill_tree_ui.set_skill_tree(skill_tree)
	skill_tree_ui.set_player_level(player.get_stats().current_level)
	_update_passive_display_ui()

	print("[MAIN] Selected character: %s" % character.character_name)

#endregion
#region PLAYER 2 MULTIPLAYER SUPPORT
# ============================================
# PLAYER 2 MULTIPLAYER SUPPORT
# ============================================


# Player 2 co-op UI moved to
# scripts/ui/player2_ui.gd

#endregion
#region PLAYER MOVEMENT PIPELINE
var _player_last_grid_cell: Vector2i = Vector2i(-1, -1)
## `mover` is the character whose step fired this (each Player's tile_reached
## is bound to itself); hazards and Slowed land on them, not on whoever holds
## the controls. Unbound callers fall back to the active player.
func _on_player_tile_reached(mover: Player = null) -> void:
	# Scoop up any loot pile on the tile just reached (checked for BOTH players,
	# and before the batch-move early-out so batch movers loot too). Looting is
	# tempo-free — only the movement itself costs tempo.
	_check_loot_pickup()
	# During a locked-in batch move, the shared movement tempo is charged once up
	# front (see _on_move_players_pressed), so skip the normal per-tile accounting.
	if _batch_moving:
		return
	# Check if the player stepped onto an enemy-occupied tile (pass-through costs 2 tempo)
	var player_cell := grid_manager.world_to_grid(player.position)
	# Gold lying on the ground (the Ice Troll Lair's hoard): walked onto, taken.
	_check_gold_pile_pickup()
	var passed_through_enemy = false
	for enemy in enemy_spawner.get_living_enemies():
		if enemy.is_structure:
			continue  # a nest is walked onto, not squeezed past
		if grid_manager.world_to_grid(enemy.position) == player_cell:
			passed_through_enemy = true
			break
	if passed_through_enemy:
		tempo_manager.add_pass_through_tempo()
	# Rat King's Lair: treading on a nest sends its archer up the cliff.
	_check_rat_nest_step(player_cell)

	# Climbing penalty: going to higher elevation costs +1 extra tempo per tile
	if dungeon_manager and _player_last_grid_cell.x >= 0:
		var prev_elev := dungeon_manager.get_elevation(_player_last_grid_cell)
		var curr_elev := dungeon_manager.get_elevation(player_cell)
		if curr_elev > prev_elev:
			var climb_cost := curr_elev - prev_elev
			tempo_manager.add_tempo(climb_cost)
			add_battle_log("Climbing! +%d tempo" % climb_cost, Color(0.8, 0.7, 0.4))
			print("[MAIN] Climbing penalty: +%d tempo (elev %d -> %d)" % [climb_cost, prev_elev, curr_elev])
	# An Air Totem's vortex: each tile moved within it costs 4 - N extra
	# tempo, N the squares between the tile stepped from and the totem.
	if _player_last_grid_cell.x >= 0 and _player_last_grid_cell != player_cell:
		var drag := vortex_drag(_player_last_grid_cell)
		if drag > 0:
			tempo_manager.add_tempo(drag)
			add_battle_log("The vortex drags at you! +%d tempo" % drag, Color(0.6, 0.85, 1.0))
	var _vacated_cell := _player_last_grid_cell
	_player_last_grid_cell = player_cell
	# A rescued NPC follows one tile behind, onto the tile just vacated.
	if _follower and is_instance_valid(_follower) and _vacated_cell.x >= 0 and _vacated_cell != player_cell:
		_follower.step_to(_ground_pos(_vacated_cell), _vacated_cell)

	# Elemental Trail Blazers: moving with flash points leaves fire on the vacated tile.
	if _vacated_cell.x >= 0 and _vacated_cell != player_cell:
		_maybe_drop_fire_trail(_vacated_cell)

	# Fire walls (Fire Goblin Shaman): burn whoever stepped into one.
	var stepper: Player = mover if mover != null and is_instance_valid(mover) else player
	var step_cell: Vector2i = grid_manager.world_to_grid(stepper.position)
	_check_fire_walls(step_cell, stepper)

	# Stepping off a climbed tree drops the player back to the ground.
	if _climbed_tree_tile.x >= 0 and player_cell != _climbed_tree_tile:
		_clear_climbed_tree()

	# Forest hazards: bear traps / hunters' darts spring on whoever steps on them.
	_trigger_terrain_traps_for(step_cell, stepper, true)
	# Crops: stepping onto a berry bushel eats it (checks every ally).
	_check_berry_bushels()

	# Player Y follows terrain smoothly via ground_y_provider (see player.gd)

	# Approach: "for each movement taken, gain 5 armor" while the card's
	# window lasts (BuffManager.approach_*, set by the card; nothing paid it
	# out before). Granted before this step's tempo can close the window.
	var ap_bm = stepper.get_buff_manager()
	if ap_bm and ap_bm.approach_armor_per_move > 0 and ap_bm.approach_tempo_remaining > 0 and stepper.get_stats():
		stepper.get_stats().add_armor(ap_bm.approach_armor_per_move)

	# Normal per-tile tempo (the stepper's own Slowed prices it)
	tempo_manager.add_movement_tempo(stepper.get_debuff_manager())
	# Check if player entered a new dungeon zone
	_check_dungeon_zones()
	# Reveal fog of war around the player
	_update_fog_of_war()
	# Check if player stepped onto a waypoint to discover it
	waypoint_mgr._check_waypoint_discovery(player_cell)
	# (The camera follows the player every frame: _follow_camera.)

func _on_player_move_completed() -> void:
	# High-ground riders (Mountain Boots) read a cached flag: refresh it the
	# moment the move ends, not only at the next cycle tick.
	if player and player.get_stats():
		player.get_stats().on_high_ground = _is_on_high_ground(player.position)
	# Catch any pickup missed by per-tile checks (e.g. teleports/blinks).
	_check_loot_pickup()
	# Final zone check at destination
	_check_dungeon_zones()
	_update_fog_of_war()
	# Sphere grid passive triggers for movement
	progression_triggers._trigger_sphere_passives("on_move", {})
	# Walking up to (or away from) an enemy is an entry/exit of melee range
	# too (Territorial Death), and may change whether Brad is surrounded.
	if enemy_spawner:
		for en in enemy_spawner.get_living_enemies():
			_update_enemy_melee_state(en, false)
	progression_triggers.refresh_solemn()

func _movement_locked() -> bool:
	## While the active character's own action ticks run (card or basic
	## attack), they are glued in place — that is the point of tempo. Cancel
	## un-started queued actions from the tempo bar's queue dropdown to free
	## up sooner; the currently ticking action always finishes.
	return tempo_manager != null and tempo_manager.owner_is_busy(_active_index)

func _notify_movement_locked() -> void:
	add_battle_log("Committed! Your action is still ticking — cancel queued actions (▾ by the tempo bar) to bail out.", Color(1.0, 0.6, 0.3))

func _move_dialog_avoid_rects() -> Array:
	## Screen areas the move confirm box must stay clear of.
	var rects: Array = []
	var hand_area := get_node_or_null("UI/HandArea") as Control
	if hand_area:
		rects.append(hand_area.get_global_rect())
	if _action_vbox and is_instance_valid(_action_vbox):
		rects.append(_action_vbox.get_global_rect())
	return rects

## Movement budget that never cuts a route short (the real route is always
## far shorter than this).
const ROUTE_BUDGET := 100000

## Tiles the character would actually walk to reach `target_world`: the BFS
## route trimmed off any taken tile at its end. 0 when there is no route, the
## tile is the one they stand on, or they cannot move.
func _route_length(target_world: Vector3) -> int:
	return player.preview_path_cells(target_world, ROUTE_BUDGET).size()

func _on_move_confirmed(target_pos: Vector3, spaces: int) -> void:
	if _movement_locked():
		_notify_movement_locked()
		return
	player.move_to_grid(target_pos, spaces)

func _on_move_cancelled() -> void:
	print("[INPUT] Movement cancelled")

# ---- Co-op locked-in (batched) movement ----

#endregion
#region CO-OP: LOCKED MOVEMENT
func _on_move_lock_in(target_pos: Vector3, spaces: int) -> void:
	## Queue the active character's move without spending tempo or moving yet, so
	## the player can TAB to the partner and queue theirs too. The "Move Players"
	## button then runs every locked move together on shared tempo.
	if _movement_locked():
		_notify_movement_locked()
		return
	_locked_moves[_active_index] = {"pos": target_pos, "spaces": spaces}
	_show_locked_marker(_active_index, target_pos)
	_ensure_move_players_button()
	_move_players_button.visible = true
	var who := player2_character.character_name if _active_index == 1 else starting_character.character_name
	add_battle_log("%s movement locked in (%d). TAB to the partner or press Move Players." % [who, spaces], Color(1.0, 0.85, 0.4))
	_refresh_tick_bar()
	print("[MAIN] Locked in move for player %d: %d spaces" % [_active_index + 1, spaces])

func _ensure_move_players_button() -> void:
	if _move_players_button and is_instance_valid(_move_players_button):
		return
	var ui := $UI as CanvasLayer
	_move_players_button = Button.new()
	_move_players_button.name = "MovePlayersButton"
	_move_players_button.text = "▶ Move Players"
	_move_players_button.add_theme_font_size_override("font_size", 16)
	_move_players_button.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	ui.add_child(_move_players_button)
	_move_players_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_move_players_button.offset_left = -80.0
	_move_players_button.offset_top = 70.0
	_move_players_button.offset_right = 80.0
	_move_players_button.offset_bottom = 104.0
	_move_players_button.pressed.connect(_on_move_players_pressed)
	_move_players_button.visible = false

func _on_move_players_pressed() -> void:
	## Execute every locked-in move at once. Because the moves happen
	## simultaneously, the shared movement tempo is the LONGEST move's cost,
	## charged a single time rather than summed per character.
	if _locked_moves.is_empty():
		return

	var shared_steps := 0
	for idx in _locked_moves:
		shared_steps = max(shared_steps, int(_locked_moves[idx]["spaces"]))

	_batch_moving = true
	_batch_pending = _locked_moves.size()

	# Charge the shared movement tempo once for the synchronized steps.
	for i in range(shared_steps):
		tempo_manager.add_movement_tempo()

	for idx in _locked_moves.keys():
		var mv = _locked_moves[idx]
		var p: Player = _p1_player if idx == 0 else _p2_player
		if p and is_instance_valid(p):
			if not p.move_completed.is_connected(_on_batch_mover_done):
				p.move_completed.connect(_on_batch_mover_done, CONNECT_ONE_SHOT)
			p.move_to_grid(mv["pos"], int(mv["spaces"]))

	_clear_locked_markers()
	_locked_moves.clear()
	if _move_players_button:
		_move_players_button.visible = false
	add_battle_log("Players move together! (%d tempo)" % shared_steps, Color(0.5, 1.0, 0.6))
	_refresh_tick_bar()
	print("[MAIN] Batch move: %d movers, shared %d steps" % [_batch_pending, shared_steps])

func _on_batch_mover_done() -> void:
	_batch_pending -= 1
	if _batch_pending <= 0:
		_batch_moving = false
		_batch_pending = 0
		print("[MAIN] Batch move complete.")

#endregion
#region SANDBOX MODE
# ============================================
# SANDBOX MODE
# ============================================

func _setup_sandbox() -> void:
	## Free-play arena: no story enemies spawn, the player gets a fat pool of
	## health/mana to experiment with, a couple of raised platforms give High
	## Ground to play with, and the Sandbox control panel opens.
	# Testing ground: the story-mode mythic equip limit does not apply here.
	if player and player.get_inventory():
		player.get_inventory().enforce_mythic_limit = false
	# TEMP (testing convenience): sandbox runs on 999 mana so expensive plays
	# can be spammed. Sandbox never writes saves, so this cannot leak into a
	# real character. Remove once mana tuning starts.
	var sb_stats := player.get_stats() if player else null
	if sb_stats:
		sb_stats.max_mana = 999
		sb_stats.current_mana = 999
		sb_stats.mana_changed.emit(sb_stats.current_mana, sb_stats.max_mana)
	var start_cell := grid_manager.world_to_grid(player.position)
	# Two raised platforms flanking the start so High Ground is always nearby
	# — in the arena only: a boss room is fought exactly as it is laid out.
	if dungeon_manager and not boss_room_mode:
		dungeon_manager.build_high_ground(start_cell + Vector2i(5, -1), 1, 1)
		dungeon_manager.build_high_ground(start_cell + Vector2i(-4, 3), 2, 1)
		_sync_dungeon_blocked_tiles()

	_sandbox_refill()

	# Stats aren't inflated in sandbox — instead the character panel (I) gets
	# free-form -/+ stat editing.
	if character_panel:
		character_panel.set_sandbox_stat_edit(true)

	sandbox_ui = SandboxUIScript.new()
	sandbox_ui.name = "SandboxUI"
	add_child(sandbox_ui)
	sandbox_ui.add_card_requested.connect(_on_sandbox_add_card)
	sandbox_ui.add_item_requested.connect(_on_give_item)
	sandbox_ui.spawn_enemy_requested.connect(_on_sandbox_spawn_enemy)
	sandbox_ui.clear_enemies_requested.connect(_on_sandbox_clear_enemies)
	sandbox_ui.refill_requested.connect(_sandbox_refill)
	sandbox_ui.add_ally_requested.connect(_on_sandbox_add_ally)
	sandbox_ui.spawn_summon_requested.connect(_on_sandbox_spawn_summon)
	sandbox_ui.grant_passive_requested.connect(_on_sandbox_grant_passive)
	sandbox_ui.enter_boss_room_requested.connect(_on_sandbox_enter_boss_room)
	sandbox_ui.leave_boss_room_requested.connect(_on_sandbox_leave_boss_room)
	# Boss Simulator: the panel knows which fight it is in (restart / leave).
	if boss_room_mode and dungeon_manager:
		sandbox_ui.set_boss_room(current_interior_id, dungeon_manager.get_location_name())
	sandbox_ui.open()
	if boss_room_mode:
		add_battle_log("Boss Simulator: %s. The sandbox panel (top-right) still adds cards, items and passives; Restart or Back there when you are done." % dungeon_manager.get_location_name(), Color(0.7, 0.85, 1.0))
	else:
		add_battle_log("Sandbox mode: use the panel (top-right) to add cards and spawn enemies.", Color(0.7, 0.85, 1.0))
	# Test > Boss Simulator boots straight onto the fight picker.
	if boss_sim_pick and not boss_room_mode:
		boss_sim_pick = false
		sandbox_ui.show_boss_picker()

## Boss Simulator: step into a boss room with every sandbox tool intact.
## From the arena the room returns to the arena; from inside a boss room
## (switching fights, or restarting this one) it returns wherever this room
## would have, so the player never has to walk back out through old fights.
func _on_sandbox_enter_boss_room(interior_id: String) -> void:
	if not DungeonManager.is_boss_room(interior_id):
		add_battle_log("Sandbox: '%s' is not a boss room." % interior_id, Color(1.0, 0.5, 0.4))
		return
	_enter_interior(interior_id, interior_id, boss_room_mode)

func _on_sandbox_leave_boss_room() -> void:
	if not boss_room_mode:
		add_battle_log("Sandbox: already in the arena.", Color(0.8, 0.8, 0.85))
		return
	_exit_interior()

func _sandbox_refill() -> void:
	## Top health/mana back up WITHOUT touching the character's real stats —
	## sandbox uses the same pools as the story; tweak them via the +/- stat
	## controls in the character panel instead.
	var s := player.get_stats()
	if s:
		s.current_health = s.max_health
		s.current_mana = s.max_mana
		s.health_changed.emit(s.current_health, s.max_health)
		s.mana_changed.emit(s.current_mana, s.max_mana)

func _on_sandbox_add_card(card_id: String) -> void:
	var card := deck_manager._create_card_from_id(card_id)
	if card == null:
		add_battle_log("Sandbox: couldn't create '%s'." % card_id, Color(1.0, 0.5, 0.4))
		return
	# An Engrave card (Fireball, Cover…) plays only from an item's card slot,
	# and a copy dropped straight into the hand has none — it could never be
	# played. The sandbox's copy comes engraved in a bare stand-in slot (no
	# item stats, no riders) so it can be tried from the hand.
	if card.requires_engraving and card.slotted_in_item == null:
		var holder := ItemData.new()
		holder.item_name = "Sandbox slot"
		holder.card_slots = 1
		holder.slotted_cards.append(card)
		card.slotted_in_item = holder
	deck_manager.hand.append(card)
	deck_manager.hand_updated.emit()
	add_battle_log("Sandbox: added %s to hand." % card.card_name, Color(0.5, 1.0, 0.6))

func _on_sandbox_add_ally(char_name: String) -> void:
	## Spawn a second character as an ally so ally-targeting cards can be tested.
	## Reuses the whole co-op (Player 2) pipeline: own stats, deck, figure, and
	## TAB control switching.
	if _p2_player:
		add_battle_log("Sandbox: an ally is already on the field.", Color(1.0, 0.7, 0.4))
		return
	var chosen: CharacterData = null
	for c in CharacterData.get_all_characters():
		if c.character_name == char_name:
			chosen = c
			break
	if chosen == null:
		add_battle_log("Sandbox: unknown character '%s'." % char_name, Color(1.0, 0.5, 0.4))
		return

	player2_character = chosen
	is_multiplayer = true
	_p1_player = player
	_p1_deck_manager = deck_manager
	player2_ui._initialize_player2()

	# Same wiring the normal co-op path does in _ready().
	if _p2_player:
		_p2_player.tile_reached.connect(_on_player_tile_reached.bind(_p2_player))
		_wire_marvolo_hooks(_p2_player)
		_wire_hero_pause(_p2_player)
		_p2_player.move_completed.connect(_on_player_move_completed)
		enemy_spawner.players = [_p1_player, _p2_player]
		# Cover reactions: each partner can mitigate the other's damage.
		var sb_p2s := _p2_player.get_stats()
		if sb_p2s:
			sb_p2s.damage_taken.connect(_on_ally_damage_taken.bind(_p2_player))
		var sb_p1s := _p1_player.get_stats()
		if sb_p1s:
			sb_p1s.damage_taken.connect(_on_ally_damage_taken.bind(_p1_player))
	if _p2_deck_manager:
		_p2_deck_manager.card_discarded.connect(_animate_card_discard)
		_p2_deck_manager.reaction_triggered.connect(_animate_card_instant)
		_p2_deck_manager.reaction_triggered.connect(_arm_lethal_recall)
		_p2_deck_manager.card_erased.connect(_animate_card_erase)
		_p2_deck_manager.erase_counted.connect(_on_erase_counted.bind(_p2_deck_manager))
	if _p2_player and _p2_player.get_inventory():
		_p2_player.get_inventory().ring_triggered.connect(_on_ring_triggered_visual.bind(_p2_player))
	_setup_co_op_defeat()

	# Ally spawns topped up, with their real stats untouched (like the player).
	var s2 := _p2_player.get_stats() if _p2_player else null
	if s2:
		s2.current_health = s2.max_health
		s2.current_mana = s2.max_mana
		s2.health_changed.emit(s2.current_health, s2.max_health)
		s2.mana_changed.emit(s2.current_mana, s2.max_mana)

	if sandbox_ui and sandbox_ui.has_method("mark_ally_added"):
		sandbox_ui.mark_ally_added()
	add_battle_log("Sandbox: %s joined as your ally! (TAB to switch control)" % char_name, Color(0.5, 1.0, 0.6))

## Sandbox: put one summoned ally beside the player, through the same
## spawner its card / item / passive uses (so it behaves exactly as in play).
func _on_sandbox_spawn_summon(summon_id: String) -> void:
	if not grid_manager or not player:
		return
	var here := grid_manager.world_to_grid(player.position)
	var near: Array = _free_cells_near(here + Vector2i(0, -1), 1)
	var spot: Vector2i = near[0] if not near.is_empty() else here
	var spot_world := grid_manager.grid_to_world(spot)
	match summon_id:
		"card_skeleton":
			_summon_from_card("summon_skeleton", spot_world)
		"shadow_hound":
			_summon_from_card("summon_shadow_hound", spot_world)
		"battle_turtle":
			_summon_from_card("summon_battle_turtle", spot_world)
		"bone_skeleton":
			_spawn_summon(15, spot_world, "skeleton")
		"spirit":
			_spawn_summon(8, spot_world, "spirit")
		"golem":
			_spawn_summon(30, spot_world, "golem")
		"specter":
			var rank := maxi(1, player.get_stats().get_passive_level("seance")) if player.get_stats() else 1
			_spawn_specter(spot, PassiveScaling.value("seance", "specter", rank))
		"frankenstein":
			# It's Alive raises a corpse; lay one down to raise.
			_corpses.append({"cell": spot, "position": spot_world})
			_resurrect_frankenstein(spot_world)
		"wolf":
			_spawn_wolf()
		"penguin":
			_summon_penguin()
		"bull_worm":
			_spawn_bull_worms(1)
		_:
			add_battle_log("Sandbox: unknown summon '%s'." % summon_id, Color(1.0, 0.5, 0.4))
			return
	add_battle_log("Sandbox: summoned %s." % summon_id.replace("_", " "), Color(0.5, 1.0, 0.6))

func _on_sandbox_grant_passive(option, rank: int = 1) -> void:
	## Grant a skill-tree passive to the ACTIVE player at the chosen rank so it
	## can be tested: the rank is the passive's real level (passive_levels),
	## which its effect, the passive tray and its tooltip all read.
	if option == null:
		return
	progression_triggers._apply_skill_tree_option(option)
	var pid: String = option.passive_id if option.passive_id != "" else option.name.to_lower().replace(" ", "_")
	var stats := player.get_stats()
	if stats:
		stats.passive_levels[pid] = clampi(rank, 1, PlayerStats.PASSIVE_MAX_LEVEL)
		stats.stats_updated.emit()
	_update_passive_display_ui()
	if character_panel:
		character_panel.update_display()
	add_battle_log("Sandbox: granted passive '%s' at rank %d." % [option.name, clampi(rank, 1, PlayerStats.PASSIVE_MAX_LEVEL)], Color(0.9, 0.7, 0.2))

func _on_sandbox_spawn_enemy(enemy_type: int) -> void:
	## Spawn the chosen enemy on a free tile a few cells in front of the player.
	var base_cell := grid_manager.world_to_grid(player.position)
	var spot := _sandbox_free_cell(base_cell)
	var world := grid_manager.grid_to_world(spot)
	if dungeon_manager:
		world.y = dungeon_manager.get_elevation_world_y(spot)
	var enemy := enemy_spawner.spawn_enemy(enemy_type, world)
	_update_enemy_count()
	_refresh_unit_tracker()
	if enemy:
		add_battle_log("Sandbox: spawned %s." % enemy.enemy_name, Color(1.0, 0.7, 0.4))

func _sandbox_free_cell(base: Vector2i) -> Vector2i:
	## Find an unoccupied floor tile near the player, spiralling outward.
	var occupied: Dictionary = {}
	for e in enemy_spawner.get_living_enemies():
		occupied[grid_manager.world_to_grid(e.position)] = true
	occupied[grid_manager.world_to_grid(player.position)] = true
	for r in range(2, 8):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var c := base + Vector2i(dx, dz)
				if occupied.has(c):
					continue
				if c.x < 0 or c.x >= grid_manager.grid_width or c.y < 0 or c.y >= grid_manager.grid_height:
					continue
				if player.blocked_tiles.has(c):
					continue
				return c
	return base + Vector2i(3, 0)

func _on_sandbox_clear_enemies() -> void:
	enemy_spawner.clear_enemies()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("Sandbox: cleared all enemies.", Color(0.8, 0.8, 0.85))

# ---- Co-op locked-in (batched) card play ----

#endregion
#region CO-OP: LOCKED CARD PLAY
func _ensure_card_confirm_dialog() -> void:
	if _card_confirm_panel and is_instance_valid(_card_confirm_panel):
		return
	var ui := $UI as CanvasLayer
	_card_confirm_panel = PanelContainer.new()
	_card_confirm_panel.name = "CardConfirmPanel"
	window_layer().add_child(_card_confirm_panel)
	var vbox := VBoxContainer.new()
	_card_confirm_panel.add_child(vbox)
	_card_confirm_label = Label.new()
	_card_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_card_confirm_label)
	var buttons := HBoxContainer.new()
	vbox.add_child(buttons)
	var play_btn := Button.new()
	play_btn.text = "Play Now"
	play_btn.pressed.connect(_on_card_play_now)
	buttons.add_child(play_btn)
	var lock_btn := Button.new()
	lock_btn.text = "Lock In Card"
	lock_btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	lock_btn.pressed.connect(_on_card_lock_in)
	buttons.add_child(lock_btn)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.pressed.connect(_on_card_confirm_cancel)
	buttons.add_child(cancel_btn)
	_card_confirm_panel.visible = false

func _show_card_confirm_dialog(card: Card, target) -> void:
	_ensure_card_confirm_dialog()
	_pending_card = card
	_pending_card_target = target
	# The aim is locked at the click: moving the mouse to the buttons must
	# not drag the target along (designer, 2026-11-08). The indicator stays
	# on this tile (_process) and Play Now / Lock In fire at it.
	_pending_card_aim = _last_aim_world if "point" in card.target_types and _last_aim_world is Vector3 else null
	var tname := ""
	if target is Enemy and is_instance_valid(target):
		tname = " on %s" % target.enemy_name
	elif target is Player and target != player:
		tname = " on your partner"
	_card_confirm_label.text = "Play %s%s?" % [card.card_name, tname]
	_card_confirm_panel.visible = true
	# Position near the mouse, kept on screen (same feel as the move dialog)
	var mouse_pos := get_viewport().get_mouse_position()
	_card_confirm_panel.position = mouse_pos + Vector2(20, -50)
	var screen_size := get_viewport().get_visible_rect().size
	_card_confirm_panel.reset_size()
	if _card_confirm_panel.position.x + _card_confirm_panel.size.x > screen_size.x:
		_card_confirm_panel.position.x = screen_size.x - _card_confirm_panel.size.x - 10
	if _card_confirm_panel.position.y < 0:
		_card_confirm_panel.position.y = 10

func _hide_card_confirm_dialog() -> void:
	if _card_confirm_panel:
		_card_confirm_panel.visible = false
	_pending_card = null
	_pending_card_target = null
	_pending_card_aim = null

func _on_card_play_now() -> void:
	var card := _pending_card
	var target = _pending_card_target
	var aim = _pending_card_aim
	_hide_card_confirm_dialog()
	if card == null:
		return
	# Re-find the card in the active hand in case the selection shifted while
	# the dialog was up.
	var idx := deck_manager.hand.find(card)
	if idx < 0:
		add_battle_log("%s is no longer in hand." % card.card_name, Color(1.0, 0.6, 0.3))
		return
	selected_card_index = idx
	if aim is Vector3:
		_last_aim_world = aim   # the tile clicked, wherever the mouse went since
	_card_play_confirmed = true
	play_selected_card(target)
	_card_play_confirmed = false

func _on_card_lock_in() -> void:
	## Queue the card without paying tempo or leaving the hand, so the player
	## can TAB to the partner and line up theirs too. "Play Cards" fires all of
	## them together.
	var card := _pending_card
	var target = _pending_card_target
	var aim = _pending_card_aim
	_hide_card_confirm_dialog()
	if card == null:
		return
	for e in _locked_cards:
		if e["card"] == card:
			add_battle_log("%s is already locked in." % card.card_name, Color(1.0, 0.6, 0.3))
			return
	_locked_cards.append({"card": card, "target": target, "owner": _active_index, "aim": aim})
	selected_card_index = -1
	if range_indicator:
		range_indicator.hide_range()
	if aoe_indicator:
		aoe_indicator.hide_indicator()
	update_card_highlights()
	_ensure_play_cards_button()
	_play_cards_button.text = "▶ Play Cards (%d)" % _locked_cards.size()
	_play_cards_button.visible = true
	var who := player2_character.character_name if _active_index == 1 else starting_character.character_name
	add_battle_log("%s locked in %s. TAB to the partner or press Play Cards." % [who, card.card_name], Color(1.0, 0.85, 0.4))
	_refresh_tick_bar()
	print("[MAIN] Locked in card for player %d: %s" % [_active_index + 1, card.card_name])

func _on_card_confirm_cancel() -> void:
	# Keep the card selected so the player can re-target or dismiss with ESC.
	_hide_card_confirm_dialog()

func _ensure_play_cards_button() -> void:
	if _play_cards_button and is_instance_valid(_play_cards_button):
		return
	var ui := $UI as CanvasLayer
	_play_cards_button = Button.new()
	_play_cards_button.name = "PlayCardsButton"
	_play_cards_button.text = "▶ Play Cards"
	_play_cards_button.add_theme_font_size_override("font_size", 16)
	_play_cards_button.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	ui.add_child(_play_cards_button)
	_play_cards_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_play_cards_button.offset_left = -80.0
	_play_cards_button.offset_top = 110.0
	_play_cards_button.offset_right = 80.0
	_play_cards_button.offset_bottom = 144.0
	_play_cards_button.pressed.connect(_on_play_cards_pressed)
	_play_cards_button.visible = false

func _on_play_cards_pressed() -> void:
	## Fire every locked-in card. Each is played as its owner (the same
	## owner-binding trick _on_card_tick_resolved uses), so tempo, buffs and
	## hands all charge to the right character; the ticks then run together.
	if _locked_cards.is_empty():
		return
	var batch := _locked_cards.duplicate()
	_locked_cards.clear()
	if _play_cards_button:
		_play_cards_button.visible = false

	var prev_p := player
	var prev_d := deck_manager
	var prev_idx := _active_index
	for e in batch:
		var card: Card = e["card"]
		var target = e["target"]
		var owner: int = e["owner"]
		if target is Enemy and (not is_instance_valid(target) or target.is_dead):
			add_battle_log("%s: target is gone — card stays in hand." % card.card_name, Color(1.0, 0.6, 0.3))
			continue
		_active_index = owner
		player = _p1_player if owner == 0 else _p2_player
		deck_manager = _p1_deck_manager if owner == 0 else _p2_deck_manager
		var idx := deck_manager.hand.find(card)
		if idx < 0:
			add_battle_log("%s is no longer in hand — skipped." % card.card_name, Color(1.0, 0.6, 0.3))
			continue
		selected_card_index = idx
		if e.get("aim") is Vector3:
			_last_aim_world = e["aim"]   # each card fires at the tile it was locked on
		_card_play_confirmed = true
		play_selected_card(target)
		_card_play_confirmed = false
	_active_index = prev_idx
	player = prev_p
	deck_manager = prev_d
	selected_card_index = -1
	_on_hand_updated()
	update_deck_info()
	add_battle_log("Locked cards played together!", Color(0.5, 1.0, 0.6))
	_refresh_tick_bar()
	print("[MAIN] Batch card play: %d cards" % batch.size())

# ---- Ally interaction (right-click menu + trade) ----

#endregion
#region ALLY MENU & PARTY HELPERS
func _show_ally_menu(ally: Player, screen_pos: Vector2) -> void:
	## Small context menu shown when right-clicking the co-op partner.
	if _ally_menu == null:
		_ally_menu = PopupMenu.new()
		_ally_menu.add_item("Trade", 0)
		_ally_menu.id_pressed.connect(_on_ally_menu_pressed)
		get_node("UI").add_child(_ally_menu)
	_ally_menu_target = ally
	_ally_menu.position = Vector2i(screen_pos)
	_ally_menu.popup()

func _on_ally_menu_pressed(id: int) -> void:
	if id == 0 and _ally_menu_target and is_instance_valid(_ally_menu_target):
		_open_trade_ui(player, _ally_menu_target)

func _open_trade_ui(a: Player, b: Player) -> void:
	if trade_ui == null:
		trade_ui = preload("res://scripts/ui/trade_ui.gd").new()
		get_node("UI").add_child(trade_ui)
	trade_ui.open_trade(a, b)

## Returns the player character whose tile is at/near the world position, or null.
## Used for co-op ally targeting (click the partner to heal/buff them).
## The living summon standing on the clicked tile, if any (ally targeting).
func _summon_at_position(world_pos: Vector3) -> Node3D:
	if not grid_manager or not enemy_spawner:
		return null
	var cell: Vector2i = grid_manager.world_to_grid(world_pos)
	for s in enemy_spawner.summons:
		if s is Node3D and is_instance_valid(s) and not bool(s.get("is_dead")) and grid_manager.world_to_grid(s.position) == cell:
			return s
	return null

func _player_at_position(world_pos: Vector3) -> Player:
	var best: Player = null
	var best_d := 1.2  # within ~1 tile of the click
	for p in _all_allies():
		var d := Vector2(p.position.x - world_pos.x, p.position.z - world_pos.z).length()
		if d < best_d:
			best_d = d
			best = p
	return best

func _all_players() -> Array:
	if is_multiplayer and _p2_player:
		return [_p1_player, _p2_player]
	return [player]

## "Ally" means every friendly character on the board, the player included:
## the party plus the dojo's practice allies. Every ally-targeted effect
## (heals, auras, Hold the Line, Psionic Flow...) enumerates through here.
## Frankenstein's Monsters are not Player nodes and keep their own hooks.
## The ally-target cards whose effect works on a summon (a heal, Fortify
## Alliance's heal, Shepherd's Mark). Every other ally card acts on a hero's
## stats, hand or buffs, and used to land on the CASTER when a summon was
## picked (Cryonics, Friendship, Lady Luck, Provider, Swap…): a summon pick
## for those is refused. Whether summons should count as their "ally" is
## FLAGGED (docs/audit/validation.md, pass2.md).
const SUMMON_ALLY_CARDS := ["heal", "healing_tonic", "gulped_potion", "fortify_alliance", "shepherds_mark", "acro_medic"]

func _all_allies() -> Array:
	var out: Array = []
	for p in _all_players() + _dojo_allies:
		if is_instance_valid(p):
			out.append(p)
	return out

## Elixir (designer, 2026-12-18): poison the caster's card would have applied
## heals the caster and every ally by that much instead — one heal per
## application, so a poison that would land on three enemies heals three times.
func _elixir_heal_party(amount: int) -> void:
	if amount <= 0:
		return
	var healed := 0
	for ally in _all_allies():
		if not ally.has_method("get_stats"):
			continue
		var a_stats = ally.get_stats()
		if a_stats and a_stats.current_health > 0:
			a_stats.heal(amount)
			healed += 1
	if healed > 0:
		add_battle_log("Elixir: %d poison became %d healing for you and your allies" % [amount, amount], Color(0.3, 0.9, 0.5))

## Friendly summons and pets on the board (worms, Frankensteins, wolves,
## skeletons, spirit bows, the penguin): "allies" for card text too, though
## they are not Player nodes. Only the living, healable ones are returned.
func _all_summons() -> Array:
	var out: Array = []
	var pools: Array = [_summoned_worms, _frankensteins, _wolves, _skeletons, _spirit_bows, _clones]
	if _penguin != null:
		pools.append([_penguin])
	for pool in pools:
		for u in pool:
			if is_instance_valid(u) and u.has_method("heal") and u.has_method("take_damage") \
					and (not ("health" in u) or int(u.health) > 0):
				out.append(u)
	return out

# ---- Co-op downed / revive / defeat ----

#endregion
#region SOLO DEFEAT: BACK TO THE START OF THE LEVEL
var _solo_fallen: bool = false

func _on_solo_player_died() -> void:
	_set_player_invisible(false)  # a fallen figure is seen, whatever hid it
	## No permadeath, no run reset (CLAUDE.md): the character falls, and rises
	## again at the start of the level they are in — same world, same
	## interior, everything they carry intact. Enemies stay where they are.
	if is_multiplayer or _solo_fallen:
		return
	_solo_fallen = true
	player.cancel_movement()
	_leave_fallen_pile(player.position)
	add_battle_log("You have fallen.", Color(1.0, 0.3, 0.3))
	_leave_soul_mourning()
	print("[MAIN] Solo defeat — returning to the start of %s" % get_location_label())
	_show_fallen_overlay()

## The designer's pile of a fallen hero's gear (sword in the breastplate,
## cloak, pouch, boots; 2026-12-10), 128 texels, shown 1.2 tiles wide. No
## pack draws one. It stays on the tile where the character fell for as long
## as they are in this level: rising at the start leaves it behind.
const FALLEN_PILE_TEXTURE := "res://assets/textures/props/fallen_pile.png"
const FALLEN_PILE_TILES := 1.2  # a touch over a tile, so the sword reads beside a hero
var _fallen_piles: Dictionary = {}  # grid cell -> Node3D, one pile per tile

func _leave_fallen_pile(world_pos: Vector3) -> void:
	if not grid_manager:
		return
	var cell: Vector2i = grid_manager.world_to_grid(world_pos)
	var old: Node3D = _fallen_piles.get(cell)
	if old and is_instance_valid(old):
		return  # fell on the same tile again: one pile is enough
	var pile := Node3D.new()
	pile.name = "FallenPile"
	pile.position = _ground_pos(cell)
	var sprite := Sprite3D.new()
	sprite.name = "Sprite"
	sprite.texture = load(FALLEN_PILE_TEXTURE)
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.shaded = false
	var w: float = float(sprite.texture.get_width())
	sprite.pixel_size = CameraView.PIXEL_SIZE * 32.0 * FALLEN_PILE_TILES / w
	sprite.centered = false
	sprite.offset = Vector2(-w * 0.5, 0.0)
	sprite.position = Vector3(0, CameraView.SPRITE_LIFT, 0)
	# Behind whoever stands on the tile, as the loot bag is.
	sprite.sorting_offset = -0.5
	pile.add_child(sprite)
	add_child(pile)
	_fallen_piles[cell] = pile

func _show_fallen_overlay() -> void:
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "FallenOverlay"
	overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(overlay)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 18)
	box.modulate.a = 0.0
	overlay.add_child(box)

	var title := Label.new()
	title.text = "FALLEN"
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var sub := Label.new()
	sub.text = "You come to at the start of %s.\nEverything you carry is still yours." % get_location_label()
	if not sandbox_mode and not dojo_mode:
		sub.text += "\n\nSoul Mourning: return to where you fell and press Shift there\nto reclaim your experience, hand size and mana."
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var rise_btn := Button.new()
	rise_btn.text = "Rise"
	rise_btn.custom_minimum_size = Vector2(220, 44)
	rise_btn.pressed.connect(func():
		_respawn_at_level_start()
		overlay.queue_free())
	box.add_child(rise_btn)

	var tw := create_tween()
	tw.tween_property(overlay, "color:a", 0.8, 0.6)
	tw.parallel().tween_property(box, "modulate:a", 1.0, 0.6)

func _respawn_at_level_start() -> void:
	## Put the fallen character back on their feet at the level's start tile:
	## full health, statuses cleared, nothing else touched.
	var stats := player.get_stats()
	if stats:
		stats.current_health = stats.max_health
		stats.health_changed.emit(stats.current_health, stats.max_health)
	player.debuff_manager.clear_all_debuffs()
	player.cancel_movement()
	player.is_moving = false
	player.move_path.clear()
	if _climbed_tree_tile.x >= 0:
		_clear_climbed_tree()
	var start: Vector3 = dungeon_manager.get_player_start_world() if dungeon_manager else Vector3.ZERO
	start.y = _desired_ground_y(start)
	player.position = start
	player.target_position = start
	_player_last_grid_cell = grid_manager.world_to_grid(start)
	if _follower and is_instance_valid(_follower):
		# The follower scrambles back too, one tile beside you.
		var beside := dungeon_manager.pick_free_cell_near(_player_last_grid_cell, 2) if dungeon_manager else Vector2i(-1, -1)
		if beside.x >= 0:
			_follower.place_at(_ground_pos(beside), beside)
	if dungeon_manager:
		_follow_camera()
		_update_fog_of_war()
	_solo_fallen = false
	add_battle_log("You rise again at the start of %s." % get_location_label(), Color(0.5, 1.0, 0.6))
	print("[MAIN] Respawned at %s" % str(grid_manager.world_to_grid(start)))

#endregion
#region SOUL MOURNING
## Dying leaves a Soul Mourning on the tile the hero fell (PlayerStats holds
## the penalty and the list). Its spot carries one of the undead pack's
## headstones; standing on that tile and pressing Shift reclaims it.
var _soul_mourning_markers: Dictionary = {}  # Vector2i cell -> Node3D

func _leave_soul_mourning() -> void:
	if sandbox_mode or dojo_mode:
		return  # free play: no penalty for falling
	var stats := player.get_stats() if player else null
	if stats == null or grid_manager == null:
		return
	var cell := grid_manager.world_to_grid(player.position)
	var entry := stats.add_soul_mourning(current_world_level, current_interior_id, cell, get_location_label())
	add_battle_log("Soul Mourning: %d XP, 1 hand size and %d%% of your mana stay where you fell." % [
		int(entry["xp"]), roundi(PlayerStats.SOUL_MOURNING_MANA_SHARE * 100.0)], Color(0.55, 0.75, 1.0))
	_place_soul_mourning_markers()

func _place_soul_mourning_markers() -> void:
	## One headstone per tile in this place that holds a Soul Mourning.
	for c in _soul_mourning_markers:
		var old = _soul_mourning_markers[c]
		if is_instance_valid(old):
			old.queue_free()
	_soul_mourning_markers.clear()
	var stats := player.get_stats() if player else null
	if stats == null or dungeon_manager == null or grid_manager == null:
		return
	for sm in stats.soul_mournings:
		if int(sm.get("world", -1)) != current_world_level or str(sm.get("interior", "")) != current_interior_id:
			continue
		var c: Array = sm.get("cell", [])
		if c.size() != 2:
			continue
		var cell := Vector2i(int(c[0]), int(c[1]))
		if _soul_mourning_markers.has(cell):
			continue  # more than one on a tile: one headstone, one reclaim
		_soul_mourning_markers[cell] = _make_soul_mourning_marker(cell)

func _make_soul_mourning_marker(cell: Vector2i) -> Node3D:
	var root := Node3D.new()
	root.name = "SoulMourning_%d_%d" % [cell.x, cell.y]
	var pos := _ground_pos(cell)
	pos.y = _desired_ground_y(pos)
	root.position = pos
	var grave := dungeon_manager._make_prop_sprite("undead_grave", 1.0, 3)
	if grave:
		grave.modulate = Color(0.75, 0.88, 1.0)  # a cold, mournful cast
		root.add_child(grave)
	var tag := Label3D.new()
	tag.name = "InteractLabel"
	tag.text = "Soul Mourning\n[Shift] Reclaim"
	tag.font_size = 22
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color(0.6, 0.8, 1.0)
	tag.outline_size = 8
	tag.position = Vector3(0, 1.6, 0)
	WorldText.crisp(tag)
	root.add_child(tag)
	add_child(root)
	return root

func _try_reclaim_soul_mourning() -> bool:
	## Shift while standing on a Soul Mourning's tile reclaims it.
	var stats := player.get_stats() if player else null
	if stats == null or stats.get_soul_mourning_count() == 0 or grid_manager == null:
		return false
	var cell := grid_manager.world_to_grid(player.position)
	var got := stats.reclaim_soul_mournings_at(current_world_level, current_interior_id, cell)
	if int(got["count"]) <= 0:
		return false
	add_battle_log("Soul reclaimed: +%d XP, hand size and mana restored." % int(got["xp"]), Color(0.55, 0.85, 1.0))
	_place_soul_mourning_markers()
	return true

#endregion
#region QUEST NPCS: RESCUES, FOLLOWERS
var _rescue_npcs: Array = []      # RescueNpc nodes placed for active quests
var _follower: RescueNpc = null   # the one currently trailing the player

const WOODCUTTER_SHEET := "res://assets/sprites/NPCpackage2/npc man B v02.png"
const OLORIN_SHEET := "kind:olorin"  # the designer's Olorin and his bear, as in town (RescueNpc takes a figure kind)
var _field_olorin: RescueNpc = null  # Olorin at the Transport Portal on the first trip out of town
const PARTNER_SHEET := "res://assets/sprites/NPCpackage2/npc girl v03.png"

func _ground_pos(cell: Vector2i) -> Vector3:
	var p := grid_manager.grid_to_world(cell)
	p.y = _desired_ground_y(p)
	return p

func _place_quest_npcs() -> void:
	## Rescue targets appear in their interior while their quest wants them
	## found or walked out.
	if quest_manager == null or dungeon_manager == null or sandbox_mode:
		return
	var kind: String = dungeon_manager.interior_kind
	if kind == "forest" and (quest_manager.is_objective_active("missing_woodcutter", 0)
			or quest_manager.is_objective_active("missing_woodcutter", 1)):
		_spawn_rescue_npc("npc_woodcutter", "Aldric the Foreman", WOODCUTTER_SHEET, "deep")
	if kind == "cave" and (quest_manager.is_objective_active("sellswords_debt", 0)
			or quest_manager.is_objective_active("sellswords_debt", 1)):
		_spawn_rescue_npc("npc_partner", "Maren", PARTNER_SHEET, "deep")
	# What the Crows Saw: feathers lead from the start to the hidden graveyard.
	if kind == "" and quest_manager.is_objective_active("what_the_crows_saw", 0):
		for s in dungeon_manager.site_nodes:
			if s["id"] == "graveyard_0":
				dungeon_manager.place_feather_trail(s["grid_pos"])

## Olorin waits beside the Transport Portal the first time the player steps
## out of town, and reads them the screen (OlorinTutorial.show_field_tour).
## He stays for that visit so the tour can be heard again with Shift; once
## it has been heard, later trips find the portal empty.
func _place_field_olorin() -> void:
	_field_olorin = null
	if sandbox_mode or olorin == null or dungeon_manager == null:
		return
	if current_interior_id != "" or current_world_level != 1:
		return
	if olorin.has_seen(OlorinTutorial.FIELD_TOUR_ID):
		return
	var cell: Vector2i = dungeon_manager.pick_free_cell_near(dungeon_manager.player_start, 2)
	if cell.x < 0:
		return
	var npc := RescueNpc.new()
	npc.setup("npc_olorin", "Olorin", OLORIN_SHEET, "[Shift] Talk")
	add_child(npc)
	npc.place_at(_ground_pos(cell), cell)
	_rescue_npcs.append(npc)
	_field_olorin = npc
	# Let the HUD lay itself out before he points at it.
	get_tree().create_timer(0.8).timeout.connect(_start_field_tour)
	print("[MAIN] Olorin waits at the portal (%s)" % [cell])

func _start_field_tour() -> void:
	if olorin and _field_olorin and is_instance_valid(_field_olorin):
		olorin.show_field_tour()

func _spawn_rescue_npc(id: String, display_name: String, sheet: String, room_kind: String) -> RescueNpc:
	var cell: Vector2i = dungeon_manager.pick_room_cell(room_kind)
	if cell.x < 0:
		cell = dungeon_manager.pick_room_cell("clearing")
	if cell.x < 0:
		cell = dungeon_manager.pick_room_cell("chamber")
	if cell.x < 0:
		return null
	var npc := RescueNpc.new()
	npc.setup(id, display_name, sheet, "[Shift] Talk")
	add_child(npc)
	npc.place_at(_ground_pos(cell), cell)
	npc.visible = false  # until fog reveals the tile
	_rescue_npcs.append(npc)
	print("[MAIN] Placed rescue NPC %s at %s" % [id, cell])
	return npc

func _check_hidden_site_discovery(pg: Vector2i) -> void:
	## Walking up to a site that is on no map puts it on the map.
	if dungeon_manager == null:
		return
	var idx: int = dungeon_manager.get_hidden_site_near(pg, 2)
	if idx < 0:
		return
	var site: Dictionary = dungeon_manager.site_nodes[idx]
	dungeon_manager.discover_site(idx)
	add_battle_log("You found the %s. The crows scatter." % site["display_name"], Color(0.8, 0.85, 1.0))
	if quest_manager:
		quest_manager.on_event("reach", {"object": "site_" + str(site["id"]).get_slice("_", 0)})
	dungeon_manager.clear_feather_trail()
	if minimap_tab_ui:
		minimap_tab_ui._update_minimap()

func _update_rescue_npc_prompts(pg: Vector2i) -> void:
	for npc in _rescue_npcs:
		if not is_instance_valid(npc):
			continue
		npc.visible = npc.following or dungeon_manager.is_revealed(npc.grid_cell)
		var dist: int = absi(pg.x - npc.grid_cell.x) + absi(pg.y - npc.grid_cell.y)
		npc.set_prompt_visible(dist <= 2 and not npc.following)

func _nearby_rescue_npc(pg: Vector2i) -> RescueNpc:
	for npc in _rescue_npcs:
		if not is_instance_valid(npc):
			continue
		if absi(pg.x - npc.grid_cell.x) + absi(pg.y - npc.grid_cell.y) <= 1:
			return npc
	return null

func _try_interact_rescue_npc() -> bool:
	var npc := _nearby_rescue_npc(grid_manager.world_to_grid(player.position))
	if npc == null:
		return false
	if npc == _field_olorin:
		if olorin:
			olorin.show_field_tour(true)
		return true
	if npc.following:
		add_battle_log("%s: \"Right behind you.\"" % npc.display_name, Color(0.9, 0.85, 0.7))
		return true
	npc.following = true
	_prompts_dirty = true
	_follower = npc
	npc.set_prompt_visible(false)
	if quest_manager:
		quest_manager.on_event("reach", {"object": npc.npc_id})
	add_battle_log("%s: \"Thank the light! Stay close — I'll follow you out.\"" % npc.display_name, Color(0.9, 0.85, 0.7))
	return true

func _deliver_follower() -> void:
	## Leaving the interior with a rescued NPC in tow completes the escort.
	if _follower == null or not is_instance_valid(_follower):
		return
	if quest_manager:
		quest_manager.on_event("escort", {"npc": _follower.npc_id})
	add_battle_log("You lead %s out into the daylight." % _follower.display_name, Color(0.6, 1.0, 0.6))
	_follower = null

#endregion
#region QUEST WORLD OBJECTS: TRAP DISARM, DROWNED SHRINE, CHANNEL BREAKS
var _trap_prompt: Label3D = null

func _on_enemy_channel_broken(enemy: Enemy, action_name: String) -> void:
	add_battle_log("%s's %s collapses — channel broken!" % [enemy.enemy_name, action_name.replace("_", " ")], Color(1.0, 0.7, 0.3))
	if quest_manager:
		quest_manager.on_event("channel_break", {"enemy_name": enemy.enemy_name,
			"zone": dungeon_manager.interior_kind if dungeon_manager else ""})

func _update_trap_prompt(pg: Vector2i) -> void:
	## A floating "[Shift] Disarm" over an unsprung bear trap beside the player.
	var idx := dungeon_manager.get_nearby_trap(pg, "bear") if dungeon_manager else -1
	if idx < 0:
		if _trap_prompt and is_instance_valid(_trap_prompt):
			_trap_prompt.visible = false
		return
	var trap: Dictionary = dungeon_manager.trap_defs[idx]
	var node = trap.get("node")
	if node == null or not is_instance_valid(node):
		return
	if _trap_prompt == null or not is_instance_valid(_trap_prompt):
		_trap_prompt = Label3D.new()
		_trap_prompt.text = "[Shift] Disarm"
		_trap_prompt.font_size = 16
		_trap_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_trap_prompt.modulate = Color(1.0, 0.9, 0.4)
		WorldText.crisp(_trap_prompt)
		add_child(_trap_prompt)
	_trap_prompt.global_position = node.global_position + Vector3(0, 1.1, 0)
	_trap_prompt.visible = true

func _try_disarm_trap() -> bool:
	if not dungeon_manager:
		return false
	var pg := grid_manager.world_to_grid(player.position)
	var idx := dungeon_manager.get_nearby_trap(pg, "bear")
	if idx < 0:
		return false
	if dungeon_manager.disarm_trap(idx):
		add_battle_log("You wedge the jaws open and pull the pin. Trap disarmed.", Color(0.6, 0.9, 0.5))
		if quest_manager:
			quest_manager.on_event("interact", {"object": "bear_trap", "zone": dungeon_manager.interior_kind})
	return true

func _try_interact_shrine() -> bool:
	if not dungeon_manager or not dungeon_manager.is_near_shrine(grid_manager.world_to_grid(player.position)):
		return false
	if quest_manager and quest_manager.is_objective_active("the_faithless", 1):
		_show_shrine_choice()
	elif quest_manager and quest_manager.is_objective_active("the_faithless", 0):
		add_battle_log("The shrine's keepers still breathe. Deal with the Faithless first.", Color(0.85, 0.7, 1.0))
	elif quest_manager and quest_manager.get_quest("the_faithless") != null and quest_manager.get_quest("the_faithless").chosen != "":
		add_battle_log("Only ash and silence remain here." if quest_manager.get_quest("the_faithless").chosen == "burn" else "The shrine hums softly. Its bargain holds.", Color(0.7, 0.7, 0.8))
	else:
		add_battle_log("A drowned shrine. Olorin might know what it is for.", Color(0.7, 0.7, 0.8))
	return true

func _show_shrine_choice() -> void:
	var quest := quest_manager.get_quest("the_faithless")
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "ShrineChoice"
	overlay.color = Color(0.0, 0.0, 0.0, 0.6)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(overlay)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.07, 0.14, 0.97)
	style.border_color = Color(0.6, 0.4, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(18.0)
	panel.add_theme_stylebox_override("panel", style)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := Label.new()
	title.text = "The Drowned Shrine"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.85, 0.7, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var prompt := Label.new()
	prompt.text = quest.choice.get("prompt", "")
	prompt.add_theme_font_size_override("font_size", 14)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(prompt)
	for opt_id in quest.choice.get("options", {}):
		var btn := Button.new()
		btn.text = quest.choice["options"][opt_id]["label"]
		btn.custom_minimum_size = Vector2(360, 38)
		btn.pressed.connect(func():
			if quest_manager.choose("the_faithless", opt_id):
				add_battle_log("The choice is made. Return to Olorin." , Color(0.85, 0.7, 1.0))
			overlay.queue_free())
		box.add_child(btn)
	var leave := Button.new()
	leave.text = "Not yet"
	leave.custom_minimum_size = Vector2(360, 34)
	leave.pressed.connect(overlay.queue_free)
	box.add_child(leave)

#endregion
#region HEALING FOUNTAINS
# "Bathe in the light": +20% incoming XP for the next 20 kills (PlayerStats.FOUNTAIN_XP_BOOST_*), once per fountain
var _fountain_menu: Control = null

func _try_interact_fountain() -> bool:
	## Shift beside a Healing Fountain opens its menu (or closes an open one).
	if _fountain_menu and is_instance_valid(_fountain_menu):
		_close_fountain_menu()
		return true
	if not dungeon_manager:
		return false
	var idx := dungeon_manager.get_nearby_fountain(grid_manager.world_to_grid(player.position))
	if idx < 0:
		return false
	_show_fountain_menu(idx)
	return true

func _fountain_drink(idx: int) -> bool:
	## Restore the active character to full health. Spends the blessing.
	var f = dungeon_manager.fountain_nodes[idx]
	if not f["blessed"]:
		add_battle_log("The basin has run dry. Pour in Holy Water to bless it again.", Color(1.0, 0.6, 0.3))
		return false
	var stats := player.get_stats()
	if stats:
		var missing: int = stats.max_health - stats.current_health
		if missing > 0:
			stats.heal(missing)
	dungeon_manager.set_fountain_state(idx, false, f["xp_used"])
	add_battle_log("You drink from the fountain and feel whole again.", Color(0.5, 0.9, 1.0))
	return true

func _fountain_pour(idx: int) -> bool:
	## Pour one vial of Holy Water in to bless a dry fountain.
	var f = dungeon_manager.fountain_nodes[idx]
	if f["blessed"]:
		return false
	var stats := player.get_stats()
	if not stats or not stats.spend_holy_water(1):
		add_battle_log("You have no Holy Water to pour.", Color(1.0, 0.6, 0.3))
		return false
	dungeon_manager.set_fountain_state(idx, true, f["xp_used"])
	add_battle_log("The water glows again with holy light.", Color(0.5, 0.9, 1.0))
	return true

func _fountain_bathe(idx: int) -> bool:
	## Once per fountain: +20% of the XP needed for the next level.
	var f = dungeon_manager.fountain_nodes[idx]
	if f["xp_used"]:
		add_battle_log("This fountain's light has already touched you.", Color(1.0, 0.6, 0.3))
		return false
	var stats := player.get_stats()
	if not stats:
		return false
	stats.apply_xp_boost()
	dungeon_manager.set_fountain_state(idx, f["blessed"], true)
	add_battle_log("You bathe in the light: +%d%% XP for your next %d kills." % [stats.xp_boost_percent, stats.xp_boost_kills_remaining], Color(0.85, 0.8, 1.0))
	return true

func _show_fountain_menu(idx: int) -> void:
	_close_fountain_menu()
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "FountainMenu"
	overlay.color = Color(0.0, 0.0, 0.0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(overlay)
	_fountain_menu = overlay

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.97)
	style.border_color = Color(0.5, 0.75, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(18.0)
	panel.add_theme_stylebox_override("panel", style)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var f = dungeon_manager.fountain_nodes[idx]
	var stats := player.get_stats()

	var title := Label.new()
	title.text = "Healing Fountain"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.75, 0.92, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var status := Label.new()
	status.text = ("The water glows with holy light." if f["blessed"] else "The basin has run dry.") \
		+ "\nHoly Water in your pack: %d" % (stats.holy_water if stats else 0)
	if stats and stats.has_xp_boost():
		status.text += "\nBlessing active: +%d%% XP for %d more kills" % [stats.xp_boost_percent, stats.xp_boost_kills_remaining]
	status.add_theme_font_size_override("font_size", 14)
	status.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(status)

	var drink := Button.new()
	drink.text = "Drink — restore to full health"
	drink.disabled = not f["blessed"]
	drink.custom_minimum_size = Vector2(300, 38)
	drink.pressed.connect(func():
		_fountain_drink(idx)
		_show_fountain_menu(idx))
	box.add_child(drink)

	var pour := Button.new()
	pour.text = "Pour Holy Water — bless the fountain (1 vial)"
	pour.disabled = f["blessed"] or stats == null or stats.holy_water <= 0
	pour.custom_minimum_size = Vector2(300, 38)
	pour.pressed.connect(func():
		_fountain_pour(idx)
		_show_fountain_menu(idx))
	box.add_child(pour)

	var bathe := Button.new()
	bathe.text = ("Bathe in the light — +%d%% XP for your next %d kills (once)" % [PlayerStats.FOUNTAIN_XP_BOOST_PERCENT, PlayerStats.FOUNTAIN_XP_BOOST_KILLS]) if not f["xp_used"] else "Bathe in the light — already taken"
	bathe.disabled = f["xp_used"]
	bathe.custom_minimum_size = Vector2(300, 38)
	bathe.pressed.connect(func():
		_fountain_bathe(idx)
		_show_fountain_menu(idx))
	box.add_child(bathe)

	var close := Button.new()
	close.text = "Leave"
	close.custom_minimum_size = Vector2(300, 34)
	close.pressed.connect(_close_fountain_menu)
	box.add_child(close)

func _close_fountain_menu() -> void:
	if _fountain_menu and is_instance_valid(_fountain_menu):
		_fountain_menu.queue_free()
	_fountain_menu = null

#endregion
#region CO-OP: DOWNED & DEFEAT
func _setup_co_op_defeat() -> void:
	var s1 := _p1_player.get_stats()
	var s2 := _p2_player.get_stats()
	if s1:
		s1.died.connect(_on_co_op_player_died.bind(0))
		s1.health_changed.connect(func(c, _m): _on_co_op_health(0, c))
	if s2:
		s2.died.connect(_on_co_op_player_died.bind(1))
		s2.health_changed.connect(func(c, _m): _on_co_op_health(1, c))

func _on_co_op_player_died(idx: int) -> void:
	if idx == 0:
		_set_player_invisible(false)
	if not is_multiplayer or _downed.get(idx, false):
		return
	_downed[idx] = true
	var who := player2_character.character_name if idx == 1 else starting_character.character_name
	add_battle_log("%s has fallen! Heal them to revive." % who, Color(1.0, 0.3, 0.3))
	print("[MAIN] Co-op: player %d (%s) is DOWNED" % [idx + 1, who])
	_show_downed_marker(idx, true)

	# If the fallen character was the one being controlled, hand control to the
	# surviving partner automatically.
	if _active_index == idx and not _downed.get(1 - idx, false):
		_switch_active_player()

	if _downed.get(0, false) and _downed.get(1, false):
		_on_co_op_defeat()

func _on_co_op_health(idx: int, current: int) -> void:
	# Revive a downed partner the moment they're healed above 0.
	if not is_multiplayer or _co_op_defeated:
		return
	if current > 0 and _downed.get(idx, false):
		_downed[idx] = false
		var who := player2_character.character_name if idx == 1 else starting_character.character_name
		add_battle_log("%s is back on their feet!" % who, Color(0.5, 1.0, 0.6))
		print("[MAIN] Co-op: player %d (%s) REVIVED at %d HP" % [idx + 1, who, current])
		_show_downed_marker(idx, false)

func _show_downed_marker(idx: int, downed: bool) -> void:
	var p: Player = _p1_player if idx == 0 else _p2_player
	if not p or not is_instance_valid(p):
		return
	if not downed:
		if _downed_markers.has(idx):
			var old = _downed_markers[idx]
			if is_instance_valid(old):
				old.queue_free()
			_downed_markers.erase(idx)
		return
	var tag := Label3D.new()
	tag.text = "DOWNED"
	tag.font_size = 32
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color(1.0, 0.25, 0.25)
	tag.outline_size = 10
	tag.position = Vector3(0, 2.6, 0)
	WorldText.crisp(tag)
	p.add_child(tag)
	_downed_markers[idx] = tag

func _on_co_op_defeat() -> void:
	if _co_op_defeated:
		return
	_co_op_defeated = true
	add_battle_log("Both heroes have fallen. Defeat.", Color(1.0, 0.2, 0.2))
	print("[MAIN] CO-OP DEFEAT — both players down.")
	_show_defeat_overlay()

#endregion
#region OVERLAY PICKERS & DEFENSIVE SACRIFICE
## Release Tension: every enemy debuff it can drain — [name, field, flag].
## Stack debuffs lose one stack; timed ones ("" flag = no on/off switch) are
## a single stack, so draining one lifts it outright.
const RELEASE_TENSION_DEBUFFS := [
	["poison", "poison_stacks", ""], ["burn", "burn_stacks", ""],
	["shock", "shock_stacks", ""], ["cold", "cold_stacks", ""],
	["bleed", "bleed_stacks", ""], ["vulnerable", "vulnerable_stacks", ""],
	["weaken", "weaken_stacks", ""], ["slow", "slow_stacks", ""],
	["choke", "choke_dot_stacks", ""],
	["stun", "stun_tempo", "is_stunned"], ["silence", "silenced_tempo", "is_silenced"],
	["disarm", "disarmed_tempo", "is_disarmed"], ["mark", "marked_tempo", "is_marked"],
	["frozen", "frozen_tempo", "is_frozen"], ["root", "rooted_tempo", ""],
	["curse", "cursed_tempo", ""],
	# "any debuff": every kind Enemy.apply_debuff can put on, these two included.
	["polymorph", "polymorph_tempo", ""], ["narashimha", "narashimha_tempo", ""],
]
const RT_TIMED_FIELDS := ["stun_tempo", "silenced_tempo", "disarmed_tempo", "marked_tempo",
	"frozen_tempo", "rooted_tempo", "cursed_tempo",
	"polymorph_tempo", "narashimha_tempo"]

func _show_release_tension_picker(card: Card, enemy) -> void:
	## Let the player choose which debuff to drain from the enemy.
	## Auto-resolves when there are 0 or 1 choices.
	var present: Array = []
	for rt in RELEASE_TENSION_DEBUFFS:
		var v = enemy.get(rt[1])
		if v != null and int(v) > 0:
			present.append({"name": rt[0], "stacks": 1 if rt[1] in RT_TIMED_FIELDS else int(v)})

	if present.size() <= 1:
		card.rt_chosen_debuff = present[0]["name"] if present.size() == 1 else ""
		play_selected_card(enemy)
		return

	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "ReleaseTensionPicker"
	overlay.color = Color(0.0, 0.0, 0.0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(overlay)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.12, 0.13, 0.18, 1.0)
	pstyle.set_border_width_all(2)
	pstyle.border_color = Color(0.4, 0.6, 0.5)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", pstyle)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(280, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Release Tension — drain which debuff?"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 1.0, 0.8))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	for entry in present:
		var b := Button.new()
		b.text = "%s  (%d)" % [str(entry["name"]).capitalize(), entry["stacks"]]
		b.custom_minimum_size = Vector2(260, 36)
		b.pressed.connect(func():
			card.rt_chosen_debuff = entry["name"]
			overlay.queue_free()
			play_selected_card(enemy))
		vbox.add_child(b)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(260, 32)
	cancel.pressed.connect(func(): overlay.queue_free())
	vbox.add_child(cancel)

func show_hand_multi_picker(prompt: String, on_done: Callable) -> void:
	## Multi-select hand picker: toggle any number of cards, then press Done.
	## Calls on_done(Array[Card]) with the selection (possibly empty). Resolves
	## immediately with [] when the hand is empty.
	if deck_manager.hand.is_empty():
		on_done.call([])
		return
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "HandMultiPicker"
	overlay.color = Color(0.0, 0.0, 0.0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(overlay)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.12, 0.13, 0.18, 1.0)
	pstyle.set_border_width_all(2)
	pstyle.border_color = Color(0.6, 0.5, 0.3)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", pstyle)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.custom_minimum_size = Vector2(300, 0)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = prompt
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	vbox.add_child(title)
	var picked: Array = []
	var count_lbl := Label.new()
	count_lbl.text = "0 selected"
	count_lbl.add_theme_font_size_override("font_size", 13)
	vbox.add_child(count_lbl)
	var rows_scroll := ScrollContainer.new()
	rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows_scroll.custom_minimum_size = Vector2(300, minf(320.0, deck_manager.hand.size() * 40.0))
	vbox.add_child(rows_scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_scroll.add_child(rows)
	for c in deck_manager.hand:
		var b := Button.new()
		b.toggle_mode = true
		b.text = "%s  (%dm/%dt)" % [c.card_name, c.mana_cost, c.get_burden_tempo_cost()]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var cc := c
		b.toggled.connect(func(on: bool):
			if on:
				picked.append(cc)
			else:
				picked.erase(cc)
			count_lbl.text = "%d selected" % picked.size())
		rows.add_child(b)
	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(120, 34)
	done.pressed.connect(func():
		overlay.queue_free()
		on_done.call(picked))
	vbox.add_child(done)

func show_hand_card_picker(prompt: String, on_pick: Callable, exclude: Card = null, on_cancel: Callable = Callable()) -> void:
	## Reusable hand-card picker: presents the cards in hand (minus `exclude`) and
	## calls on_pick(chosen_card) with the selection. Auto-resolves when there are
	## 0 or 1 candidates, so callers don't have to special-case those. Pass
	## `on_cancel` when the flow must resume after a Cancel (Defensive Sacrifice
	## holds a paused tree — a silent Cancel would hard-lock it). The overlay
	## runs PROCESS_MODE_ALWAYS so it stays live under a paused tree.
	var candidates: Array = []
	for c in deck_manager.hand:
		if c != exclude:
			candidates.append(c)
	show_card_list_picker(prompt, candidates, on_pick, on_cancel)

func show_card_list_picker(prompt: String, candidates: Array, on_pick: Callable, on_cancel: Callable = Callable()) -> void:
	## The picker UI itself, over an arbitrary card list (hand, discard pile —
	## House Rule picks from the discard through this). Same auto-resolve rules.
	if candidates.is_empty():
		on_pick.call(null)
		return
	if candidates.size() == 1:
		on_pick.call(candidates[0])
		return

	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "HandCardPicker"
	overlay.color = Color(0.0, 0.0, 0.0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	ui.add_child(overlay)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.12, 0.13, 0.18, 1.0)
	pstyle.set_border_width_all(2)
	pstyle.border_color = Color(0.4, 0.6, 0.5)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", pstyle)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(280, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = prompt
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 1.0, 0.8))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	for c in candidates:
		var b := Button.new()
		b.text = c.card_name
		b.custom_minimum_size = Vector2(260, 36)
		b.pressed.connect(func():
			overlay.queue_free()
			on_pick.call(c))
		vbox.add_child(b)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(260, 32)
	cancel.pressed.connect(func():
		overlay.queue_free()
		if on_cancel.is_valid():
			on_cancel.call())
	vbox.add_child(cancel)

## Full-card picker: the candidates drawn as real card faces (not just their
## titles), the player toggles up to `pick_count` of them and confirms.
## on_done(chosen: Array) gets the picks. With no more candidates than picks
## there is nothing to choose, so it resolves at once with all of them.
func show_full_card_picker(prompt: String, candidates: Array, pick_count: int, on_done: Callable, on_cancel: Callable = Callable()) -> void:
	if candidates.size() <= pick_count:
		on_done.call(candidates.duplicate())
		return

	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "FullCardPicker"
	overlay.color = Color(0.0, 0.0, 0.0, 0.6)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	ui.add_child(overlay)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.12, 0.13, 0.18, 1.0)
	pstyle.set_border_width_all(2)
	pstyle.border_color = Color(0.4, 0.6, 0.5)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", pstyle)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = prompt
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 1.0, 0.8))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var scroll := ScrollContainer.new()
	var cols: int = mini(5, candidates.size())
	var rows: int = mini(2, int(ceil(candidates.size() / float(cols))))
	scroll.custom_minimum_size = Vector2(cols * (Card_UI_W + 12) + 16, rows * (Card_UI_H + 12))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = cols
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)

	var chosen: Array = []
	var badges := {}   # card -> its check badge
	var glows := {}    # card -> the glow behind it
	var confirm := Button.new()
	# A negative pick_count asks for ANY number, up to that many (Flames of
	# Alexandria): Confirm is always live.
	var any_number: bool = pick_count < 0
	if any_number:
		pick_count = -pick_count
	var refresh_confirm := func():
		confirm.text = "Confirm (%d/%d)" % [chosen.size(), pick_count]
		confirm.disabled = not any_number and chosen.size() != pick_count
	for c in candidates:
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(Card_UI_W, Card_UI_H)
		grid.add_child(holder)
		# The selected card's glow, drawn behind the face (a shadow drawn over
		# it would wash the card out).
		var glow := Panel.new()
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.set_anchors_preset(Control.PRESET_FULL_RECT)
		var glow_style := StyleBoxFlat.new()
		glow_style.bg_color = Color(1.0, 0.8, 0.2, 0.9)
		glow_style.set_corner_radius_all(8)
		glow_style.shadow_color = Color(1.0, 0.75, 0.15, 0.75)
		glow_style.shadow_size = 14
		glow_style.set_expand_margin_all(4)
		glow.add_theme_stylebox_override("panel", glow_style)
		glow.visible = false
		holder.add_child(glow)
		glows[c] = glow
		var face := CardUIScene.instantiate()
		holder.add_child(face)
		face.setup(c, -1)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# The pick button lies over the face. Not flat: a flat button draws no
		# box, so the selection never showed. Selected: a thick gold border
		# with a glow, a light gold wash and a numbered check in the corner;
		# hovered: a faint outline.
		var pick := Button.new()
		pick.toggle_mode = true
		pick.focus_mode = Control.FOCUS_NONE
		pick.set_anchors_preset(Control.PRESET_FULL_RECT)
		pick.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		pick.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		pick.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
		var hover_style := StyleBoxFlat.new()
		hover_style.bg_color = Color(1.0, 1.0, 1.0, 0.06)
		hover_style.set_border_width_all(2)
		hover_style.border_color = Color(1.0, 0.9, 0.55, 0.55)
		hover_style.set_corner_radius_all(6)
		pick.add_theme_stylebox_override("hover", hover_style)
		var sel_style := StyleBoxFlat.new()
		sel_style.bg_color = Color(1.0, 0.85, 0.3, 0.07)
		sel_style.set_border_width_all(5)
		sel_style.border_color = Color(1.0, 0.84, 0.2)
		sel_style.set_corner_radius_all(8)
		sel_style.set_expand_margin_all(4)
		pick.add_theme_stylebox_override("pressed", sel_style)
		pick.add_theme_stylebox_override("hover_pressed", sel_style)
		holder.add_child(pick)
		var badge := Label.new()
		badge.name = "PickBadge"
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.size = Vector2(30, 30)
		badge.position = Vector2(Card_UI_W - 24, Card_UI_H - 26)
		badge.add_theme_font_size_override("font_size", 16)
		badge.add_theme_color_override("font_color", Color(0.12, 0.08, 0.02))
		var badge_bg := StyleBoxFlat.new()
		badge_bg.bg_color = Color(1.0, 0.84, 0.2)
		badge_bg.set_corner_radius_all(15)
		badge_bg.set_border_width_all(2)
		badge_bg.border_color = Color(0.35, 0.22, 0.02)
		badge.add_theme_stylebox_override("normal", badge_bg)
		badge.visible = false
		holder.add_child(badge)
		badges[c] = badge
		pick.toggled.connect(func(on: bool):
			if on:
				if chosen.size() >= pick_count:
					pick.set_pressed_no_signal(false)
					return
				chosen.append(c)
			else:
				chosen.erase(c)
			# Each pick shows its order (1, 2...) on its check.
			for bc in badges:
				var bl: Label = badges[bc]
				var at: int = chosen.find(bc)
				bl.visible = at >= 0
				glows[bc].visible = at >= 0
				bl.text = "✓" if pick_count == 1 else str(at + 1)
			refresh_confirm.call())

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 12)
	vbox.add_child(btns)
	confirm.custom_minimum_size = Vector2(180, 34)
	confirm.pressed.connect(func():
		overlay.queue_free()
		on_done.call(chosen.duplicate()))
	btns.add_child(confirm)
	refresh_confirm.call()
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(140, 34)
	cancel.pressed.connect(func():
		overlay.queue_free()
		if on_cancel.is_valid():
			on_cancel.call())
	btns.add_child(cancel)

const Card_UI_W := CardUI.CARD_W  # the picker lays faces out at full size
const Card_UI_H := 210.0  # CardUI.CARD_H

var _ds_prompt_active: bool = false  # Defensive Sacrifice: one prompt at a time

func offer_defensive_sacrifice(attacker, player_node, dmg: int, dmgr, bmgr, dmg_type: int) -> bool:
	## Abjurers Cane: an enemy attack is about to land. If a Defensive
	## Sacrifice sits in hand (with something else to give up), pause the
	## battle and offer the choice. Returns true when main takes ownership of
	## the hit; false lets the enemy apply it normally. A second attack in the
	## same tick lands normally while a prompt is open.
	if _ds_prompt_active or dmg <= 0 or not deck_manager or player_node != player:
		return false
	var ds: Card = null
	for ds_c in deck_manager.hand:
		if ds_c and ds_c.card_id == "defensive_sacrifice":
			ds = ds_c
			break
	if ds == null or deck_manager.hand.size() < 2:
		return false
	_ds_prompt_active = true
	get_tree().paused = true
	_show_defensive_sacrifice_prompt(dmg,
		func():  # YES — pick the card to give up.
			show_hand_card_picker("Defensive Sacrifice — discard which card?",
				func(chosen):
					if chosen == null or not deck_manager.discard_card_from_hand(chosen):
						_ds_resume(attacker, player_node, dmg, dmgr, bmgr, dmg_type)
						return
					deck_manager.spend_reaction_from_hand(ds)
					var ds_stats := player.get_stats()
					if ds_stats:
						ds_stats.gain_mana(10)
					var ds_half: int = floori(dmg / 2.0)
					add_battle_log("Defensive Sacrifice! The blow is halved to %d — +10 mana." % ds_half, Color(0.6, 0.75, 0.95))
					_ds_resume(attacker, player_node, ds_half, dmgr, bmgr, dmg_type),
				ds,
				func():  # picker cancelled — that's declining: full hit, card kept.
					_ds_resume(attacker, player_node, dmg, dmgr, bmgr, dmg_type)),
		func():  # NO — the card stays in hand, the blow lands whole.
			_ds_resume(attacker, player_node, dmg, dmgr, bmgr, dmg_type))
	return true

func _ds_resume(attacker, player_node, dmg: int, dmgr, bmgr, dmg_type: int) -> void:
	## Unpause and land the (possibly halved) deferred hit, then run the
	## enemy's post-hit riders exactly as the direct path would have.
	get_tree().paused = false
	_ds_prompt_active = false
	if is_instance_valid(player_node) and player_node.has_method("get_stats") and player_node.get_stats():
		player_node.get_stats().take_damage(dmg, dmgr, bmgr, dmg_type)
	if is_instance_valid(attacker) and attacker.has_method("_finish_player_hit") \
			and is_instance_valid(player_node):
		attacker._finish_player_hit(player_node)

func _show_defensive_sacrifice_prompt(dmg: int, on_yes: Callable, on_no: Callable) -> void:
	## A yes/no overlay that stays live while the tree is paused.
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "DefensiveSacrificePrompt"
	overlay.color = Color(0.0, 0.0, 0.0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	ui.add_child(overlay)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.12, 0.13, 0.18, 1.0)
	pstyle.set_border_width_all(2)
	pstyle.border_color = Color(0.5, 0.6, 0.8)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", pstyle)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(320, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Defensive Sacrifice: discard a card to halve %d incoming damage and gain 10 mana?" % dmg
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(320, 0)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var yes := Button.new()
	yes.text = "Sacrifice"
	yes.custom_minimum_size = Vector2(150, 36)
	yes.pressed.connect(func():
		overlay.queue_free()
		on_yes.call())
	row.add_child(yes)
	var no := Button.new()
	no.text = "Take the hit"
	no.custom_minimum_size = Vector2(150, 36)
	no.pressed.connect(func():
		overlay.queue_free()
		on_no.call())
	row.add_child(no)
	vbox.add_child(row)

func _show_defeat_overlay() -> void:
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "DefeatOverlay"
	overlay.color = Color(0.0, 0.0, 0.0, 0.8)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(overlay)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 18)
	overlay.add_child(box)

	var title := Label.new()
	title.text = "DEFEAT"
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var sub := Label.new()
	sub.text = "Both heroes have fallen."
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var town_btn := Button.new()
	town_btn.text = "Return to Town"
	town_btn.custom_minimum_size = Vector2(220, 44)
	town_btn.pressed.connect(_travel_to_town)
	box.add_child(town_btn)

func _show_locked_marker(idx: int, world_pos: Vector3) -> void:
	## A translucent ghost at the locked destination so the queued move is visible.
	_remove_locked_marker(idx)
	var marker := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.35
	mesh.bottom_radius = 0.35
	mesh.height = 0.08
	marker.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.9, 0.4, 0.45) if idx == 0 else Color(1.0, 0.6, 0.3, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker.material_override = mat
	marker.position = Vector3(world_pos.x, 0.1, world_pos.z)
	add_child(marker)
	_locked_move_markers[idx] = marker

func _remove_locked_marker(idx: int) -> void:
	if _locked_move_markers.has(idx):
		var m = _locked_move_markers[idx]
		if is_instance_valid(m):
			m.queue_free()
		_locked_move_markers.erase(idx)

func _clear_locked_markers() -> void:
	for idx in _locked_move_markers.keys():
		var m = _locked_move_markers[idx]
		if is_instance_valid(m):
			m.queue_free()
	_locked_move_markers.clear()

## Fires on every global tempo addition - routes to per-system handlers.
#endregion
#region TEMPO TICK DISPATCHER
func _on_tempo_advanced(global_total: int, amount: int) -> void:
	_process_glut_countdown(amount)
	if deck_manager:
		_check_volatile_mixture_in_hand()
	# Brad's War Rack: its cooldown and the drawn weapon's return clock.
	if player and player.get_inventory() and player.get_inventory().has_back_rack:
		player.get_inventory().advance_rack_tempo(amount)
	# Stephen's build-switch window (his weapon portion's rising price).
	if player and player.get_inventory():
		player.get_inventory().advance_build_swap_tempo(amount)
	# Timed statuses (stun, frozen, blind...) tick on RAW tempo so durations
	# like "3 tempo" work; per-cycle effects still run on the 5-tempo turn.
	# Skill-tree cooldowns and intervals with exact tempo values tick here too.
	if progression_triggers:
		progression_triggers._trigger_skill_tree_on_tempo(amount)
	_update_passive_display_ui()
	NewCardsA.tempo(self, amount)  # Ember Heart: its 2-tempo transfer, before the heroes' own Burn ticks
	for tick_p in _all_players():
		if not is_instance_valid(tick_p):
			continue
		var tick_dm = tick_p.get_debuff_manager()
		if tick_dm:
			tick_dm.advance_time(amount)
		var tick_bm = tick_p.get_buff_manager()
		if tick_bm:
			tick_bm.advance_time(amount)
		var tick_stats = tick_p.get_stats()
		if tick_stats:
			tick_stats.advance_status_tempo(amount)
	# Summons' debuff timers (stun, root, the stack clocks) run on raw tempo too.
	for tick_s in _all_summon_nodes().duplicate():
		if is_instance_valid(tick_s) and tick_s.get("debuff_manager") != null:
			# Burn and Poison tick in here (every 2 tempo); a summon has no
			# stats behind its manager, so the damage comes back to land.
			var tick_dot: int = tick_s.debuff_manager.advance_time(amount)
			if tick_dot > 0 and tick_s.get("is_dead") != true:
				tick_s.take_damage(tick_dot, true)
				add_battle_log("%s suffers %d from its afflictions." % [tick_s.display_name, tick_dot], Color(0.85, 0.55, 0.45))
	# Gauntlet skill circles and passive boxes show tempo-granular recharge
	# progress, so they refresh on every tempo step, not just at cycle
	# boundaries. The auto attack's damage readout rides along so stat
	# swings (Determination, spent points, gear) show up immediately.
	_update_gauntlet_skills_ui()
	_update_passive_display_ui()
	_update_attack_button_text()

	# Sync enemy positions so they don't stack on each other
	_sync_occupied_tiles()
	# Summons are ordinary units to enemy target selection
	enemy_spawner.summons = _frankensteins + _summoned_worms + _wolves + _specters \
		+ _skeletons + _spirit_bows + _clones \
		+ ([_penguin] if (_penguin != null and is_instance_valid(_penguin)) else [])
	# Each enemy manages its own action counter independently
	enemy_spawner.on_tempo_advanced(amount)

	# Mirror each enemy's action progress onto its tracker-side yellow bar.
	if unit_tracker:
		unit_tracker.update_tempo_bars()

	# Summoned Bull Worms move/attack after the enemies act: one step (or
	# bite) per tempo, so a multi-tempo advance (Basic Block's 4) runs them
	# that many times.
	for _wt in range(maxi(1, amount)):
		_update_summoned_worms()
	# Frankensteins Monsters act on their own tempo cadence.
	_update_frankensteins(amount)
	# Elemental Trail Blazers: fire spots burn enemies then fade.
	_update_fire_spots(amount)
	# Tempo-fused fire walls (Ifrit breath, Minotaur wake) burn down by the clock.
	_tick_fire_walls(amount)
	# The Labyrinth: every 25 tempo the maze takes hold; a lapsed hold frees the hand.
	_tick_labyrinth(amount)
	_sync_labyrinth_lost()
	# Chewbaccas Bandolier: casings explode on contact or when their timer runs out.
	_update_bullet_casings(amount)
	# Sanguine the penguin waddles after the wielder and pecks on his own clock.
	_update_penguin(amount)
	# Wolves hunt on their own cadence; smoke clouds shelter then disperse.
	_update_wolves(amount)
	_update_specters(amount)
	_update_vitality_window(amount)
	_update_bastion_return(amount)
	for w in _wolves:
		if is_instance_valid(w) and w.has_method("tick_shepherd_mark"):
			w.tick_shepherd_mark(amount)
	# Timed in-hand card tweaks (Keep Them Guessing, Clean Exchange, Ancestral
	# Aid) run on exact tempo.
	for tp in _all_players():
		var tdm := _deck_for_player(tp)
		if tdm:
			tdm.tick_temp_mods(amount)
	_refresh_erase_countdowns()
	_update_smoke_zones(amount)
	NewCardsE.on_tempo(self, amount)  # batch E clocks: the Ward, fog, crates, lions
	NewCardsF.on_tempo(self, amount)  # Shock Absorber's balls of lightning
	NewCardsG.on_tempo(self, amount)  # Rolling Flame's 25 tempo
	NewCardsH.on_tempo(self, amount)  # Frostbitten's clock, the ice sculptures' snowballs
	# Bone-arrow skeletons sprint at whatever their quiver's kill left behind.
	_update_skeletons(amount)
	# Spirit bows stalk and shoot; budded turrets just shoot.
	_update_spirit_bows(amount)
	# Elemental Weaver: refresh the pollination flag enemies read while ticking.
	_update_element_pollination()
	NewCardsA.tick(self)  # The Wolf's Howl / Lodestone Field follow where everyone stands
	# Reaction Rod: keep Grounding's Shock discount current on the card face.
	_update_grounding_discount()
	# Crops: catch an ally who ended up standing on a bushel (P2 movement
	# routes through the shared tile handler reading the active player only).
	_check_berry_bushels()
	# Territorial Mark: refresh which enemies stand in the blue smoke.
	_update_mark_zones(amount)
	# Magma Spider: Fire Webs slow and burn whoever stands in them.
	_update_fire_webs(amount)
	# (Close is Favored springs from _update_enemy_melee_state when an enemy
	# ENTERS the next tile — never on one already standing there.)
	# Draupnir duplicates fight on their own cadence.
	_update_clones(amount)

	# Fire any scheduled delayed card effects whose timer has elapsed.
	_process_delayed_effects(amount)
	# Sky Fall arrows in flight count down on raw tempo too.
	_process_pending_sky_falls(amount)
	# Absorb Essence's "Delay: 10 tempo" runs on exact tempo, like every other
	# Delay (it used to count down in whole 5-tempo cycles, so the Energy
	# Ball could arrive as early as 6 tempo after the cast).
	_process_pending_absorb_essences(amount)

	# Mana regen on each character's own tempo interval — and with it the
	# raw-tempo stat timers (shadow form, invulnerability, temp mana, temp
	# Determination). A partner off the controls keeps their own clock: the
	# active player first, as always, then each other partner once. Raw-tempo
	# clocks run for a downed partner too, like their buff/debuff timers above.
	for regen_p in _cycle_status_players(true):
		var regen_stats = regen_p.get_stats()
		if regen_stats:
			regen_stats.process_tempo(amount)

	# Card draw is tracked by draw_timer against its own tempo interval
	draw_timer.process_tempo(amount)
	_refresh_live_count_faces()
	# The draw pile's green countdown (and its card count) follow every tempo
	# step, not only the card events that refresh the deck info.
	_update_draw_label()

	# Process pillar durations
	_process_pillars(amount)

	# Check if invisibility expired and restore player opacity
	_restore_player_visibility_if_seen()

	# Always update the 20-tick global counter (fills on ALL tempo sources)
	_refresh_tick_bar()
	_pile_popup.on_tempo()  # the discard menu's Recently Erased ages

	_refresh_unit_tracker()

#endregion
#region ENEMY ACTION LOG
## The battle log tells what the enemies do, not only what the player does
## (designer, 2026-10-30): one line per enemy action, gathered while it runs
## — "Goblin used Bite on you: 8 damage (3 blocked by armor), applied 2
## Bleed." — and written at the end of the frame. Hits come from the enemy's
## hit_landed; effects are the debuffs that land on a player while the
## action runs. Plain movement with nothing to report stays out of the log.
const ELOG_MOVES := ["move", "scurry", "scurry_away", "get_into_range", "seek_nest", "dig_walk",
	"wander", "flee", "retreat", "approach", "reposition", "follow", "chase", "hop", "fly", "creep", "burrow"]
const ELOG_COLOR := Color(1.0, 0.62, 0.45)
var _elog_entries: Array = []
var _elog_current = null          # the entry the running action fills
var _elog_flush_queued := false

func _elog_entry(enemy: Enemy, key: String, label: String) -> Dictionary:
	var e := {"id": enemy.get_instance_id(), "enemy": enemy.enemy_name, "key": key, "label": label, "hits": [], "effects": []}
	_elog_entries.append(e)
	if not _elog_flush_queued:
		_elog_flush_queued = true
		_elog_flush.call_deferred()
	return e

func _elog_watch_players() -> void:
	for p in _all_players():
		if is_instance_valid(p) and p.has_method("get_debuff_manager") and p.get_debuff_manager():
			var dm = p.get_debuff_manager()
			if not dm.debuff_applied.is_connected(_elog_on_player_debuff):
				dm.debuff_applied.connect(_elog_on_player_debuff.bind(p))

func _elog_on_action_fired(enemy: Enemy, action_name: String) -> void:
	_elog_watch_players()
	_elog_current = _elog_entry(enemy, action_name, enemy.last_action_label)

func _elog_on_action_finished(_enemy: Enemy) -> void:
	_elog_current = null

func _elog_on_hit(enemy: Enemy, victim: Node, attack_name: String, damage: int, health_lost: int) -> void:
	if _elog_current == null or _elog_current["id"] != enemy.get_instance_id():
		# A blow outside an action (a projectile landing, a boss's own clock).
		_elog_watch_players()
		_elog_current = _elog_entry(enemy, attack_name.to_lower(), attack_name.capitalize())
		(func(): _elog_current = null).call_deferred()
	_elog_current["hits"].append({"victim": _elog_victim_name(victim), "damage": damage, "lost": health_lost})

func _elog_on_player_debuff(debuff: Debuff, who: Node) -> void:
	if _elog_current == null or debuff == null:
		return
	var txt := debuff.debuff_name
	if debuff.value > 0:
		txt = "%d %s" % [debuff.value, debuff.debuff_name]
	elif debuff.duration > 0:
		txt = "%s (%d tempo)" % [debuff.debuff_name, debuff.duration]
	if who != player:
		txt += " to " + _elog_victim_name(who)
	_elog_current["effects"].append(txt)

func _elog_victim_name(victim: Node) -> String:
	if victim == player:
		return "you"
	if victim is Player:
		return "your ally"
	for key in ["display_name", "enemy_name"]:
		var v = victim.get(key) if is_instance_valid(victim) else null
		if v is String and v != "":
			return "your " + v
	return "your ally"

func _elog_flush() -> void:
	_elog_flush_queued = false
	for e in _elog_entries:
		var line := _elog_line(e)
		if line != "":
			add_battle_log(line, ELOG_COLOR)
	_elog_entries.clear()

## The one-line telling of an enemy action ("" when there is nothing to tell).
static func _elog_line(e: Dictionary) -> String:
	var hits: Array = e["hits"]
	var effects: Array = e["effects"]
	if hits.is_empty() and effects.is_empty() and str(e["key"]) in ELOG_MOVES:
		return ""
	var line := "%s used %s" % [e["enemy"], e["label"]]
	var parts: Array = []
	var by_victim := {}
	for h in hits:
		var v: String = h["victim"]
		if not by_victim.has(v):
			by_victim[v] = {"damage": 0, "lost": 0}
		by_victim[v]["damage"] += int(h["damage"])
		by_victim[v]["lost"] += int(h["lost"])
	for v in by_victim:
		var d: int = by_victim[v]["damage"]
		var blocked: int = d - int(by_victim[v]["lost"])
		var t := "hit %s for %d damage" % [v, d]
		if blocked > 0:
			t += " (%d blocked)" % blocked
		parts.append(t)
	if not effects.is_empty():
		parts.append("applied " + ", ".join(effects))
	if parts.is_empty():
		return line + "."
	return line + ": " + "; ".join(parts) + "."

#endregion
#region ENEMY SIGNAL HANDLERS
func _on_enemy_spawned_connect_debuffs(enemy: Enemy) -> void:
	## Connect debuff signals for skill tree passives (Pop Rocks, etc.).
	enemy.debuff_applied.connect(_on_enemy_debuff_applied)
	enemy.exposed.connect(_on_enemy_exposed)
	enemy.attacked_player.connect(_on_enemy_attacked_player)
	enemy.attacking_player.connect(_on_enemy_attacking_player)
	enemy.action_fired.connect(_elog_on_action_fired)
	enemy.action_fired.connect(NewCardsH.on_enemy_action.bind(self))  # the ice sculpture's chill
	enemy.action_finished.connect(_elog_on_action_finished)
	enemy.swing_started.connect(_on_enemy_swing_started)
	enemy.hit_landed.connect(_elog_on_hit)
	enemy.damaged.connect(_on_enemy_damaged.bind(enemy))
	enemy.movement_completed.connect(_on_enemy_movement_completed)
	enemy.barricade_attacked.connect(_on_enemy_barricade_attacked)
	enemy.channel_broken.connect(_on_enemy_channel_broken)
	# Skill-tree % modifiers on the player's direct hits (Eat, Solemn Independence).
	enemy.player_hit_modifier = Callable(progression_triggers, "modify_player_hit")
	# Give enemy a reference to dungeon_manager for elevation lookups
	if dungeon_manager:
		enemy.dungeon_manager = dungeon_manager
	# Walls/pits/barricades/trees this enemy must not walk through. Without this
	# a freshly-spawned enemy has an empty list and clips through structures.
	if grid_manager:
		var et := _enemy_blocked_tiles()
		enemy.blocked_tiles = _blocked_tiles_for_enemy(enemy, et, _climber_blocked_tiles(et))
	# Smooth terrain-following Y (elevation, pillars)
	enemy.ground_y_provider = Callable(self, "_desired_ground_y")
	# Live player/summon tiles: a route that would end on one is cut short.
	enemy.unit_cells_provider = Callable(self, "_ally_unit_cells")
	# Snap initial Y position to terrain elevation
	if dungeon_manager and grid_manager:
		var enemy_cell := grid_manager.world_to_grid(enemy.position)
		var elev_y := dungeon_manager.get_elevation_world_y(enemy_cell)
		enemy.position.y = elev_y
		enemy.target_position.y = elev_y

	# Olorin offers a one-time word of counsel on the player's first story battle.
	if olorin:
		olorin.show_combat_intro()

var _wither_applying: bool = false  # Guard against recursive wither
var _elemental_conclusion_applying: bool = false  # Guard against recursive Elemental Conclusion
var _polymorph_firing: bool = false  # Guard: Polymorph's own debuff must not re-trigger it
var _reapers_taking_firing: bool = false  # Guard: Reaper's Taking's damage must not re-trigger it
var _enemy_melee_state: Dictionary = {}  # Territorial Death: tracks enemy melee range state

## Wither skips these without spending its cooldown: a "+1 charge" means
## nothing on them (Exposed lasts until the enemy gains armor again).
const WITHER_NOTHING_TO_ADD := ["exposed"]

func _on_enemy_debuff_applied(enemy: Enemy, debuff_name: String, value: int) -> void:
	# Capture "was this a NEW debuff type on the enemy" before the riders below
	# (Harnessed Sun / Elemental Conclusion / Wither) re-apply and overwrite the flag.
	var debuff_was_new: bool = enemy.last_debuff_was_new
	progression_triggers._trigger_skill_tree_on_debuff_applied(enemy, debuff_name, value)
	# Ring pass: feed the poison/burn accumulators and the Circlet checklist,
	# then the Harnessed Sun amplifies burns (+2) — guarded so the bonus
	# never amplifies itself (it still counts toward the 25-burn total).
	if player and player.get_inventory():
		player.get_inventory().on_player_debuff_applied(debuff_name, value)
		if debuff_name == "burn" and not _harnessed_reentry:
			for hs_r in player.get_inventory().equipped_rings:
				if hs_r != null and hs_r.item_name == "Harnessed Sun":
					_harnessed_reentry = true
					enemy.apply_debuff("burn", 2)
					_harnessed_reentry = false
					break
	# Stephen: Elemental Conclusion — when applying burn, cold, or shock, a rank-scaled
	# chance (50%..100%) to apply +1 additional charge (guarded against recursion)
	if not _elemental_conclusion_applying and debuff_name in ["burn", "cold", "shock"]:
		var stats = player.get_stats()
		if stats and stats.has_skill_tree_passive("elemental_conclusion"):
			var la_chance: int = PassiveScaling.value("elemental_conclusion", "chance", stats.get_passive_level("elemental_conclusion"))
			if randi() % 100 < la_chance:
				_elemental_conclusion_applying = true
				if enemy.has_method("apply_debuff"):
					enemy.apply_debuff(debuff_name, 1)
					add_battle_log("Elemental Conclusion: +1 %s" % debuff_name, Color(0.4, 0.9, 0.4))
				_elemental_conclusion_applying = false
	# Cory: Wither — +1 charge to the applied debuff, on a rank-scaled tempo
	# cooldown (15..1; guarded against recursion)
	if not _wither_applying and debuff_name not in WITHER_NOTHING_TO_ADD:
		var stats = player.get_stats()
		if stats and stats.has_skill_tree_passive("wither"):
			var wither_cd: int = PassiveScaling.value("wither", "cooldown", stats.get_passive_level("wither"))
			if tempo_manager.get_global_tempo() - stats.st_wither_last_tempo >= wither_cd:
				stats.st_wither_last_tempo = tempo_manager.get_global_tempo()
				_wither_applying = true
				if enemy.has_method("apply_debuff"):
					enemy.apply_debuff(debuff_name, 1)
				_wither_applying = false
	# Cory: Prey on the Weak — bonus damage on debuff to low HP enemy
	progression_triggers._trigger_skill_tree_cory_on_debuff_applied(enemy, debuff_name, value, debuff_was_new)
	# Spell weapons pass: weapon passives that watch every debuff you land.
	var sw_inv := player.get_inventory() if player else null
	if sw_inv and "equipped_weapons" in sw_inv:
		for sw_w in sw_inv.equipped_weapons:
			if sw_w == null:
				continue
			# Elemental Weaver: applying Burn, Shock or Cold stings the target
			# for +X per charge applied.
			if sw_w.elemental_charge_damage > 0 and debuff_name in ["burn", "shock", "cold"] \
					and is_instance_valid(enemy) and not enemy.is_dead:
				var ew_dmg: int = sw_w.elemental_charge_damage * maxi(value, 1)
				enemy.take_damage(ew_dmg, true)
				add_battle_log("Elemental Weaver: +%d damage (%d charge(s) woven)" % [ew_dmg, maxi(value, 1)], Color(0.7, 0.5, 1.0))
			# Wand of the Phoenix Feather: each Burn occasion singes the wielder
			# for 1 — riders like Elemental Conclusion / Wither / Harnessed Sun amplify
			# the SAME occasion, so their guarded re-entries don't singe again.
			if sw_w.burn_backlash_self > 0 and debuff_name == "burn" \
					and not _harnessed_reentry and not _elemental_conclusion_applying and not _wither_applying \
					and not _phoenix_singed_this_play:
				_phoenix_singed_this_play = true
				var pb_dm := player.get_debuff_manager()
				if pb_dm:
					var pb_burn := Debuff.create(Debuff.DebuffType.BURN, sw_w.burn_backlash_self, 15)
					pb_burn.source_name = sw_w.item_name
					pb_dm.apply_debuff(pb_burn)
					add_battle_log("The phoenix feather singes you: %d Burn" % sw_w.burn_backlash_self, Color(1.0, 0.5, 0.2))
	# Circe's Wand: landing a 5th distinct debuff springs Polymorph from hand.
	if not _polymorph_firing and deck_manager and is_instance_valid(enemy) and not enemy.is_dead \
			and enemy.polymorph_tempo <= 0 and Card.count_debuff_kinds(enemy) >= 5:
		var pm_card := deck_manager.trigger_one_reaction_jailed("on_enemy_fifth_debuff", 25)
		if pm_card:
			_polymorph_firing = true
			pm_card.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
			_fire_instant_site_effect(pm_card, {"target": enemy})
			_polymorph_firing = false

func _on_enemy_exposed(enemy: Enemy) -> void:
	progression_triggers._trigger_skill_tree_stephen_on_expose(enemy)

func _on_enemy_movement_completed(enemy: Enemy) -> void:
	# Enemy Y follows terrain smoothly via ground_y_provider (see enemy.gd)

	# Forest hazards: an enemy can blunder into a bear trap or tripwire too.
	if dungeon_manager and is_instance_valid(enemy) and not enemy.is_dead:
		_trigger_terrain_traps_for(grid_manager.world_to_grid(enemy.position), enemy, false)
		NewCardsE.on_enemy_move_end(self, enemy)  # Thickened Nature's fog roots

	_update_enemy_melee_state(enemy, true)
	progression_triggers.refresh_solemn()

## Melee-range edge detection for the passives that watch it. Territorial
## Death fires whether the enemy or Cory did the moving; In the Trenches'
## free attack only when the ENEMY steps in (`enemy_moved`).
func _update_enemy_melee_state(enemy: Enemy, enemy_moved: bool) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead:
		return
	var dist := player.position.distance_to(enemy.position)
	var in_melee := dist <= 1.8  # Slightly larger than 1.5 to catch edge cases
	var enemy_id := enemy.get_instance_id()
	var was_in_melee = _enemy_melee_state.get(enemy_id, false)
	_enemy_melee_state[enemy_id] = in_melee
	if in_melee and not was_in_melee:
		progression_triggers._trigger_skill_tree_cory_on_enemy_enter_melee(enemy)
		if enemy_moved:
			progression_triggers._trigger_skill_tree_brad_itt_on_enter(enemy)
			_fire_melee_range_reactions(enemy)
	elif was_in_melee and not in_melee:
		progression_triggers._trigger_skill_tree_cory_on_enemy_leave_melee(enemy)

func _on_enemy_damaged(damage: int, enemy: Enemy) -> void:
	_lemon_drop_on_hit(damage, enemy)
	if Card.play_scope_open and enemy != null and is_instance_valid(enemy):
		Card.play_damage_dealt += enemy.last_hit_total
	progression_triggers._trigger_skill_tree_cory_on_enemy_damaged(enemy, damage)
	# Reaper's Taking (Reaper Scythe): an enemy dropping below a quarter within
	# 5 squares pulls the reaper to them — edge-detected on the crossing hit.
	if _reapers_taking_firing or enemy == null or not is_instance_valid(enemy) \
			or enemy.is_dead or enemy.max_health <= 0 or not deck_manager or not grid_manager:
		return
	var rt_after: int = enemy.current_health
	var rt_before: int = rt_after + damage
	var rt_quarter: float = enemy.max_health * 0.25
	if rt_after <= 0 or float(rt_after) >= rt_quarter or float(rt_before) < rt_quarter:
		return
	if grid_manager.get_distance_in_cells(player.position, enemy.position) > 5:
		return
	var rt_cards := deck_manager.trigger_reactions("on_enemy_low_health_nearby")
	for rt_card in rt_cards:
		_reapers_taking_firing = true
		rt_card.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
		_fire_instant_site_effect(rt_card, {"target": enemy})
		_reapers_taking_firing = false

## Magic Barrier (designer, 2026-11-16): spending 30 or more mana at once
## fires every Magic Barrier in the hand, each for its armor. Fired
## after the spend's own call returns, so a card play that pays mana is not
## interrupted mid-play.
const MAGIC_BARRIER_SPEND := 30

var _magic_barrier_due := false

func _on_player_mana_spent(amount: int) -> void:
	if amount >= MAGIC_BARRIER_SPEND:
		_magic_barrier_due = true
		_fire_magic_barriers.call_deferred()

func _fire_magic_barriers() -> void:
	if not _magic_barrier_due or deck_manager == null or player == null:
		return
	_magic_barrier_due = false
	var fired := deck_manager.trigger_reactions("on_spend_30_mana")
	for rc in fired:
		rc.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
		add_battle_log("%s! +%d armor (instant)" % [rc.card_name, rc.block], Color(0.6, 0.8, 1.0))
		if rc.erase_on_play:
			deck_manager.discard_pile.erase(rc)
			deck_manager.note_erased(rc)
	if not fired.is_empty():
		_on_hand_updated()

## An enemy is about to land a hit: instants that shield against it
## fire now so their armor is up before the damage math.
func _on_enemy_attacking_player(_enemy: Enemy, victim = null) -> void:
	if deck_manager == null or (victim != null and victim != player):
		return  # a partner or a dojo ally being hit is not "you"
	for rc in deck_manager.trigger_reactions("on_incoming_attack"):
		rc.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
		add_battle_log("%s! (instant)" % rc.card_name, Color(0.6, 0.8, 1.0))
		if rc.erase_on_play:
			# Consumed, not discarded — trigger_reactions parked it in the discard pile.
			deck_manager.discard_pile.erase(rc)
			deck_manager.note_erased(rc)
	_on_hand_updated()

func _on_enemy_attacked_player(enemy: Enemy, victim = null) -> void:
	if victim != null and victim != player:
		return  # "when an enemy attacks you": not the partner, not a dojo ally
	NewCardsB.on_enemy_attacked_player(self, enemy)  # Spiteful Sting
	_note_axe_hit_streak()
	progression_triggers._trigger_skill_tree_brad_on_attacked(enemy)
	progression_triggers._trigger_skill_tree_stephen_on_attacked(enemy)
	progression_triggers._trigger_skill_tree_jeremy_on_enemy_attacked(enemy)

## Axe's Axe: "after you are hit 5 times" — an enemy's blow landing on you
## (attacked_player), not a damage-over-time tick or a cost you pay yourself.
## Five wind the Death Vortexes: every copy in hand spins at once; a copy
## that kills climbs back into the hand.
func _note_axe_hit_streak() -> void:
	var hs_stats := player.get_stats() if player else null
	if hs_stats == null:
		return
	hs_stats.hit_streak = mini(5, hs_stats.hit_streak + 1)
	if hs_stats.hit_streak >= 5 and deck_manager and enemy_spawner:
		var vortexes := deck_manager.trigger_reactions("on_hit_streak_5")
		if vortexes.size() > 0:
			hs_stats.hit_streak = 0
			for dv_card in vortexes:
				_fire_instant_site_effect(dv_card, {})

func _on_enemy_killed(enemy: Enemy) -> void:
	print("[MAIN] Enemy killed: %s (XP: %d)" % [enemy.enemy_name, enemy.xp_reward])
	# Snapshot a corpse where the enemy fell so ITS ALIVE!!!!! can raise it. The
	# enemy is still valid here (it frees a moment later), so its position is good.
	if grid_manager and is_instance_valid(enemy):
		_corpses.append({"cell": grid_manager.world_to_grid(enemy.position), "position": enemy.position})
		_garmr_death_stack(enemy.position)
	# Everyone in the party earns the kill's XP, so the co-op partner's level
	# progresses alongside the active player's.
	for p in _all_players():
		if is_instance_valid(p) and p.get_stats():
			p.get_stats().gain_xp(enemy.xp_reward, enemy.get_intended_level())
	# Bestiary: record kills per character (feeds the compendium and any future
	# monster-intent reveals gated on "defeated before").
	if current_character and not current_character.defeated_monster_ids.has(enemy.enemy_name):
		current_character.defeated_monster_ids.append(enemy.enemy_name)
	_update_enemy_count()
	_refresh_unit_tracker()
	# Sphere grid passive triggers for kills
	progression_triggers._trigger_sphere_passives("on_kill", {"target": enemy})
	# Cory: Eat — heal on kill
	progression_triggers._trigger_skill_tree_cory_on_kill(enemy)
	progression_triggers.refresh_solemn()
	# Quest tracking: what died, where, and whether the active player held
	# the high ground when it did (The High Road).
	if quest_manager:
		quest_manager.on_enemy_killed(enemy.enemy_name,
			dungeon_manager.interior_kind if dungeon_manager else "",
			_is_on_high_ground(player.position))

	# A boss room opens the moment its boss falls: the way out appears, and
	# the character remembers the room as cleared.
	# A guardian room (Act 2's sealed rooms) opens when the last of its
	# guardians falls.
	var guardians_fallen := boss_room_mode and DungeonManager.is_guardian_room(current_interior_id) \
		and _guardians_fallen(enemy)
	# The Confluence: the gauntlet's fall brings the dais's keepers (the
	# final boss's stand-in); the room opens when THEY fall.
	if guardians_fallen and _raise_dais_keepers():
		guardians_fallen = false
	if boss_room_mode and (enemy.enemy_type == _boss_room_boss_type() or guardians_fallen):
		# A sandbox kill is practice: the character's record is untouched.
		if current_character and not sandbox_mode:
			current_character.mark_boss_defeated(DungeonManager.boss_room_key(current_interior_id))
		_open_boss_room_exit()
		if enemy.enemy_type == Enemy.EnemyType.INFLAMED_MINOTAUR:
			_lift_lost_in_labyrinth()
	# The Boneyard: a fallen digger leaves the broken stone to the next one.
	if boss_room_mode and enemy.enemy_type == Enemy.EnemyType.GRAVE_DIGGER:
		if _active_digger == enemy:
			_active_digger = null
		call_deferred("_maybe_send_grave_digger")

	# First-room tutorial: the very first rat felled in the story carries the
	# Bladed Doughnut (injected into its loot in _on_loot_dropped, which fires
	# right after this handler).
	if current_world_level == 1 and olorin \
			and not olorin.has_seen("item_levels_intro") \
			and enemy.enemy_type in [Enemy.EnemyType.WERERAT, Enemy.EnemyType.ARCHER_RAT]:
		_pending_doughnut_drop = true

	# Act-mythic pity ("mythic creep"): every story kill raises the chance of
	# the act's near-guaranteed mythic until it drops, then the act returns to
	# its per-tier baseline (act 1: capped at that one mythic forever). The
	# scripted doughnut kill is skipped so the tutorial drop stays scripted.
	if current_character and not _pending_doughnut_drop:
		var tier: String = enemy_spawner.get_loot_tier(enemy.enemy_type)
		if DropRates.roll_act_mythic_kill(current_character, current_world_level, tier):
			var pool := ItemData.get_items_of_rarity(ItemData.Rarity.MYTHIC)
			_pending_mythic_item = pool[randi() % pool.size()]
			if dungeon_manager and current_world_level == 1:
				dungeon_manager.block_act1_mythics = true

	# Return any queued cards targeting this dead enemy back to the player's hand
	_return_queued_cards_for_dead_target(enemy)

func _on_all_enemies_defeated() -> void:
	_clear_summoned_worms()
	_clear_frankensteins()
	_clear_fire_spots()
	_clear_bullet_casings()
	_clear_penguin()
	_clear_wolves()
	_clear_specters()
	for sz in _smoke_zones:
		_free_smoke_nodes(sz)
	_smoke_zones.clear()
	NewCardsE.on_battle_end(self)  # The Ledger closes, the fog lifts
	# Bone-arrow skeletons and Draupnir duplicates deliberately survive the
	# wave — "lives until killed": one cumulative journey, no battle resets.
	_clear_spirit_bows()
	_clear_mark_zones()
	_clear_fire_webs()
	_clear_flame_zones()
	_sync_maintained_passives()
	# Spell weapons: no element remap or pollination survives the wave, and
	# unpicked berries wilt with it.
	Card.active_element_remap = ""
	Card.element_pollination_active = false
	_clear_berry_bushels()
	# (The Wrist Rocket's banked crit is cumulative — one journey, no resets.)
	print("[MAIN] Wave complete! Press 'Spawn Wave' for more enemies.")
	_refresh_unit_tracker()

#endregion
#region FIRE WALLS (Fire Goblin Shaman)
# ============================================
# FIRE WALLS (Fire Goblin Shaman)
# ============================================

func register_fire_wall(tiles: Array, damage: int, burn: int, moves: int = 6,
		tempo: int = -1, heal_source: Node = null, heal_amount: int = 0, style: String = "") -> Dictionary:
	## Lays a fire hazard on the given grid cells that burns the player when
	## they walk into it. Expires after `moves` player moves, or — when
	## `tempo` >= 0 — after that much raw tempo (Ifrit breath, Minotaur wake).
	## A `heal_source` enemy heals `heal_amount` every time the fire burns a
	## player (the Inflamed Minotaur feeds on his own wake). `style` "wall":
	## the Fire Goblin Shaman's own wall art (FireWallSprite), else the pack flame.
	var visuals: Array = []
	for cell in tiles:
		var v := _spawn_fire_wall_visual(cell, style)
		if v:
			visuals.append(v)
	var wall := {"tiles": tiles, "damage": damage, "burn": burn, "moves_left": moves,
		"tempo_left": tempo, "heal_source": heal_source, "heal_amount": heal_amount, "visuals": visuals}
	_fire_walls.append(wall)
	# A creature's wake (the Minotaur's trail) lays a tile at every step —
	# the log would be nothing else; only a cast sheet of flame announces itself.
	if heal_source == null:
		add_battle_log("A wall of fire erupts!", Color(1.0, 0.5, 0.2))
	return wall

## A fire hazard's tile is spent: the Shaman's wall dies out under its smoke,
## the pack flame just goes.
func _end_fire_wall_visual(v) -> void:
	if not is_instance_valid(v):
		return
	if v.has_method("die_out"):
		v.die_out()
	else:
		v.queue_free()

func _spawn_fire_wall_visual(cell: Vector2i, style: String = "") -> Node3D:
	## A tongue of flame on the tile (the demons pack's fire sheet — see
	## FireTileSprite), replacing the old emissive orange box.
	if not grid_manager:
		return null
	var pos := grid_manager.grid_to_world(cell)
	if dungeon_manager:
		pos.y = dungeon_manager.get_elevation_world_y(cell)
	var flame: Node3D = FireWallSpriteScript.make(pos) if style == "wall" else null
	if flame == null:
		flame = FireTileSpriteScript.make(pos)
	add_child(flame)
	return flame

## `stepper` is the character who walked onto `player_cell` — in co-op not
## necessarily the one being controlled. Unset, the active player.
func _check_fire_walls(player_cell: Vector2i, stepper: Player = null) -> void:
	if _fire_walls.is_empty():
		return
	var survivors: Array = []
	for wall in _fire_walls:
		if wall["tiles"].has(player_cell):
			_burn_player_from_fire(wall["damage"], wall["burn"], stepper)
			# The Inflamed Minotaur feeds on players burned by his wake.
			var healer = wall.get("heal_source")
			if healer and is_instance_valid(healer) and int(wall.get("heal_amount", 0)) > 0 \
					and healer.has_method("_regenerate") and healer.is_alive():
				healer._regenerate(int(wall["heal_amount"]))
		wall["moves_left"] -= 1
		if wall["moves_left"] > 0:
			survivors.append(wall)
		else:
			for v in wall["visuals"]:
				_end_fire_wall_visual(v)
	_fire_walls = survivors

func _tick_fire_walls(amount: int) -> void:
	## Tempo-fused fire walls (tempo_left >= 0) expire by the clock instead of
	## waiting on player moves.
	if _fire_walls.is_empty():
		return
	var survivors: Array = []
	for wall in _fire_walls:
		var fuse: int = int(wall.get("tempo_left", -1))
		if fuse < 0:
			survivors.append(wall)
			continue
		fuse -= amount
		wall["tempo_left"] = fuse
		if fuse > 0:
			survivors.append(wall)
		else:
			for v in wall["visuals"]:
				_end_fire_wall_visual(v)
	_fire_walls = survivors

## Rage of the bear: enraged (sub-half-health) Large Bears feed on the bleed
## damage their enemies take. Called by player.gd whenever Bleed tears on a move.
func on_player_bled(amount: int) -> void:
	if not enemy_spawner or amount <= 0:
		return
	for e in enemy_spawner.get_living_enemies():
		if e.enemy_type == Enemy.EnemyType.LARGE_BEAR and e.current_health * 2 < e.max_health:
			e._regenerate(amount)

func _burn_player_from_fire(damage: int, burn: int, victim: Player = null) -> void:
	# The flames take whoever is standing in them, controlled or not.
	if victim == null or not is_instance_valid(victim):
		victim = player
	var stats := victim.get_stats()
	if not stats:
		return
	var dm := victim.get_debuff_manager() if victim.has_method("get_debuff_manager") else null
	var bm := victim.get_buff_manager() if victim.has_method("get_buff_manager") else null
	stats.take_damage(damage, dm, bm)
	if dm:
		for _i in range(burn):
			dm.apply_debuff(Debuff.new(Debuff.DebuffType.BURN, 1))
	add_battle_log("Fire wall burns you for %d (+%d burn)!" % [damage, burn], Color(1.0, 0.4, 0.1))

#endregion
#region FOREST HAZARDS
# ============================================
# FOREST HAZARDS — bear traps & hunters' tripwire darts
# ============================================

func _trigger_terrain_traps_for(cell: Vector2i, unit, is_player: bool) -> void:
	## Springs any armed forest trap on `cell`. Bear traps and dart tripwires are
	## single-use: once sprung they no longer trigger.
	if not dungeon_manager:
		return
	for trap in dungeon_manager.trap_defs:
		if trap.get("sprung", false):
			continue
		if not trap["tiles"].has(cell):
			continue
		trap["sprung"] = true
		_prompts_dirty = true
		_spring_trap(trap, unit, is_player)

func _spring_trap(trap: Dictionary, unit, is_player: bool) -> void:
	var kind: String = trap["kind"]
	var dmg: int
	var label: String
	match kind:
		"bear":
			dmg = BEAR_TRAP_DAMAGE
			if not is_player and _is_bear(unit):
				dmg = BEAR_TRAP_BEAR_DAMAGE
			label = "bear trap"
		"web":
			dmg = WEB_TRAP_DAMAGE
			label = "spiked web"
		"wall_dart":
			dmg = WALL_DART_DAMAGE
			label = "wall dart"
		_:
			dmg = DART_TRAP_DAMAGE
			label = "hunters' darts"

	if is_player:
		# The trap bites the character who sprang it — a co-op partner walking
		# in while the other is controlled takes it themselves.
		var victim = unit if unit != null and is_instance_valid(unit) and unit.has_method("get_stats") else player
		var stats = victim.get_stats()
		if stats:
			var dmgr = victim.get_debuff_manager() if victim.has_method("get_debuff_manager") else null
			var bmgr = victim.get_buff_manager() if victim.has_method("get_buff_manager") else null
			stats.take_damage(dmg, dmgr, bmgr)
			# Spiked webs snare whoever blunders in.
			if kind == "web" and dmgr:
				dmgr.apply_debuff(Debuff.create_slowed(2, "Spiked Web"))
		add_battle_log("A %s snaps shut — %d damage!" % [label, dmg], Color(0.9, 0.5, 0.2))
	elif is_instance_valid(unit):
		# Hermes Boots: trap damage against enemies is amplified — the whole
		# point of dancing them into the hazards.
		var tstats := player.get_stats() if player else null
		if tstats and tstats.equipment_trap_damage_percent > 0.0:
			dmg = floori(dmg * (1.0 + tstats.equipment_trap_damage_percent / 100.0))
		unit.take_damage(dmg, false)
		if kind == "web" and unit.has_method("apply_debuff"):
			unit.apply_debuff("root", 25)
		add_battle_log("%s hits a %s for %d!" % [unit.enemy_name, label, dmg], Color(0.8, 0.7, 0.4))

	_animate_trap_sprung(trap)

func _is_bear(enemy) -> bool:
	if not is_instance_valid(enemy):
		return false
	if enemy.enemy_type == Enemy.EnemyType.MINI_BEAR or enemy.enemy_type == Enemy.EnemyType.LARGE_BEAR:
		return true
	return "Bear" in enemy.enemy_name

func _animate_trap_sprung(trap: Dictionary) -> void:
	## Visual feedback: bear traps darken (snapped shut), dart traps and wall
	## shooters flash red, webs collapse to a torn grey.
	var node = trap.get("node")
	if not node or not is_instance_valid(node):
		return
	var tint: Color
	match trap["kind"]:
		"dart", "wall_dart":
			tint = Color(0.35, 0.1, 0.1)
		"web":
			tint = Color(0.30, 0.30, 0.32)
		_:
			tint = Color(0.08, 0.08, 0.09)
	for child in node.get_children():
		if child is MeshInstance3D and child.material_override is StandardMaterial3D:
			(child.material_override as StandardMaterial3D).albedo_color = tint
		elif child is Sprite3D:
			child.modulate = tint  # the pack-sprite web greys out like the mesh traps

#endregion
#region CLIMBABLE TREES
# ============================================
# CLIMBABLE TREES — climb a low branch for high ground (forest)
# ============================================

func _try_climb_tree() -> bool:
	## Shift near a climbable tree: climb up (high ground) or, if already up, down.
	if not dungeon_manager:
		return false
	if _climbed_tree_tile.x >= 0:
		_climb_down()
		return true
	var pg := grid_manager.world_to_grid(player.position)
	var idx := dungeon_manager.get_nearby_climbable_tree(pg)
	if idx < 0:
		return false
	var tree = dungeon_manager.tree_nodes[idx]
	var tile: Vector2i = tree["grid_pos"]
	var wpos := grid_manager.grid_to_world(tile)
	wpos.y = TREE_CANOPY_Y
	player.position = wpos
	player.target_position = wpos
	_climbed_tree_tile = tile
	tree["climbed"] = true
	add_battle_log("You climb the tree — high ground!", Color(0.6, 0.9, 0.4))

	# One-time tutorial the first time the player ever climbs.
	if olorin:
		olorin.show_tutorial(
			"first_climbable_tree",
			"Climbing Trees",
			[
				"Some trees have a sturdy low branch you can climb. Press [Shift] beside one to scramble up.",
				"From the branches you hold the high ground: ranged attacks gain damage and reach, and most enemies can't strike you up there. Press [Shift] again — or simply move — to come back down.",
			]
		)
	return true

func _climb_down() -> void:
	## Drop the player from a tree to the nearest open adjacent floor tile.
	var base := _climbed_tree_tile
	_clear_climbed_tree()
	if base.x < 0:
		return
	var occupied: Array[Vector2i] = []
	for e in enemy_spawner.get_living_enemies():
		occupied.append(grid_manager.world_to_grid(e.position))
	for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var t = base + dir
		if dungeon_manager.is_floor(t) and not dungeon_manager.pit_tiles.has(t) \
				and not dungeon_manager.is_obstacle(t) and t not in occupied:
			var wpos := grid_manager.grid_to_world(t)
			wpos.y = dungeon_manager.get_elevation_world_y(t)
			player.position = wpos
			player.target_position = wpos
			break
	add_battle_log("You climb down.", Color(0.7, 0.8, 0.6))

func _clear_climbed_tree() -> void:
	if _climbed_tree_tile.x < 0:
		return
	if dungeon_manager:
		for tree in dungeon_manager.tree_nodes:
			if tree["grid_pos"] == _climbed_tree_tile:
				tree["climbed"] = false
	_climbed_tree_tile = Vector2i(-1, -1)

func _is_climbed_tree(world_pos: Vector3) -> bool:
	if _climbed_tree_tile.x < 0:
		return false
	return grid_manager.world_to_grid(world_pos) == _climbed_tree_tile

#endregion
#region XP & LEVEL-UP
func _on_player_leveled_up(new_level: int) -> void:
	print("[MAIN] *** LEVEL UP to %d! ***" % new_level)
	_olorin_first_level_up()
	# Swirling mist flourish on the character
	player.show_level_up()
	_update_attack_button_text()
	# Grant sphere rewards for this level
	var rewards := SphereInventory.get_level_rewards(new_level)
	for reward in rewards:
		sphere_inventory.add_sphere(reward[0], reward[1])
	print("[MAIN] Granted level %d sphere rewards" % new_level)

	# Update skill tree with new level
	skill_tree_ui.set_player_level(new_level)

	# Force-refresh health and mana UI to guarantee display shows full restore
	var stats := player.get_stats()
	if stats:
		_on_player_health_changed(stats.current_health, stats.max_health)
		_on_player_mana_changed(stats.current_mana, stats.max_mana)
		_update_xp_display()

func _on_player_xp_changed(current_xp: int, xp_to_next: int) -> void:
	_update_xp_display()

## The first level-up: Olorin explains the full heal, stat points, the
## sphere grid and constellations — once per character, after any dialog
## already open.
func _olorin_first_level_up() -> void:
	if olorin == null or sandbox_mode or olorin.has_seen(OlorinTutorial.FIRST_LEVEL_UP_ID):
		return
	if olorin.is_busy():
		olorin.dialog_closed.connect(_olorin_first_level_up, CONNECT_ONE_SHOT)
		return
	olorin.show_first_level_up()

func _on_ally_leveled_up(new_level: int) -> void:
	## The co-op partner leveled up: flourish + log, and their own sphere
	## rewards (Player 2 has their own grid and spheres on the progression
	## screen; their stat and passive points bank on their PlayerStats).
	if _p2_player and is_instance_valid(_p2_player):
		_p2_player.show_level_up()
	var p2set := _progression_set(1)
	if not p2set.is_empty():
		for reward in SphereInventory.get_level_rewards(new_level):
			p2set["inventory"].add_sphere(reward[0], reward[1])
		if _progression_index == 1:
			skill_tree_ui.set_player_level(new_level)
	var ally_name: String = player2_character.character_name if player2_character else "Your ally"
	add_battle_log("%s reached level %d!" % [ally_name, new_level], Color(1.0, 0.85, 0.4))
	print("[MAIN] Ally leveled up to %d" % new_level)

#endregion
#region CO-OP PROGRESSION SCREEN
# ============================================
# Each hero has their own passive tree, sphere grid and spheres. The one
# progression screen shows one hero at a time; its P1/P2 tabs (or TAB) swap
# which hero it is bound to. Player 1's data stays on the screen's own
# fields whenever it is closed, so saves and scene carries see P1.
# ============================================

var _progression_index: int = 0
var _progression_sets: Dictionary = {}  # hero index -> {tree, grid, inventory}

func _create_skill_tree_for(character: CharacterData) -> SkillTreeData:
	## The hero's own passive tree, keyed off the preset identity so a renamed
	## character keeps their tree.
	match character.get_base_character():
		"Brad":
			return SkillTreeData.create_brad_tree()
		"Stephen":
			return SkillTreeData.create_stephen_tree()
		"Ryan":
			return SkillTreeData.create_ryan_tree()
		"Cory":
			return SkillTreeData.create_cory_tree()
		"Jeremy":
			return SkillTreeData.create_jeremy_tree()
	return SkillTreeData.create_placeholder_tree(character.character_name, 20, character.archetypes)

func progression_player() -> Player:
	## The hero the progression screen is showing (sphere nodes, constellations
	## and stat allocations land on them).
	if _progression_index == 1 and _p2_player and is_instance_valid(_p2_player):
		return _p2_player
	if _p1_player and is_instance_valid(_p1_player):
		return _p1_player
	return player

func _progression_coop() -> bool:
	return is_multiplayer and player2_character != null \
		and _p2_player != null and is_instance_valid(_p2_player)

func _progression_set(idx: int) -> Dictionary:
	## Player 1's set is whatever the screen holds while bound to P1; Player
	## 2's is built on first use (a fresh tree for their character, a fresh
	## grid, and the spheres their levels so far have earned).
	if idx == 0:
		if _progression_index == 0:
			return {"tree": skill_tree_ui.skill_tree, "grid": sphere_grid_ui.sphere_grid, "inventory": sphere_inventory}
		return _progression_sets.get(0, {})
	if not _progression_coop():
		return {}
	if not _progression_sets.has(1):
		var grid := SphereGrid.new()
		grid.constellation_completed.connect(progression_triggers._on_constellation_completed)
		grid.constellation_replaced.connect(progression_triggers._on_constellation_replaced)
		var inv := SphereInventory.new()
		inv.name = "P2SphereInventory"
		add_child(inv)
		var level: int = _p2_player.get_stats().current_level if _p2_player.get_stats() else 1
		for lv in range(1, level + 1):
			for reward in SphereInventory.get_level_rewards(lv):
				inv.add_sphere(reward[0], reward[1])
		_progression_sets[1] = {"tree": _create_skill_tree_for(player2_character), "grid": grid, "inventory": inv}
	return _progression_sets[1]

func _bind_progression(idx: int) -> void:
	## Point the progression screen (passive tree, Stats, sphere grid) at hero
	## `idx`. Outside co-op it stays on Player 1.
	if idx == 1 and not _progression_coop():
		idx = 0
	if idx != _progression_index:
		if _progression_index == 0:
			_progression_sets[0] = _progression_set(0)
		var dest := _progression_set(idx)
		if dest.is_empty():
			return
		_progression_index = idx
		var hero := progression_player()
		var stats := hero.get_stats() if hero else null
		skill_tree_ui.player_stats = stats
		skill_tree_ui.sphere_inventory = dest["inventory"]
		skill_tree_ui.set_skill_tree(dest["tree"])
		skill_tree_ui.set_player_level(stats.current_level if stats else 1)
		sphere_grid_ui.bind_hero(dest["grid"], dest["inventory"], stats)
		skill_tree_ui.refresh_current_tab()
	if _progression_coop():
		skill_tree_ui.set_heroes([starting_character.character_name if starting_character else "Player 1",
			player2_character.character_name], _progression_index)
	else:
		skill_tree_ui.set_heroes([], 0)

func _open_progression_screen() -> void:
	## L / the level button: in co-op the screen opens on the hero you control.
	if skill_tree_ui.visible:
		skill_tree_ui.hide_panel()
		_refresh_hud_notifications()
		return
	_bind_progression(_active_index if _progression_coop() else 0)
	skill_tree_ui.show_panel()

#endregion
#region SPHERE GRID → CHARACTER SYNC
# ============================================
# SPHERE GRID → CHARACTER SYNC
# ============================================


# Progression triggers (sphere grid, skill tree, sphere passives) moved to
# scripts/progression/progression_triggers.gd

func _update_enemy_count() -> void:
	# The unit tracker shows the live count; the old test panel that listed it is gone.
	pass

func _on_turn_ended(turn_number: int) -> void:
	update_deck_info()

func _on_player_health_changed(current: int, max_hp: int) -> void:
	_update_passive_display_ui()
	_draw_hp_bar(current, max_hp)

	# Trigger instant reaction cards when HP DROPS below 50% — the crossing,
	# not every change while already low.
	var stats := player.get_stats()
	var hp_ratio: float = float(current) / float(max_hp) if max_hp > 0 else 1.0
	var crossed_half: bool = hp_ratio < 0.5 and _last_hp_ratio >= 0.5
	_last_hp_ratio = hp_ratio
	if stats and current > 0 and crossed_half:
		var triggered := deck_manager.trigger_reactions("on_hp_below_50")
		for card in triggered:
			if card.card_id == "gift_from_the_phoenix":
				var heal_target := int(max_hp * 0.8)
				var heal_amount := heal_target - current
				# "Heal up to 80%": heal() adds the INT / healing-gear bonus on
				# top, which carried the heal past 80% — pass the base that
				# lands on 80% once the bonus is added.
				while heal_amount > 1 and stats.get_effective_heal_amount(heal_amount) > heal_target - current:
					heal_amount -= 1
				if heal_amount > 0:
					stats.heal(heal_amount)
				# Apply 5 burn to nearest enemy
				var nearest_enemy: Enemy = null
				var nearest_dist = INF
				for e in enemy_spawner.get_living_enemies():
					var d := (e.position - player.position).length()
					if d < nearest_dist:
						nearest_dist = d
						nearest_enemy = e
				if nearest_enemy:
					nearest_enemy.apply_debuff("burn", 5)
					print("[MAIN] Gift of the Phoenix: applied 5 burn to %s" % nearest_enemy.enemy_name)
				PhoenixRise.play(player)  # the designer's phoenix rises over the head
				add_battle_log("Gift of the Phoenix! Healed to 80%% HP!", Color(1.0, 0.5, 0.2))
				print("[MAIN] Gift of the Phoenix triggered! Healed %d HP to %d/%d" % [heal_amount, heal_target, max_hp])

func _on_player_mana_changed(current: float, max_mana: int) -> void:
	if _mana_bar:
		_mana_bar.max_value = max_mana
		_mana_bar.value = int(current)
	if _mana_bar_label:
		_mana_bar_label.text = "%d/%d" % [int(current), max_mana]
	_update_mana_regen_indicator()

func _on_player_carry_changed(load: int, capacity: int) -> void:
	if _carry_bar:
		_carry_bar.max_value = maxi(capacity, 1)
		_carry_bar.value = mini(load, capacity)
		# Overloaded: the leather fill turns red.
		(_carry_bar as TextureProgressBar).tint_progress = Color(1.4, 0.45, 0.35) if load > capacity else Color(1, 1, 1)
	if _carry_bar_label:
		_carry_bar_label.text = "Carry %d/%d" % [load, capacity]

## Capacity follows strength, so any stat change re-reads it.
func _refresh_carry_bar() -> void:
	var stats := player.get_stats() if player else null
	if stats:
		_on_player_carry_changed(stats.current_carry_load, stats.get_carry_capacity())

func _on_player_armor_changed(_current: int) -> void:
	## The shield reads REGULAR armor only; unerring armor has its own grey bar.
	var stats := player.get_stats() if player else null
	if _armor_shield_label and stats:
		_armor_shield_label.text = "%d" % stats.current_armor
	_update_unerring_bar()

func _on_player_unerring_changed(_current: int, _cap: int) -> void:
	_on_player_armor_changed(0)

func _update_unerring_bar() -> void:
	var stats := player.get_stats() if player else null
	if stats == null:
		return
	var cap: int = stats.get_unerring_cap()
	if _unerring_bar:
		_unerring_bar.max_value = maxi(1, cap)
		_unerring_bar.value = stats.unerring_armor
	if _unerring_bar_label:
		_unerring_bar_label.text = "%d/%d" % [stats.unerring_armor, cap]

func _update_xp_display() -> void:
	var stats := player.get_stats()
	if stats and _xp_bar:
		var xp_to_next := stats.get_xp_to_next_level()
		_xp_bar.max_value = xp_to_next
		_xp_bar.value = stats.current_xp
	if stats and _level_badge_label:
		_level_badge_label.text = "Lvl: %d" % stats.current_level

#endregion
#region FLASH & BRAIN POINT BUTTONS
func _on_flash_points_changed(_current: int, _max_points: int) -> void:
	_update_flash_button()

func _on_flash_move_toggled(pressed: bool) -> void:
	var stats := player.get_stats() if player else null
	if stats:
		stats.flash_movement_enabled = pressed
	if pressed:
		add_battle_log("Flash movement ON — moving spends flash points instead of tempo.", Color(1.0, 0.9, 0.4))
	else:
		add_battle_log("Flash movement off — moving costs tempo.", Color(1.0, 0.9, 0.4))
	_update_flash_button()

func _on_flash_block_pressed() -> void:
	var stats := player.get_stats() if player else null
	if not stats:
		return
	if _stun_refuses("Flash Cut" if stats.keystone_flash_strike else "Sidestep"):
		return
	# Flash Cut keystone: the Sidestep spend becomes an attack instead of armor.
	if stats.keystone_flash_strike:
		_flash_strike(stats)
		return
	var parry_cost := stats.get_flash_block_cost()
	if stats.spend_flash_for_block():
		add_battle_log("Sidestep! -%d flash, +%d block." % [
			parry_cost, PlayerStats.FLASH_BLOCK_ARMOR], Color(1.0, 0.9, 0.4))
	else:
		add_battle_log("Not enough flash points (%d needed)." % parry_cost, Color(1.0, 0.5, 0.5))

func _flash_strike(stats) -> void:
	## Flash Cut: spend Sidestep flash to strike the nearest enemy in reach.
	var nearby := enemy_spawner.get_enemies_in_radius(player.position, 2.5)
	if nearby.is_empty():
		add_battle_log("Flash Cut: no enemy in reach!", Color(1.0, 0.6, 0.3))
		return
	var target = nearby[0]
	var closest_dist = INF
	for enemy in nearby:
		var diff := player.position - enemy.position
		var dist := Vector3(diff.x, 0, diff.z).length()
		if dist < closest_dist:
			closest_dist = dist
			target = enemy
	if not stats.spend_flash_for_strike():
		add_battle_log("Not enough flash points (%d needed)." % stats.get_flash_block_cost(), Color(1.0, 0.5, 0.5))
		return
	if player.has_method("play_animation"):
		player.play_animation("attack_slash", _facing_dir_toward(target))
	# Flash Cut is an attack: a blinded cut whiffs, and the flash is spent
	# all the same (as a blinded card keeps its cost).
	if _blind_misses("Flash Cut", target):
		return
	target.take_damage(PlayerStats.FLASH_STRIKE_DAMAGE, true)
	add_battle_log("Flash Cut! -%d flash, %d damage to %s." % [
		stats.get_flash_block_cost(), PlayerStats.FLASH_STRIKE_DAMAGE, target.enemy_name], Color(1.0, 0.9, 0.4))

func _try_arcane_echo(stats) -> void:
	## Arcane Echo keystone: a spell cast has an INT/3% chance to deal INT/2
	## bonus damage to a random living enemy.
	if not stats or not stats.keystone_int_spell_proc:
		return
	if randf() * 100.0 >= stats.get_int_spell_proc_chance():
		return
	var dmg = stats.get_int_spell_proc_damage()
	if dmg <= 0:
		return
	var enemies := enemy_spawner.get_living_enemies()
	if enemies.is_empty():
		return
	var target := enemies[randi() % enemies.size()]
	if not (target and target.has_method("take_damage")):
		return
	target.take_damage(dmg, true)
	add_battle_log("Arcane Echo! %d bonus damage to %s." % [dmg, target.enemy_name], Color(0.6, 0.4, 1.0))

func _on_brain_draw_pressed() -> void:
	var stats := player.get_stats() if player else null
	if not stats:
		return
	if _stun_refuses("draw"):
		return
	var cost := stats.get_next_brain_draw_cost()
	if stats.current_brain_points < cost:
		add_battle_log("Not enough brain points (%d needed)." % cost, Color(1.0, 0.5, 0.5))
		return
	var debuff_mgr := player.get_debuff_manager()
	if debuff_mgr and debuff_mgr.has_method("can_draw_cards") and not debuff_mgr.can_draw_cards():
		add_battle_log("Cuffed — cannot draw cards.", Color(1.0, 0.5, 0.5))
		return
	if deck_manager.hand.size() >= deck_manager.get_hand_cap():
		add_battle_log("Hand is full.", Color(1.0, 0.5, 0.5))
		return
	if deck_manager.get_draw_pile_size() == 0 and deck_manager.get_discard_pile_size() == 0:
		add_battle_log("No cards left to draw.", Color(1.0, 0.5, 0.5))
		return
	if stats.spend_brain_for_draw():
		deck_manager.draw_card()
		add_battle_log("Insight! -%d brain, drew a card (next: %d)." % [
			cost, stats.get_next_brain_draw_cost()], Color(0.85, 0.6, 0.9))
		# Umbral Eclipse: brain-point draws restore flash.
		if player and player.get_inventory():
			for ue_w in player.get_inventory().equipped_weapons:
				if ue_w and ue_w.insight_flash_restore > 0:
					var ue_flash: int = ue_w.rider_int(ue_w.insight_flash_restore)  # off-hand modifier
					stats.gain_flash_points(ue_flash)
					add_battle_log("%s: +%d flash" % [ue_w.item_name, ue_flash], Color(0.6, 0.6, 0.9))
					break
		update_peaked_display()
		_update_brain_button()

func _on_brain_peek_pressed() -> void:
	var stats := player.get_stats() if player else null
	if not stats:
		return
	if _stun_refuses("peek"):
		return
	var cost := stats.get_next_brain_peek_cost()
	if stats.current_brain_points < cost:
		add_battle_log("Not enough brain points (%d needed)." % cost, Color(1.0, 0.5, 0.5))
		return
	if deck_manager.brain_peek_depth >= deck_manager.get_draw_pile_size():
		add_battle_log("The draw pile is already fully revealed.", Color(1.0, 0.5, 0.5))
		return
	if stats.spend_brain_for_peek():
		deck_manager.brain_peek_depth += 1
		var seen := deck_manager.get_brain_peeked_cards()
		if seen.size() > 0:
			add_battle_log("Peek! -%d brain — card %d down is %s (next peek: %d)." % [
				cost, seen.size(), seen[seen.size() - 1].card_name,
				stats.get_next_brain_peek_cost()], Color(0.85, 0.6, 0.9))
		update_peaked_display()
		_update_brain_button()

func _on_brain_points_changed(_current: int, _max_points: int) -> void:
	_update_brain_button()
	NewCardsB.refresh_foresight(self, true)  # Foresight: 2 less mana per Brain point held

func _update_brain_button() -> void:
	if not _brain_button:
		return
	var stats := player.get_stats() if player else null
	if not stats:
		return
	var pool: int = stats.current_brain_points
	_brain_button.text = "%d" % pool
	_brain_button.tooltip_text = "Brain points: %d / %d (1 per WIS, refresh every %d cycles).\nRefills in %d tempo." % [
		pool, stats.get_max_brain_points(), PlayerStats.BRAIN_REFRESH_CYCLES,
		tempo_manager.get_tempo_until_brain_refresh() if tempo_manager else 0]
	# Spend buttons fade while unaffordable (still clickable — the click explains).
	if _brain_peek_button:
		var pk := stats.get_next_brain_peek_cost()
		_brain_peek_button.modulate.a = 1.0 if pool >= pk else 0.45
		_brain_peek_button.tooltip_text = "Peek: spend %d brain to reveal the next unseen card of your draw pile.\nEach peek this window costs %d more." % [
			pk, PlayerStats.BRAIN_PEEK_COST_STEP]
	if _brain_draw_button:
		var dc := stats.get_next_brain_draw_cost()
		# The corner badge wears the NEXT draw's price so the player always
		# knows where they are on the ladder; the glyph keeps the full button.
		if _brain_draw_cost_label:
			_brain_draw_cost_label.text = "%d" % dc
		_brain_draw_button.modulate.a = 1.0 if pool >= dc else 0.45
		_brain_draw_button.tooltip_text = "Insight: spend %d brain to draw a card.\nEach draw this window costs more (5, 10, 15, 20, 25...)." % dc

func _on_flash_proc_pressed() -> void:
	var stats := player.get_stats() if player else null
	if not stats:
		return
	if _stun_refuses("use Quick hands"):
		return
	if stats.spend_flash_for_proc_tick():
		add_battle_log("Quick hands! -%d flash, %d attacks to proc." % [
			PlayerStats.FLASH_COST_PROC_TICK, stats.get_attacks_until_proc()], Color(1.0, 0.9, 0.4))
		_update_attack_button_text()
	else:
		add_battle_log("Not enough flash points (%d needed)." % PlayerStats.FLASH_COST_PROC_TICK, Color(1.0, 0.5, 0.5))

func _update_flash_button() -> void:
	if not _flash_button:
		return
	var stats := player.get_stats() if player else null
	if not stats:
		return
	var pool: int = stats.current_flash_points
	_flash_button.text = "%d" % pool
	_flash_button.tooltip_text = "Flash points: %d / %d (refresh every %d cycles).\nRefills in %d tempo." % [
		pool, stats.get_max_flash_points(), PlayerStats.FLASH_REFRESH_CYCLES,
		tempo_manager.get_tempo_until_flash_refresh() if tempo_manager else 0]
	# Spend buttons fade while unaffordable (still clickable — the click explains).
	if _flash_move_button:
		_flash_move_button.set_pressed_no_signal(stats.flash_movement_enabled)
		_flash_move_button.modulate.a = 1.0 if pool >= PlayerStats.FLASH_COST_MOVE else 0.45
		if _flash_move_sparkle:
			_flash_move_sparkle.active = stats.flash_movement_enabled
		_flash_move_button.tooltip_text = "Flash movement: %s.\nWhile on, each tile moved spends %d flash points instead of tempo." % [
			"ON" if stats.flash_movement_enabled else "off", PlayerStats.FLASH_COST_MOVE]
	if _flash_block_button:
		_flash_block_button.modulate.a = 1.0 if pool >= PlayerStats.FLASH_COST_BLOCK else 0.45
		if stats.keystone_flash_strike:
			_flash_block_button.tooltip_text = "Flash Cut: spend %d flash to strike the nearest enemy for %d damage." % [
				PlayerStats.FLASH_COST_BLOCK, PlayerStats.FLASH_STRIKE_DAMAGE]
		else:
			_flash_block_button.tooltip_text = "Sidestep: spend %d flash for %d block." % [
				PlayerStats.FLASH_COST_BLOCK, PlayerStats.FLASH_BLOCK_ARMOR]
	if _flash_proc_button:
		_flash_proc_button.modulate.a = 1.0 if pool >= PlayerStats.FLASH_COST_PROC_TICK else 0.45
		_flash_proc_button.tooltip_text = "Quick hands: spend %d flash to advance the attack-speed counter by 1 tick." % PlayerStats.FLASH_COST_PROC_TICK

func _on_dexterity_proc() -> void:
	print("[MAIN] Dexterity proc! Next attack: half tempo + 2 mana discount!")
	deck_manager.apply_dex_proc_bonus()
	# Stephen: Dominate — on dex proc, gain free attack card
	progression_triggers._trigger_skill_tree_stephen_on_dex_proc()
	# Refresh hand so attack cards show discounted mana/tempo
	_on_hand_updated()
	# Refresh attack button to show PROC state
	_update_attack_button_text()

func _on_maintained_cards_broken() -> void:
	## Called when player's mana hits 0 - all maintained cards are discarded
	deck_manager.break_all_maintained_cards()
	_maintained_list.refresh()
	print("[MAIN] All maintained cards broken due to mana depletion!")

func _on_player_health_damage_taken(hp_amount: int) -> void:
	## Process maintained card effects that trigger on HP damage
	if hp_amount <= 0:
		# Damage was fully absorbed by armor → trigger on_block passives
		progression_triggers._trigger_sphere_passives("on_block", {})
		return
	player.spawn_damage_number(hp_amount)
	# Play hit animation when taking damage
	if player.has_method("play_animation"):
		if hp_amount >= 10:
			player.play_animation("hit_heavy")
		else:
			player.play_animation("hit")
	var stats := player.get_stats()

	# on_exposed reactions moved to _on_player_armor_broken: Exposed is the
	# armor broken through (off its 10-tempo cooldown), not any health lost.
	for card in deck_manager.get_maintained_cards():
		if card.card_id == "armored_discipline":
			stats.add_armor(hp_amount)
			print("[MAIN] Armored Discipline: gained %d armor from %d HP damage!" % [hp_amount, hp_amount])

	# Skill tree passive triggers on damage taken
	progression_triggers._trigger_skill_tree_brad_on_damage_taken(hp_amount)
	progression_triggers._trigger_skill_tree_cory_on_damage_taken(hp_amount)

func _on_player_healed(amount: int) -> void:
	player.spawn_heal_number(amount)
	# (The overhead heart pops from the hero itself — Player._ready.)
	# Sphere grid passive triggers for healing
	var stats := player.get_stats()
	var overheal = 0
	if stats and stats.current_health >= stats.max_health:
		overheal = amount  # approximate overheal
	progression_triggers._trigger_sphere_passives("on_heal", {"overheal": overheal})

	# Skill tree passive triggers on heal
	progression_triggers._trigger_skill_tree_brad_on_heal()
	progression_triggers._trigger_skill_tree_cory_on_heal()
	# (Whispers of the Flock wants an ALLY healed — it listens in
	# _trigger_skill_tree_on_card_play, not on the player's own heals.)

func _on_player_mana_gained(amount: int, is_regen: bool) -> void:
	# Cory: Energy Barrier — track non-regen mana gains
	progression_triggers._trigger_skill_tree_cory_on_mana_gain(amount, is_regen)

#endregion
#region HAND RENDERING & SLOTS
func _on_hand_updated() -> void:
	if hand_card_preview:
		hand_card_preview.visible = false
	_current_hand_hover_index = -1
	_update_draw_label()   # the pile's card count moves with every draw
	# Release Soul's Drain follows the card in and out of the hand.
	if player and deck_manager and player.get_buff_manager():
		_sync_held_drain(player.get_buff_manager().debuff_manager)
		_sync_held_slow(player.get_buff_manager().debuff_manager)
	# Drawing consumes revealed peek knowledge — keep the NEXT display honest.
	update_peaked_display()

	# Cory: Regrowth — draw 4 when hand is empty
	if deck_manager.hand.is_empty():
		progression_triggers._trigger_skill_tree_cory_on_hand_empty()

	# Quick Study (WIS keystone): auto-draw 1 when the hand empties. draw_card()
	# does NOT touch draw_timer.tempo_until_draw, so the timed draw is untouched.
	# A failed draw (empty deck) emits no hand_updated, so this can't loop.
	var _qs_stats := player.get_stats() if player else null
	if _qs_stats and _qs_stats.keystone_wis_empty_draw and deck_manager.hand.is_empty():
		deck_manager.draw_card()

	# Snapshot current hand card IDs to detect which are new
	var new_card_ids: Array[String] = []
	for card in deck_manager.hand:
		new_card_ids.append(card.card_id + "_" + str(card.get_instance_id()))

	# Determine which cards are newly drawn
	var new_indices: Array[int] = []
	for i in range(new_card_ids.size()):
		if not new_card_ids[i] in _prev_hand_card_ids:
			new_indices.append(i)

	_prev_hand_card_ids = new_card_ids

	# Remove old card UI nodes that aren't animating out
	for child in hand_container.get_children():
		if child is CardUI and not child._is_animating_out:
			child.queue_free()
		elif not child is CardUI:
			child.queue_free()
	_card_ui_instances.clear()

	var debuff_mgr := player.get_debuff_manager()

	# Assign Hexed/Locked cards if needed
	deck_manager.assign_hexed_locked_cards(debuff_mgr)

	# Lost in the Labyrinth: which card is next in line (the rest grey out).
	_labyrinth_lost_shown = _apply_labyrinth_statics(debuff_mgr)

	# Recalculate enchantment bonuses based on current hand contents
	_recalculate_enchantment_bonuses()

	# Roll RNG for cards that haven't been rolled yet. next_odds_boost (Loaded
	# Die / House Money) rides every chance card until one is PLAYED — it is
	# cleared in the play path, never here.
	var enemies := enemy_spawner.get_living_enemies()
	var _rng_stats := player.get_stats()
	var chance_boost := _rng_stats.get_chance_boost() + _rng_stats.next_odds_boost
	for card in deck_manager.hand:
		if card.has_chance_effect() and not card.has_been_rolled():
			card.roll_rng(enemies, chance_boost)
			card.rng_roll_tempo = tempo_manager.global_tempo

	# Identical cards collapse into one lettered stack; assign/keep slot letters
	# so playing a card never re-letters the rest, and build the render groups.
	_build_hand_groups(debuff_mgr)

	var group_count := _hand_groups.size()
	if group_count == 0:
		if selected_card_index >= 0:
			selected_card_index = -1
		update_deck_info()
		update_card_highlights()
		return

	# Which card instances are newly drawn this update (for the slide-in anim).
	var new_card_set := {}
	for i in new_indices:
		if i < deck_manager.hand.size():
			new_card_set[deck_manager.hand[i].get_instance_id()] = true

	var card_width: float = CardUI.CARD_W
	var card_height: float = 210.0
	var container_width: float = hand_container.size.x
	if container_width <= 0:
		container_width = 1080.0  # fallback

	# Overlapping fan: cards sit ~45% over their neighbour at rest, and as the
	# hand grows past what fits in the band they compress further (more cards =
	# more overlap), always staying inside the container between the action
	# buttons (left) and the deck/maintained panels (right).
	var ideal_spacing: float = card_width * 0.55  # step between card centres at rest
	var spacing: float
	if group_count <= 1:
		spacing = 0.0
	else:
		var fit_spacing: float = (container_width - card_width) / float(group_count - 1)
		spacing = min(ideal_spacing, fit_spacing)  # never wider than the fan; tighten to fit

	# Center the hand
	var total_hand_width = card_width + spacing * max(group_count - 1, 0)
	var start_x = (container_width - total_hand_width) / 2.0
	if start_x < 0.0:
		start_x = 0.0
	var card_y = (hand_container.size.y - card_height) / 2.0
	if card_y < 0:
		card_y = 0.0

	# Fan rotation: slight arc for cards in hand
	var max_fan_angle: float = 3.0  # Max degrees for outermost card
	if group_count <= 1:
		max_fan_angle = 0.0

	# Draw pile position for draw animation origin (bottom-left of screen)
	var draw_origin := _get_draw_pile_pos()

	var dex_proc_active := deck_manager.next_attack_half_tempo or deck_manager.next_attack_mana_discount > 0
	var pocket_knife = false
	if dex_proc_active:
		var hand_inv := player.get_inventory()
		pocket_knife = hand_inv and hand_inv.has_pocket_knife_equipped()

	var anim_ordinal := 0
	for g in range(group_count):
		var group: Dictionary = _hand_groups[g]
		var rep: Card = group["rep"]
		var count: int = group["cards"].size()
		var rep_hand_index: int = deck_manager.hand.find(rep)

		var card_ui := CardUIScene.instantiate()
		hand_container.add_child(card_ui)
		# Debuff hexed/locked display keys off the card's real hand index.
		if rep.card_id == DeckManager.GREEDY_CHEESE_ID:
			rep.mana_cost = deck_manager.greedy_cheese_mana()  # 20% of max mana, live
		card_ui.setup(rep, rep_hand_index, debuff_mgr, dex_proc_active, pocket_knife, deck_manager.greedy_tax(rep))
		card_ui.set_stack_depth(count)
		# The instant stack has no play key — its badge reads AUTO instead.
		var badge_letter: String = "" if group["slot"] == HandSlotsScript.INSTANT_SLOT else _slot_letter(group["slot"])
		card_ui.set_keybind_badge(badge_letter, count, rep.is_slotted())
		# Slotted chip: red dot + a glyph of the item type holding this card.
		card_ui.set_slotted_item(rep.slotted_in_item)
		group["card_ui"] = card_ui

		var final_pos := Vector2(start_x + g * spacing, card_y)

		# Fan rotation: arc from left to right
		var fan_t = 0.0
		if group_count > 1:
			fan_t = float(g) / float(group_count - 1) * 2.0 - 1.0  # -1..1
		var fan_angle = fan_t * max_fan_angle
		card_ui.set_fan_rotation(fan_angle)

		card_ui.z_index = g
		card_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE

		if new_card_set.has(rep.get_instance_id()):
			# New card: animate sliding in from draw pile area
			card_ui.position = final_pos  # Set base for store
			card_ui.store_base_position()
			var delay := anim_ordinal * 0.08
			anim_ordinal += 1
			card_ui.animate_draw_in(draw_origin, final_pos, delay)
		else:
			# Existing card: slide to new position
			card_ui.position = final_pos
			card_ui.store_base_position()

		_card_ui_instances.append(card_ui)

	if selected_card_index >= deck_manager.hand.size():
		selected_card_index = -1

	update_deck_info()
	update_card_highlights()

# ---- Persistent hand-slot / stacking layer ----

func _slot_letter(slot: int) -> String:
	return HandSlotsScript.letter(slot)

func _build_hand_groups(debuff_mgr = null) -> void:
	## Reconcile the persistent slot map against the current hand, then build the
	## rendered view (one entry per occupied slot, ordered by slot index so cards
	## keep their left-to-right position as others are played).
	_hand_slots.reconcile(deck_manager.hand)
	var locked_idx: int = -1
	if debuff_mgr and debuff_mgr.has_method("get_locked_card_index"):
		locked_idx = debuff_mgr.get_locked_card_index()
	# Lost in the Labyrinth: no stacks — every card in hand order, keyed by
	# position, since the curse makes the player play it left to right. The
	# slot map above still reconciles, so the stacks return when it lifts.
	if debuff_mgr and debuff_mgr.has_method("is_lost") and debuff_mgr.is_lost():
		_hand_groups = _hand_slots.build_ordered_groups(deck_manager.hand)
	else:
		_hand_groups = _hand_slots.build_groups(deck_manager.hand, locked_idx)
	for g in _hand_groups:
		g["card_ui"] = null

func _select_slot(slot: int) -> void:
	## Route a card key press to the card occupying that lettered slot.
	for g in _hand_groups:
		if g["slot"] == slot:
			# Pressing the key of the card already selected puts it back down.
			if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size() \
					and deck_manager.hand[selected_card_index] in g["cards"]:
				select_card(-1)
				return
			select_card(deck_manager.hand.find(g["rep"]))
			return
	# No card bound to that key — leave the current selection untouched.

## Scroll the view by a world-space delta, clamped so the character can
## never be scrolled out of reach.
func _pan_camera(delta: Vector3) -> void:
	_camera_pan = CameraPan.panned(_camera_pan, delta, CAMERA_PAN_LIMIT)
	_update_camera()


## Hold-to-walk: while a WASD key stays down the hero takes the next step as
## soon as the last one lands. Anything that would refuse a tapped step (a
## window open, typing, the action still ticking, a wall) ends the hold
## quietly instead of retrying every frame.
func _update_held_move() -> void:
	var dir := _held_move.current_dir()
	if dir == Vector2.ZERO:
		return
	if player == null or not is_instance_valid(player) or player.is_moving:
		return
	if _co_op_defeated or _donation_active or _waypoint_menu_visible or _chest_modal_open:
		_held_move.clear()
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus is SpinBox:
		_held_move.clear()
		return
	if _movement_locked():
		_held_move.clear()
		return
	_wasd_step(dir)
	if not player.is_moving:
		_held_move.clear()  # blocked: let go and press again to retry

func _wasd_step(dir: Vector2) -> void:
	## Move the active player one grid cell in a camera-relative direction.
	## `dir` is (right, forward) in view space: (0,1)=W, (0,-1)=S, (-1,0)=A,
	## (1,0)=D. It's projected onto the ground using the camera yaw, then snapped
	## to the nearest cardinal grid axis (movement is Manhattan — no diagonals).
	## `player` already tracks the active co-op character (see _switch_active_player).
	if player == null or not is_instance_valid(player):
		return
	if player.is_moving:
		return  # one hop at a time; tap again once the step lands
	if not grid_manager:
		return
	if _movement_locked():
		_notify_movement_locked()
		return

	# Camera ground basis: forward is where the camera looks (−offset on XZ),
	# right is forward rotated so +X is screen-right at yaw 0. The yaw is
	# fixed north-up (CameraView) but is still quantized to the nearest 90°
	# so a scripted angle can never scramble the key→direction map; a tiny
	# bias breaks exact-diagonal ties deterministically.
	var quantized_yaw := snappedf(_camera_yaw, PI / 2.0) + 0.0001
	var forward := Vector2(-sin(quantized_yaw), -cos(quantized_yaw))  # (x, z)
	var right := Vector2(-forward.y, forward.x)
	var world_dir := right * dir.x + forward * dir.y  # (x, z) on the ground

	# Snap to the dominant grid axis so a move is always one clean cell.
	var cell_delta: Vector2i
	if absf(world_dir.x) >= absf(world_dir.y):
		cell_delta = Vector2i(int(signf(world_dir.x)), 0)
	else:
		cell_delta = Vector2i(0, int(signf(world_dir.y)))
	if cell_delta == Vector2i.ZERO:
		return

	var target_cell := grid_manager.world_to_grid(player.position) + cell_delta
	var target_world := grid_manager.grid_to_world(target_cell)
	player.move_to_grid(target_world, 1)

# ---- Card exit animations (visual-only; safe to fire for either deck) ----

#endregion
#region CARD EXIT ANIMATIONS
func _hand_ui_for_card(card: Card) -> CardUI:
	## The on-screen CardUI currently showing `card`, or null (e.g. the card
	## belongs to the deck that isn't displayed right now).
	for child in hand_container.get_children():
		if child is CardUI and not child._is_animating_out and child.get_card() == card:
			return child
	return null

func _animate_card_discard(card: Card) -> void:
	## Any card headed for the discard pile pops up, pauses, then gets sucked
	## in bottom-first (like squeezing into a too-small tube).
	var ui := _hand_ui_for_card(card)
	if ui:
		ui.animate_played_to_discard(_get_discard_pile_pos())

## Lethal Recall's memory: a reaction that actually TRIGGERS counts as the
## "last instant card" (they fire from trigger sites, never through the manual
## play path below, so without this hook Lethal Recall could never arm).
func _arm_lethal_recall(card: Card) -> void:
	if card.card_id != "lethal_recall":
		_last_played_card = card
		_last_played_target = null

func _animate_card_instant(card: Card) -> void:
	## Instant (reaction) cards pop up, spin twice, then discard.
	var ui := _hand_ui_for_card(card)
	if ui:
		ui.animate_instant(_get_discard_pile_pos())

func _animate_card_erase(card: Card) -> void:
	## Erase expiring in hand: the card disintegrates into drifting particles.
	var ui := _hand_ui_for_card(card)
	if ui:
		ui.animate_disintegrate()

func _on_non_play_discard(_card: Card) -> void:
	## Ladder Work (Ryan): count cards that reach the discard pile by means
	## other than being played; the count feeds next cycle's opening strike.
	var stats := player.get_stats() if player else null
	if stats and stats.has_skill_tree_passive("ladder_work"):
		stats.st_ladder_discard_count += 1
	# Keep Them Guessing counts true discards, never plays.
	progression_triggers._trigger_skill_tree_on_discard(_card)
	# Volatile Mixture / Improvised Ammo: "if discarded" means discarded.
	_on_true_discard_effects(_card)
	# Abjurers Cane: every true discard raises the guard.
	if stats and player.get_inventory():
		for ac_w in player.get_inventory().equipped_weapons:
			if ac_w != null and ac_w.discard_gain_block > 0:
				stats.add_armor(ac_w.discard_gain_block)
				add_battle_log("Abjurers Cane: +%d block" % ac_w.discard_gain_block, Color(0.6, 0.75, 0.95))

#endregion
#region DISCARD & DRAW HANDLERS
func _on_card_discarded(card: Card) -> void:
	NewCardsG.on_card_discarded(self, card)  # Rolling Flame: an Ember for every card that reaches the discard pile
	# Sphere grid passive triggers for discard
	progression_triggers._trigger_sphere_passives("on_discard", {"card": card})
	# (Skill-tree discard passives and the "if discarded" card effects listen
	# to non_play_discard — see _on_non_play_discard — because a PLAYED card
	# also passes through the discard pile.)

func _on_true_discard_effects(card: Card) -> void:
	# Volatile Mixture: deal damage to a random nearby enemy when discarded
	if card.card_id == "volatile_mixture":
		var stats := player.get_stats()
		var total_damage = card.damage
		if stats:
			total_damage = stats.get_effective_spell_damage(card.damage)
		# The nearest enemy in range 5 takes it; ties are broken at random.
		var nearby := enemy_spawner.get_enemies_in_radius(player.position, 5.0)
		if nearby.size() > 0:
			var best_d: float = INF
			var closest: Array = []
			for ne in nearby:
				var nd: float = player.position.distance_to(ne.position)
				if nd < best_d - 0.01:
					best_d = nd
					closest = [ne]
				elif absf(nd - best_d) <= 0.01:
					closest.append(ne)
			var target_enemy = closest[randi() % closest.size()]
			target_enemy.take_damage(total_damage, true)
			print("[MAIN] Volatile Mixture discarded! Dealt %d damage to %s" % [total_damage, target_enemy.enemy_name])
		else:
			print("[MAIN] Volatile Mixture discarded! No enemies nearby to damage")
	# Generic on-discard effects
	if card.has_on_discard:
		_handle_on_discard_effect(card)

func _handle_on_discard_effect(card: Card) -> void:
	match card.on_discard_effect:
		"improvised_ammo_blast":
			# Wrist Rocket: the discarded shell pops for 4 on the nearest enemy
			# and banks +10% crit for Improvised Ammo's next play (stacks until
			# then; the play spends it).
			var ia_stats := player.get_stats() if player else null
			if ia_stats:
				ia_stats.improvised_ammo_crit_bonus += 10.0
				add_battle_log("Improvised Ammo sharpens: +%.0f%% crit on its next play." % ia_stats.improvised_ammo_crit_bonus, Color(0.8, 0.7, 0.5))
			if enemy_spawner and player:
				var ia_near := _nearest_enemy_to(player.position, enemy_spawner.get_living_enemies())
				if ia_near:
					ia_near.take_damage(4, true)
					add_battle_log("The discarded shell pops! %s takes 4." % ia_near.enemy_name, Color(0.8, 0.7, 0.5))
		"discard_2_cards":
			if deck_manager and deck_manager.hand.size() > 0:
				var cards_to_discard := mini(2, deck_manager.hand.size())
				for i in range(cards_to_discard):
					var random_index := randi() % deck_manager.hand.size()
					var discarded := deck_manager.hand[random_index]
					deck_manager.hand.remove_at(random_index)
					deck_manager.discard_pile.append(discarded)
					deck_manager.discards_this_cycle += 1
					deck_manager.card_discarded.emit(discarded)
					deck_manager.non_play_discard.emit(discarded)
					print("[MAIN] %s On Discard: discarded %s" % [card.card_name, discarded.card_name])
				deck_manager.hand_updated.emit()
				add_battle_log("%s discarded! Lost %d cards!" % [card.card_name, cards_to_discard], Color(1.0, 0.5, 0.3))

func _on_card_drawn_sphere_passive(card: Card) -> void:
	_gems_on_draw(card)
	if card.card_id == "volatile_mixture" and tempo_manager:
		card.set_meta("vm_in_hand_since", tempo_manager.get_global_tempo())
	progression_triggers._trigger_sphere_passives("on_draw", {"card": card})
	progression_triggers._trigger_skill_tree_on_draw(card)

func _on_deck_shuffled() -> void:
	update_deck_info()
	_animate_shuffle()
	# Cory: Circle of Life
	progression_triggers._trigger_skill_tree_cory_on_shuffle()
	# Ring of Thomas the Train Tracks rides every shuffle.
	if player and player.get_inventory():
		player.get_inventory().on_deck_shuffled()

func _on_card_peaked(card: Card) -> void:
	update_peaked_display()

func _on_overflow_triggered(mode: String, card: Card) -> void:
	update_deck_info()
	update_peaked_display()

#endregion
#region CYCLE DISPATCHER & CARD HOUSEKEEPING
## Fires every 5 global tempo (one tempo cycle).
## Handles buff/debuff effects, armor decay, deck upkeep, sky falls, etc.
## Enemy actions and mana regen are handled in _on_tempo_advanced instead.
func _on_tempo_threshold_reached(times: int) -> void:
	print("[MAIN] === TEMPO CYCLE × %d ===" % times)

	var was_moving := player.is_moving
	if was_moving:
		player.pause_movement()

	for i in range(times):
		# Maintained card effects (Halo healing, etc.)
		_process_maintained_card_effects()

		# Statuses belong to the character who carries them, not to whoever
		# holds the controls: in co-op every living partner's Regen, Burn,
		# Blessed, temp HP... runs each cycle, each against its own managers.
		# The active player stays first, so solo play runs exactly as before.
		var cycle_players: Array = _cycle_status_players()

		# Cycle-start: sphere regen/armor, buff payloads (REGEN heal, FOCUSED
		# mana, BLESSED draws, SMITH armor), debuff ticks (BURN, POISON, DRAIN,
		# SHOCKED).
		for cp in cycle_players:
			_cycle_status_start(cp)
		# Summons carry enemy debuffs too: their Burn, Poison and Shocked tick here.
		_cycle_summon_debuffs()

		deck_manager.process_turn()

		# Armor decay, temp HP and healing-boost timers (mana regen is handled
		# by process_tempo)
		for cp in cycle_players:
			var cp_stats = cp.get_stats()
			if cp_stats:
				cp_stats.process_turn(cp.get_debuff_manager(), cp.get_buff_manager())

		# Advance cycle counter and process inventory
		draw_timer.take_turn()

		# Buff/debuff cycle-end effects (Regen/Smith decay, flag-badge sync)
		for cp in cycle_players:
			var end_dm = cp.get_debuff_manager()
			if end_dm:
				end_dm.process_turn_end()
			var end_bm = cp.get_buff_manager()
			if end_bm:
				end_bm.process_turn_end()

	# Sphere grid passive triggers for tempo cycle
	progression_triggers._trigger_sphere_passives("on_cycle", {})
	progression_triggers._trigger_sphere_passives("on_tempo_cycle", {})

	# Skill tree passive triggers for tempo cycle
	progression_triggers._trigger_skill_tree_on_cycle()
	progression_triggers._trigger_skill_tree_brad_on_cycle()
	progression_triggers._trigger_skill_tree_cory_on_cycle()
	progression_triggers._trigger_skill_tree_jeremy_on_cycle()

	# Helm per-cycle passives (Horned Nasal auto-purge, Mane void-resistance aura)
	_helm_on_cycle_passives()
	# Shield per-cycle passives (Vanguard's Regen, Spiked Shield's Thorns)
	_shield_on_cycle_passives()

	# Reset per-cycle movement tracking (after passives have read it)
	tempo_manager.spaces_moved_this_cycle = 0

	_apply_in_hand_debuffs()
	_process_enchantment_cycles()
	_process_healthy_bliss_cards()
	_update_gauntlet_skills_ui()
	_update_enemy_count()
	_reroll_card_rng()
	_on_hand_updated()
	_refresh_unit_tracker()

	if was_moving:
		player.resume_movement()

## Who the cycle's status step runs for: the active player first (in the
## order the loop always ran it), then every other partner on their feet.
## Each appears once, so nothing ticks twice. A downed partner sits out of
## the cycle's payloads — a Regen tick must not quietly revive them, nor
## Poison beat on a body at 0 — unless `include_downed` (plain clocks).
func _cycle_status_players(include_downed: bool = false) -> Array:
	var out: Array = [player]
	for p in _all_players():
		if p == player or not is_instance_valid(p):
			continue
		if not include_downed and is_multiplayer and _downed.get(1 if p == _p2_player else 0, false):
			continue
		out.append(p)
	return out

## One character's cycle-start status step, against their own stats, buff
## and debuff managers — Blessed's extra draws land in their own deck.
## The cycle's debuff ticks on every summon carrying debuffs (Burn, Poison,
## Shocked arcing to the allies beside it) — what _cycle_status_start does
## for the heroes. The ticks come back from the manager and land here (a
## summon has no stats behind its manager).
func _cycle_summon_debuffs() -> void:
	for s in _all_summon_nodes().duplicate():
		if not is_instance_valid(s) or s.get("is_dead") == true or s.get("debuff_manager") == null:
			continue
		if s.debuff_manager.debuffs.is_empty():
			continue
		var res: Dictionary = s.debuff_manager.process_turn_start()
		var dot: int = int(res.get("damage_taken", 0))
		if dot > 0:
			s.take_damage(dot, true)
			add_battle_log("%s suffers %d from its afflictions." % [s.display_name, dot], Color(0.85, 0.55, 0.45))
		var arc: int = int(res.get("ally_damage", 0))
		if arc > 0 and is_instance_valid(s):
			LightningFX.crackle(self, s.position)
			for ally in _all_allies() + _all_summon_nodes():
				if ally == s or not is_instance_valid(ally) or ally.get("is_dead") == true:
					continue
				var dd: Vector3 = s.position - ally.position
				if Vector3(dd.x, 0, dd.z).length() > grid_manager.grid_size * 2.5:
					continue
				LightningFX.arc(self, s.position, ally.position)
				if ally.has_method("get_stats") and ally.get_stats():
					ally.get_stats().take_damage(arc, ally.get_debuff_manager(), ally.get_buff_manager())
				elif ally.has_method("take_damage"):
					ally.take_damage(arc, true)
				add_battle_log("Shocked arcs %d damage to an ally!" % arc, Color(1.0, 0.9, 0.3))

func _cycle_status_start(cp) -> void:
	var debuff_mgr = cp.get_debuff_manager()
	var buff_mgr = cp.get_buff_manager()
	# Sphere-grid regen (e.g. Nature's Grace): heal each cycle, routed through
	# heal() so Raged Circulation's healing boost applies to it too.
	var regen_stats = cp.get_stats()
	if regen_stats and regen_stats.sphere_bonus_regen > 0:
		regen_stats.heal(regen_stats.sphere_bonus_regen)

	# Sphere-grid "Arm/Cyc" nodes: raw armor each cycle (no block-card
	# bonuses) — into the capped unerring pool, like every armor clock.
	if regen_stats and regen_stats.sphere_bonus_armor_per_cycle > 0:
		regen_stats.add_unerring_armor(regen_stats.sphere_bonus_armor_per_cycle)

	# Buff cycle-start effects (REGEN heal, FOCUSED mana, BLESSED draws, SMITH armor)
	if buff_mgr:
		var buff_result = buff_mgr.process_turn_start()
		if buff_result["extra_draws"] > 0:
			var own_deck := _deck_for_player(cp)
			if own_deck:
				for d in range(buff_result["extra_draws"]):
					own_deck.attempt_draw()

	# Debuff cycle-start effects (BURN damage, POISON, DRAIN, SHOCKED)
	if debuff_mgr:
		var debuff_result = debuff_mgr.process_turn_start()
		# Shocked: arc the accumulated damage to the carrier's nearby allies
		# (within 2 tiles), never back onto the carrier.
		var ally_dmg: int = debuff_result.get("ally_damage", 0)
		if ally_dmg > 0:
			LightningFX.crackle(self, cp.position)  # the designer's blue lightning over the shocked carrier
			for ally in _all_allies():
				if ally == cp or not is_instance_valid(ally):
					continue
				var shock_diff = cp.position - ally.position
				if Vector3(shock_diff.x, 0, shock_diff.z).length() <= grid_manager.grid_size * 2.5 \
						and ally.has_method("get_stats") and ally.get_stats():
					LightningFX.arc(self, cp.position, ally.position)
					ally.get_stats().take_damage(ally_dmg, ally.get_debuff_manager(), ally.get_buff_manager())
					add_battle_log("Shocked arcs %d damage to an ally!" % ally_dmg, Color(1.0, 0.9, 0.3))

func _process_maintained_card_effects() -> void:
	## Process ongoing effects from maintained cards each tempo cycle.
	_burn_flame_zones()
	NewCardsA.cycle(self)  # Spirit Armor, Lodestone Field
	var maintained_result := deck_manager.process_maintained_cards()
	var stats := player.get_stats()
	if maintained_result["total_heal"] > 0 and stats:
		# Halo: heal allies within its AOE (3 tiles of the caster). The caster
		# always heals; a partner must be inside the radius. Blood Libation
		# boosts the caster's performed heal once for the whole sweep.
		var halo_heal: int = maintained_result["total_heal"]
		if stats:
			halo_heal = stats.boost_performed_heal(halo_heal)
		for ally in _all_allies():
			if not is_instance_valid(ally) or not ally.get_stats():
				continue
			var halo_diff = ally.position - player.position
			if ally != player and Vector3(halo_diff.x, 0, halo_diff.z).length() > 3.0:
				continue
			ally.get_stats().heal(halo_heal, ally != player, true)
		# "heal all allies ... radius of 3": summons inside the circle are
		# allies too (Healthy Bliss heals them the same way) — they were skipped.
		var halo_summon_heal: int = stats.get_effective_heal_amount(halo_heal)
		for s in _all_summons():
			var halo_sdiff = s.position - player.position
			if Vector3(halo_sdiff.x, 0, halo_sdiff.z).length() <= 3.0:
				s.heal(halo_summon_heal)
		print("[MAIN] Maintained cards healed for %d HP" % maintained_result["total_heal"])
	if maintained_result["self_damage"] > 0 and stats:
		stats.take_direct_damage(maintained_result["self_damage"])
		print("[MAIN] Cultish Wounds: dealt %d damage to self (ignoring armor)" % maintained_result["self_damage"])

	# Fountain of Life: deal damage to self and draw a card each cycle
	if maintained_result["fountain_self_damage"] > 0 and stats:
		stats.take_damage(maintained_result["fountain_self_damage"])
		add_battle_log("Fountain of Life: took %d damage!" % maintained_result["fountain_self_damage"], Color(1.0, 0.3, 0.3))
		print("[MAIN] Fountain of Life dealt %d self-damage" % maintained_result["fountain_self_damage"])
	if maintained_result["fountain_draws"] > 0:
		for i in range(maintained_result["fountain_draws"]):
			deck_manager.draw_card()
		add_battle_log("Fountain of Life: drew %d card(s)!" % maintained_result["fountain_draws"], Color(0.4, 0.8, 1.0))
		print("[MAIN] Fountain of Life drew %d card(s)" % maintained_result["fountain_draws"])

func _append_keyword_tooltips(parent: VBoxContainer, card: Card) -> void:
	## Each keyword on the card in its own box below the card's text
	## (KeywordBoxes).
	if card.get_matching_keywords().is_empty():
		return
	parent.add_child(HSeparator.new())
	KeywordBoxes.add_for_card(parent, card)

## Volatile Mixture's fuse: once a copy has sat in hand for 5 tempo it blows —
## 8 self-damage, then it is discarded (which also sets off its discard hit).
## Checked on every tempo advance; the fuse starts when the card is drawn.
func _check_volatile_mixture_in_hand() -> void:
	var stats := player.get_stats()
	var now: int = tempo_manager.get_global_tempo() if tempo_manager else 0
	for i in range(deck_manager.hand.size() - 1, -1, -1):
		var card := deck_manager.hand[i]
		if card.card_id == "volatile_mixture":
			if not card.has_meta("vm_in_hand_since"):
				card.set_meta("vm_in_hand_since", now)
			if now - int(card.get_meta("vm_in_hand_since")) < 5:
				continue
			card.remove_meta("vm_in_hand_since")
			# Self-damage is FLAT — your own INT doesn't sharpen the blast in
			# your hand. (The discard leg that hits an ENEMY stays INT-scaled.)
			var self_damage := card.damage
			if stats:
				stats.take_damage(self_damage)
			deck_manager.hand.remove_at(i)
			deck_manager.discard_pile.append(card)
			deck_manager.non_play_discard.emit(card)
			deck_manager.hand_updated.emit()
			print("[MAIN] Volatile Mixture still in hand! Took %d self-damage" % self_damage)

func _recalculate_enchantment_bonuses() -> void:
	var stats := player.get_stats()
	if not stats:
		return
	var damage_bonus: int = 0
	var block_bonus: int = 0
	var mana_regen_bonus: float = 0.0
	var movement_bonus: int = 0
	for card in deck_manager.hand:
		if card.in_hand_buff == "":
			continue
		match card.in_hand_buff:
			"damage_3":
				damage_bonus += 3
			"block_3":
				block_bonus += 3
			"movement_1":
				movement_bonus += 1
			"mana_regen_1":
				mana_regen_bonus += 10.0
	var changed := (stats.enchantment_damage_bonus != damage_bonus
		or stats.enchantment_block_bonus != block_bonus
		or stats.enchantment_mana_regen_bonus != mana_regen_bonus
		or stats.enchantment_movement_bonus != movement_bonus)
	if changed:
		stats.enchantment_damage_bonus = damage_bonus
		stats.enchantment_block_bonus = block_bonus
		stats.enchantment_mana_regen_bonus = mana_regen_bonus
		stats.enchantment_movement_bonus = movement_bonus
		print("[MAIN] Enchantment bonuses updated — DMG: +%d, BLK: +%d, MOVE: +%d, MANA REGEN: +%.1f" % [damage_bonus, block_bonus, movement_bonus, mana_regen_bonus])

## Life Steal (designer, 2026-11-19): "heal for the amount of damage done on
## the next source of damage done by a card played" — any card that deals
## damage, attack or spell, and all it dealt (every hit, health and armor
## together). Spent only by a play that dealt damage.
func _settle_life_steal(dealt: int) -> void:
	Card.play_damage_dealt = 0
	if dealt <= 0 or player == null:
		return
	var bm := player.get_buff_manager()
	if bm and bm.has_life_steal():
		bm.consume_life_steal(dealt)

## The Enchantment gems that answer a draw while they sit in the hand
## (designer, 2026-11-15). Every copy answers.
##   Life from Resource: heal the drawn card's tempo cost.
##   Fumbleitis: discard a random card from the hand — any card, the one
##   just drawn and the Fumbleitis itself included (designer, 2026-11-15).
##   A Fumbleitis does not answer its own draw. Its own discards never set it
##   off again (a passive that draws on a discard would otherwise chain it
##   through the deck).
var _fumbling := false

func _count_in_hand(cid: String, except: Card = null) -> int:
	var n := 0
	for c in deck_manager.hand:
		if c != except and c.card_id == cid:
			n += 1
	return n

func _gems_on_draw(card: Card) -> void:
	if deck_manager == null or player == null or card == null:
		return
	var stats := player.get_stats()
	var lfr := _count_in_hand("life_from_resource", card)
	if lfr > 0 and stats and card.tempo_cost > 0:
		var amount := card.tempo_cost * lfr
		stats.heal(amount)
		add_battle_log("Life from Resource: +%d health (%s)" % [amount, card.card_name], Color(0.4, 1.0, 0.5))
	if _fumbling:
		return
	var fumbles := _count_in_hand("fumbleitis", card)
	if fumbles <= 0:
		return
	_fumbling = true
	for _i in range(fumbles):
		if deck_manager.hand.is_empty():
			break
		var lost: Card = deck_manager.hand[randi() % deck_manager.hand.size()]
		if deck_manager.discard_card_from_hand(lost):
			add_battle_log("Fumbleitis: dropped %s" % lost.card_name, Color(0.9, 0.7, 0.3))
	_fumbling = false

## Lemon Drop (designer, 2026-11-15): while it is in the hand, an offensive
## card's hit (attacks and offensive spells alike) or the auto attack that
## gets past the target's armor to its health applies 1 Poison. Each copy
## adds 1. (The enemy's damaged signal carries the health damage, after armor.)
func _lemon_drop_on_hit(damage: int, enemy: Enemy) -> void:
	if damage <= 0 or not PlayerStats.hit_source_offensive or not PlayerStats.hit_source_direct:
		return
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead or deck_manager == null:
		return
	var drops := _count_in_hand("lemon_drop")
	if drops > 0:
		enemy.apply_debuff("poison", drops)

func _apply_in_hand_debuffs() -> void:
	var debuff_mgr = player.get_buff_manager().debuff_manager if player.get_buff_manager() else null
	if not debuff_mgr:
		return
	for card in deck_manager.hand:
		if card.in_hand_debuff != "":
			match card.in_hand_debuff:
				"slowed_2":
					pass  # held at 2 stacks by _sync_held_slow below, which also runs on every hand change
				"drain_1":
					pass  # held at 1 stack by _sync_held_drain below, which also runs on every hand change
	_sync_held_drain(debuff_mgr)
	_sync_held_slow(debuff_mgr)

## The source name on the Slowed that Petey the Pet Rock holds on you.
const HELD_SLOW_SOURCE := "Petey the Pet Rock"

## Petey the Pet Rock: "While in hand: Slowed 2". Put on the moment it is
## drawn, topped back up to 2 after the stack falls each cycle, and lifted
## when the last copy leaves the hand. A Slowed from another source is
## topped up but never removed here.
func _sync_held_slow(debuff_mgr) -> void:
	if debuff_mgr == null:
		return
	var held := false
	for card in deck_manager.hand:
		if card.in_hand_debuff == "slowed_2":
			held = true
			break
	var slow = debuff_mgr.get_debuff(Debuff.DebuffType.SLOWED)
	if held:
		if slow == null:
			debuff_mgr.apply_debuff(Debuff.create_slowed(2, HELD_SLOW_SOURCE))
		elif not slow.clock_timed and slow.value < 2:
			slow.value = 2  # a Slowed's stacks are its value
			slow._set_name_and_description()
			debuff_mgr.debuffs_changed.emit()
	elif slow != null and slow.source_name == HELD_SLOW_SOURCE:
		debuff_mgr.remove_debuff(Debuff.DebuffType.SLOWED)

## The source name on the Drain that Release Soul puts there, so only that
## Drain is lifted when the card leaves — one from another source is kept.
const HELD_DRAIN_SOURCE := "Release Soul"

func _sync_held_drain(debuff_mgr) -> void:
	## Spirit Collector (sheet): "While 'Release Soul' is in a player's hand
	## they are inflicted with Drain." Held at 1 stack — the stack burns each
	## cycle (10 mana, DebuffManager.process_turn_start) and is put back here
	## — and lifted the moment the last such card leaves the hand.
	if debuff_mgr == null:
		return
	var held := false
	for card in deck_manager.hand:
		if card.in_hand_debuff == "drain_1":
			held = true
			break
	var drain = debuff_mgr.get_debuff(Debuff.DebuffType.DRAIN)
	if held:
		if drain == null:
			var d := Debuff.create(Debuff.DebuffType.DRAIN, 1, 15)
			d.source_name = HELD_DRAIN_SOURCE
			debuff_mgr.apply_debuff(d)
	elif drain != null and drain.source_name == HELD_DRAIN_SOURCE:
		debuff_mgr.remove_debuff(Debuff.DebuffType.DRAIN)

func _process_enchantment_cycles() -> void:
	var hand_changed = false
	for i in range(deck_manager.hand.size() - 1, -1, -1):
		var card := deck_manager.hand[i]
		if card.card_type != Card.CardType.ENCHANTMENT:
			continue
		card.cycles_in_hand += 1
		if card.cycles_in_hand >= 2:
			deck_manager.hand.remove_at(i)
			deck_manager.discard_pile.append(card)
			deck_manager.non_play_discard.emit(card)
			card.cycles_in_hand = 0
			hand_changed = true
			add_battle_log("%s faded away" % card.card_name, Color(0.2, 0.9, 0.8))
			print("[MAIN] Enchantment '%s' auto-discarded after 2 cycles" % card.card_name)
	if hand_changed:
		deck_manager.hand_updated.emit()

## Healthy Bliss's payload: heal ALL allies — every party member, not just
## the card holder (also what Lethal Recall replays).
func _healthy_bliss_heal(card: Card) -> void:
	# Poisoned Blood turns this heal card's sweep into damage too.
	var hb_bm := player.get_buff_manager()
	var hb_poisoned: bool = hb_bm != null and hb_bm.has_poisoned_blood()
	if hb_poisoned:
		hb_bm.consume_poisoned_blood()
		PlayerStats.heal_to_damage = true
	_healthy_bliss_sweep(card)
	PlayerStats.heal_to_damage = false

func _healthy_bliss_sweep(card: Card) -> void:
	var stats := player.get_stats()
	var base_amt: int = card.heal_amount
	var heal_amt = card.heal_amount
	if stats:
		# Blood Libation boosts the caster's performed heal ONCE for the sweep
		base_amt = stats.boost_performed_heal(card.heal_amount)
		heal_amt = stats.get_effective_heal_amount(base_amt)
	add_battle_log("Healthy Bliss heals all allies for %d!" % heal_amt, Color(0.4, 1.0, 0.5))
	for ally in _all_allies():
		if not is_instance_valid(ally):
			continue
		var ally_stats = ally.get_stats()
		if ally_stats:
			# heal() adds the INT / healing bonus itself — passing the already
			# boosted amount counted it twice ("heal all allies for 10").
			ally_stats.heal(base_amt, ally != player, true)
	for summon in _all_summons():
		summon.heal(heal_amt)

func _process_healthy_bliss_cards() -> void:
	## The single Healthy Bliss implementation: after 4 cycles (20 tempo) in
	## hand, heal every party member (stat-scaled) and discard the card.
	## cycles_in_hand resets on draw, so a reshuffled copy works again.
	var decks := [deck_manager]
	if is_multiplayer and _p1_deck_manager and _p2_deck_manager:
		decks = [_p1_deck_manager, _p2_deck_manager]
	for dmgr in decks:
		if not dmgr:
			continue
		var hand_changed = false
		for i in range(dmgr.hand.size() - 1, -1, -1):
			var card = dmgr.hand[i]
			if card.card_id != "healthy_bliss":
				continue
			card.cycles_in_hand += 1
			if card.cycles_in_hand >= 4 and dmgr.fire_reaction(card):  # 4 cycles = 20 tempo
				# fire_reaction already moved the card to the discard pile.
				card.cycles_in_hand = 0
				_fire_instant_site_effect(card, {})
				hand_changed = true
				print("[MAIN] Healthy Bliss triggered after 20 tempo in hand")
		if hand_changed:
			dmgr.hand_updated.emit()

## Sky Fall: "In 10 tempo, it lands". Counted on raw tempo (like every other
## "in N tempo" card delay): stepped 5 at a time on the cycle, the arrow came
## down anywhere from 5 to 10 tempo after the shot depending on where in the
## cycle it was loosed.
func _process_pending_sky_falls(amount: int) -> void:
	for i in range(pending_sky_falls.size() - 1, -1, -1):
		var sf = pending_sky_falls[i]
		sf.tempo_remaining -= amount
		if sf.tempo_remaining <= 0:
			# Arrow lands! Damage whatever stands on the designated square.
			var enemies_hit := enemy_spawner.get_enemies_in_radius(sf.position, 0.5)
			for enemy in enemies_hit:
				enemy.take_damage(sf.damage, true)
			pending_sky_falls.remove_at(i)
			print("[MAIN] Sky Fall landed at %s! Hit %d enemies for %d damage" % [sf.position, enemies_hit.size(), sf.damage])
		else:
			print("[MAIN] Sky Fall: %d tempo until landing at %s" % [sf.tempo_remaining, sf.position])

## Run `callback` after `tempo_delay` global tempo elapses. The caller captures
## any needed references (player, deck) so the effect resolves on the right
## target even if control has switched in the meantime.
#endregion
#region DELAYED EFFECT SCHEDULER
func schedule_delayed_effect(tempo_delay: int, callback: Callable, label: String = "") -> void:
	_delayed_effects.append({"remaining": tempo_delay, "callback": callback, "label": label})

func _process_delayed_effects(amount: int) -> void:
	for i in range(_delayed_effects.size() - 1, -1, -1):
		var d = _delayed_effects[i]
		d.remaining -= amount
		if d.remaining <= 0:
			_delayed_effects.remove_at(i)
			if d.callback.is_valid():
				d.callback.call()

## Map a player character to its own DeckManager (co-op aware).
func _deck_for_player(p) -> DeckManager:
	if is_multiplayer:
		if p == _p2_player:
			return _p2_deck_manager
		if p == _p1_player:
			return _p1_deck_manager
	return deck_manager

## Add `delta` tempo (clamped at 0) to `count` random cards in a deck's hand.
func _adjust_random_hand_tempo(deck, count: int, delta: int) -> void:
	if not deck or deck.hand.is_empty():
		return
	var cards: Array = deck.hand.duplicate()
	cards.shuffle()
	for i in range(min(count, cards.size())):
		# An in-hand delta (ends when the card is played or discarded), never a
		# permanent rewrite of the deck's costs.
		cards[i].temp_hand_tempo_reduction -= delta
	deck.hand_updated.emit()

# --- Delayed card-effect handlers (scheduled via schedule_delayed_effect) ---

func _spark_delayed(deck) -> void:
	_adjust_random_hand_tempo(deck, 2, 2)
	add_battle_log("Spark: +2 tempo to 2 random cards", Color(0.7, 0.85, 1.0))

func _patience_delayed(deck) -> void:
	if deck:
		for i in range(3):
			deck.draw_card()
	add_battle_log("Patience: drew 3 cards", Color(0.5, 0.9, 0.5))

func _adrenaline_delayed(deck) -> void:
	# +3 and +2 land on two DIFFERENT random cards (either may be one that
	# had its tempo cut). One card in hand takes only the +3.
	if not deck or deck.hand.is_empty():
		return
	var ad_cards: Array = deck.hand.duplicate()
	ad_cards.shuffle()
	ad_cards[0].temp_hand_tempo_reduction -= 3
	if ad_cards.size() > 1:
		ad_cards[1].temp_hand_tempo_reduction -= 2
	deck.hand_updated.emit()
	add_battle_log("Adrenaline Shot wears off: +tempo to the target's cards", Color(1.0, 0.7, 0.5))

func _vines_tick(en, dmg: int) -> void:
	if is_instance_valid(en) and not en.is_dead and en.has_method("take_damage"):
		en.take_damage(dmg, true)

func _try_this_revert(tt_stats) -> void:
	if is_instance_valid(tt_stats):
		tt_stats.max_mana = max(10, tt_stats.max_mana - 30)
		tt_stats.adjust_temp_hand(-2)

func _stun_nearest_enemy(within: float) -> void:
	## Stun the closest living enemy within `within` tiles of the player.
	if not enemy_spawner:
		return
	var nearest = null
	var best := INF
	for en in enemy_spawner.get_living_enemies():
		var d := player.position.distance_to(en.position)
		if d <= within and d < best:
			best = d
			nearest = en
	if nearest and nearest.has_method("apply_stun"):
		nearest.apply_stun()
		add_battle_log("Vengeful Shield: stunned %s!" % nearest.enemy_name, Color(1.0, 1.0, 0.3))

func _harness_lightning_tick() -> void:
	## Harness Lightning orb: zap a random living enemy within 3 tiles for 4.
	if not enemy_spawner or not grid_manager:
		return
	# "within 3 spaces": grid steps, like every other "within N" (not a 3D
	# world distance, which cut diagonals and height short).
	var victim = _random_enemy_within(3)
	if victim:
		# 4 base, through the INT spell pipeline.
		var hl_stats := player.get_stats()
		var hl_dmg: int = hl_stats.get_effective_spell_damage(4) if hl_stats else 4
		victim.take_damage(hl_dmg, true)

func _cryonics_heal(p, poisoned: bool = false) -> void:
	if is_instance_valid(p) and p.get_stats():
		PlayerStats.heal_to_damage = poisoned  # cast under Poisoned Blood: the thaw hurts
		p.get_stats().heal(3)
		PlayerStats.heal_to_damage = false

func _cryonics_end(p) -> void:
	if is_instance_valid(p):
		p.untargetable = false
		CryonicsIceFX.thaw(p)
		add_battle_log("The ice melts — ally can act again.", Color(0.6, 0.85, 1.0))

## Friendship: link both players' stats so heals are shared and incoming damage
## is split 50/50 (handled inside PlayerStats.heal/take_damage on pre-modifier
## amounts, so each side applies its own amplification/penalty).
const FRIENDSHIP_TEMPO := 5  # the bond's timer
const FRIENDSHIP_SECOND_RANGE := 10  # the second ally may stand within 10
var _friendship_pair: Array = []  # the two linked allies (Player nodes)

func _link_friendship(a = null, b = null) -> void:
	if a == null or b == null:
		a = _p1_player
		b = _p2_player
	if _friendship_linked:
		_unlink_friendship()
	var s1 = a.get_stats() if a else null
	var s2 = b.get_stats() if b else null
	if s1 == null or s2 == null:
		return
	_friendship_linked = true
	_friendship_pair = [a, b]
	s1.friendship_partner = s2
	s1.friendship_partner_debuff = b.get_debuff_manager()
	s1.friendship_partner_buff = b.get_buff_manager()
	s2.friendship_partner = s1
	s2.friendship_partner_debuff = a.get_debuff_manager()
	s2.friendship_partner_buff = a.get_buff_manager()
	schedule_delayed_effect(FRIENDSHIP_TEMPO, _unlink_friendship, "friendship")

func _unlink_friendship() -> void:
	if not _friendship_linked:
		return
	_friendship_linked = false
	for p in _friendship_pair:
		if p == null or not is_instance_valid(p):
			continue
		var s = p.get_stats()
		if s:
			s.friendship_partner = null
			s.friendship_partner_debuff = null
			s.friendship_partner_buff = null
	_friendship_pair = []
	add_battle_log("Friendship fades.", Color(0.8, 0.6, 0.9))

func _ally_display_name(a) -> String:
	if a == null or not is_instance_valid(a):
		return "?"
	var st = a.get_stats() if a.has_method("get_stats") else null
	if st and st.character_data:
		return st.character_data.character_name
	return str(a.name)

## A small list-of-names picker: on_pick(index) with the chosen row. One
## option resolves at once.
## Invisibility's draw (designer rule): whenever the player enters
## invisibility they look at the top card of the draw pile and may draw it;
## if they do, they must discard a separate card. With a full hand the
## discard comes first so the draw can land; with no other card in hand
## there is nothing separate to discard and the draw stands alone.
func _on_player_entered_invisibility() -> void:
	if deck_manager == null:
		return
	# Like every draw: an empty draw pile takes the whole discard back first.
	if deck_manager.draw_pile.is_empty():
		deck_manager.shuffle_discard_into_draw()
	if deck_manager.draw_pile.is_empty():
		return
	if deck_manager.debuff_manager and deck_manager.debuff_manager.has_method("is_lost") and deck_manager.debuff_manager.is_lost():
		return
	var top: Card = deck_manager.draw_pile.back()
	print("[MAIN] Invisibility draw offered: top card %s (hand %d/%d)" % [top.card_name, deck_manager.hand.size(), deck_manager.get_hand_cap()])
	add_battle_log("Invisibility: the top card is %s" % top.card_name, Color(0.8, 0.4, 0.9))
	_show_choice_picker("Invisibility: the top card is %s. Draw it? (then discard another card)" % top.card_name,
		["Draw %s" % top.card_name, "Leave it"], func(i: int):
			print("[MAIN] Invisibility draw: %s" % ("draw" if i == 0 else "leave it"))
			if i == 0:
				_invisibility_draw(top))

func _invisibility_draw(top: Card) -> void:
	var dm := deck_manager
	if dm.hand.size() >= dm.get_hand_cap():
		show_hand_card_picker("Invisibility: discard a card to draw %s" % top.card_name, func(c):
			if c != null:
				dm.discard_card_from_hand(c)
				print("[MAIN] Invisibility draw: discarded %s (full hand)" % c.card_name)
				add_battle_log("Invisibility: discarded %s" % c.card_name, Color(0.8, 0.4, 0.9))
			_invisibility_finish_draw(top, null))
	else:
		_invisibility_finish_draw(top, top)

func _invisibility_finish_draw(top: Card, then_discard_excluding: Card) -> void:
	var dm := deck_manager
	if dm.draw_pile.is_empty() or dm.draw_pile.back() != top:
		return
	var drawn: Card = dm.draw_card()
	if drawn == null:
		return
	add_battle_log("Invisibility: drew %s" % drawn.card_name, Color(0.8, 0.4, 0.9))
	dm.hand_updated.emit()
	if then_discard_excluding == null:
		return
	var others := 0
	for c in dm.hand:
		if c != drawn:
			others += 1
	if others == 0:
		return
	_invisibility_forced_discard(drawn)

## The discard that pays for the draw is not optional: Cancel re-opens the
## picker instead of letting the player keep the card for free.
func _invisibility_forced_discard(drawn: Card) -> void:
	var dm := deck_manager
	show_hand_card_picker("Invisibility: discard a card (not %s)" % drawn.card_name, func(c):
		if c != null:
			dm.discard_card_from_hand(c)
			print("[MAIN] Invisibility draw: discarded %s" % c.card_name)
			add_battle_log("Invisibility: discarded %s" % c.card_name, Color(0.8, 0.4, 0.9))
			dm.hand_updated.emit(), drawn,
		func(): _invisibility_forced_discard.call_deferred(drawn))

func _show_choice_picker(prompt: String, labels: Array, on_pick: Callable) -> void:
	if labels.is_empty():
		return
	if labels.size() == 1:
		on_pick.call(0)
		return
	var ui := $UI as CanvasLayer
	var overlay := ColorRect.new()
	overlay.name = "ChoicePicker"
	overlay.color = Color(0.0, 0.0, 0.0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	ui.add_child(overlay)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.12, 0.13, 0.18, 1.0)
	pstyle.set_border_width_all(2)
	pstyle.border_color = Color(0.4, 0.6, 0.5)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", pstyle)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	overlay.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(280, 0)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = prompt
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 1.0, 0.8))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	for i in range(labels.size()):
		var b := Button.new()
		b.text = str(labels[i])
		b.custom_minimum_size = Vector2(260, 36)
		b.pressed.connect(func():
			overlay.queue_free()
			on_pick.call(i))
		vbox.add_child(b)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(260, 32)
	cancel.pressed.connect(func(): overlay.queue_free())
	vbox.add_child(cancel)

## A Snowball's Chance: five snowballs leave the caster's square together and
## fan forward in a cone, each flying to its OWN end square up to 5 away
## (they may share squares on the way). A snowball stops at the first enemy
## it hits — dealing 4 (INT-scaled) — or at a wall. Returns the enemies hit.
const SNOWBALL_RANGE := 5
const SNOWBALL_DAMAGE := 4
const SNOWBALL_SPREAD_DEG := [-40.0, -20.0, 0.0, 20.0, 40.0]

func _throw_snowballs(direction: Vector3) -> Array:
	var hits: Array = []
	if direction.length() < 0.01:
		return hits
	var stats := player.get_stats()
	var dmg: int = stats.get_effective_spell_damage(SNOWBALL_DAMAGE) if stats else SNOWBALL_DAMAGE
	var start: Vector2i = grid_manager.world_to_grid(player.position)
	# Pick five distinct end squares across the cone.
	var ends: Array = []
	for deg in SNOWBALL_SPREAD_DEG:
		var d: Vector3 = direction.rotated(Vector3.UP, deg_to_rad(deg))
		var cell: Vector2i = grid_manager.world_to_grid(player.position + d * SNOWBALL_RANGE * grid_manager.grid_size)
		var tries := 0
		while (cell in ends or cell == start) and tries < 8:
			# Nudge a duplicate sideways so every snowball ends in its own square.
			var side := Vector3(-d.z, 0, d.x).normalized() * (1 if tries % 2 == 0 else -1) * (tries / 2 + 1)
			cell = grid_manager.world_to_grid(player.position + d * SNOWBALL_RANGE * grid_manager.grid_size + side)
			tries += 1
		ends.append(cell)
	for end_cell in ends:
		var steps: int = maxi(absi(end_cell.x - start.x), absi(end_cell.y - start.y))
		for i in range(1, steps + 1):
			var t := float(i) / float(steps)
			var c := Vector2i(roundi(lerpf(start.x, end_cell.x, t)), roundi(lerpf(start.y, end_cell.y, t)))
			if c in player.blocked_tiles:
				break
			var victim: Enemy = null
			for en in enemy_spawner.get_living_enemies():
				if grid_manager.world_to_grid(en.position) == c:
					victim = en
					break
			if victim:
				victim.take_damage(dmg, true)
				if not victim in hits:
					hits.append(victim)
				break  # a snowball that deals damage is gone
	add_battle_log("Snowballs! %d hit%s for %d each" % [hits.size(), "" if hits.size() == 1 else "s", dmg], Color(0.8, 0.9, 1.0))
	return hits

## Misery Loves Company: if armed, spread every debuff on the player and on
## any hit enemy across all the hit enemies, topping each up to the highest
## stack (or longest timer) seen. Wired into every AOE attack. Consumes the arm.
## Misery spreads the highest value: a target ends with at least the top,
## never more.
## [enemy apply_debuff key, enemy field, true = apply_debuff ADDS (stacks and
## the additive timers Disarm, Root, Curse) / false = it keeps the longer timer]
const MISERY_KINDS := [
	["burn", "burn_stacks", true], ["poison", "poison_stacks", true],
	["shock", "shock_stacks", true], ["cold", "cold_stacks", true],
	["bleed", "bleed_stacks", true], ["vulnerable", "vulnerable_stacks", true],
	["weaken", "weaken_stacks", true], ["slow", "slow_stacks", true],
	["disarmed", "disarmed_tempo", true], ["root", "rooted_tempo", true],
	["cursed", "cursed_tempo", true],
	["stun", "stun_tempo", false], ["silenced", "silenced_tempo", false],
	["marked", "marked_tempo", false],
]

func _apply_misery_spread(hit_enemies: Array) -> void:
	if not _misery_active or hit_enemies.is_empty():
		return
	_misery_active = false
	var maxv := {}
	for k in MISERY_KINDS:
		maxv[k[0]] = 0
	for en in hit_enemies:
		if not is_instance_valid(en):
			continue
		for k in MISERY_KINDS:
			var v = en.get(k[1])
			if v != null and int(v) > maxv[k[0]]:
				maxv[k[0]] = int(v)
	# The caster's own debuffs join the pool (stack counts, or the timer left).
	var pdm := player.get_debuff_manager()
	if pdm:
		var pmap := {
			Debuff.DebuffType.BURN: "burn", Debuff.DebuffType.POISON: "poison",
			Debuff.DebuffType.SHOCKED: "shock", Debuff.DebuffType.COLD: "cold",
			Debuff.DebuffType.BLEED: "bleed", Debuff.DebuffType.VULNERABLE: "vulnerable",
			Debuff.DebuffType.WEAKENED: "weaken", Debuff.DebuffType.SLOWED: "slow",
			Debuff.DebuffType.STUN: "stun", Debuff.DebuffType.SILENCE: "silenced",
			Debuff.DebuffType.DISARM: "disarmed", Debuff.DebuffType.ROOTED: "root",
			Debuff.DebuffType.CURSED: "cursed",
		}
		for d in pdm.debuffs:
			if not pmap.has(d.debuff_type):
				continue
			var key: String = pmap[d.debuff_type]
			var amount: int = d.value
			if key in ["stun", "silenced", "disarmed", "root", "cursed"]:
				amount = d.duration if d.duration > 0 else maxi(1, d.value) * 5
			if amount > maxv.get(key, 0):
				maxv[key] = amount
	for en in hit_enemies:
		if not is_instance_valid(en) or not en.has_method("apply_debuff"):
			continue
		for k in MISERY_KINDS:
			var top: int = maxv[k[0]]
			if top <= 0:
				continue
			var cur = en.get(k[1])
			cur = int(cur) if cur != null else 0
			if cur >= top:
				continue
			# Additive keys get only the gap; max-timer keys get the top.
			en.apply_debuff(k[0], top - cur if k[2] else top)
			# apply_debuff adds the sphere amps (Stun, Silence, Disarm, Root,
			# Shock) on its own, but the top already carries the amp of the
			# hit that set it — spreading it must not count that twice.
			var now = en.get(k[1])
			if now != null and int(now) > top:
				en.set(k[1], top)
	add_battle_log("Misery spread debuffs across %d enemies!" % hit_enemies.size(), Color(0.85, 0.5, 0.95))
	print("[MAIN] Misery Loves Company spread: %s" % str(maxv))

func _succumb_phase1(caster) -> void:
	if is_instance_valid(caster) and caster.get_stats():
		caster.get_stats().take_damage(10)
		add_battle_log("Succumb: took 10 damage", Color(1.0, 0.45, 0.45))

func _succumb_phase2(caster) -> void:
	if not is_instance_valid(caster):
		return
	if caster.get_stats():
		caster.get_stats().take_damage(10)
	var bm = caster.get_buff_manager()
	if bm and bm.debuff_manager:
		bm.debuff_manager.apply_debuff(Debuff.create(Debuff.DebuffType.CUFFED, 1, 10))
		bm.debuff_manager.apply_debuff(Debuff.create(Debuff.DebuffType.DRAIN, 1, 10))
		bm.debuff_manager.apply_debuff(Debuff.create(Debuff.DebuffType.DISARM, 1, 10))
	add_battle_log("Succumb: took 10 more damage; cuffed, drained, disarmed", Color(1.0, 0.3, 0.3))


func _process_pending_absorb_essences(amount: int = 5) -> void:
	for i in range(pending_absorb_essences.size() - 1, -1, -1):
		var ae = pending_absorb_essences[i]
		ae.tempo_remaining -= amount
		if ae.tempo_remaining <= 0:
			# Create Energy Ball card and add to hand
			var energy_ball := Card.create_by_id("energy_ball")
			energy_ball.damage = ae.total_damage
			energy_ball.base_damage = ae.total_damage
			deck_manager.hand.append(energy_ball)
			deck_manager.hand_updated.emit()
			pending_absorb_essences.remove_at(i)
			add_battle_log("Energy Ball obtained! (%d damage)" % ae.total_damage, Color(0.5, 0.8, 1.0))
			print("[MAIN] Absorb Essence: Energy Ball created with %d damage!" % ae.total_damage)
		else:
			print("[MAIN] Absorb Essence: %d tempo until Energy Ball" % ae.tempo_remaining)

## Glut counts down with every tempo (designer, 2026-11-12), so "Glut 10"
## is 10 tempo whenever in the cycle it lands. It once fell 5 per cycle
## start, which cut a Glut short by up to 4 tempo.
func _process_glut_countdown(amount: int = 1) -> void:
	if glut_tempo_remaining > 0 and amount > 0:
		# Glutton's Cleaver: each tempo of the Glut also ticks the
		# attack-speed counter (a counter tick, not a real attack).
		var gc_inv = player.get_inventory() if player else null
		if gc_inv and "equipped_weapons" in gc_inv and player.get_stats():
			for gc_w in gc_inv.equipped_weapons:
				if gc_w != null and gc_w.glut_ticks_attack_counter:
					for _gc_i in range(mini(amount, glut_tempo_remaining)):
						player.get_stats().register_attack(false)
					break
		glut_tempo_remaining -= amount
		if glut_tempo_remaining <= 0:
			glut_tempo_remaining = 0
			add_battle_log("Glut expired! You can play cards again.", Color(0.4, 1.0, 0.5))
			print("[MAIN] Glut expired!")
		else:
			print("[MAIN] Glut: %d tempo remaining" % glut_tempo_remaining)
#endregion
#region TEMPO & DECK DISPLAYS
func _reroll_card_rng() -> void:
	var enemies := enemy_spawner.get_living_enemies()
	# The armed Loaded Die / House Money boost survives the 15-tempo reroll.
	var chance_boost := player.get_stats().get_chance_boost() + player.get_stats().next_odds_boost
	var any_outcome_changed = false

	for card in deck_manager.hand:
		if card.has_chance_effect():
			if card.should_reroll_rng(tempo_manager.global_tempo):
				var old_index := card.rng_selected_index
				card.roll_rng(enemies, chance_boost)
				card.rng_roll_tempo = tempo_manager.global_tempo
				if card.rng_selected_index != old_index:
					any_outcome_changed = true

	# A Mage's Favor: reroll outcome changed → add Magic Barrier to hand
	if any_outcome_changed:
		progression_triggers._trigger_skill_tree_jeremy_on_rng_reroll()

	# Update chance displays on existing card UIs
	for child in hand_container.get_children():
		if child is CardUI:
			child.update_chance_display()
	
func _on_tempo_changed(current: int, threshold: int) -> void:
	update_tempo_display()
	_update_mana_regen_indicator()
	# Keep the "refills in N tempo" tooltips on the point pools current.
	_update_flash_button()
	_update_brain_button()

func update_tempo_display() -> void:
	if tempo_label:
		tempo_label.text = "Tempo: %d/%d" % [tempo_manager.get_tempo(), tempo_manager.get_threshold()]
	if tempo_bar:
		tempo_bar.max_value = tempo_manager.get_threshold()
		tempo_bar.value = tempo_manager.get_tempo()
func update_deck_info() -> void:
	_update_draw_label()
	if discard_label:
		discard_label.text = "%d" % deck_manager.get_discard_pile_size()
	if _discard_pile_btn:
		_discard_pile_btn.tooltip_text = "Discard pile: %d card(s)" % deck_manager.get_discard_pile_size()
	if jailed_icon:
		jailed_icon.set_cards(deck_manager.jail_pile)
	_maintained_list.refresh()
	_pile_popup.refresh_if_open()

func _update_draw_label() -> void:
	var tempo_until := draw_timer.get_tempo_until_draw()
	if draw_label:
		# The small number is how many tempo until the next draw.
		draw_label.text = "%d" % int(tempo_until)
	if _draw_count_label:
		_draw_count_label.text = "%d" % deck_manager.get_draw_pile_size()
	if _draw_pile_btn:
		_draw_pile_btn.tooltip_text = "Draw pile: %d card(s)\nNext draw in %d tempo" % [deck_manager.get_draw_pile_size(), int(tempo_until)]
	if _hand_info_popup and _hand_info_popup.visible:
		_refresh_hand_info_popup()

#endregion
#region HAND INFO POPUP
func _toggle_hand_info_popup() -> void:
	if not _hand_info_popup:
		return
	if _hand_info_popup.visible:
		_hand_info_popup.visible = false
		return
	_refresh_hand_info_popup()
	_hand_info_popup.visible = true
	# Open to the right of the ⓘ button, clamped onto the screen.
	await get_tree().process_frame  # let the panel size itself to fresh content
	if not _hand_info_popup.visible:
		return
	var btn_rect := _hand_info_btn.get_global_rect()
	var pos := btn_rect.position + Vector2(btn_rect.size.x + 8, -_hand_info_popup.size.y / 2.0)
	var screen := get_viewport().get_visible_rect().size
	pos.x = clampf(pos.x, 8.0, screen.x - _hand_info_popup.size.x - 8.0)
	pos.y = clampf(pos.y, 8.0, screen.y - _hand_info_popup.size.y - 8.0)
	_hand_info_popup.global_position = pos

func _refresh_hand_info_popup() -> void:
	if not _hand_info_vbox:
		return
	for child in _hand_info_vbox.get_children():
		child.queue_free()

	var stats := player.get_stats() if player else null
	var max_hand := stats.hand_size if stats else 0
	var current_hand := deck_manager.hand.size() if deck_manager else 0

	var title := Label.new()
	title.text = "Hand"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.45, 0.7, 1.0))
	_hand_info_vbox.add_child(title)

	var size_line := Label.new()
	size_line.text = "Current hand: %d / %d max" % [current_hand, max_hand]
	size_line.add_theme_font_size_override("font_size", 12)
	var over_max := current_hand > max_hand
	size_line.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3) if over_max else Color(0.85, 0.85, 0.9))
	_hand_info_vbox.add_child(size_line)

	var overflow_title := Label.new()
	overflow_title.text = "Overflow effects:"
	overflow_title.add_theme_font_size_override("font_size", 12)
	overflow_title.add_theme_color_override("font_color", Color(0.8, 0.8, 0.9))
	_hand_info_vbox.add_child(overflow_title)

	var effects: Array = overflow_manager.overflow_effects if overflow_manager else []
	if effects.is_empty():
		var none := Label.new()
		none.text = "  None active"
		none.add_theme_font_size_override("font_size", 11)
		none.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
		_hand_info_vbox.add_child(none)
	else:
		for effect in effects:
			var line := Label.new()
			var source := " — %s" % effect.source_name if effect.source_name != "" else ""
			line.text = "  %s%s" % [effect.get_display_text(), source]
			line.add_theme_font_size_override("font_size", 11)
			line.add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
			_hand_info_vbox.add_child(line)

## The predictable damage a basic attack would deal right now: baseline + STR
## (via get_effective_physical_damage) + Weighted Strikes. Transient bonuses
## (dex proc stores, Strengthen, crits) are excluded — they resolve on swing.
func _get_basic_attack_display_damage() -> int:
	var stats := player.get_stats()
	var damage: int = stats.get_basic_attack_damage()
	if stats.keystone_str_weight_basic:
		var inv := player.get_inventory()
		if inv:
			damage += inv.get_single_hand_weight_damage_bonus()
	return damage

## Armor Chopper: the auto attack (a melee attack) shreds extra enemy armor.
func _basic_attack_armor_shred(target) -> void:
	var stats := player.get_stats() if player else null
	if not stats or stats.equipment_armor_shred <= 0 or target == null or not is_instance_valid(target):
		return
	if _basic_attack_is_ranged():
		return  # a bow's shot is not a melee attack
	if "current_armor" in target and target.current_armor > 0:
		target.current_armor = max(0, target.current_armor - stats.equipment_armor_shred)
		if target.has_method("_update_armor_bar"):
			target._update_armor_bar()
		print("[MAIN] Armor Chopper: auto attack shredded %d armor" % stats.equipment_armor_shred)

## Auto attack reach in tiles: 5 with a bow; in melee the next tile, plus
## Reach from equipment (the Spartan Spear with a shield: +1) — the auto
## attack is a melee attack like the cards, which already read it
## (designer, 2026-12-14: Reach on items did not reach the auto attack).
func _basic_attack_reach() -> int:
	if _basic_attack_is_ranged():
		return 5
	var st := player.get_stats() if player else null
	return 1 + (int(st.equipment_melee_reach) if st else 0)

## A bow's shot, not a melee swing.
func _basic_attack_is_ranged() -> bool:
	var inv := player.get_inventory() if player else null
	return inv != null and inv.holds_ranged_weapon()

## Auto attack tempo: 5, plus the Attack card's ranged penalty with a bow.
func _basic_attack_tempo() -> int:
	var inv := player.get_inventory() if player else null
	if inv and inv.holds_ranged_weapon():
		return 5 + Card.CONDITIONAL_RANGED_TEMPO_PENALTY
	return 5

## The auto attack's hover words (its Space keycap heads the window): damage,
## tempo, how to aim it, and the swings left until the attack speed proc.
func _attack_tooltip(tempo: int, reach: int, until_proc: int, proc_ready: bool) -> String:
	var lines: Array[String] = [
		"%d base + STR modifier damage. Costs %d tempo." % [PlayerStats.BASIC_ATTACK_BASE_DAMAGE, tempo],
		"Press Space or click, then click an enemy within %s." % ("melee range" if reach == 1 else "%d tiles (bow)" % reach),
	]
	if proc_ready:
		lines.append("Attack speed proc ready: this attack costs half tempo.")
	else:
		lines.append("%d until next attack speed proc" % until_proc)
	return "\n".join(lines)

func _update_attack_button_text() -> void:
	## Refreshes the auto attack button: the red damage number beside the
	## sword, the tempo cost / attacks-until-proc readout, and the proc glow.
	## Called on setup, gear changes, level-ups, procs, and every tempo step.
	if _attack_button and player and is_instance_valid(player) and player.get_stats() and deck_manager:
		var proc_count := player.get_stats().get_attacks_until_proc()
		var proc_active := deck_manager.next_attack_half_tempo

		if _attack_damage_label:
			_attack_damage_label.text = str(_get_basic_attack_display_damage())
		var base_tempo := _basic_attack_tempo()
		if proc_active:
			var proc_tempo = base_tempo / 2  # Halved
			var btn_inv := player.get_inventory()
			if btn_inv and btn_inv.has_pocket_knife_equipped():
				proc_tempo = maxi(0, proc_tempo - 2)
			_attack_tempo_label.text = "%dT (PROC)" % proc_tempo
		else:
			_attack_tempo_label.text = "%dT (%d)" % [base_tempo, proc_count]
		if _attack_button:
			var reach := _basic_attack_reach()
			_attack_button.tooltip_text = "Auto attack [~]: %d base + STR modifier damage. Costs %d tempo. Press ~ or click, then click an enemy within %s." % [
				PlayerStats.BASIC_ATTACK_BASE_DAMAGE, base_tempo,
				("%d tiles (bow)" % reach) if _basic_attack_is_ranged() else ("melee range" if reach == 1 else "%d tiles (Reach)" % reach)]

		# Glow red when the dex proc is active (next attack benefits from it):
		# the stone face under a hot red cast.
		if proc_active:
			_attack_button.add_theme_stylebox_override("normal", _hud_face("attack_slim", Color(1.55, 0.62, 0.55)))
			_attack_button.add_theme_stylebox_override("hover", _hud_face("attack_slim", Color(1.75, 0.75, 0.65)))
			if _attack_tempo_label:
				_attack_tempo_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.85))
		else:
			# Back to the plain stone face.
			_attack_button.add_theme_stylebox_override("normal", _hud_face("attack_slim"))
			_attack_button.add_theme_stylebox_override("hover", _hud_face("attack_slim", Color(1.22, 1.22, 1.12)))
			if _attack_tempo_label:
				_attack_tempo_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))

func update_peaked_display() -> void:
	if not peaked_label:
		return
	# Brain-point peeks reveal the top N draw-pile cards.
	var names: Array[String] = []
	for c in deck_manager.get_brain_peeked_cards():
		names.append(c.card_name)
	if names.is_empty():
		peaked_label.visible = false
	else:
		peaked_label.text = "NEXT: %s" % " → ".join(names)
		peaked_label.visible = true

# ---- The chosen card, up close -------------------------------------------
## Right-clicking a card in hand shows it big beside the battlefield
## (designer, 2026-10-31; selecting a card, by click or key, no longer does):
## a full-size face at CLOSEUP_SCALE in the open strip left of the map,
## between the stat bars and the action buttons, so its text reads while the
## field stays clear. It never takes the mouse. Right-clicking it again, or
## anywhere off the hand, or Esc puts it away; so does the card leaving the
## hand (played, discarded, swapped).
const CLOSEUP_SCALE := 1.75
var _closeup: Control = null
var _closeup_card: Card = null
var _closeup_pick: Card = null   # the card right-clicked for a close look

## A right-click on the hand: the card under the mouse up close (or put away
## if it is already). True when the click was the hand's.
func _hand_right_click() -> bool:
	var i := _current_hand_hover_index
	if i < 0 or i >= _hand_groups.size():
		return false
	var card: Card = _hand_groups[i].get("rep")
	_closeup_pick = null if card == _closeup_pick else card
	return true

func _update_card_closeup() -> void:
	var want: Card = _closeup_pick
	if want != null and (deck_manager == null or not want in deck_manager.hand):
		want = null
		_closeup_pick = null
	if want == _closeup_card:
		return
	_closeup_card = want
	if _closeup and is_instance_valid(_closeup):
		_closeup.queue_free()
	_closeup = null
	if want == null:
		return
	var holder := Control.new()
	holder.name = "CardCloseup"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.z_index = 50
	holder.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	var w := CardUI.CARD_W * CLOSEUP_SCALE
	var h := CardUI.CARD_H * CLOSEUP_SCALE
	holder.offset_left = 18.0
	holder.offset_right = 18.0 + w
	holder.offset_top = -h * 0.5 - 40.0     # between the stat bars and the action buttons
	holder.offset_bottom = h * 0.5 - 40.0
	($UI as CanvasLayer).add_child(holder)
	var face: CardUI = CardUIScene.instantiate()
	face.scale = Vector2(CLOSEUP_SCALE, CLOSEUP_SCALE)
	holder.add_child(face)
	face.setup(want, deck_manager.hand.find(want), player.get_debuff_manager() if player else null)
	# A hand card scales about its bottom centre (the fan); this one grows
	# from its corner to fill the holder.
	face.pivot_offset = Vector2.ZERO
	face.position = Vector2.ZERO
	_ignore_mouse_tree(face)
	var kb = face.get_node_or_null("Panel/KeybindBadge")
	if kb:
		kb.visible = false
	# Its keywords beside it, ending with the kinds of item it slots into
	# (designer, 2026-12-09), as the inventory shows a card.
	var kw := KeywordWindow.for_card(want)
	if kw:
		kw.name = "CloseupKeywords"
		kw.z_index = 0
		holder.add_child(kw)
		kw.position = Vector2(w + 10.0, 0.0)
		_ignore_mouse_tree(kw)
	# Fade in, so it reads as the card lifted up to the eye.
	holder.modulate.a = 0.0
	holder.create_tween().tween_property(holder, "modulate:a", 1.0, 0.12)
	_closeup = holder

func _ignore_mouse_tree(n: Node) -> void:
	if n is Control:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore_mouse_tree(c)

func update_card_highlights() -> void:
	# Highlight the stack that contains the selected card.
	var sel_card: Card = null
	if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size():
		sel_card = deck_manager.hand[selected_card_index]
	for g in _hand_groups:
		var card_ui = g["card_ui"]
		if card_ui and is_instance_valid(card_ui):
			card_ui.set_selected(sel_card != null and sel_card in g["cards"])

#endregion
#region CARD SELECTION & TARGETING
func _aoe_follows_cursor(card: Card) -> bool:
	## True for AOE cards whose area is placed at the clicked tile (a circle
	## with point targeting: Fireball, Poison Bomb, Heroic Leap's landing…).
	## Player-origin shapes — lines, cones, and self / all-nearby bursts —
	## return false so their indicator stays on the player.
	return card.is_aoe and card.aoe_shape == "circle" and "point" in card.target_types

func select_card(index: int) -> void:
	# Selecting a card disarms a pending basic attack or armed gauntlet skill —
	# one targeting mode at a time.
	_set_basic_attack_pending(false)
	_pending_gauntlet_skill = null
	if index < 0 or index >= deck_manager.hand.size():
		selected_card_index = -1
		if aoe_indicator:
			aoe_indicator.hide_indicator()
		if range_indicator:
			range_indicator.hide_range()
		update_card_highlights()
		return

	var blocked_why: String = deck_manager.hand[index].world_block_reason()
	if blocked_why != "":
		add_battle_log("%s — %s" % [deck_manager.hand[index].card_name, blocked_why], Color(1.0, 0.6, 0.4))
		selected_card_index = -1
		update_card_highlights()
		return

	selected_card_index = index
	update_card_highlights()

	# Show AOE indicator if applicable
	var card := deck_manager.hand[selected_card_index]
	if card.card_id == "peshtigos_kiss":
		card.aoe_range = _peshtigo_radius()
	if card.is_aoe and aoe_indicator:
		aoe_indicator.update_indicator(card.aoe_shape, card.aoe_range, card.aoe_inner_range)
		# The green centre dot marks a point burst's target tile.
		aoe_indicator.set_center_dot(_aoe_follows_cursor(card))
		# Only a circle that lands where you click sits at the cursor. Lines
		# and cones (Charge, Snowball's Chance, the piercing arrows) always
		# start from the player and merely aim at the cursor.
		if _aoe_follows_cursor(card):
			var mouse_pos := get_mouse_world_position()
			aoe_indicator.position = grid_manager.snap_to_grid(mouse_pos) if mouse_pos != Vector3.ZERO else player.position
		else:
			aoe_indicator.position = player.position
		aoe_indicator.show_indicator()

		# Update enemy RNG indicators
		var enemies := enemy_spawner.get_living_enemies()
		aoe_indicator.update_enemy_rng_indicators(enemies, card)
	elif aoe_indicator:
		aoe_indicator.hide_indicator()

	# Show range indicator for ranged / spell cards (not melee)
	if card.is_ranged and range_indicator and card.range_modifier >= Card.INFINITE_RANGE:
		# Reaches the whole field — a ring would just tint the map.
		range_indicator.hide_range()
		add_battle_log("%s selected — Range: anywhere" % card.card_name, Color(0.6, 0.85, 1.0))
	elif card.is_ranged and range_indicator:
		var effective_range = float(card.get_effective_range())
		# Include Tighten String bonus if active
		var buff_mgr := player.get_buff_manager() if player else null
		if buff_mgr and buff_mgr.tighten_string_charges > 0 and card.is_attack():
			effective_range += 6  # ranged ATTACKS, not spells
		# Include High Ground bonus if on pillar or elevated terrain (any
		# ranged offensive card)
		if card.is_offensive() and _is_on_high_ground(player.position):
			effective_range += 2
		# (Eagle Eye no longer grants range — it now deals range-scaled bonus
		# damage on ranged offensive cards.)
		var st_stats := player.get_stats()
		# Scouted: rank-scaled bonus range (2..6) on next attack after 3 consecutive hits
		if st_stats and st_stats.st_scouted_bonus_active and card.is_attack():
			effective_range += int(PassiveScaling.value("scouted", "range", st_stats.get_passive_level("scouted")))
		# Sphere grid "Range +X" nodes
		if st_stats and st_stats.sphere_bonus_range > 0:
			effective_range += st_stats.sphere_bonus_range
		# Helm on-self range (Dragon Skull/Monocle) + 20/20 maintain
		effective_range += _helm_range_bonus(card)
		range_indicator.position = player.position
		range_indicator.show_range(effective_range)
		add_battle_log("%s selected — Range: %d tiles" % [card.card_name, int(effective_range)], Color(0.6, 0.85, 1.0))
	elif card.is_aoe and card.aoe_shape == "circle" and not card.is_ranged and range_indicator:
		# A radius ring only makes sense for a circular burst; lines and cones
		# already draw their own reach from the player.
		# AOE spells centered on player — show the AOE range
		range_indicator.position = player.position
		range_indicator.show_range(card.aoe_range)
		add_battle_log("%s selected — Radius: %d tiles" % [card.card_name, int(card.aoe_range)], Color(0.7, 0.6, 1.0))
	elif range_indicator:
		range_indicator.hide_range()

#endregion
#region DAMAGE PREVIEW PIPELINE
func calculate_damage_preview(card: Card, target_enemy: Enemy) -> int:
	## The health damage a card would deal to a target enemy (what gets past
	## its armor). Returns 0 for non-damaging cards.
	return calculate_damage_preview_split(card, target_enemy)["health"]

func calculate_damage_preview_split(card: Card, target_enemy: Enemy, crit: bool = false) -> Dictionary:
	## Calculate the estimated damage a card would deal to a target enemy, split
	## into what its armor would take and what reaches health:
	## {"armor": int, "health": int}. Mirrors the damage pipeline without side
	## effects (no consuming buffs). Both 0 for non-damaging cards. `crit`
	## previews the hit as a crit (see preview_card_on_enemy).
	var none := {"armor": 0, "health": 0}
	if card == null or not target_enemy or not is_instance_valid(target_enemy) or target_enemy.is_dead:
		return none
	if not player.get_stats():
		return none
	var hits: Array = _preview_hits(card, target_enemy, crit)
	if hits.is_empty():
		return none
	var buff_mgr := player.get_buff_manager()
	# Enemy side, exactly as take_damage will run it: resistances, lowered
	# defense, Eat / Solemn Independence, Brace, the pending Premeditated
	# bonus, Marked, the Narashimha aura, Vulnerable, Jordan 1s, Armor Break
	# and armor. Cards that hand the enemy a raw number (Shield Slam, Huck,
	# God of Thunder...) call take_damage without a type: physical.
	var armor_break: bool = buff_mgr != null and buff_mgr.has_armor_break()
	var dtype: int = card.damage_type
	if card.card_id in PREVIEW_UNTYPED:
		dtype = DamageTypes.Type.PHYSICAL
	elif card.card_id == "chain_lightning":
		dtype = DamageTypes.Type.LIGHTNING
	# Each hit of a volley meets the armor the hits before it left.
	var out := {"armor": 0, "health": 0}
	var armor_before: int = target_enemy.current_armor
	for h in hits:
		if int(h) <= 0:
			continue
		var p: Dictionary = target_enemy.preview_player_hit(int(h), dtype, armor_break)
		out["armor"] += int(p["armor"])
		out["health"] += int(p["health"])
		target_enemy.current_armor = maxi(0, target_enemy.current_armor - int(p["armor"]))
	target_enemy.current_armor = armor_before
	return out

## Multi-hit cards: how many times they strike one target.
const PREVIEW_VOLLEYS := {"crash_from_the_sea": 4, "multishot": 3, "exhausted_assault": 3}

## The player-side damage of each hit the card would land on `target_enemy`
## (one entry for a single hit, several for a volley). The pre-rolled crit
## rides the first hit; Strengthen is spent a charge per hit.
func _preview_hits(card: Card, target_enemy: Enemy, crit: bool) -> Array:
	match card.card_id:
		"crash_from_the_sea", "multishot", "exhausted_assault":
			# Later hits roll their own crit: shown only when it is certain
			# (multishot adds 10% per arrow).
			var out: Array = []
			var bm := player.get_buff_manager()
			var step: int = 10 if card.card_id == "multishot" else 0
			for i in int(PREVIEW_VOLLEYS[card.card_id]):
				var c: bool = crit if i == 0 else (bm != null and bm.crit_chance(step * (i + 1), 1, 1) >= 100.0)
				out.append(_preview_roll(card, card.base_damage, false, c, target_enemy, i))
			return out
		"energizer":
			var first := _preview_player_damage(card, target_enemy, crit)
			var plain := _preview_player_damage(card, target_enemy, false) - _preview_strengthen(0)
			var out: Array = [first]
			for i in range(1, NewCardsF.ENERGIZER_HITS):
				out.append(plain + _preview_strengthen(i))
			return out
		"oops":
			# One rolled hit, repeated: the pre-rolled count (30% 5, 40% 3,
			# 30% 2); not rolled yet = the fewest.
			var hit := _preview_roll(card, card.base_damage, false, crit, target_enemy)
			var n := 2
			match card.rng_selected_index:
				0: n = 5
				1: n = 3
			var out: Array = []
			for i in n:
				out.append(hit)
			return out
		"worst_that_could_happen":
			var out: Array = [_preview_roll(card, 5, false, crit, target_enemy)]
			if card.rng_selected_index == 0:
				out.append(15)   # the pre-rolled +15 rider, its own raw hit
			return out
	var d := _preview_player_damage(card, target_enemy, crit)
	return [d] if d > 0 else []

## Strengthen on the i-th hit of a play: every timed Strengthen, and each
## charged one that still has a charge left by then.
func _preview_strengthen(hit_index: int) -> int:
	var bm := player.get_buff_manager()
	if bm == null:
		return 0
	var total := 0
	for st in bm.get_buffs(Buff.BuffType.STRENGTHEN):
		if st.charges <= 0 or st.charges > hit_index:
			total += st.value
	return total

## Cards main lands with a plain take_damage (no crit roll): physical.
const PREVIEW_UNTYPED := ["exposed_artery", "shield_slam", "huck", "god_of_thunder",
	"the_nibelung_curse", "choke", "parry", "worms_armageddon", "bouncing_shield"]
## Cards whose hit never rolls a crit.
const PREVIEW_NO_CRIT := ["exposed_artery", "shield_slam", "huck", "god_of_thunder",
	"the_nibelung_curse", "choke", "parry", "worms_armageddon", "bouncing_shield", "chain_lightning",
	"sprinkle_bomb", "balistic_arrow", "surrounding_ice", "ice_grenade"]

## Whether the card's hit rolls a crit: everything that deals damage through
## the shared roll, but not the cards above.
func preview_card_can_crit(card: Card) -> bool:
	return card != null and not (card.card_id in PREVIEW_NO_CRIT)

## The player-side damage one card would put on `target_enemy` (before the
## enemy's own resistances and armor), 0 when the card deals it nothing.
## Cards whose damage is not their printed base (Exacerbate Wounds, Blade
## Barrage, Shield Slam...) work their number out as their executor does.
func _preview_player_damage(card: Card, target_enemy: Enemy, crit: bool = false) -> int:
	var stats := player.get_stats()
	var buff_mgr := player.get_buff_manager()
	var strengthen: int = buff_mgr.get_strengthen_bonus() if buff_mgr else 0
	match card.card_id:
		"exacerbate_wounds":
			var ew: int = deck_manager.true_discards_this_cycle * Card.exacerbate_per_card(stats) + card.bonus_damage + strengthen
			return _preview_finish_roll(ew, crit, target_enemy) if ew > 0 else 0
		"last_breath":   # 3 per 10 mana, the whole pool
			return _preview_roll(card, floori(int(stats.current_mana) * 0.3), false, crit, target_enemy)
		"blade_barrage":
			var attacks := 0
			for c in deck_manager.hand:
				if c != card and c.is_attack():   # it has left the hand when it lands
					attacks += 1
			return _preview_roll(card, attacks * 10, false, crit, target_enemy) if attacks > 0 else 0
		"energy_ball":
			return _preview_roll(card, card.damage, true, crit, target_enemy) if card.damage > 0 else 0
		"exposed_artery":
			if target_enemy.max_health <= 0:
				return 0
			var missing := float(target_enemy.max_health - target_enemy.current_health) / float(target_enemy.max_health) * 100.0
			return floori(0.5 * missing)
		"shield_slam", "huck":
			return stats.current_armor
		"god_of_thunder":
			var shock := 0
			for en in enemy_spawner.get_enemies_in_radius(target_enemy.position, 4.0):
				shock += en.shock_stacks
			return shock
		"the_nibelung_curse":
			return int(card.get_meta("curse_value", 0))
		"choke":
			return 2   # the grip's flat 2 at the next cycle
		"bouncing_shield":
			return 5   # a flat 5 to each body it bounces through
		"chain_lightning":
			return stats.get_effective_spell_damage(10)   # main's arc: INT-scaled 10, no roll
		"worms_armageddon":
			return _card_player_damage(card)              # the face number, no roll
		"lead_arrow":
			# Stat-scaled, x1.8, then Strengthen and the crit.
			var la: int = floori(stats.get_effective_physical_damage(card.base_damage + card.bonus_damage) * 1.8) + strengthen
			return _preview_finish_roll(la, crit, target_enemy)
		"wet_metal":
			# The crit is raised 2% per Shock already on the target.
			var wm_bonus: float = NewCardsF.shock_on(target_enemy) * NewCardsF.WET_CRIT_PER_SHOCK
			stats.temp_crit_damage_bonus += wm_bonus
			var wm := _preview_card_hit(card, target_enemy, crit)
			stats.temp_crit_damage_bonus -= wm_bonus
			return wm
		"parry":
			return stats.get_effective_physical_damage(5 + card.bonus_damage)
	if card.base_damage <= 0 or not card.is_offensive():
		return 0
	# Card riders folded into bonus_damage for the hit, as their executors do.
	var rider := 0
	if card.card_id == "bastion_battle" and stats.current_armor > target_enemy.current_armor:
		rider = NewCardsC.BASTION_ARMOR_BONUS
	elif card.card_id == "momentous_slam":
		rider = NewCardsC.carry_weight_bonus(stats)
	card.bonus_damage += rider
	var total := _preview_card_hit(card, target_enemy, crit)
	card.bonus_damage -= rider
	return total

func _preview_card_hit(card: Card, target_enemy: Enemy, crit: bool) -> int:
	# High Ground is for every ranged offensive card, attack or spell
	# (designer, 2026-10-30): the one position-dependent flat the vacuum
	# number skips; fed through the shared pipeline so Cursed still cuts it.
	var high_ground := 0
	if card.is_ranged and _has_high_ground(player.position, target_enemy):
		high_ground = 4
	var total := _card_player_damage(card, high_ground, crit, target_enemy)
	# Premeditated: the first card at an enemy Premeditated exposed carries
	# its +15 onto the hit (Card._execute_card moves it onto the next hit).
	total += target_enemy.premeditated_card_bonus
	if card.card_id == "overload":
		total += NewCardsF.overload_bonus(target_enemy)  # +3 per 5 Shock on it
	return total

## _roll_hit_damage without its side effects: base + bonus -> stat scaling
## -> Strengthen -> crit -> Cursed.
func _preview_roll(card: Card, base: int, spell: bool, crit: bool, target_enemy, hit_index: int = 0) -> int:
	var stats := player.get_stats()
	var total: int = base + card.bonus_damage
	total = stats.get_effective_spell_damage(total) if spell else stats.get_effective_physical_damage(total)
	total += _preview_strengthen(hit_index)
	return _preview_finish_roll(total, crit, target_enemy)

func _preview_finish_roll(total: int, crit: bool, target_enemy) -> int:
	var stats := player.get_stats()
	if crit:
		total = Card.crit_multiply(total, stats, target_enemy)
	var debuff_mgr := player.get_debuff_manager()
	if debuff_mgr:
		var reduction := debuff_mgr.get_damage_reduction_percent()
		if reduction > 0.0:
			total = max(1, floori(total * (1.0 - reduction)))
	return total

## The basic attack's swing at `target_enemy`, as _execute_basic_attack rolls
## it (peeking, never spending, the armed bonuses).
func _preview_basic_attack_damage(target_enemy: Enemy, crit: bool) -> int:
	var stats := player.get_stats()
	if stats == null:
		return 0
	var damage: int = stats.get_basic_attack_damage() + stats.pending_dex_bonus_damage
	if stats.keystone_str_weight_basic and player.get_inventory():
		damage += player.get_inventory().get_single_hand_weight_damage_bonus()
	# Deadly's flat vs an isolated target (deadly_flat_bonus logs, so peek).
	if stats.has_skill_tree_passive("deadly") and progression_triggers._deadly_isolated(target_enemy):
		damage += int(PassiveScaling.value("deadly", "damage", stats.get_passive_level("deadly")))
	var buff_mgr := player.get_buff_manager()
	if buff_mgr:
		damage += buff_mgr.get_strengthen_bonus()
	return _preview_finish_roll(damage, crit, target_enemy)

## Everything the hover preview shows over one enemy for the armed card (or
## the armed basic attack when `card` is null): {"armor", "health",
## "lethal", "crit"}. Empty when it would deal the enemy nothing. The crit is
## the next pre-rolled crit roll (BuffManager.peek_crit_roll), so a d20 over
## the enemy means the hit WILL crit when it is played now.
func preview_card_on_enemy(card: Card, enemy: Enemy) -> Dictionary:
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead or player == null:
		return {}
	var buff_mgr := player.get_buff_manager()
	var crit := false
	if buff_mgr and (card == null or preview_card_can_crit(card)):
		var crit_base: int = 10 if card != null and card.card_id == "multishot" else 0   # +10% from the first arrow
		crit = buff_mgr.will_crit(crit_base, card == null or card.is_attack(), card == null or card.is_offensive())
	var split: Dictionary
	if card == null:
		var dmg := _preview_basic_attack_damage(enemy, crit)
		var armor_break: bool = buff_mgr != null and buff_mgr.has_armor_break()
		split = enemy.preview_player_hit(dmg, DamageTypes.Type.PHYSICAL, armor_break) if dmg > 0 else {"armor": 0, "health": 0}
	else:
		split = calculate_damage_preview_split(card, enemy, crit)
	if int(split["health"]) <= 0 and int(split["armor"]) <= 0:
		return {}
	split = split.duplicate()
	split["crit"] = crit
	split["lethal"] = int(split["health"]) >= enemy.current_health
	return split


# Block cards whose _execute hardcodes the armor amount instead of reading
# the block fields — the display must match what add_armor actually gets.
const BLOCK_AMOUNT_OVERRIDES := {"hold_the_line": 5, "vengeful_shield": 5}

# Block cards whose _execute reads base_block (not block), so they miss the
# play-time Harnessed Power block bonus.
const BASE_BLOCK_CARDS := ["bob_and_weave", "fortify_alliance", "communal_donation", "shield_ready"]


func _card_player_damage(card: Card, extra_flat: int = 0, crit: bool = false, crit_target = null) -> int:
	## The player-side damage pipeline for one card: every deterministic
	## stat / equipment / passive / keystone / standing-buff term, mirroring
	## Card.execute() and the play-time mods. Position- and enemy-dependent
	## terms are excluded; the hover preview passes them via extra_flat /
	## adds them on top. Shared by get_card_vacuum_values and
	## calculate_damage_preview so the two never drift apart.
	# Absorb Essence is defined as a flat 1 to everything — its payoff scales
	# through Energy Ball instead, so no player amplification applies here.
	if card.card_id == "absorb_essence":
		return 1

	var stats := player.get_stats()
	var buff_mgr := player.get_buff_manager()
	var debuff_mgr := player.get_debuff_manager()
	var on_self := card.get_on_self_bonus()

	var total = card.base_damage + card.bonus_damage + on_self["damage"] + extra_flat

	# Quivers and other ranged equipment.
	if card.is_ranged and stats.ranged_damage_bonus > 0:
		total += stats.ranged_damage_bonus
	# Deadeye Form keystone: ranged attacks scale with DEX instead of STR
	# (the physical pipeline adds STR/2 downstream, so swap in the delta).
	if card.is_ranged and stats.keystone_dex_ranged:
		total += floori(stats.dexterity / 2.0) - stats.get_strength_damage_bonus()
	# Killing Rhythm keystone: the armed flat DEX bonus lands on the next
	# attack (peek, don't consume).
	total += stats.pending_dex_bonus_damage
	# Tighten String charges: +6 on ranged attacks.
	if buff_mgr and buff_mgr.tighten_string_charges > 0 and card.is_ranged:
		total += 6
	# Harnessed Power: +30% of base with 2 or fewer cards in hand.
	var hp_mult := progression_triggers._get_jeremy_harnessed_power_multiplier()
	if hp_mult > 1.0:
		total += floori(card.base_damage * (hp_mult - 1.0))

	# Stat scaling by school: INT spell pipeline for SPELL cards, STR physical
	# (strength, enchantments, sphere, two-handing) for everything else.
	if card.school == Card.CardSchool.SPELL or card.card_id == "ember":  # Ember: Offensive, yet it scales with INT
		total = stats.get_effective_spell_damage(total)
	else:
		total = stats.get_effective_physical_damage(total)

	# Standing buffs.
	if card.draw_empowered and card.is_offensive():
		total += stats.empower_damage_bonus
	if buff_mgr:
		total += buff_mgr.get_strengthen_bonus()
	# Swing for the Fences: heavy swings (tempo > 4) land their tempo times a
	# rank-scaled multiplier (100%..380%).
	if stats.has_skill_tree_passive("swing_for_the_fences") and card.tempo_cost > 4:
		total += maxi(1, roundi(card.tempo_cost * int(PassiveScaling.value("swing_for_the_fences", "multiplier", stats.get_passive_level("swing_for_the_fences"))) / 100.0))
	# Ladder Work: banked discards cash in on the cycle's first attack
	# (rank-scaled 1..6 damage per banked card).
	if stats.has_skill_tree_passive("ladder_work") and stats.st_ladder_banked > 0:
		total += stats.st_ladder_banked * int(PassiveScaling.value("ladder_work", "damage_per_discard", stats.get_passive_level("ladder_work")))

	var halved: bool = card.card_id in ["quick_shot", "poke"]
	# A crit (the hover preview's pre-rolled one) lands after Strengthen and
	# before the Cursed cut, as _roll_hit_damage runs it.
	if crit and not halved:
		total = Card.crit_multiply(total, stats, crit_target)
	# Cursed debuff: percentage reduction, applied last like the pipeline.
	if debuff_mgr:
		var reduction_pct := debuff_mgr.get_damage_reduction_percent()
		if reduction_pct > 0.0:
			total = max(1, floori(total * (1.0 - reduction_pct)))
	# Quick Shot / Poke: 2 base + HALF of everything on top (mirrors their
	# _execute), the crit on that halved total.
	if halved:
		total = card.base_damage + floori((total - card.base_damage) / 2.0)
		if crit:
			total = Card.crit_multiply(total, stats, crit_target)
	return max(0, total)


## What a counting card (Card.LIVE_COUNT_ANCHOR) has counted so far, or -1.
func live_card_count(card: Card) -> int:
	if card == null or not Card.LIVE_COUNT_ANCHOR.has(card.card_id):
		return -1
	match card.card_id:
		"exacerbate_wounds":
			return deck_manager.true_discards_this_cycle if deck_manager else 0
		"fireball":
			return deck_manager.fire_spells_this_turn if deck_manager else 0
		"down_but_not_out":
			var stacks := 0
			var bm := player.get_buff_manager() if player else null
			if bm and bm.debuff_manager:
				for d in bm.debuff_manager.debuffs:
					stacks += maxi(1, d.value)   # as the card counts them
			return stacks
		"defensive_awareness":
			return enemy_spawner.get_enemies_in_radius(player.position, 2.0).size() if enemy_spawner and player else 0
		"specific_strike":
			return maxi(0, deck_manager.hand.size() - 1) if deck_manager else 0
	return -1

## The hand's counting cards follow their count as the world moves (tempo,
## enemies stepping in, debuffs ticking).
func _refresh_live_count_faces() -> void:
	for g in _hand_groups:
		var ui = g.get("card_ui")
		var rep: Card = g.get("rep")
		if rep and Card.LIVE_COUNT_ANCHOR.has(rep.card_id) and ui and is_instance_valid(ui):
			ui.refresh_description()

func get_card_vacuum_values(card: Card) -> Dictionary:
	## Effective card numbers for the current character "in a vacuum": base
	## value + every deterministic player-side term — stats, equipment,
	## passives, keystones, standing buffs/debuffs — with no enemy- or
	## position-specific modifiers (those stay on the hover preview, see
	## calculate_damage_preview). Feeds the numbers printed on the card face.
	## Returns effective values plus the base token each one replaces.
	var out := {}
	if not player or not is_instance_valid(player) or not player.is_inside_tree():
		return out
	var stats := player.get_stats()
	if not stats:
		return out
	var buff_mgr := player.get_buff_manager()
	var on_self := card.get_on_self_bonus()
	var hp_mult := progression_triggers._get_jeremy_harnessed_power_multiplier()

	# Damage.
	if card.card_type == Card.CardType.ATTACK and card.base_damage > 0:
		out["damage"] = _card_player_damage(card) + NewCardsF.aim_damage_bonus(card)  # Overload: the aimed enemy's Shock
		out["damage_base"] = card.base_damage
	elif card.card_id == "exacerbate_wounds":
		# Its "3 per discarded card" scales with the player's stats.
		out["damage"] = Card.exacerbate_per_card(stats)
		out["damage_base"] = Card.EXACERBATE_PER_CARD
	# A counting card's live count, read in brackets on its face.
	var live_count := live_card_count(card)
	if live_count >= 0:
		out["count"] = live_count

	# Block — mirrors PlayerStats.add_armor without applying it, including
	# the per-card quirks (hardcoded amounts, base_block readers).
	var block_base: int
	if BLOCK_AMOUNT_OVERRIDES.has(card.card_id):
		block_base = BLOCK_AMOUNT_OVERRIDES[card.card_id]
	elif card.card_id in BASE_BLOCK_CARDS:
		block_base = card.base_block
	else:
		block_base = card.block if card.block > 0 else card.base_block
	if block_base > 0:
		var total_block = block_base + on_self["block"]
		# Harnessed Power's block leg only reaches cards whose _execute
		# reads the live block field.
		if hp_mult > 1.0 and not BLOCK_AMOUNT_OVERRIDES.has(card.card_id) \
				and card.card_id not in BASE_BLOCK_CARDS:
			total_block += floori(card.base_block * (hp_mult - 1.0))
		total_block += stats.enchantment_block_bonus + stats.sphere_bonus_block
		# Equipment's per-card armor and a two-handed shield's block.
		total_block += stats.get_defense_card_block()
		# Bolster is consumed by exactly one card's armor pipeline.
		if card.card_id == "smith_thy_soul" and buff_mgr:
			total_block += buff_mgr.get_bolster_bonus()
		out["block"] = total_block
		out["block_base"] = block_base
	# Clean Exchange's flat grant shows on any card, attacks included.
	if card.temp_flat_block > 0:
		out["block"] = int(out.get("block", 0)) + card.temp_flat_block

	# Heal — the full heal() pipeline: on-self item bonus, Harnessed Power's
	# heal leg, Blood Libation stacks, then INT/equipment/percent scaling.
	if card.heal_amount > 0:
		var raw = card.heal_amount + on_self["heal"]
		if hp_mult > 1.0:
			raw += floori(card.heal_amount * (hp_mult - 1.0))
		if stats.has_skill_tree_passive("blood_libation") and stats.sanguine_stacks > 0:
			var bl_per: int = PassiveScaling.value("blood_libation", "heal_per_stack", stats.get_passive_level("blood_libation"))
			raw += stats.sanguine_stacks * bl_per
			if stats.sanguine_stacks >= 5:
				raw *= 2
		out["heal"] = stats.get_effective_heal_amount(raw)
		out["heal_base"] = card.heal_amount

	return out

#endregion
#region CARD PLAY & TICKED RESOLUTION
func play_selected_card(target) -> void:
	if selected_card_index < 0:
		add_battle_log("No card selected!", Color(1.0, 0.6, 0.3))
		print("[INPUT] No card selected!")
		return

	# Glut: cannot play cards while glutted
	if glut_tempo_remaining > 0:
		add_battle_log("Glutted! Cannot play cards for %d more tempo." % glut_tempo_remaining, Color(1.0, 0.3, 0.3))
		print("[INPUT] Cannot play cards - Glutted for %d more tempo!" % glut_tempo_remaining)
		return

	var selected := deck_manager.hand[selected_card_index]

	# Co-op: playing a card offers the same choice as multi-space movement —
	# play immediately, or lock it in and fire together with the partner's, so
	# one person can set up both characters before anything spends tempo.
	if is_multiplayer and _p2_player and not _card_play_confirmed:
		_show_card_confirm_dialog(deck_manager.hand[selected_card_index], target)
		return

	# Player can always queue cards — they append to the tick queue

	# Hide range + AOE indicators when playing a card (the AOE shading was
	# sticking around because playing clears selected_card_index directly
	# rather than through select_card).
	if range_indicator:
		range_indicator.hide_range()
	if aoe_indicator:
		aoe_indicator.hide_indicator()

	var card := deck_manager.hand[selected_card_index]
	var tempo_cost = card.get_burden_tempo_cost()
	# Specific Strike: +1 tempo per OTHER card in hand (mana handled in play_card).
	if card.card_id == "specific_strike":
		tempo_cost += max(0, deck_manager.hand.size() - 1)
	# Heavy Greedy Cheese: +2 tempo per OTHER Cheese in the hand (mana in play_card).
	tempo_cost += int(deck_manager.greedy_tax(card)["tempo"])
	var resolve_tick = mini(card.resolve_tick, tempo_cost)  # Clamp resolve_tick to tempo_cost
	var is_ranged_attack := card.is_ranged and card.is_attack()  # Tighten String / High Ground: ranged ATTACKS

	# Arcane Overflow: -1 tempo on spells when primed (had 0 mana after previous spell)
	var ao_stats := player.get_stats()
	var ao_spent := false
	if ao_stats and ao_stats.has_skill_tree_passive("arcane_overflow") and ao_stats.st_arcane_overflow_discount:
		if card.is_offensive():  # the next OFFENSIVE card, attack or tagged spell
			tempo_cost = maxi(0, tempo_cost - 1)
			resolve_tick = mini(resolve_tick, tempo_cost)
			ao_stats.st_arcane_overflow_discount = false  # one card gets it
			ao_spent = true
			add_battle_log("Arcane Overflow: -1 tempo!", Color(0.9, 0.3, 0.3))

	var debuff_mgr := player.get_debuff_manager()
	var buff_mgr := player.get_buff_manager()

	if debuff_mgr:
		tempo_cost += debuff_mgr.get_tempo_increase()
		if card.is_offensive():
			tempo_cost += debuff_mgr.get_offensive_tempo_increase()  # Cold: +1 tempo per 10 stacks
	# Back Pedal: its Steady action costs 2 less tempo as a ranged offensive card.
	tempo_cost = maxi(0, tempo_cost - NewCardsC.back_pedal_tempo_cut(player, card))
	# The Shock on the enemy aimed at: Generator costs 1 less tempo for every
	# 5 of it, Overload 1 more (after it lands: its resolve tick stays).
	var shock_tempo: int = maxi(-tempo_cost, NewCardsF.tempo_delta(card, target))
	if shock_tempo != 0:
		tempo_cost += shock_tempo
		add_battle_log("%s: %+d tempo (Shock on the target)" % [card.card_name, shock_tempo], Color(1.0, 1.0, 0.3))
	resolve_tick = mini(resolve_tick, tempo_cost)

	# Tighten String: +3 tempo, +6 damage, +6 range, Keen (+20% crit, one roll)
	var tighten_applied = false
	if buff_mgr and buff_mgr.tighten_string_charges > 0 and is_ranged_attack:
		tempo_cost += 3
		card.bonus_damage += 6
		card.range_modifier += 6
		buff_mgr.apply_buff(Buff.create_keen_rolls(20, 1, "Tighten String"))
		tighten_applied = true

	# High Ground: +4 damage, +2 range when shooting from elevated position (pillar or terrain elevation)
	# Sky Attack leaps into the air as part of the shot, so it always counts as
	# firing from High Ground.
	var high_ground_applied = false
	# Sky Attack takes the damage half only — never the range bonus.
	var hg_range: int = 0 if card.card_id == "sky_attack" else 2
	# (Every ranged offensive card, spells too — designer, 2026-10-30.)
	if card.is_ranged and card.is_offensive() and (_has_high_ground(player.position, target) or card.card_id == "sky_attack"):
		card.bonus_damage += 4
		card.range_modifier += hg_range
		high_ground_applied = true
		add_battle_log("High Ground! +4 damage" + (", +2 range" if hg_range > 0 else ""), Color(1.0, 0.9, 0.4))
		print("[MAIN] High Ground bonus applied: +4 damage, +2 range")

	# Harnessed Power: decided now (this card is one of at most 2 in hand),
	# applied while it resolves — every point of damage, armor and healing
	# it produces is scaled, whatever card computes it (PlayerStats.harnessed_mult).
	var hp_mult: float = progression_triggers._get_jeremy_harnessed_power_multiplier()
	var harnessed_power_applied: bool = hp_mult > 1.0

	# Capture the card UI before playing for animation. The selected card is
	# always its stack's representative, so its CardUI is the one on screen.
	var played_card_ui: CardUI = null
	if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size():
		played_card_ui = _hand_ui_for_card(deck_manager.hand[selected_card_index])

	# Play card with deferred execution - validates, pays mana, removes from hand, but does NOT execute
	var result := deck_manager.play_card(selected_card_index, target, player, true)

	if result["played"]:
		NewCardsC.back_pedal_spent(player)  # the action Back Pedal's rider waited for
		# Tighten String: "next 3 ranged attacks PLAYED" — the charge is spent
		# here, at play. Spent at resolve, attacks queued before the first one
		# resolved were all strung (4 shots off 3 charges, the count went -1).
		if tighten_applied:
			buff_mgr.tighten_string_charges -= 1
		# Played-card visuals: cards headed to the discard pile were already
		# animated by _animate_card_discard (pop, pause, tube-suck — fired
		# during play_card). Handle the placements that skip the discard pile.
		if played_card_ui and is_instance_valid(played_card_ui) and not played_card_ui._is_animating_out:
			if card in deck_manager.maintained_cards:
				# Maintained powers fly up toward the battlefield instead.
				played_card_ui.animate_play(_get_card_play_target_pos(target))
			# Sticky cards that stay in hand keep their UI; the use counter
			# pops over the rebuilt card below.

		# The character's swing/cast animation fires when the card actually
		# RESOLVES (see _resolve_queued_card), not here at play time — the
		# wind-up ticks pass first.

		selected_card_index = -1

		# Log the card play (effect hasn't resolved yet for delayed cards)
		var target_name = ""
		if target is Enemy:
			target_name = " on %s" % target.enemy_name
		if tempo_cost <= 0:
			# A 0-tempo card begins the moment it is played; any other card
			# begins on its first tick (TempoManager.card_started).
			progression_triggers.on_card_ticks_started(card)
		if resolve_tick <= 1:
			add_battle_log("Played %s%s" % [card.card_name, target_name], Color(0.4, 1.0, 0.5))
		else:
			add_battle_log("Winding up %s%s (resolves tick %d/%d)" % [card.card_name, target_name, resolve_tick, tempo_cost], Color(1.0, 0.85, 0.4))

		# Store pending resolve data in the queue for when the tick fires
		var resolve_entry := {
			"card": card,
			"target": target,
			"owner_index": _active_index,  # Co-op: which player played it
			"data": {
				"tighten_applied": tighten_applied,
				"high_ground_applied": high_ground_applied,
				"high_ground_range": hg_range,
				"harnessed_power_applied": harnessed_power_applied,
				"harnessed_mult": hp_mult,
				"aim_world": _last_aim_world,
				# Was the aimed (centre) tile empty as the card was played?
				# Seance judges its "empty tile" here, not after the card has
				# killed or moved what stood on it.
				"aim_empty": _aim_tile_empty(card, _last_aim_world),
				"is_ranged_attack": is_ranged_attack,
				"half_tempo": result["half_tempo"],
				"mana_spent": result.get("mana_spent", 0),
				"health_spent": result.get("health_spent", 0),
			},
		}
		_pending_resolve_queue.append(resolve_entry)
		NewCardsE.on_card_played(self, card, resolve_entry["data"])  # the Candle's charge

		# Dex proc: halve tempo cost and resolve tick (both rounded down)
		if result["half_tempo"]:
			tempo_cost = tempo_cost / 2
			resolve_tick = resolve_tick / 2
			resolve_tick = maxi(resolve_tick, mini(1, tempo_cost))  # At least tick 1 if there's any tempo
			# Pocket Knife: resolve on first tick and -2 additional tempo
			var inv := player.get_inventory()
			if inv and inv.has_pocket_knife_equipped():
				tempo_cost = maxi(0, tempo_cost - 2)
				if tempo_cost > 0:
					resolve_tick = 1
				print("[MAIN] Pocket Knife! Tempo reduced to %d, resolve tick %d" % [tempo_cost, resolve_tick])
			print("[MAIN] Dex proc! Tempo %d, resolve tick %d" % [tempo_cost, resolve_tick])

		# Start ticked tempo — card ticks are appended sequentially
		if tempo_cost <= 0:
			print("[MAIN] No tempo cost — resolving immediately.")
			_resolve_queued_card(card)
		elif buff_mgr and buff_mgr.consume_steady():
			print("[MAIN] Steady! No tempo added.")
			# Resolve immediately since no ticks
			_resolve_queued_card(card)
		else:
			# Initialize the tick bar UI
			_update_tick_bar(0, tempo_cost, resolve_tick, card.card_name)
			tempo_manager.add_card_tempo(tempo_cost, card, resolve_tick, _active_index)

		_on_hand_updated()
		update_deck_info()
		_refresh_unit_tracker()

		# Sticky: the card snapped back into the hand — pop its use counter
		# over the card until the play limit sends it to the discard pile.
		if card.sticky > 0 and card in deck_manager.hand:
			var s_ui := _hand_ui_for_card(card)
			if s_ui and is_instance_valid(s_ui):
				s_ui.show_sticky_counter(card.consecutive_uses, card.sticky)
	else:
		if str(result.get("reason", "")) != "":
			add_battle_log(str(result["reason"]), Color(1.0, 0.6, 0.4))
		# Refused for mana: the sign over the hero's head (designer, 2026-11-01).
		var p_stats := player.get_stats()
		if p_stats and not p_stats.has_mana(card.get_burden_mana_cost() if card.has_method("get_burden_mana_cost") else card.mana_cost) \
				and player.has_method("show_no_mana"):
			player.show_no_mana()
		# Card didn't play - undo temporary modifications
		if ao_spent and ao_stats:
			ao_stats.st_arcane_overflow_discount = true  # the play failed: keep the discount
		if tighten_applied:
			card.bonus_damage -= 6
			card.range_modifier -= 6
		if high_ground_applied:
			card.bonus_damage -= 4
			card.range_modifier -= hg_range

# ---- Ticked Tempo: Card Resolution Handlers ----

## A queued card's first tick: its wind-up has begun (Arcane Overflow).
func _on_card_ticks_started(card: Card) -> void:
	if progression_triggers:
		progression_triggers.on_card_ticks_started(card)

## The hit frame came: the card waiting on it resolves (as its owner, in
## co-op), the target checked again as it does.
func _land_queued_entry(entry: Dictionary) -> void:
	_pending_resolve_queue.push_front(entry)
	_on_card_tick_resolved(entry["card"])

func _on_card_tick_resolved(card: Card) -> void:
	## Called by TempoManager when a card's resolve_tick is reached. In co-op the
	## resolving card may belong to the player NOT currently being controlled, so
	## we bind player/deck_manager to the card's owner for the duration of the
	## resolution, then restore the active context.
	var owner_idx := _owner_index_for_card(card)
	if is_multiplayer and owner_idx >= 0 and owner_idx != _active_index:
		var prev_p := player
		var prev_d := deck_manager
		player = _p1_player if owner_idx == 0 else _p2_player
		deck_manager = _p1_deck_manager if owner_idx == 0 else _p2_deck_manager
		_resolve_queued_card(card)
		_refresh_flag_buffs(player)
		player = prev_p
		deck_manager = prev_d
		# Restore the active player's hand/deck readout (resolution refreshed the
		# owner's hand into the shared display).
		_on_hand_updated()
		update_deck_info()
	else:
		_resolve_queued_card(card)
		_refresh_flag_buffs(player)

func _refresh_flag_buffs(p) -> void:
	## Surface any raw-flag effects (Raged Circulation, Quiver charges, etc.) as
	## visible badges immediately after a card resolves.
	if p and p.has_method("get_buff_manager"):
		var bm = p.get_buff_manager()
		if bm and bm.has_method("sync_flag_buffs"):
			bm.sync_flag_buffs()

func _owner_index_for_card(card: Card) -> int:
	## Which player (0 = P1, 1 = P2) queued this still-pending card. -1 if unknown.
	for e in _pending_resolve_queue:
		if e["card"] == card:
			return e.get("owner_index", 0)
	return -1

func _switch_active_player() -> void:
	## Co-op: TAB toggles which character you control. Both players' health/mana
	## bars stay visible; the main hand area, deck info and card-play routing
	## follow the active character. Cards already in flight keep resolving on
	## their own owner (see _on_card_tick_resolved).
	# Don't hand control to a downed or iced (Cryonics) partner.
	var target_index := 1 - _active_index
	var target_node: Player = _p2_player if target_index == 1 else _p1_player
	if _downed.get(target_index, false) or (target_node and target_node.untargetable):
		add_battle_log("%s can't be controlled right now." % (player2_character.character_name if target_index == 1 else starting_character.character_name), Color(1.0, 0.5, 0.5))
		return

	selected_card_index = -1
	if range_indicator:
		range_indicator.hide_range()

	# Each hero keeps its own lettered hand; reset the slot map on the swap so
	# the incoming hand reletters cleanly from A.
	_hand_slots.reset()
	_prev_hand_card_ids.clear()

	# Move the main hand display off the old active deck.
	if deck_manager.hand_updated.is_connected(_on_hand_updated):
		deck_manager.hand_updated.disconnect(_on_hand_updated)

	_active_index = 1 - _active_index
	if _active_index == 0:
		player = _p1_player
		deck_manager = _p1_deck_manager
	else:
		player = _p2_player
		deck_manager = _p2_deck_manager
	# Slowed prices the tiles of whoever is walking: the shared tempo bar
	# reads the newly controlled character's debuffs from here on.
	tempo_manager.debuff_manager = player.get_debuff_manager()

	# Drive the main hand display from the new active deck.
	if not deck_manager.hand_updated.is_connected(_on_hand_updated):
		deck_manager.hand_updated.connect(_on_hand_updated)

	_on_hand_updated()
	update_deck_info()
	if player2_ui:
		player2_ui.update_control_indicator()
	var who := player2_character.character_name if _active_index == 1 else starting_character.character_name
	add_battle_log("Now controlling %s" % who, Color(1.0, 0.85, 0.4))
	print("[MAIN] Co-op: now controlling player %d (%s)" % [_active_index + 1, who])

func _on_ticking_finished() -> void:
	## Called when all pending ticks are done. Reset the tick bar.
	_reset_tick_bar()
	print("[MAIN] All ticks complete. Player is free.")

func _return_queued_cards_for_dead_target(dead_enemy: Enemy) -> void:
	## When an enemy dies, return all unresolved cards targeting it back to the player's hand.
	var cards_returned := 0
	for i in range(_pending_resolve_queue.size() - 1, -1, -1):
		var entry := _pending_resolve_queue[i]
		if entry["target"] == dead_enemy:
			var card: Card = entry["card"]
			var data: Dictionary = entry["data"]
			_pending_resolve_queue.remove_at(i)
			if _return_dead_target_card(card, data, "%s defeated" % dead_enemy.enemy_name):
				cards_returned += 1

	if cards_returned > 0:
		_on_hand_updated()
		update_deck_info()

func _return_dead_target_card(card: Card, data: Dictionary, context: String) -> bool:
	## Shared handling for a queued card whose target is gone. Basic attacks are
	## temporary so they're simply cancelled; real cards return to hand with their
	## temp mods undone and remaining ticks refunded. Returns true when the card
	## was put back in hand (false for a cancelled basic attack), so callers know
	## whether the hand/deck readout needs refreshing.
	if data.get("is_basic_attack", false):
		var cancelled_basic := tempo_manager.cancel_card_ticks(card)
		add_battle_log("Basic attack cancelled — %s! (%d tempo refunded)" % [context, cancelled_basic], Color(1.0, 0.85, 0.4))
		print("[MAIN] Basic attack cancelled — %s. Refunded %d ticks." % [context, cancelled_basic])
		return false

	# Move from discard pile (where play_card put it) back to hand
	var discard_idx := deck_manager.discard_pile.find(card)
	if discard_idx >= 0:
		deck_manager.discard_pile.remove_at(discard_idx)
	deck_manager.release_draw_reservation(card)  # queued no more
	deck_manager.add_card_to_hand(card)

	_undo_card_temp_mods(card, data)
	var cancelled := tempo_manager.cancel_card_ticks(card)

	add_battle_log("%s returned to hand — %s! (%d tempo refunded)" % [card.card_name, context, cancelled], Color(1.0, 0.85, 0.4))
	print("[MAIN] Card '%s' returned to hand — %s. Refunded %d ticks." % [card.card_name, context, cancelled])
	return true

func _undo_card_temp_mods(card: Card, data: Dictionary) -> void:
	## Undo temporary card modifications applied before queuing (tighten, high ground, harnessed).
	if data.get("tighten_applied", false):
		# (Its Tighten String charge was spent at play — play_selected_card.)
		card.bonus_damage -= 6
		card.range_modifier -= 6
	if data.get("high_ground_applied", false):
		card.bonus_damage -= 4
		card.range_modifier -= int(data.get("high_ground_range", 2))
	# (Harnessed Power no longer edits the card: nothing to undo.)

func _resolve_queued_card(resolved_card: Card) -> void:
	## Find the matching card in the pending queue and execute its effect.
	_phoenix_singed_this_play = false  # Phoenix Feather backlash: once per play
	PlayerStats.harnessed_mult = 1.0
	var queue_index := -1
	for i in range(_pending_resolve_queue.size()):
		if _pending_resolve_queue[i]["card"] == resolved_card:
			queue_index = i
			break
	if queue_index < 0:
		return

	var entry := _pending_resolve_queue[queue_index]
	_pending_resolve_queue.remove_at(queue_index)

	var card: Card = entry["card"]
	var target = entry["target"]
	var data: Dictionary = entry["data"]

	# --- Target died before this card resolved: return card to hand ---
	var target_is_dead := false
	if target != null and not is_instance_valid(target):
		target_is_dead = true
	elif target is Enemy and target.is_dead:
		target_is_dead = true

	if target_is_dead and card.card_type == Card.CardType.ATTACK:
		# Basic attacks are cancelled; real attack cards return to hand. Only a
		# returned card needs the hand/deck readout refreshed.
		if _return_dead_target_card(card, data, "target defeated"):
			_on_hand_updated()
			update_deck_info()
		return

	# The hit wait: a drawn attack's blow lands partway through its swing,
	# so the swing starts now and the card resolves on the hit frame (the
	# entry goes back in the queue meanwhile, and the target is checked
	# again then). The second pass skips this and the animation.
	if not data.get("hit_landing", false):
		var swing := "basic_attack" if data.get("is_basic_attack", false) else _card_swing(card)
		var wait := _hit_wait(swing, target)
		if wait > 0.0:
			data["hit_landing"] = true
			data["anim_played"] = true
			if data.get("is_basic_attack", false):
				if player.has_method("play_animation"):
					player.play_animation("basic_attack", _facing_dir_toward(target))
					if target is Node3D and is_instance_valid(target) and player.has_method("face_toward"):
						player.face_toward(target.position)
			else:
				_play_card_animation(card, target, data.get("aim_world", null))
			# A thrown spell's hit lands where its missile does (designer,
			# 2026-11-20: the spells should "land correctly"): Fireball is
			# thrown on the cast's blow frame and the card resolves at the
			# blast, not as it leaves his hand.
			var flight := _launch_spell_missile(card, target, data, wait)
			_after_hit(wait + flight, func() -> void: _land_queued_entry(entry), _swing_time(swing, target) + flight)
			return

	# --- Basic attack resolution: deal damage directly ---
	if data.get("is_basic_attack", false):
		# Swing exactly when the hit lands (facing wherever the target is NOW).
		if not data.get("anim_played", false) and player.has_method("play_animation"):
			player.play_animation("basic_attack", _facing_dir_toward(target))
			if target is Node3D and is_instance_valid(target) and player.has_method("face_toward"):
				player.face_toward(target.position)
		var damage = data["basic_attack_damage"]
		# Blind rolls when the swing lands, as an Attack card's does when it
		# executes; the wind-up's tempo is already spent.
		if _blind_misses("Attack", target):
			_basic_attack_whiff(player.get_stats(), player.get_buff_manager(),
				not data.get("basic_attack_proc", false))
			return
		PlayerStats.hit_source_offensive = true  # the auto attack is offensive
		PlayerStats.hit_source_direct = true     # ...and the player's own action
		target.take_damage(damage, true)
		progression_triggers.brad_life_steal(damage)
		_basic_attack_armor_shred(target)

		var ba_buff_mgr := player.get_buff_manager()
		var ba_debuff_mgr := player.get_debuff_manager()
		var ba_stats := player.get_stats()

		# Skill tree crit check for basic attack
		if ba_buff_mgr and data.get("basic_attack_crit", false):
			ba_buff_mgr.last_crit_hit = false
			progression_triggers._trigger_skill_tree_on_crit(target)

		# Register attack for DEX proc counter
		# Proc-bonus attacks don't count towards the next cycle
		if ba_stats and not data.get("basic_attack_proc", false):
			ba_stats.register_attack()
			if ba_stats.consume_free_hand_echo() and is_instance_valid(target):
				target.take_damage(damage, true)
				progression_triggers.brad_life_steal(damage)
				_basic_attack_armor_shred(target)
				add_battle_log("Free hand echo! The strike lands twice.", Color(1.0, 0.9, 0.4))

		var target_name = ""
		if target is Enemy and is_instance_valid(target):
			target_name = target.enemy_name
		add_battle_log("Attack: %d damage to %s" % [damage, target_name], Color(0.4, 1.0, 0.5))
		print("[MAIN] Basic Attack resolved: dealt %d damage to %s" % [damage, target_name])
		_belthronding_share(player.position, damage, player)
		PlayerStats.hit_source_offensive = false
		PlayerStats.hit_source_direct = false
		return

	# The action happens NOW — play the character's animation at resolution
	# rather than back when the card was played and the wind-up began.
	if not data.get("anim_played", false):
		_play_card_animation(card, target, data.get("aim_world", null))

	# Harnessed Power (Jeremy): scale everything this card produces.
	if data.get("harnessed_power_applied", false):
		PlayerStats.harnessed_mult = float(data.get("harnessed_mult", 1.0))
	# Solemn Independence reads whether this hit comes from an offensive card;
	# Eat reads that it is the player's own action (not a summon or a tick).
	PlayerStats.hit_source_offensive = card.is_offensive()
	PlayerStats.hit_source_direct = true
	# The play scope: the slotted item's riders (Megingjörð, Blue Robe, Thick
	# Steel) and the armed passives cover the card's executor AND its world
	# effects (AoE splashes, chains, armor granted there). Closed at the end.
	Card.play_scope_open = true
	Card.play_damage_dealt = 0
	progression_triggers.arm_pre_attack_passives(card, target)
	# Bonus-damage passives (Deadly, Eagle Eye, Swing for the Fences) ride the
	# card's own damage, folded in before it executes, so every enemy an AoE
	# or a chain touches gets them and a second play (Skilled Momentum) too.
	# A point-aimed card judges Deadly's isolation on the enemy nearest its aim.
	var bonus_ref = target
	if not (target is Enemy):
		bonus_ref = _nearest_living_enemy_to(data.get("aim_world", null))
	var passive_bonus: int = progression_triggers._trigger_skill_tree_stephen_on_attack(card, target, bonus_ref)
	if card.is_attack():
		passive_bonus += progression_triggers._trigger_skill_tree_brad_on_attack(card, target)
		passive_bonus += progression_triggers._trigger_skill_tree_cory_on_attack(card, target)
	if passive_bonus > 0:
		card.bonus_damage += passive_bonus
	# Eye Scrape counts every critical strike: a multi-hit card's crits each count.
	if player.get_buff_manager():
		player.get_buff_manager().crit_hits = 0
	# From the Hip: "the discount is lost when any card is played" — ended
	# before the effect, so a card that re-prices itself (Consecutive Snap)
	# keeps its own new cost.
	progression_triggers.end_from_the_hip_discount()
	NewCardsC.before_execute(self, card, target)  # Lunge's walk, Acro-medic's blink: the move comes first
	# Execute the card's effect (damage, block, heal, etc.)
	var nce_snap: Dictionary = NewCardsE.pre_card(self, card, data)  # The Ledger / the Candle
	deck_manager.execute_deferred_card(card, target, player)
	# Clean Exchange's flat block: a separate "gain X block" on top of whatever
	# the card did, granted once, whatever card it rode in on.
	if card.temp_flat_block > 0:
		var ce_stats := player.get_stats()
		if ce_stats:
			ce_stats.add_armor(card.temp_flat_block)
			add_battle_log("%s: +%d block (Clean Exchange)" % [card.card_name, card.temp_flat_block], Color(0.3, 0.7, 1.0))
		card.temp_flat_block = 0

	var debuff_mgr := player.get_debuff_manager()
	var buff_mgr := player.get_buff_manager()

	# Log damage after execution
	var target_name = ""
	if target is Enemy and is_instance_valid(target):
		target_name = " on %s" % target.enemy_name
	if card.last_damage_dealt > 0:
		add_battle_log("%s resolved — %d damage%s" % [card.card_name, card.last_damage_dealt, target_name], Color(0.4, 1.0, 0.5))
		# Another player's damage near a Belthronding wearer: the wearer takes 10%.
		_belthronding_share(player.position, card.last_damage_dealt, player)

	# Sphere grid passive triggers for card play
	progression_triggers._trigger_sphere_passives("on_card_play", {"card": card, "target": target})
	# "On attack" passives fire for the Attack shape only — an offensive
	# spell is not an attack (designer, 2026-10-30); spells have on_spell_cast.
	if card.is_attack():
		progression_triggers._trigger_sphere_passives("on_attack", {"card": card, "target": target})
	# "Casting a spell" is defined by the school tag — offensive spells
	# (Fireball) count exactly like support ones (previously only paid
	# utility cards qualified, so Fireball never triggered caster passives).
	if card.school == Card.CardSchool.SPELL:
		progression_triggers._trigger_sphere_passives("on_spell_cast", {"card": card, "target": target})
		_try_arcane_echo(player.get_stats())

	# Surprise Opener fires on any offensive card; Ladder Work (inside) on
	# attacks only, not spells.
	if card.is_offensive():
		progression_triggers._trigger_skill_tree_on_attack(card, target)
		if card.is_ranged and card.is_attack():
			progression_triggers._trigger_skill_tree_stephen_on_ranged_attack(card, target)
	if card.card_type == Card.CardType.DEFENSE:
		progression_triggers._trigger_skill_tree_brad_on_defense_card_play(card)
	else:
		var pa_stats := player.get_stats()
		if pa_stats:
			pa_stats.st_consecutive_defense = 0

	# Crit-based skill tree passives (Eye Scrape): every crit the card rolled.
	if buff_mgr and buff_mgr.last_crit_hit:
		buff_mgr.last_crit_hit = false
		progression_triggers._trigger_skill_tree_on_crit(target, maxi(1, buff_mgr.crit_hits))
		# Bow of Budding Blasts: a crit with a slotted card buds a bow turret.
		if card.slotted_in_item and bool(card.get_on_self_bonus().get("crit_bud_bow", false)):
			_spawn_bud_bow()

	# Cyclops Ring: hits of 25+ feed the counter — but never while a
	# Strengthen is active, so the empowered hits can't feed the next round.
	_ring_note_big_hit(card.last_damage_dealt)

	# Apply world effects (knockback, movement, AOE). A point card lands on
	# the tile it was aimed at when played ("Pick a point"), not wherever the
	# cursor has wandered by the end of its wind-up.
	_resolving_aim = data.get("aim_world", null) if "point" in card.target_types else null
	_apply_card_world_effects(card, target)
	# Skilled Momentum (Stephen): the attack plays a second time, in full —
	# its own crit roll, riders and debuffs — for no tempo. One-shot buffs
	# (Strengthen) were spent by the first play, as separate attacks should.
	var sm_stats := player.get_stats()
	if sm_stats and sm_stats.st_skilled_momentum_echo:
		sm_stats.st_skilled_momentum_echo = false
		if not (target is Enemy) or (is_instance_valid(target) and not target.is_dead):
			progression_triggers.arm_pre_attack_passives(card, target)
			if buff_mgr:
				buff_mgr.crit_hits = 0
			deck_manager.execute_deferred_card(card, target, player)
			if card.is_attack() and sm_stats.has_method("register_attack"):
				sm_stats.register_attack()  # a second attack for the DEX counter
			_apply_card_world_effects(card, target)
			if card.last_damage_dealt > 0:
				add_battle_log("%s again — %d damage" % [card.card_name, card.last_damage_dealt], Color(0.9, 0.3, 0.3))
			if buff_mgr and buff_mgr.last_crit_hit:
				buff_mgr.last_crit_hit = false
				progression_triggers._trigger_skill_tree_on_crit(target, maxi(1, buff_mgr.crit_hits))

	_resolving_aim = null
	NewCardsE.post_card(self, card, data, nce_snap)  # The Ledger banks / pays out; the Candle burns
	FeverfangCards.after_card(self, card)  # Redline: an offensive card draws 2
	# The play is over: undo the folded bonus, disarm the passives, close
	# the scope and drop the hit-source flags.
	if passive_bonus > 0:
		card.bonus_damage -= passive_bonus
	progression_triggers.clear_pre_attack_passives()
	_settle_life_steal(Card.play_damage_dealt)
	Card.close_play_scope(player.get_stats())
	PlayerStats.harnessed_mult = 1.0
	PlayerStats.hit_source_offensive = false
	PlayerStats.hit_source_direct = false
	# Skill tree card-play triggers run AFTER the world effects: Seance's
	# specter lands where Jeremy ends up (after a leap), and Lethal
	# Resourcefulness's free swing runs outside this card's riders.
	progression_triggers._trigger_skill_tree_on_card_play(card, target)
	progression_triggers._trigger_skill_tree_stephen_on_card_play(card)
	progression_triggers._trigger_skill_tree_cory_on_card_play(card)
	progression_triggers._trigger_skill_tree_jeremy_on_card_play(card, target, data.get("aim_world", null), data.get("aim_empty", null))
	# Undo temporary card modifications (tighten, high ground, harnessed power)
	_undo_card_temp_mods(card, data)

	# Enchanted Quiver: create a free arrow card after ranged attacks
	if buff_mgr and buff_mgr.enchanted_quiver_charges > 0 and data.get("is_ranged_attack", false):
		var arrow := Card.create_by_id("quick_arrow")
		deck_manager.hand.append(arrow)
		buff_mgr.enchanted_quiver_charges -= 1
		deck_manager.hand_updated.emit()
		print("[MAIN] Enchanted Quiver: Quick Arrow added to hand! (%d charges left)" % buff_mgr.enchanted_quiver_charges)

	# Card-specific post-play effects
	if card.card_id == "shuriken_pouch":
		var shuriken_effect := OverflowEffect.create_manifest_shuriken(3, "Shuriken Pouch")
		overflow_manager.add_overflow_effect(shuriken_effect)

	if card.card_id == "bottomless_quiver":
		var quiver_effect := OverflowEffect.create_quiver(5, "Bottomless Quiver")
		overflow_manager.add_overflow_effect(quiver_effect)
		if quiver_ui:
			quiver_ui.refresh()

	if card.card_id == "reckless_strike":
		for i in range(2):
			var wound := Card.create_by_id("minor_wounds")
			deck_manager.shuffle_card_into_draw_pile(wound)
		add_battle_log("Reckless Strike: 2 Minor Wounds shuffled into your deck!", Color(1.0, 0.5, 0.3))
		print("[MAIN] Reckless Strike: shuffled 2 Minor Wounds into the draw pile")

	if card.card_id == "collect_arrows":
		# The two attack cards the player chose in the picker (still in the
		# discard pile); an unpicked play falls back to the two most recent.
		var collected = 0
		for pc in card.picked_cards:
			if collected >= 2:
				break
			var pi: int = deck_manager.discard_pile.find(pc)
			if pi >= 0:
				deck_manager.discard_pile.remove_at(pi)
				deck_manager.hand.append(pc)
				collected += 1
				print("[MAIN] Collect Arrows: retrieved %s from discard" % pc.card_name)
		var ca_fallback: bool = card.picked_cards.is_empty()
		card.picked_cards = []
		for i in range(deck_manager.discard_pile.size() - 1, -1, -1):
			if collected >= 2 or not ca_fallback:
				break
			var discard_card := deck_manager.discard_pile[i]
			if discard_card.is_attack():  # attack-specific: not offensive spells
				deck_manager.discard_pile.remove_at(i)
				deck_manager.hand.append(discard_card)
				collected += 1
				print("[MAIN] Collect Arrows: retrieved %s from discard" % discard_card.card_name)
		if collected > 0:
			deck_manager.hand_updated.emit()
			add_battle_log("Collect Arrows: retrieved %d attack card(s)!" % collected, Color(0.4, 0.8, 1.0))
		else:
			add_battle_log("Collect Arrows: no attack cards in discard pile!", Color(1.0, 0.6, 0.3))

	# Track last INSTANT card for Lethal Recall (instant cards mark "Instant" in
	# their description).
	if card.card_id != "lethal_recall" and "Instant" in card.description:
		_last_played_card = card
		_last_played_target = target

	# Loaded Die / House Money: the boost applies to every chance card in hand
	# (re-rolled now so the faces show it) and to every draw, until one chance
	# card is played — that play spends it.
	var odds_stats := player.get_stats()
	if card.card_id in ["loaded_die", "house_money"]:
		for oc in deck_manager.hand:
			if oc != card and oc.has_chance_effect():
				oc.rng_selected_index = -1
				oc.rng_outcomes.clear()
		_on_hand_updated()
	elif card.has_chance_effect() and odds_stats and odds_stats.next_odds_boost > 0.0:
		odds_stats.next_odds_boost = 0.0
		add_battle_log("The boosted odds are spent.", Color(0.7, 0.7, 0.8))

	# Lethal Recall: replay last card's effect 2 times
	if card.card_id == "lethal_recall" and _last_played_card:
		var replay_card := _last_played_card
		var replay_target = _last_played_target if is_instance_valid(_last_played_target) else null
		var stats := player.get_stats()
		var damage_reduction = 0.0
		var self_damage = 0.0
		if debuff_mgr:
			damage_reduction = debuff_mgr.get_damage_reduction_percent()
			self_damage = debuff_mgr.get_self_damage_percent()
		for i in range(2):
			progression_triggers.arm_pre_attack_passives(replay_card, replay_target)
			replay_card.execute(replay_target, stats, deck_manager, damage_reduction, self_damage, buff_mgr)
			progression_triggers.clear_pre_attack_passives()
			_apply_card_world_effects(replay_card, replay_target)
			# Most instants do their real work at the trigger site (Vengeful
			# Shield's stun, Reaper's Taking's teleport, Death Vortex's blast…);
			# replay that part as well, aimed at the original target.
			_fire_instant_site_effect(replay_card, {"target": replay_target, "replay": true})
			print("[MAIN] Lethal Recall: replayed %s (repeat %d/2)" % [replay_card.card_name, i + 1])
		add_battle_log("Lethal Recall: %s triggered 2 times!" % replay_card.card_name, Color(0.8, 0.4, 1.0))

	# Glut: apply card lockout
	if card.glut_tempo > 0:
		# The Glut is the full printed tempo AFTER this play: the ticks the
		# card still has to run (it resolves before its last tick) are added
		# on, since the Glut counts down with every tempo.
		var glut_play_left: int = 0
		if tempo_manager:
			glut_play_left = tempo_manager._owner_busy_ticks(0) + (1 if tempo_manager.resolving_in_tick else 0)
		# Speed Force: the Shock it absorbed takes tempo off this Glut.
		var glut_now: int = card.glut_tempo - NewCardsF.spend_glut_ignore(player, card.glut_tempo)
		if glut_now < card.glut_tempo:
			add_battle_log("Speed Force: %d of %s's Glut %d ignored." % [card.glut_tempo - glut_now, card.card_name, card.glut_tempo], Color(1.0, 1.0, 0.3))
		if glut_now > 0:
			glut_tempo_remaining = glut_now + maxi(0, glut_play_left)
			add_battle_log("Glutted for %d tempo! Cannot play cards." % glut_now, Color(1.0, 0.4, 0.4))
			print("[MAIN] Glut activated: %d tempo lockout (%d with the play's own %d ticks left)" % [glut_now, glut_tempo_remaining, glut_play_left])
			progression_triggers._trigger_skill_tree_stephen_on_glut(glut_now)

	# Queue entry already removed above — no further cleanup needed

	_on_hand_updated()
	update_deck_info()
	_refresh_unit_tracker()
	print("[MAIN] Card '%s' fully resolved" % card.card_name)

#endregion
#region TARGETING & EQUIPMENT RIDERS
func _get_distance_to_target(target) -> int:
	if not target or not target is Node3D:
		return 0
	var diff = player.position - target.position
	var flat_dist := Vector3(diff.x, 0, diff.z).length()
	return roundi(flat_dist / grid_manager.grid_size)

## Extra range a helm grants a card at play time. Kept in one place so the range
## preview and the range enforcement stay in lockstep.
##   - On-self +range from the item the card is slotted in (Dragon Skull +1 to
##     any offensive card; Monocle +5 to offensive ranged cards).
##   - 20/20 (Monocle's granted Maintain): +3 range on ranged offensive cards.
func _helm_range_bonus(card) -> int:
	if card == null:
		return 0
	var bonus := 0
	# Wand of Deliverance: +range on ALL cards while it is in a hand
	# (10% weaker — floored — from the off hand, like everything else).
	if player and player.get_inventory():
		for wr_w in player.get_inventory().equipped_weapons:
			if wr_w != null and wr_w.range_bonus_all_cards > 0:
				bonus += floori(wr_w.range_bonus_all_cards * wr_w.rider_scale())
	if not card.is_offensive():
		return bonus
	if card.slotted_in_item and card.slotted_in_item.has_method("get_on_self_bonus"):
		# The card's own view of the item: a plain (vanilla) slot carries no
		# riders (Monocle / Long Bow: "3 card slots (2 bonus, 1 plain)").
		var osb = card.get_on_self_bonus()
		var r := int(osb.get("range_offensive", 0))
		if r > 0 and (not osb.get("range_requires_ranged", false) or card.is_ranged):
			bonus += r
	if card.is_ranged and deck_manager:
		for mc in deck_manager.get_maintained_cards():
			if mc and mc.card_id == "twenty_twenty":
				bonus += 3
				break
	# Tigers Sunday Red: +range on ranged OFFENSIVE cards while equipped.
	if card.is_ranged and card.is_offensive() and player and player.get_stats():
		bonus += maxi(0, player.get_stats().equipment_ranged_range_bonus)
	return bonus

## Boot Holsters: "On-self: if an instant, deal 10 damage to the nearest enemy
## within 3 squares." Instants never go through a play (deck_manager refuses
## them; they fire from the hand), so the rider hangs off reaction_triggered —
## the one signal every way an instant fires emits.
## Phoenix Feather: "once per play" — an instant firing starts a play of its own.
func _phoenix_new_play(_card: Card) -> void:
	_phoenix_singed_this_play = false

func _slotted_instant_fired(card: Card) -> void:
	if card == null or card.slotted_in_item == null or not player or not enemy_spawner or not grid_manager:
		return
	var inst_dmg := int(card.get_on_self_bonus().get("instant_damage_nearest", 0))
	if inst_dmg <= 0:
		return
	var nearest := _nearest_enemy_to(player.position, enemy_spawner.get_living_enemies())
	if nearest and grid_manager.get_distance_in_cells(player.position, nearest.position) <= 3:
		nearest.take_damage(inst_dmg, true)
		add_battle_log("%s: %d damage to %s" % [card.slotted_in_item.item_name, inst_dmg, nearest.enemy_name], Color(0.8, 0.7, 0.4))

## Shamans mask: playing a UTILITY card zaps a random enemy within 3 tiles for
## a little INT-scaled spell damage. (The utility heal is applied in execute().)
func _helm_card_world_effects(card, target = null) -> void:
	if not card or not card.slotted_in_item or not player or not enemy_spawner or not grid_manager:
		return
	# Through the card, so a plain (vanilla) slot stays neutral: no wolf
	# (Dungeon Mastering), no vanishing (Houdini's) from a plain-slot card.
	var osb = card.get_on_self_bonus()

	# Shamans mask: a UTILITY card zaps a random enemy within 3. The zap is a
	# fixed 1 spell damage — capped at 1, no INT/enchant/sphere modifiers.
	# Utility = the type or the tag (CARD_TAXONOMY: Healthy Bliss).
	var is_utility: bool = card.card_type == Card.CardType.UTILITY or card.has_keyword("utility")
	if is_utility:
		var spell_dmg := int(osb.get("utility_spell_damage", 0))
		if spell_dmg > 0:
			var victim = _random_enemy_within(3)
			if victim:
				victim.take_damage(spell_dmg, true)
				add_battle_log("%s: %d spell damage to %s" % [card.slotted_in_item.item_name, spell_dmg, victim.enemy_name], Color(0.5, 0.85, 0.6))

	# (Boot Holsters' instant rider lives in _slotted_instant_fired: instants
	# fire from the hand and never pass through here.)

	# Gauntlets of Dungeon Mastering: a slotted card play summons a wolf.
	var wolf_count := int(osb.get("summon_wolf", 0))
	for _wi in range(wolf_count):
		_spawn_wolf()

	# Slotted Sash: a slotted UTILITY card Weakens a random enemy within 5.
	if is_utility and int(osb.get("utility_weaken", 0)) > 0:
		var sash_victim = _random_enemy_within(5)
		if sash_victim and sash_victim.has_method("apply_debuff"):
			sash_victim.apply_debuff("weaken", int(osb["utility_weaken"]))
			add_battle_log("%s: %s Weakened" % [card.slotted_in_item.item_name, sash_victim.enemy_name], Color(0.6, 0.6, 0.85))

	# Tactical belt: a slotted card detonates around its target (enemies only).
	# Only a card AIMED AT AN ENEMY (the tooltip): a self- or ally-targeted
	# card used to blast every enemy standing next to the player/ally.
	if int(osb.get("target_aoe_damage", 0)) > 0 and target is Enemy and is_instance_valid(target):
		var blast := int(osb["target_aoe_damage"])
		var blast_hits := 0
		for be in enemy_spawner.get_living_enemies():
			if be and is_instance_valid(be) and grid_manager.get_distance_in_cells(target.position, be.position) <= 1:
				be.take_damage(blast, true)
				blast_hits += 1
		if blast_hits > 0:
			add_battle_log("%s: explosive hits %d for %d" % [card.slotted_in_item.item_name, blast_hits, blast], Color(1.0, 0.6, 0.3))

	# Houdinis Slippers: any slotted card turns the player invisible for a while.
	var invis_tempo := int(osb.get("invisible_tempo", 0))
	if invis_tempo > 0:
		var bm := player.get_buff_manager()
		if bm:
			bm.apply_buff(Buff.create_invisible(invis_tempo, card.slotted_in_item.item_name))
			_set_player_invisible(true)
			add_battle_log("%s: you vanish for %d tempo" % [card.slotted_in_item.item_name, invis_tempo], Color(0.7, 0.7, 0.9))

	# Shadow Cowl: an offensive slotted card lets you shift — the next N tiles
	# of movement are free (no tempo, no flash).
	if card.is_offensive() and int(osb.get("offensive_shift", 0)) > 0:
		var cowl_stats := player.get_stats()
		if cowl_stats:
			cowl_stats.free_move_tiles += int(osb["offensive_shift"])
			add_battle_log("%s: shift — next %d tiles are free" % [card.slotted_in_item.item_name, int(osb["offensive_shift"])], Color(0.6, 0.6, 0.85))

## Elemental Trail Blazers: if the player moved on flash points and the boots are
## worn, ignite the tile they just left. Damage scales with INT like a spell.
func _maybe_drop_fire_trail(cell: Vector2i) -> void:
	if not player or not grid_manager:
		return
	var stats := player.get_stats()
	if not stats or not stats.flash_movement_enabled:
		return  # only "when moving with flash points"
	var inv := player.get_inventory()
	if not inv:
		return
	var dmg := 0
	var persist := 0
	for boot in inv.equipped_boots:
		if boot and boot.fire_trail_damage > 0:
			dmg = boot.fire_trail_damage
			persist = boot.fire_trail_tempo
			break
	if dmg <= 0:
		return
	# Skip if a fire spot already burns here.
	for spot in _fire_spots:
		if spot["cell"] == cell:
			return
	# Fire spots deal INT/5 (min 1) — deliberately NOT the full spell pipeline.
	var scaled: int = maxi(1, floori(stats.intelligence / 5.0))
	var node := _make_fire_spot_visual(grid_manager.grid_to_world(cell))
	add_child(node)
	_fire_spots.append({"cell": cell, "tempo": persist, "damage": scaled, "node": node})

func _make_fire_spot_visual(world_pos: Vector3) -> Node3D:
	# The same flame as every fire hazard, a little smaller: a spot, not a wall.
	return FireTileSpriteScript.make(Vector3(world_pos.x, 0.0, world_pos.z), 0.8)

## Per-tempo: burn any enemy standing on a fire spot (which then extinguishes),
## and age out spots whose timer has run down.
func _update_fire_spots(amount: int) -> void:
	if _fire_spots.is_empty() or not grid_manager or not enemy_spawner:
		return
	var survivors: Array = []
	for spot in _fire_spots:
		var extinguished := false
		for e in enemy_spawner.get_living_enemies():
			if e and is_instance_valid(e) and grid_manager.world_to_grid(e.position) == spot["cell"]:
				e.take_damage(spot["damage"], true, DamageTypes.Type.FIRE)
				add_battle_log("Fire scorches %s for %d!" % [e.enemy_name, spot["damage"]], Color(1.0, 0.5, 0.1))
				extinguished = true
				break
		spot["tempo"] -= amount
		if extinguished or spot["tempo"] <= 0:
			if is_instance_valid(spot["node"]):
				spot["node"].queue_free()
		else:
			survivors.append(spot)
	_fire_spots = survivors

#endregion
#region BULLET CASINGS (Chewbaccas Bandolier)
# ============================================
# BULLET CASINGS (Chewbaccas Bandolier)
# ============================================

## After a ranged offensive card, the bandolier ejects a casing. The first one
## lands on the wearer's square; while that square holds a casing, later ones
## bounce to a random adjacent square without one. Fully surrounded = no drop.
func _maybe_drop_bullet_casing(card) -> void:
	if not player or not grid_manager or card == null:
		return
	if not (card.is_offensive() and card.is_ranged):
		return
	var inv := player.get_inventory()
	if not inv:
		return
	var dmg := 0
	var persist := 0
	for chest in inv.equipped_chests:
		if chest and chest.casing_damage > 0:
			dmg = chest.casing_damage
			persist = maxi(1, chest.casing_tempo)
			break
	if dmg <= 0:
		return
	var player_cell: Vector2i = grid_manager.world_to_grid(player.position)
	var drop_cell := player_cell
	if _casing_at(player_cell):
		var open: Array = []
		for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
				Vector2i(1,1), Vector2i(1,-1), Vector2i(-1,1), Vector2i(-1,-1)]:
			var c: Vector2i = player_cell + off
			if not _casing_at(c) and not (c in player.blocked_tiles):
				open.append(c)
		if open.is_empty():
			print("[MAIN] Bandolier: fully surrounded by casings — no drop")
			return
		drop_cell = open[randi() % open.size()]
	var node := _make_casing_visual(grid_manager.grid_to_world(drop_cell))
	add_child(node)
	_bullet_casings.append({"cell": drop_cell, "tempo": persist, "damage": dmg, "node": node})

func _casing_at(cell: Vector2i) -> bool:
	for casing in _bullet_casings:
		if casing["cell"] == cell:
			return true
	return false

func _make_casing_visual(world_pos: Vector3) -> Node3D:
	var n := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.12
	mesh.bottom_radius = 0.15
	mesh.height = 0.12
	n.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.65, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(0.6, 0.45, 0.1)
	n.material_override = mat
	n.position = Vector3(world_pos.x, 0.07, world_pos.z)
	return n

## Per-tempo: a casing explodes when an enemy stands on it, or when its timer
## runs out — 8 damage to enemies within 1 square. Allies, summons, and the
## player are never hurt.
func _update_bullet_casings(amount: int) -> void:
	if _bullet_casings.is_empty() or not grid_manager or not enemy_spawner:
		return
	var survivors: Array = []
	for casing in _bullet_casings:
		var stepped := false
		for e in enemy_spawner.get_living_enemies():
			if e and is_instance_valid(e) and grid_manager.world_to_grid(e.position) == casing["cell"]:
				stepped = true
				break
		casing["tempo"] -= amount
		if stepped or casing["tempo"] <= 0:
			var blast_pos: Vector3 = grid_manager.grid_to_world(casing["cell"])
			var hit := 0
			for e in enemy_spawner.get_living_enemies():
				if e and is_instance_valid(e) and grid_manager.get_distance_in_cells(blast_pos, e.position) <= 1:
					e.take_damage(casing["damage"], true)
					hit += 1
			if hit > 0:
				add_battle_log("Casing explodes! %d damage to %d enem%s" % [casing["damage"], hit, "y" if hit == 1 else "ies"], Color(1.0, 0.7, 0.2))
			if is_instance_valid(casing["node"]):
				casing["node"].queue_free()
		else:
			survivors.append(casing)
	_bullet_casings = survivors

func _clear_bullet_casings() -> void:
	for casing in _bullet_casings:
		if is_instance_valid(casing["node"]):
			casing["node"].queue_free()
	_bullet_casings.clear()

#endregion
#region SANGUINE THE PENGUIN (Nine Ruins of Sanguine)
# ============================================
# SANGUINE THE PENGUIN (Nine Ruins of Sanguine)
# ============================================

const VITALITY_WINDOW_TEMPO := 5
const BASTION_FLIGHT_TEMPO := 10

## Bouncing Shield: the shield leaves the arm for BASTION_FLIGHT_TEMPO. The
## flight and the banked armor live on the thrower's PlayerStats (they
## survive a change of area); while it is away the card cannot be played
## again (Card.bastion_shield_in_flight, synced from the active player);
## when it returns the armor it took comes back, straight to the pile (no
## armor-gain riders).
func _throw_bastion(armor_out: int) -> void:
	var st := player.get_stats() if player else null
	if st == null:
		return
	st.bastion_armor_out += armor_out
	st.bastion_flight_tempo = BASTION_FLIGHT_TEMPO
	_sync_bastion_flag()
	_on_hand_updated()  # grey a Bouncing Shield already in hand

func _sync_bastion_flag() -> void:
	var st := player.get_stats() if player else null
	Card.bastion_shield_in_flight = st != null and st.bastion_flight_tempo > 0

func _update_bastion_return(amount: int) -> void:
	var st := player.get_stats() if player else null
	if st == null:
		return
	_sync_bastion_flag()
	if st.bastion_flight_tempo <= 0:
		return
	st.bastion_flight_tempo -= amount
	if st.bastion_flight_tempo > 0:
		return
	st.bastion_flight_tempo = 0
	Card.bastion_shield_in_flight = false
	if st.bastion_armor_out > 0:
		st.current_armor += st.bastion_armor_out
		st.armor_changed.emit(st.current_armor)
		add_battle_log("The shield returns — %d armor back on your arm." % st.bastion_armor_out, Color(0.6, 0.75, 1.0))
	else:
		add_battle_log("The shield returns to your arm.", Color(0.6, 0.75, 1.0))
	st.bastion_armor_out = 0
	_on_hand_updated()

var _vitality_window: Dictionary = {}   # Nine Ruins: {weapon, tempo} while the nine stacks wait for Sanguine's card

## Nine Ruins at 9 Vitality: fire Sanguine's instant if it is in hand and
## call the penguin. Returns false when the card is not there.
func _try_call_penguin(vw: ItemData) -> bool:
	var vt := deck_manager.trigger_reactions("on_vitality_9")
	if vt.is_empty():
		return false
	for vt_card in vt:
		vt_card.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
	vw.vitality_stacks = 0
	_vitality_window = {}
	_summon_penguin()
	return true

## The 5-tempo window after Vitality peaks: the card arriving in hand calls
## the penguin; the window closing purges the stacks and discards the card.
func _update_vitality_window(amount: int) -> void:
	if _vitality_window.is_empty():
		return
	var vw: ItemData = _vitality_window.get("weapon")
	if vw == null or not (vw in player.get_inventory().equipped_weapons):
		_vitality_window = {}
		return
	if _try_call_penguin(vw):
		return
	_vitality_window["tempo"] = int(_vitality_window["tempo"]) - amount
	if int(_vitality_window["tempo"]) > 0:
		return
	vw.vitality_stacks = 0
	_vitality_window = {}
	for c in deck_manager.draw_pile.duplicate():
		if c.card_type == Card.CardType.REACTION and c.reaction_trigger == "on_vitality_9":
			deck_manager.draw_pile.erase(c)
			deck_manager.discard_pile.append(c)
	add_battle_log("The Vitality fades — Sanguine's card was not drawn in time.", Color(0.6, 0.6, 0.7))
	update_deck_info()

func _summon_penguin() -> void:
	if _penguin != null and is_instance_valid(_penguin):
		return
	if not grid_manager or not player:
		return
	var pcell: Vector2i = grid_manager.world_to_grid(player.position)
	# Beside the player; when all four sides are taken, the nearest open tile.
	var wider: Array = _free_cells_near(pcell, 1)
	var spawn: Vector2i = wider[0] if not wider.is_empty() else pcell + Vector2i(1, 0)
	for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var c: Vector2i = pcell + off
		if _cell_is_empty_for_summon(c):
			spawn = c
			break
	var peng := PenguinScript.new()
	add_child(peng)
	peng.setup(grid_manager, grid_manager.grid_to_world(spawn))
	# Every point Sanguine bleeds heals the wielder for half.
	peng.hurt.connect(func(amount):
		if player and player.get_stats() and amount > 0:
			player.get_stats().heal(maxi(1, floori(amount / 2.0))))
	peng.died.connect(func(p): _garmr_death_stack(p.position); _penguin = null)
	_penguin = peng
	add_battle_log("Sanguine the blood penguin waddles forth!", Color(0.9, 0.4, 0.4))

## Per-tempo: Sanguine mimics the wielder — never straying more than a square —
## and pecks a melee-range enemy every 5 tempo.
func _update_penguin(amount: int) -> void:
	if _penguin == null or not is_instance_valid(_penguin) or _penguin.is_dead:
		return
	if not grid_manager or not player:
		return
	var pcell: Vector2i = grid_manager.world_to_grid(player.position)
	var mycell: Vector2i = _penguin.get_cell()
	if (absi(pcell.x - mycell.x) > 1 or absi(pcell.y - mycell.y) > 1) and _penguin.can_move_now():
		var dest := pcell + Vector2i(1, 0)
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var c: Vector2i = pcell + off
			if not (c in player.blocked_tiles):
				dest = c
				break
		_penguin.move_to_cell(dest)
	_penguin.attack_accum += amount
	if _penguin.attack_accum >= _penguin.ATTACK_INTERVAL and enemy_spawner:
		_penguin.attack_accum = 0
		var prey := _nearest_reachable_enemy_to(_penguin.position, enemy_spawner.get_living_enemies())
		if prey and grid_manager.get_distance_in_cells(_penguin.position, prey.position) <= 1.5 and _penguin.can_attack_now():
			var peck: int = _penguin.outgoing_damage(_penguin.BASE_ATTACK)
			if peck <= 0:
				add_battle_log("Sanguine pecks blindly and misses.", Color(0.7, 0.7, 0.7))
			else:
				prey.take_damage(peck, false)
				add_battle_log("Sanguine pecks %s for %d!" % [prey.enemy_name, peck], Color(0.9, 0.4, 0.4))
				_belthronding_share(_penguin.position, peck)

func _clear_penguin() -> void:
	if _penguin and is_instance_valid(_penguin):
		_penguin.queue_free()
	_penguin = null

#endregion
#region WEAPON CARD RIDERS (weapons pass 1)
# ============================================
# WEAPON CARD RIDERS (weapons pass 1) — generic post-resolution effects
# ============================================

func _feral_current_color(item: ItemData, card: Card) -> String:
	## The element a feral-slotted card counts as RIGHT NOW: a conversion
	## override when one is held, its slot's printed color otherwise.
	if card.has_meta("feral_color"):
		return str(card.get_meta("feral_color"))
	return item.get_slot_color(card)

func _feral_conversion_effects(card: Card) -> void:
	## Feral Evocation: playing a slotted elemental card converts every OTHER
	## card slotted in the staff that is currently IN HAND to its element —
	## cards not in hand keep their color (they weren't there to be swayed).
	## Each actual change zaps a random enemy within 4 squares. Conversion
	## resets when a card leaves the hand (cleared on draw in DeckManager).
	if card == null or card.slotted_in_item == null or not card.slotted_in_item.feral_weapon:
		return
	var fe_item = card.slotted_in_item
	var fe_color := _feral_current_color(fe_item, card)
	if fe_color == "":
		return
	for fe_other in deck_manager.hand:
		if fe_other == card or fe_other.slotted_in_item != fe_item:
			continue
		if fe_item.is_vanilla_slot(fe_other):
			continue  # a plain slot has no color to convert
		if _feral_current_color(fe_item, fe_other) == fe_color:
			continue
		fe_other.set_meta("feral_color", fe_color)
		add_battle_log("Feral Evocation: %s turns %s!" % [fe_other.card_name, fe_color], Color(0.8, 0.5, 1.0))
		if fe_item.feral_change_damage > 0:
			var fe_victim = _random_enemy_within(4)
			if fe_victim:
				fe_victim.take_damage(fe_item.feral_change_damage, true)
				add_battle_log("The staff lashes out: %d damage to %s!" % [fe_item.feral_change_damage, fe_victim.enemy_name], Color(0.8, 0.5, 1.0))

func _weapon_post_card_effects(card: Card, target) -> void:
	if card == null or not player or not deck_manager:
		return
	var stats := player.get_stats()
	if stats == null:
		return

	# Feral Evocation: the played color pollinates the rest of the hand.
	_feral_conversion_effects(card)

	# Shepherds Crook: every targeted card play pulls its target one square
	# toward the wielder — enemies and allies alike.
	if target != null and is_instance_valid(target) and target != player and player.get_inventory():
		var pull_amt := 0
		for pull_w in player.get_inventory().equipped_weapons:
			if pull_w != null and pull_w.card_pull_target > 0:
				pull_amt += pull_w.card_pull_target
		if pull_amt > 0:
			_pull_toward_player(target, pull_amt)

	# Hard Helmet (Construction Hammer): a utility play can trigger the instant.
	if card.card_type == Card.CardType.UTILITY:
		var hh := deck_manager.trigger_reactions("on_utility_played")
		for hh_card in hh:
			hh_card.execute(null, stats, deck_manager, 0.0, 0.0, player.get_buff_manager())
			_fire_instant_site_effect(hh_card, {"target": target})

	# Psionic Flow, attack mode: the strike hits harder and shoves ("when you
	# play an offensive card targeting an enemy" — spells too, designer
	# 2026-11-21; it was attacks only).
	if card.is_offensive() and target and is_instance_valid(target) and target is Enemy:
		var pf := deck_manager.trigger_reactions("psionic_flow")
		for pf_card in pf:
			_fire_instant_site_effect(pf_card, {"target": target, "mode": "attack"})

	# Poseidons Trident: the thrust continues through the target in a line
	# ("your attacks").
	if card.is_attack() and target and is_instance_valid(target) and target is Enemy \
			and card.last_damage_dealt > 0 and grid_manager and enemy_spawner:
		var pierce := 0
		var pt_inv := player.get_inventory()
		if pt_inv:
			for pw in pt_inv.equipped_weapons:
				if pw and pw.pierce_targets > 1:
					# The squares past the target take the off-hand modifier.
					pierce = 1 + pw.rider_int(pw.pierce_targets - 1)
					break
		if pierce > 1:
			var dirv: Vector3 = target.position - player.position
			var step := Vector2i(signi(roundi(dirv.x)), 0) if absf(dirv.x) >= absf(dirv.z) \
				else Vector2i(0, signi(roundi(dirv.z)))
			if step != Vector2i.ZERO:
				var tcell: Vector2i = grid_manager.world_to_grid(target.position)
				for i in range(1, pierce):
					var c: Vector2i = tcell + step * i
					for e in enemy_spawner.get_living_enemies():
						if e != target and e and is_instance_valid(e) and grid_manager.world_to_grid(e.position) == c:
							e.take_damage(card.last_damage_dealt, true)
							add_battle_log("The trident runs %s through!" % e.enemy_name, Color(0.4, 0.7, 0.9))

	# Nine Ruins of Sanguine: attacks build Vitality; the ninth calls the
	# penguin ("every attack" — spells do not).
	if card.is_attack():
		var nr_inv := player.get_inventory()
		if nr_inv:
			for vw in nr_inv.equipped_weapons:
				if vw and vw.vitality_weapon:
					var penguin_alive: bool = _penguin != null and is_instance_valid(_penguin)
					if not penguin_alive and vw.vitality_stacks < 9:
						vw.vitality_stacks += 1
						if vw.vitality_stacks >= 9:
							# The nine hold for 5 tempo: Sanguine's card in hand within
							# that window calls him; otherwise the stacks purge, the card
							# is discarded and no penguin comes (_update_vitality_window).
							if not _try_call_penguin(vw):
								_vitality_window = {"weapon": vw, "tempo": VITALITY_WINDOW_TEMPO}
								add_battle_log("Vitality peaks — Sanguine waits %d tempo for his card." % VITALITY_WINDOW_TEMPO, Color(0.6, 0.6, 0.7))
						else:
							print("[MAIN] %s: Vitality %d/9" % [vw.item_name, vw.vitality_stacks])
					break

#endregion
#region DEATH STACKS (Hide of Garmr Lv.3)
# ============================================
# DEATH STACKS (Hide of Garmr Lv.3)
# ============================================

## Any death within the hide's radius — enemy, wolf, worm, or Frankenstein —
## feeds the frenzy: +5% crit damage per stack. The 5th stack purges them all
## and tears 10% of the wearer's CURRENT health away.
func _garmr_death_stack(death_pos: Vector3) -> void:
	if not player or not grid_manager:
		return
	var inv := player.get_inventory()
	var stats := player.get_stats()
	if not inv or not stats:
		return
	for chest in inv.equipped_chests:
		if chest == null or chest.death_crit_stack_radius <= 0:
			continue
		if grid_manager.get_distance_in_cells(player.position, death_pos) > chest.death_crit_stack_radius:
			continue
		chest.death_crit_stacks += 1
		if chest.death_crit_stacks >= 5:
			chest.death_crit_stacks = 0
			stats.death_stack_crit_damage = 0.0
			var recoil: int = maxi(1, floori(stats.current_health * 0.10))
			stats.take_direct_damage(recoil)
			add_battle_log("%s: frenzy purged — %d recoil damage!" % [chest.item_name, recoil], Color(0.9, 0.3, 0.3))
		else:
			stats.death_stack_crit_damage = chest.death_crit_stacks * chest.death_crit_damage_per_stack / 100.0
			add_battle_log("%s: %d death stack(s), +%d%% crit damage" % [chest.item_name,
				chest.death_crit_stacks, int(chest.death_crit_stacks * chest.death_crit_damage_per_stack)], Color(0.8, 0.5, 0.5))

#endregion
#region WOLVES (Gauntlets of Dungeon Mastering)
# ============================================
# WOLVES (Gauntlets of Dungeon Mastering)
# ============================================

const WOLF_PACK_CAP := 3

func _spawn_wolf() -> void:
	if not grid_manager or not player:
		return
	_wolves = _wolves.filter(func(w): return is_instance_valid(w) and not w.is_dead)
	if _wolves.size() >= WOLF_PACK_CAP:
		add_battle_log("The pack is full (%d wolves)." % WOLF_PACK_CAP, Color(0.7, 0.7, 0.8))
		return
	var player_cell := grid_manager.world_to_grid(player.position)
	# Beside the player; when all four sides are taken, the nearest open tile.
	var wider: Array = _free_cells_near(player_cell, 1)
	var spawn_cell = wider[0] if not wider.is_empty() else player_cell + Vector2i(1, 0)
	for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var c = player_cell + off
		if _cell_is_empty_for_summon(c):
			spawn_cell = c
			break
	var wolf := WolfScript.new()
	add_child(wolf)
	wolf.setup(grid_manager, grid_manager.grid_to_world(spawn_cell))
	wolf.died.connect(func(w): _garmr_death_stack(w.position); _wolves.erase(w))
	_wolves.append(wolf)
	add_battle_log("A wolf answers the call! (%d in the pack)" % _wolves.size(), Color(0.7, 0.7, 0.8))

## Seance: raise a Specter on `cell`. Returns the node, or null when the
## tile is unusable.
func _spawn_specter(cell: Vector2i, hp: int) -> Node3D:
	if not grid_manager:
		return null
	_specters = _specters.filter(func(s): return is_instance_valid(s) and not s.is_dead)
	var sp := SpecterScript.new()
	add_child(sp)
	sp.setup(grid_manager, grid_manager.grid_to_world(cell), hp)
	sp.specter_died.connect(_on_specter_died)
	_specters.append(sp)
	return sp

func _on_specter_died(sp, killed: bool) -> void:
	_specters.erase(sp)
	if not killed:
		add_battle_log("The Specter fades.", Color(0.6, 0.5, 0.8))
		return
	var killer = sp.last_attacker
	if killer != null and is_instance_valid(killer) and killer.has_method("take_damage") and not bool(killer.get("is_dead")):
		killer.take_damage(sp.death_damage, true)
		_belthronding_share(sp.position, sp.death_damage)  # an ally's damage like any other summon's
		add_battle_log("Seance: the Specter is destroyed — %d damage to %s!" % [sp.death_damage, killer.enemy_name if "enemy_name" in killer else "its killer"], Color(0.7, 0.5, 1.0))

func _update_specters(amount: int) -> void:
	for sp in _specters.duplicate():
		if is_instance_valid(sp) and not sp.is_dead:
			sp.tick(amount)

func _clear_specters() -> void:
	for sp in _specters:
		if is_instance_valid(sp):
			sp.queue_free()
	_specters.clear()

## True when `cell` is walkable and holds no enemy, player or summon.
func _cell_is_empty_for_summon(cell: Vector2i) -> bool:
	if not grid_manager or cell.x < 0 or cell.y < 0 or cell.x >= grid_manager.grid_width or cell.y >= grid_manager.grid_height:
		return false
	if player and (cell in player.blocked_tiles):
		return false
	if cell in _living_enemy_cells():
		return false
	for p in _all_players() + _dojo_allies:
		if is_instance_valid(p) and grid_manager.world_to_grid(p.position) == cell:
			return false
	for s in _all_summon_nodes():
		if is_instance_valid(s) and not bool(s.get("is_dead")) and grid_manager.world_to_grid(s.position) == cell:
			return false
	return true

## Every living summon node right now (the EnemySpawner list is only
## refreshed per tempo).
func _all_summon_nodes() -> Array:
	var out: Array = _frankensteins + _summoned_worms + _wolves + _specters + _skeletons + _spirit_bows + _clones
	if _penguin != null and is_instance_valid(_penguin):
		out.append(_penguin)
	return out

## Is this node one of the player's summons (wolf, specter, worm…)?
func _is_summon(node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	return node in _all_summon_nodes() or (enemy_spawner != null and node in enemy_spawner.summons)

func _clear_wolves() -> void:
	for w in _wolves:
		if is_instance_valid(w):
			w.queue_free()
	_wolves.clear()

## Per-tempo wolf AI: moves 2 tiles per 3 tempo toward the nearest enemy,
## attacks every 5 tempo when adjacent. Wolfpack: each OTHER living wolf grants
## +20% attack damage and +1 bleed stack on hits.
func _update_wolves(amount: int) -> void:
	if _wolves.is_empty():
		return
	_wolves = _wolves.filter(func(w): return is_instance_valid(w) and not w.is_dead)
	if not grid_manager or not enemy_spawner:
		return
	var enemies := enemy_spawner.get_living_enemies()
	var blocked := player.blocked_tiles
	var pack_others: int = max(0, _wolves.size() - 1)
	var wolf_cells: Array = []
	for w in _wolves:
		wolf_cells.append(w.get_cell())
	for w in _wolves.duplicate():
		if not is_instance_valid(w) or w.is_dead:
			continue
		var target_enemy := _nearest_reachable_enemy_to(w.position, enemies)
		if target_enemy == null:
			continue
		var tcell := grid_manager.world_to_grid(target_enemy.position)
		w.attack_accum = mini(w.attack_accum + amount, w.ATTACK_INTERVAL)  # a walk never banks swings
		if _manhattan(w.get_cell(), tcell) <= 1:
			if w.attack_accum >= w.ATTACK_INTERVAL and w.can_attack_now():
				w.attack_accum -= w.ATTACK_INTERVAL
				var dmg: int = w.outgoing_damage(floori(w.BASE_ATTACK * (1.0 + 0.2 * pack_others)))
				if dmg <= 0:
					add_battle_log("A wolf snaps blindly and misses.", Color(0.7, 0.7, 0.7))
					continue
				target_enemy.take_damage(dmg, true)
				if target_enemy.has_method("apply_debuff"):
					target_enemy.apply_debuff("bleed", 1 + pack_others)
				add_battle_log("Wolf bites %s for %d (+%d bleed)!" % [target_enemy.enemy_name, dmg, 1 + pack_others], Color(0.7, 0.7, 0.8))
				_belthronding_share(w.position, dmg)
			continue
		if not w.can_move_now():
			w.move_accum = 0
			continue
		w.move_accum += amount
		if w.move_accum >= w.MOVE_INTERVAL * w.move_cost_mult():
			w.move_accum -= w.MOVE_INTERVAL * w.move_cost_mult()
			var cur = w.get_cell()
			wolf_cells.erase(cur)
			for _step in range(w.MOVE_STEPS):
				var tc := grid_manager.world_to_grid(target_enemy.position)
				if _manhattan(cur, tc) <= 1:
					break
				var nxt := _rat_step_toward(cur, tc, blocked, _living_enemy_cells(), wolf_cells)
				if nxt == cur:
					break
				cur = nxt
			wolf_cells.append(cur)
			if cur != w.get_cell():
				w.move_to_cell(cur)
	_wolves = _wolves.filter(func(w): return is_instance_valid(w) and not w.is_dead)

#endregion
#region RANGED PASS: SKELETONS, SPIRIT BOWS, MARK ZONES
# ============================================
# RANGED PASS: SKELETONS, SPIRIT BOWS, MARK ZONES
# ============================================

## Sack of Bone Arrows: a kill made with a card slotted in the quiver raises a
## skeleton at half the victim's max health, on or beside the corpse's cell.
func _spawn_bone_skeleton(hp: int, near_pos: Vector3) -> void:
	_spawn_summon(hp, near_pos, "skeleton")

## Shared spawn for every summoned melee ally: bone-arrow skeletons and the
## manifest summons (skeleton / spirit / golem). All share the 3-summon cap
## and the _update_skeletons brain.
func _spawn_summon(hp: int, near_pos: Vector3, kind := "skeleton") -> void:
	if not grid_manager:
		return
	_skeletons = _skeletons.filter(func(s): return is_instance_valid(s) and not s.is_dead)
	# The cap is the item / manifest summons'; card summons stand outside it.
	if _skeletons.filter(func(s): return not s.from_card).size() >= 3:
		add_battle_log("The summons will not answer — three already stand.", Color(0.8, 0.85, 0.75))
		return
	var corpse_cell := grid_manager.world_to_grid(near_pos)
	var spawn_cell = corpse_cell
	if not _cell_is_empty_for_summon(spawn_cell):
		for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var c = corpse_cell + off
			if _cell_is_empty_for_summon(c):
				spawn_cell = c
				break
	var skel := SkeletonScript.new()
	add_child(skel)
	skel.setup(grid_manager, grid_manager.grid_to_world(spawn_cell), hp, kind)
	skel.summoner = player
	skel.died.connect(func(s): _garmr_death_stack(s.position); _skeletons.erase(s))
	_skeletons.append(skel)
	add_battle_log("A %s answers the call! (%d/3, %d HP)" % [skel.display_name, _skeletons.size(), hp], Color(0.8, 0.85, 0.75))

## The summons' brain (designer, 2026-10-28): a summon moves on its own, its
## move rate each tempo (a skeleton 1 space every tempo, a hound 2), always
## the way the player who summoned it is going — unless it is engaged: an
## enemy beside it, which it fights instead (the Battle Turtle, which has no
## attack, just holds there). A wall, an enemy or another unit in the way
## stops the march until the way clears.
func _update_skeletons(amount: int) -> void:
	if _skeletons.is_empty():
		return
	_skeletons = _skeletons.filter(func(s): return is_instance_valid(s) and not s.is_dead)
	if not grid_manager or not enemy_spawner:
		return
	var enemies := enemy_spawner.get_living_enemies()
	for s in _skeletons.duplicate():
		if not is_instance_valid(s) or s.is_dead:
			continue
		if s.kind == "battle_turtle":
			_regain_turtle_armor(s, amount)
		var engaged: Enemy = _enemy_beside(s.get_destination_cell(), enemies)
		if engaged != null:
			s.move_accum = 0
			if s.base_attack <= 0:
				continue  # the Battle Turtle holds the line beside it, no bite
			s.attack_accum += amount
			if s.attack_accum >= s.attack_interval and s.can_attack_now():
				s.attack_accum -= s.attack_interval
				var hit: int = s.outgoing_damage(s.base_attack)
				if hit <= 0:
					add_battle_log("%s swings blindly and misses." % s.display_name, Color(0.7, 0.7, 0.7))
					continue
				engaged.take_damage(hit, true)
				add_battle_log("%s rakes %s for %d!" % [s.display_name, engaged.enemy_name, hit], Color(0.8, 0.85, 0.75))
				_belthronding_share(s.position, hit)
			continue
		# Not engaged: the wind-up waits for the next fight (never banks hits).
		s.attack_accum = mini(s.attack_accum + amount, s.attack_interval)
		var lead = s.summoner if s.summoner != null and is_instance_valid(s.summoner) else player
		var dir: Vector2i = lead.get_heading() if lead and lead.has_method("get_heading") else Vector2i.ZERO
		if dir == Vector2i.ZERO:
			continue
		if not s.can_move_now():
			s.move_accum = 0   # stunned, rooted or frozen: it stays put
			continue
		s.move_accum += amount
		var cur: Vector2i = s.get_destination_cell()
		var start_cell := cur
		var cost: int = s.move_interval * s.move_cost_mult() + vortex_drag(cur)   # Slowed: each move costs more; an Air Totem's vortex drags
		while s.move_accum >= cost:
			s.move_accum -= cost
			var stopped := false
			for _step in range(s.move_steps):
				var nxt: Vector2i = cur + dir
				if not _summon_can_step(nxt, s, cur):
					stopped = true
					break
				cur = nxt
				if _enemy_beside(cur, enemies) != null:
					stopped = true   # walked into a fight
					break
			if stopped:
				s.move_accum = 0
				break
		if cur != start_cell:
			s.move_to_cell(cur)
	_skeletons = _skeletons.filter(func(s): return is_instance_valid(s) and not s.is_dead)

## A living enemy on a tile beside `cell` (or on it), else null.
func _enemy_beside(cell: Vector2i, enemies: Array) -> Enemy:
	for e in enemies:
		if is_instance_valid(e) and _manhattan(cell, grid_manager.world_to_grid(e.position)) <= 1:
			return e
	return null

## Can summon `who` step onto `cell`: on the map, floor, no wall or obstacle,
## no enemy, player or other summon there (or headed there).
func _summon_can_step(cell: Vector2i, who, from: Vector2i = Vector2i(-9999, -9999)) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= grid_manager.grid_width or cell.y >= grid_manager.grid_height:
		return false
	# From `from`: up or down one level a step, no marching up a cliff.
	if from.x > -9000 and dungeon_manager and not dungeon_manager.can_step(from, cell):
		return false
	if player and (cell in player.blocked_tiles):
		return false
	if dungeon_manager and not dungeon_manager.is_floor(cell):
		return false
	if cell in _living_enemy_cells():
		return false
	for p in _all_players() + _dojo_allies:
		if is_instance_valid(p) and grid_manager.world_to_grid(p.position) == cell:
			return false
	for u in _all_summon_nodes():
		if u == who or not is_instance_valid(u) or u.get("is_dead") == true:
			continue
		var uc: Vector2i = u.get_destination_cell() if u.has_method("get_destination_cell") else grid_manager.world_to_grid(u.position)
		if uc == cell:
			return false
	return true

## The summon cards (designer, 2026-10-27): stats per card, `count` allies
## around the aimed point. HP is the card's; the rest is the kind's (see
## summoned_skeleton.gd setup).
const CARD_SUMMONS := {
	"summon_skeleton": {"kind": "card_skeleton", "hp": 10, "count": 1},
	"skeleton_army": {"kind": "card_skeleton", "hp": 10, "count": 4},
	"summon_battle_turtle": {"kind": "battle_turtle", "hp": 25, "count": 1},
	"turtle_power": {"kind": "battle_turtle", "hp": 25, "count": 3},
	"summon_shadow_hound": {"kind": "shadow_hound", "hp": 10, "count": 1},
}

func _summon_from_card(card_id: String, aim: Vector3) -> void:
	if not grid_manager or not player or not CARD_SUMMONS.has(card_id):
		return
	var spec: Dictionary = CARD_SUMMONS[card_id]
	var stats := player.get_stats()
	var summoner_int: int = stats.intelligence if stats else 0
	var cells := _free_cells_near(grid_manager.world_to_grid(aim), int(spec["count"]))
	if cells.is_empty():
		add_battle_log("%s fizzles — no room there." % Card.create_by_id(card_id).card_name, Color(0.7, 0.7, 0.7))
		return
	for cell in cells:
		var s := SkeletonScript.new()
		add_child(s)
		s.setup(grid_manager, grid_manager.grid_to_world(cell), int(spec["hp"]), str(spec["kind"]), summoner_int)
		s.summoner = player
		s.died.connect(func(dead): _garmr_death_stack(dead.position); _skeletons.erase(dead))
		_skeletons.append(s)
	add_battle_log("%d %s answer%s the call!" % [cells.size(), _summon_display_name(str(spec["kind"]), cells.size()), "" if cells.size() > 1 else "s"], Color(0.8, 0.85, 0.75))
	# Summon Skeleton: above 45 INT the caster gets the difference back.
	if card_id == "summon_skeleton" and stats and summoner_int > DeckManager.SUMMON_SKELETON_BASE_MANA:
		var refund := summoner_int - DeckManager.SUMMON_SKELETON_BASE_MANA
		stats.gain_mana(refund)
		add_battle_log("Summon Skeleton: %d mana refunded (INT %d)" % [refund, summoner_int], Color(0.5, 0.75, 1.0))

func _summon_display_name(kind: String, n: int) -> String:
	match kind:
		"battle_turtle": return "Battle Turtle" + ("s" if n > 1 else "")
		"shadow_hound": return "Shadow Hound" + ("s" if n > 1 else "")
		_: return "Skeleton" + ("s" if n > 1 else "")

## Up to `n` open cells: the aimed one first, then outward ring by ring —
## no wall, obstacle, enemy, player or summon on them.
func _free_cells_near(center: Vector2i, n: int) -> Array:
	var taken: Array = _living_enemy_cells().duplicate()
	for p in [_p1_player, _p2_player, player]:
		if p and is_instance_valid(p):
			taken.append(grid_manager.world_to_grid(p.position))
	# Every summon, the Seance's specters and the worms included (not only
	# the healable ones), so a new summon never lands on one already there.
	for u in _all_summon_nodes():
		if is_instance_valid(u) and not u.get("is_dead") == true:
			taken.append(grid_manager.world_to_grid(u.position))
	var blocked: Array = player.blocked_tiles
	var out: Array = []
	for r in range(0, 4):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := center + Vector2i(dx, dz)
				if c in blocked or c in taken or c in out:
					continue
				if dungeon_manager and not dungeon_manager.is_floor(c):
					continue
				out.append(c)
				if out.size() >= n:
					return out
	return out

## Battle Turtle: every ARMOR_REGAIN_INTERVAL tempo it regains a fifth of
## its unerring armor, never past it (designer, 2026-10-27). Its passive:
## whatever armor it actually gains, all its allies gain too — the players
## (armor) and the other Battle Turtles (up to their own cap; their passive
## does not chain off it). A full turtle gains nothing, so gives nothing.
func _regain_turtle_armor(t, amount: int) -> void:
	t.armor_accum += amount
	while t.armor_accum >= t.ARMOR_REGAIN_INTERVAL:
		t.armor_accum -= t.ARMOR_REGAIN_INTERVAL
		var gained: int = t.gain_armor(t.armor_regain())
		if gained <= 0:
			continue
		# It gave itself armor: the armor board plays on this turtle only
		# (the allies it shares with below just gain it).
		t.play_armor_up()
		for p in [_p1_player, _p2_player] if _p1_player else [player]:
			if p and is_instance_valid(p) and p.get_stats():
				p.get_stats().add_armor(gained)
		for other in _skeletons:
			if other != t and is_instance_valid(other) and not other.is_dead and other.kind == "battle_turtle":
				other.gain_armor(gained)
		add_battle_log("Battle Turtle: +%d armor to it and its allies" % gained, Color(0.55, 0.8, 0.6))

## Bow of Budding Blasts: the maintained Spirit Bow (one at a time).
func _summon_spirit_bow() -> void:
	if not grid_manager or not player:
		return
	_refresh_bow_instances()
	for b in _spirit_bows:
		if not b.is_bud:
			return  # one spirit bow at a time; the maintain is already up
	var player_cell := grid_manager.world_to_grid(player.position)
	var spawn_cell = player_cell + Vector2i(1, 0)
	for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var c = player_cell + off
		if _cell_is_empty_for_summon(c):
			spawn_cell = c
			break
	var bow := SpiritBowScript.new()
	add_child(bow)
	bow.setup(grid_manager, grid_manager.grid_to_world(spawn_cell), false)
	bow.died.connect(func(b): _garmr_death_stack(b.position); _spirit_bows.erase(b); _refresh_bow_instances())
	_spirit_bows.append(bow)
	_refresh_bow_instances()
	add_battle_log("A spirit bow takes shape beside you.", Color(0.5, 0.85, 0.8))

## Bow of Budding Blasts: a slotted crit buds a rooted bow turret (cap 4).
func _spawn_bud_bow() -> void:
	if not grid_manager or not player:
		return
	_refresh_bow_instances()
	var buds := 0
	for b in _spirit_bows:
		if b.is_bud:
			buds += 1
	if buds >= 4:
		return  # four bows is the max
	var player_cell := grid_manager.world_to_grid(player.position)
	var spawn_cell = player_cell + Vector2i(-1, 0)
	for off in [Vector2i(-1,0), Vector2i(1,0), Vector2i(0,-1), Vector2i(0,1), Vector2i(1,1), Vector2i(-1,-1)]:
		var c = player_cell + off
		if _cell_is_empty_for_summon(c):
			spawn_cell = c
			break
	var bow := SpiritBowScript.new()
	add_child(bow)
	bow.setup(grid_manager, grid_manager.grid_to_world(spawn_cell), true)
	bow.died.connect(func(b): _garmr_death_stack(b.position); _spirit_bows.erase(b); _refresh_bow_instances())
	_spirit_bows.append(bow)
	_refresh_bow_instances()
	add_battle_log("A bow buds from the crit! (%d bud%s)" % [buds + 1, "" if buds == 0 else "s"], Color(0.5, 0.85, 0.8))

func _clear_spirit_bows() -> void:
	for b in _spirit_bows:
		if is_instance_valid(b):
			b.queue_free()
	_spirit_bows.clear()
	_refresh_bow_instances()

## Keep PlayerStats.bow_instance_count matched to the living bow summons —
## the Bow of Budding Blasts reads it for its +2 damage / +5% crit stacking.
func _refresh_bow_instances() -> void:
	_spirit_bows = _spirit_bows.filter(func(b): return is_instance_valid(b) and not b.is_dead)
	var st := player.get_stats() if player else null
	if st:
		st.bow_instance_count = _spirit_bows.size()

## Per-tempo spirit-bow AI. The maintained bow stalks the nearest enemy one
## square per tempo and shoots every 4 tempo; buds are rooted and shoot every
## 5. Every bow's shot gains +2 damage per living bow and crits (x1.5) with
## 5% chance per living bow. The maintained bow dissolves the moment its
## Spirit Bow card stops being maintained.
func _update_element_pollination() -> void:
	## Elemental Weaver: cache the maintain's on/off state where enemies can
	## read it during their own debuff ticking. Recomputed every tempo tick, so
	## break, dismiss and unequip all propagate within a tick — never stored as
	## a set-and-forget flag (the break/restore paths would leak it).
	var pol_active := false
	if deck_manager:
		for pol_mc in deck_manager.maintained_cards:
			if pol_mc and pol_mc.card_id == "element_pollination":
				pol_active = true
				break
	Card.element_pollination_active = pol_active

func _make_bushel_visual(cell: Vector2i) -> Node3D:
	## A berry bush from the field pack, about a tile across (the variant
	## varies by cell so a crop of five does not read as one stamp).
	var node := Node3D.new()
	node.name = "BerryBushel"
	var k := absi(cell.x * 7 + cell.y * 13)
	var v: Dictionary = CraftpixProps.PROPS["field_berry"]["variants"][k % CraftpixProps.PROPS["field_berry"]["variants"].size()]
	node.add_child(CraftpixProps.make_sprite("field_berry", minf(1.0, 30.0 / float(v["w"])), k))
	node.position = grid_manager.grid_to_world(cell)
	node.position.y = 0.0
	add_child(node)
	return node

func _check_berry_bushels() -> void:
	## Crops (Shepherds Crook): an ally standing on a bushel eats it — 20 life,
	## 20 mana — and "ally" includes the player. One bushel, one meal.
	if _berry_bushels.is_empty() or not grid_manager:
		return
	for bb_p in _all_allies():
		if not is_instance_valid(bb_p) or not bb_p.has_method("get_stats"):
			continue
		var bb_stats = bb_p.get_stats()
		if bb_stats == null:
			continue
		var bb_cell: Vector2i = grid_manager.world_to_grid(bb_p.position)
		for i in range(_berry_bushels.size() - 1, -1, -1):
			var bb = _berry_bushels[i]
			if bb["cell"] == bb_cell:
				bb_stats.heal(20)
				bb_stats.gain_mana(20)
				if is_instance_valid(bb["node"]):
					bb["node"].queue_free()
				_berry_bushels.remove_at(i)
				add_battle_log("Berries! +20 life, +20 mana.", Color(0.5, 0.9, 0.4))

func _clear_berry_bushels() -> void:
	for bb in _berry_bushels:
		if is_instance_valid(bb["node"]):
			bb["node"].queue_free()
	_berry_bushels.clear()

func _pull_toward_player(target, squares: int) -> void:
	## Shepherds Crook: reel a unit toward the player one cell at a time —
	## stopping at blocked tiles, and at arm's length (never onto the player).
	if not grid_manager or not is_instance_valid(target) or target == player:
		return
	var t_cell: Vector2i = grid_manager.world_to_grid(target.position)
	var p_cell: Vector2i = grid_manager.world_to_grid(player.position)
	var start_cell: Vector2i = t_cell
	for _i in range(squares):
		var diff: Vector2i = p_cell - t_cell
		if maxi(absi(diff.x), absi(diff.y)) <= 1:
			break  # already beside the shepherd
		var step := Vector2i(signi(diff.x), signi(diff.y))
		var next_cell: Vector2i = t_cell + step
		if next_cell == p_cell or (next_cell in player.blocked_tiles):
			break
		t_cell = next_cell
	if t_cell == start_cell:
		return
	var dest: Vector3 = grid_manager.grid_to_world(t_cell)
	if target.has_method("blink_to"):
		target.blink_to(dest)  # allies snap cleanly (grid + ground height)
	else:
		dest.y = target.position.y
		target.position = dest
		if "target_position" in target:
			target.target_position = dest
	var pull_name: String = target.enemy_name if "enemy_name" in target else "an ally"
	add_battle_log("The crook pulls %s a square closer." % pull_name, Color(0.5, 0.9, 0.4))

func _update_grounding_discount() -> void:
	## Grounding costs 5 less per absorbable Shock within 10 squares. The count
	## is stamped onto the hand copy each tempo tick so DeckManager can read it
	## at cost time without reaching into the world.
	if not deck_manager:
		return
	var gd_cards: Array = []
	for gd_c in deck_manager.hand:
		if gd_c and gd_c.card_id == "grounding":
			gd_cards.append(gd_c)
	if gd_cards.is_empty():
		return
	var gd_shock := 0
	if enemy_spawner and grid_manager and player:
		for gd_e in enemy_spawner.get_living_enemies():
			if gd_e and is_instance_valid(gd_e) and gd_e.shock_stacks > 0 \
					and grid_manager.get_distance_in_cells(player.position, gd_e.position) <= 10:
				gd_shock += gd_e.shock_stacks
		for gd_ally in _all_allies():
			if is_instance_valid(gd_ally) and gd_ally.has_method("get_debuff_manager") \
					and grid_manager.get_distance_in_cells(player.position, gd_ally.position) <= 10:
				var gd_adm = gd_ally.get_debuff_manager()
				if gd_adm:
					var gd_sh = gd_adm.get_debuff(Debuff.DebuffType.SHOCKED)
					if gd_sh:
						gd_shock += maxi(gd_sh.value, 1)
	for gd_c2 in gd_cards:
		gd_c2.set_meta("grounding_discount", gd_shock * 5)

func _update_spirit_bows(amount: int) -> void:
	if _spirit_bows.is_empty():
		return
	_refresh_bow_instances()
	if not grid_manager or not enemy_spawner:
		return
	# Maintain check: no reserved Spirit Bow card, no spirit bow.
	var maintained := false
	if deck_manager:
		for mc in deck_manager.maintained_cards:
			if mc.card_id == "spirit_bow":
				maintained = true
				break
	for b in _spirit_bows.duplicate():
		if not b.is_bud and not maintained:
			add_battle_log("The spirit bow dissolves — its mana is no longer held.", Color(0.5, 0.85, 0.8))
			b.die()
	_refresh_bow_instances()
	var enemies := enemy_spawner.get_living_enemies()
	var blocked := player.blocked_tiles
	var instance_count: int = _spirit_bows.size()
	var bow_cells: Array = []
	for b in _spirit_bows:
		bow_cells.append(b.get_cell())
	for b in _spirit_bows.duplicate():
		if not is_instance_valid(b) or b.is_dead:
			continue
		var target_enemy := _nearest_reachable_enemy_to(b.position, enemies)
		if target_enemy == null:
			continue
		var tcell := grid_manager.world_to_grid(target_enemy.position)
		b.attack_accum = mini(b.attack_accum + amount, b.attack_interval())  # a walk never banks shots
		if _manhattan(b.get_cell(), tcell) <= b.ATTACK_RANGE:
			if b.attack_accum >= b.attack_interval() and b.can_attack_now():
				b.attack_accum -= b.attack_interval()
				var dmg: int = b.base_attack() + 2 * (instance_count - 1)  # +2 per OTHER bow
				if randf() * 100.0 < 5.0 * instance_count:
					dmg = floori(dmg * 1.5)
					add_battle_log("The bow's shot crits!", Color(0.5, 0.85, 0.8))
				dmg = b.outgoing_damage(dmg)
				if dmg <= 0:
					add_battle_log("The bow's shot goes wide.", Color(0.7, 0.7, 0.7))
					b.spend_attack()
					continue
				target_enemy.take_damage(dmg, true)
				add_battle_log("%s pierces %s for %d!" % ["A budded bow" if b.is_bud else "The spirit bow", target_enemy.enemy_name, dmg], Color(0.5, 0.85, 0.8))
				_belthronding_share(b.position, dmg)
				b.spend_attack()
			continue
		if b.is_bud:
			continue  # rooted where it sprouted
		if not b.can_move_now():
			b.move_accum = 0
			continue
		b.move_accum += amount
		# "1 square per tempo": a multi-tempo advance walks that many squares,
		# stopping once the enemy is in reach.
		while b.move_accum >= b.SPIRIT_MOVE_INTERVAL * b.move_cost_mult():
			b.move_accum -= b.SPIRIT_MOVE_INTERVAL * b.move_cost_mult()
			var cur = b.get_destination_cell()  # it glides: step on from where it is headed
			bow_cells.erase(cur)
			var nxt := _rat_step_toward(cur, tcell, blocked, _living_enemy_cells(), bow_cells)
			bow_cells.append(nxt)
			if nxt == cur:
				b.move_accum = 0
				break
			b.move_to_cell(nxt)
			if _manhattan(nxt, tcell) <= b.ATTACK_RANGE:
				b.move_accum = 0
				break
	_refresh_bow_instances()

## Shove an enemy inside a rectangular burst to its nearest edge cell (the
## outer ring of the box), along the axis with the shortest way out. One
## already on the edge stays put.
func _shove_to_burst_edge(en: Enemy, box_min: Vector2i, box_max: Vector2i) -> void:
	if not grid_manager or en == null or not is_instance_valid(en):
		return
	var c: Vector2i = grid_manager.world_to_grid(en.position)
	var to_left: int = c.x - box_min.x
	var to_right: int = box_max.x - c.x
	var to_top: int = c.y - box_min.y
	var to_bottom: int = box_max.y - c.y
	var best: int = mini(mini(to_left, to_right), mini(to_top, to_bottom))
	if best <= 0:
		return  # already on the edge
	var dir := Vector2i.ZERO
	if best == to_left:
		dir = Vector2i(-1, 0)
	elif best == to_right:
		dir = Vector2i(1, 0)
	elif best == to_top:
		dir = Vector2i(0, -1)
	else:
		dir = Vector2i(0, 1)
	en.knock_dir(dir, best)

## Belthronding: "when an ally deals damage within 3 squares of you, you take
## 10% of it". An ally is anyone friendly but the wearer: a summon, a dojo
## ally, or the other player — `dealer` (when known) is never charged for
## their own damage.
func _belthronding_share(dealer_pos: Vector3, damage: int, dealer = null) -> void:
	if damage <= 0 or not grid_manager:
		return
	for wearer in _all_players() + _dojo_allies:
		if wearer == null or not is_instance_valid(wearer) or wearer == dealer or not wearer.has_method("get_inventory"):
			continue
		var inv = wearer.get_inventory()
		if inv == null:
			continue
		for w in inv.equipped_weapons:
			if w != null and w is ItemData and w.ally_damage_share_percent > 0.0:
				if grid_manager.get_distance_in_cells(dealer_pos, wearer.position) <= w.ally_damage_share_radius:
					var share: int = maxi(1, floori(damage * w.ally_damage_share_percent / 100.0))
					var st = wearer.get_stats()
					if st:
						st.take_direct_damage(share)
						add_battle_log("Belthronding drinks the echo — %s takes %d." % [wearer.name, share], Color(0.8, 0.6, 0.6))
				break

## Territorial Mark (Bow of Arash): the corridor of cells within 2 squares of
## the arrow's flight line, shooter to target.
func _territorial_mark_cells(from_cell: Vector2i, to_cell: Vector2i) -> Array:
	var cells: Array = []
	var a := Vector2(from_cell)
	var b := Vector2(to_cell)
	var seg := b - a
	var seg_len_sq := seg.length_squared()
	for x in range(mini(from_cell.x, to_cell.x) - 2, maxi(from_cell.x, to_cell.x) + 3):
		for y in range(mini(from_cell.y, to_cell.y) - 2, maxi(from_cell.y, to_cell.y) + 3):
			var p := Vector2(x, y)
			var t := 0.0
			if seg_len_sq > 0.0:
				t = clampf((p - a).dot(seg) / seg_len_sq, 0.0, 1.0)
			if p.distance_to(a + seg * t) <= 2.0:
				cells.append(Vector2i(x, y))
	return cells

# ---- Peshtigo's Kiss: the flames ------------------------------------------

## Radius of the flames: the sheet's diameter is INT / 8 rounded down, never
## smaller than the tile the spell lands on.
func _peshtigo_radius() -> float:
	var stats := player.get_stats() if player else null
	var diameter: int = int(stats.intelligence / 8) if stats else 1
	return maxf(0.5, diameter / 2.0)

func _flame_cells(center: Vector2i) -> Array:
	var radius := _peshtigo_radius()
	var reach := int(ceil(radius))
	var cells: Array = []
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			if Vector2(dx, dz).length() <= radius + 0.001:
				cells.append(center + Vector2i(dx, dz))
	return cells

func _enemies_in_cells(cells: Array) -> Array:
	var out: Array = []
	for en in enemy_spawner.get_living_enemies():
		if grid_manager.world_to_grid(en.position) in cells:
			out.append(en)
	return out

## Ask whether to keep the flames burning. Yes maintains the card (its mana
## stays reserved, the flames stay lit); No lets them go out at once.
func _offer_to_maintain(card: Card, cells: Array) -> void:
	_close_maintain_prompt()
	if not deck_manager.can_maintain(card):
		add_battle_log("Not enough free mana to keep the flames burning.", Color(1.0, 0.6, 0.3))
		return
	_maintain_prompt = CanvasLayer.new()
	_maintain_prompt.layer = 20
	add_child(_maintain_prompt)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.07, 0.05, 0.96)
	style.border_color = Color(1.0, 0.55, 0.2)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	EmeraldTheme.apply_in_game(panel)  # Emerald Sanctum, like the menus
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_maintain_prompt.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var lbl := Label.new()
	lbl.text = "Maintain %s? (reserves %d mana)" % [card.card_name, card.maintain_cost]
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(lbl)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	var yes := Button.new()
	yes.text = "Maintain"
	yes.custom_minimum_size = Vector2(110, 32)
	yes.pressed.connect(func():
		_close_maintain_prompt()
		# Light the flames first: maintaining re-syncs the maintained pile,
		# and a maintained Peshtigo with nothing burning is dismissed.
		_create_flame_zone(cells, card)
		if deck_manager.maintain_card(card):
			add_battle_log("The flames keep burning.", Color(1.0, 0.55, 0.2))
		else:
			_sync_maintained_passives()
	)
	row.add_child(yes)
	var no := Button.new()
	no.text = "Let it go out"
	no.custom_minimum_size = Vector2(110, 32)
	no.pressed.connect(func():
		_close_maintain_prompt()
	)
	row.add_child(no)

func _close_maintain_prompt() -> void:
	if _maintain_prompt and is_instance_valid(_maintain_prompt):
		_maintain_prompt.queue_free()
	_maintain_prompt = null

func _create_flame_zone(cells: Array, card: Card) -> void:
	var nodes: Array = []
	for c in cells:
		var n := _make_flame_visual(grid_manager.grid_to_world(c))
		add_child(n)
		nodes.append(n)
	_flame_zones.append({"cells": cells, "card": card, "nodes": nodes})

## A burning tile: a translucent ember disc.
func _make_flame_visual(world_pos: Vector3) -> Node3D:
	# Peshtigo's sheet of flame: the shared fire-tile sprite on every cell.
	return FireTileSpriteScript.make(Vector3(world_pos.x, 0.0, world_pos.z))

func _clear_flame_zones() -> void:
	for z in _flame_zones:
		for n in z["nodes"]:
			if is_instance_valid(n):
				n.queue_free()
	_flame_zones.clear()

## Every cycle: enemies standing in maintained flames take half the spell's
## damage (10 + 5 per enemy in them, through the spell pipeline).
func _burn_flame_zones() -> void:
	if _flame_zones.is_empty():
		return
	var stats := player.get_stats()
	for z in _flame_zones:
		var hit := _enemies_in_cells(z["cells"])
		if hit.is_empty():
			continue
		var full: int = (stats.get_effective_spell_damage(10) if stats else 10) + 5 * hit.size()
		var half: int = maxi(1, full / 2)
		for en in hit:
			en.take_damage(half, false)  # a burn tick, not a hit: no on-hit riders
		add_battle_log("The flames burn %d enemies for %d" % [hit.size(), half], Color(1.0, 0.5, 0.2))

## Re-read the maintained pile: Barbed Exterior's thorns and Forever
## Armor's cap exist only while their cards are maintained, and Peshtigo's
## flames go out when their card leaves the pile.
func _sync_maintained_passives() -> void:
	var stats := player.get_stats() if player else null
	if stats == null:
		return
	var barbed := false
	var forever := false
	for c in deck_manager.maintained_cards:
		if c.card_id == "barbed_exterior":
			barbed = true
		elif c.card_id == "forever_armor":
			forever = true
	stats.maintained_thorns = 5 if barbed else 0
	NewCardsA.tick(self)  # The Wolf's Howl starts / ends with its maintain
	stats.set_maintained_unerring_cap(6 if forever else 0)
	var survivors: Array = []
	for z in _flame_zones:
		if deck_manager.maintained_cards.has(z["card"]):
			survivors.append(z)
		else:
			for n in z["nodes"]:
				if is_instance_valid(n):
					n.queue_free()
	_flame_zones = survivors
	# A maintained Peshtigo with no flames (the level changed under it) is
	# just reserved mana: let it go.
	for i in range(deck_manager.maintained_cards.size() - 1, -1, -1):
		var c: Card = deck_manager.maintained_cards[i]
		if c.card_id == "peshtigos_kiss":
			var lit := false
			for z in _flame_zones:
				if z["card"] == c:
					lit = true
			if not lit:
				deck_manager.dismiss_maintained_card(i)
				return  # dismiss re-syncs

func _create_mark_zone(cells: Array, tempo: int) -> void:
	var nodes: Array = []
	for c in cells:
		var n := _make_mark_smoke_visual(grid_manager.grid_to_world(c))
		add_child(n)
		nodes.append(n)
	_mark_zones.append({"cells": cells, "tempo": tempo, "nodes": nodes})

## The blue glistening smoke of the mark: a translucent emissive disc per cell.
func _make_mark_smoke_visual(world_pos: Vector3) -> Node3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.42
	mesh.bottom_radius = 0.46
	mesh.height = 0.1
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.6, 0.95, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(0.3, 0.55, 0.9)
	mat.emission_energy_multiplier = 0.6
	node.material_override = mat
	node.position = Vector3(world_pos.x, 0.06, world_pos.z)
	return node

func _clear_mark_zones() -> void:
	for z in _mark_zones:
		for n in z["nodes"]:
			if is_instance_valid(n):
				n.queue_free()
	_mark_zones.clear()
	if enemy_spawner:
		for e in enemy_spawner.get_living_enemies():
			e.set_zone_weakened(false)

## Age the mark zones, then refresh which enemies stand in the blue smoke.
## zone_weakened is a persistent no-stack Weaken that lifts on leaving.
func _update_mark_zones(amount: int) -> void:
	if _mark_zones.is_empty():
		return
	var survivors: Array = []
	for z in _mark_zones:
		z["tempo"] -= amount
		if z["tempo"] > 0:
			survivors.append(z)
		else:
			for n in z["nodes"]:
				if is_instance_valid(n):
					n.queue_free()
	_mark_zones = survivors
	if enemy_spawner:
		for e in enemy_spawner.get_living_enemies():
			var cell := grid_manager.world_to_grid(e.position)
			var inside := false
			for z in _mark_zones:
				if cell in z["cells"]:
					inside = true
					break
			e.set_zone_weakened(inside)

# ---- Magma Spider: Fire Web ----
# sheet: "create a web of fire on the ground, while in it the player is
# slowed and takes 1 damage every 3 tempo". The spider lays the 3x3 around
# itself (no size on the sheet); the web lasts while the spider lives and a
# recast lays it afresh. The tiles wear the same tongue of flame as the fire
# walls (the demons pack's fire sheet) — no new marker.

const FIRE_WEB_TICK_TEMPO: int = 3
const FIRE_WEB_TICK_DAMAGE: int = 1
const FIRE_WEB_SLOW_TEMPO: int = 2   # refreshed every tempo inside, so it outlasts the stay by one tick

## `reveal_after`: seconds before its flames show (the Magma Spider's glob
## is still in flight); the web takes effect at once. `art`: the web's own
## look (the designer's web, laid where the ball lands), worn instead of the
## fire walls' flames and freed with the web.
func register_fire_web(owner: Enemy, cells: Array, reveal_after: float = 0.0, art: Array = []) -> void:
	_remove_fire_web_of(owner)
	var nodes: Array = art.duplicate()
	for c in ([] if not art.is_empty() else cells):
		var v := _spawn_fire_wall_visual(c)
		if v:
			nodes.append(v)
			if reveal_after > 0.0:
				v.visible = false
				get_tree().create_timer(reveal_after).timeout.connect(func():
					if is_instance_valid(v):
						v.visible = true)
	_fire_webs.append({"owner": owner, "cells": cells, "nodes": nodes, "inside_tempo": {}})
	add_battle_log("%s spins a web of fire across the ground!" % owner.enemy_name, Color(1.0, 0.5, 0.2))

func _remove_fire_web_of(owner: Enemy) -> void:
	var survivors: Array = []
	for w in _fire_webs:
		if w["owner"] == owner:
			_free_fire_web(w)
		else:
			survivors.append(w)
	_fire_webs = survivors

func _free_fire_web(w: Dictionary) -> void:
	for n in w["nodes"]:
		if is_instance_valid(n):
			n.queue_free()

func _clear_fire_webs() -> void:
	for w in _fire_webs:
		_free_fire_web(w)
	_fire_webs.clear()

## Every tempo: webs of dead spiders burn out; a player standing in one is
## held Slowed (a 2-tempo clock refreshed each tempo) and takes 1 fire damage
## for every 3 tempo spent inside. Leaving resets the count. Each player keeps
## their own count (keyed by instance id), so a partner who just stepped in
## is not singed early on the other's time inside.
func _update_fire_webs(amount: int) -> void:
	if _fire_webs.is_empty() or grid_manager == null:
		return
	var survivors: Array = []
	for w in _fire_webs:
		var spider: Enemy = w["owner"]
		if spider == null or not is_instance_valid(spider) or not spider.is_alive():
			_free_fire_web(w)
			continue
		survivors.append(w)
		var inside: Dictionary = w["inside_tempo"]
		for p in _all_players():
			if not is_instance_valid(p):
				continue
			var pid: int = p.get_instance_id()
			if not (grid_manager.world_to_grid(p.position) in w["cells"]):
				inside.erase(pid)
				continue
			var pdm = p.get_debuff_manager()
			if pdm:
				var slowed: Debuff = pdm.get_debuff(Debuff.DebuffType.SLOWED)
				if slowed and slowed.clock_timed:
					slowed.duration = maxi(slowed.duration, FIRE_WEB_SLOW_TEMPO)  # hold it, do not pile stacks
				else:
					pdm.apply_debuff(Debuff.create_timed(Debuff.DebuffType.SLOWED, FIRE_WEB_SLOW_TEMPO, "Fire Web"))
			var spent: int = int(inside.get(pid, 0)) + amount
			while spent >= FIRE_WEB_TICK_TEMPO:
				spent -= FIRE_WEB_TICK_TEMPO
				spider._deal_damage_to_player(p, FIRE_WEB_TICK_DAMAGE, "Fire Web", DamageTypes.Type.FIRE)
			inside[pid] = spent
	_fire_webs = survivors

## Close is Favored (Belthronding): the trap in the hand springs on the enemy
## that has just stepped onto a tile next to the player. One already
## standing there when the card arrives never trips it.
func _fire_melee_range_reactions(adj: Enemy) -> void:
	if deck_manager == null or player == null or adj == null or not is_instance_valid(adj) or adj.is_dead:
		return
	var fired := deck_manager.trigger_reactions("on_enemy_melee_range")
	for card in fired:
		card.execute(adj, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
		_last_played_target = adj  # Lethal Recall replays this instant at its enemy
		add_battle_log("Close is Favored! %s takes %d." % [adj.enemy_name, card.last_damage_dealt], Color(0.85, 0.75, 0.5))
		if card.erase_on_play:
			# Erased, not discarded — trigger_reactions parked it in the discard pile.
			deck_manager.discard_pile.erase(card)
			deck_manager.note_erased(card)

## Colored slots (Mauls Sabre): the red slot's discard is a cost the player
## pays on their own terms — one picker per card owed, chained. The picker
## auto-resolves when only one candidate remains and the cost simply runs dry
## with the hand, so an empty or thin hand never soft-locks the play.
func _colored_slot_discard(card: Card) -> void:
	if card.slotted_in_item == null:
		return
	var fx: Dictionary = card.slotted_in_item.get_slot_effect(card)
	var owed: int = int(fx.get("discard", 0))
	if owed <= 0:
		return
	_pick_slot_discard(owed, card.slotted_in_item.get_slot_color(card))

func _pick_slot_discard(owed: int, color: String) -> void:
	if owed <= 0 or deck_manager.hand.is_empty():
		return
	show_hand_card_picker("%s slot — discard which card? (%d to go)" % [color.capitalize(), owed],
		func(picked):
			if picked != null:
				deck_manager.discard_card_from_hand(picked)
				add_battle_log("Discarded %s to the %s slot." % [picked.card_name, color], Color(1.0, 0.5, 0.5))
			_pick_slot_discard(owed - 1, color))

## Slotted-shield riders that need the world (shields pass 1): the Vengeful
## Shield's shove and the Slotted Rope Half Sleeve's discard.
func _shield_on_self_world_effects(card: Card, target) -> void:
	if card.slotted_in_item == null:
		return
	var osb := card.get_on_self_bonus()
	var shove: int = int(osb.get("knockback", 0))
	if shove > 0 and target != null and is_instance_valid(target) and target.has_method("knockback") \
			and "enemy_name" in target:
		target.knockback(player.position, shove)
		add_battle_log("%s: %s is shoved back %d" % [card.slotted_in_item.item_name, target.enemy_name, shove], Color(0.8, 0.75, 0.6))
	elif shove > 0:
		# A card with no enemy target (a block, a self-buff — Tower Shield):
		# the shield bash shoves every enemy standing next to you instead.
		var shoved := 0
		for e in enemy_spawner.get_living_enemies():
			if grid_manager.get_distance_in_cells(player.position, e.position) <= 1 and e.has_method("knockback"):
				e.knockback(player.position, shove)
				shoved += 1
		if shoved > 0:
			add_battle_log("%s: %d adjacent enem%s shoved back %d" % [card.slotted_in_item.item_name, shoved,
				"y" if shoved == 1 else "ies", shove], Color(0.8, 0.75, 0.6))
	var owed: int = int(osb.get("discard", 0))
	if owed > 0:
		_pick_slot_discard(owed, card.slotted_in_item.item_name)

## Slotted-item riders that need the world (ranged pass 1): Belthronding's
## conjure, the Rapid Recurve's second shot, the Stringless Sender's bounce,
## and the Sack of Bone Arrows' kill-raised skeleton.
func _ranged_on_self_world_effects(card: Card, target) -> void:
	if card.slotted_in_item == null:
		return
	var osb := card.get_on_self_bonus()
	# Conjure: playing a slotted card puts copies of a card into the hand —
	# Belthronding's close-range trap (balance ruling: at most 3 wait in the
	# hand at once, the stockpiled punishment nova is capped), the Blueringed
	# Skitter's 2 Wraiths Piercers (Linger: past a full hand too).
	var conjure_id: String = str(osb.get("conjure_on_play_id", ""))
	if conjure_id != "" and deck_manager:
		var cap: int = int(osb.get("conjure_cap", 0))
		var held := 0
		for hc in deck_manager.hand:
			if hc.card_id == conjure_id:
				held += 1
		var added := 0
		for _ci in range(maxi(1, int(osb.get("conjure_count", 0)))):
			if cap > 0 and held >= cap:
				break
			var conj := deck_manager._create_card_from_id(conjure_id)
			if conj == null:
				break
			conj.shop_excluded = true
			var before: int = deck_manager.hand.size()
			deck_manager.add_card_to_hand(conj)
			if deck_manager.hand.size() > before:
				held += 1
				added += 1
		if added > 0:
			add_battle_log("%s: %d %s to your hand%s" % [card.slotted_in_item.item_name, added,
				deck_manager.hand.back().card_name, (" (%d/%d)" % [held, cap]) if cap > 0 else ""], Color(0.85, 0.75, 0.5))
	# The Rapid Recurve: the card fires a SECOND, fully separate shot — its
	# own crit roll, its own ailments, its own Strengthen charge — by
	# re-executing the card against the target. World effects don't re-run
	# for the second shot, so the doubling can never recurse.
	if bool(osb.get("double_shot", false)) and card.is_offensive() \
			and target != null and is_instance_valid(target) and "is_dead" in target and not target.is_dead:
		card.execute(target, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
		add_battle_log("Double Shot! The second arrow takes %d." % card.last_damage_dealt, Color(1.0, 0.7, 0.4))
		# The second shot is its own hit for every counter that watches hits —
		# and its own crit, consumed here so the flag never leaks forward.
		_ring_note_big_hit(card.last_damage_dealt)
		var ds_bm := player.get_buff_manager()
		if ds_bm and ds_bm.last_crit_hit:
			ds_bm.last_crit_hit = false
			progression_triggers._trigger_skill_tree_on_crit(target)
	# Stringless Sender: 20% chance the shot bounces to the nearest other
	# enemy at full damage — last_damage_dealt already embeds the crit result,
	# so a crit success (or failure) is mimicked exactly.
	if float(osb.get("bounce_percent", 0.0)) > 0.0 and card.is_offensive() \
			and card.last_damage_dealt > 0 and target != null and is_instance_valid(target) \
			and randf() * 100.0 < float(osb["bounce_percent"]):
		var hop = null
		var hop_d := INF
		for ce in enemy_spawner.get_living_enemies():
			if ce and is_instance_valid(ce) and ce != target:
				var d = target.position.distance_to(ce.position)
				if d < hop_d:
					hop_d = d
					hop = ce
		if hop:
			hop.take_damage(card.last_damage_dealt, true)
			add_battle_log("The shot bounces! %s takes %d." % [hop.enemy_name, card.last_damage_dealt], Color(0.6, 0.8, 1.0))
	# Sack of Bone Arrows: a kill made with the slotted card raises a skeleton
	# at half the victim's max health.
	if bool(osb.get("kill_summon_skeleton", false)) and card.is_offensive() \
			and target != null and is_instance_valid(target) and "is_dead" in target and target.is_dead:
		_spawn_bone_skeleton(maxi(1, floori(target.max_health / 2.0)), target.position)

#endregion
#region RING PASS: BESPOKE PROCS, SHADOW FORM, WRAITHS, CLONES
# ============================================
# RING PASS: BESPOKE PROCS, SHADOW FORM, WRAITHS, CLONES
# ============================================

## Every bespoke ring proc lands here (Inventory counts; main executes).
## Jeremy's doubled fire simply calls this twice.
func _on_custom_ring_fired(ring: ItemData, kind: String, value: int) -> void:
	var stats := player.get_stats()
	var buff_mgr := player.get_buff_manager()
	match kind:
		"zap":
			# Heal Stone / Gold Band / Emerald: 2 damage to a random enemy within 5.
			var near: Array = []
			for e in enemy_spawner.get_living_enemies():
				if grid_manager.get_distance_in_cells(player.position, e.position) <= 5:
					near.append(e)
			if near.size() > 0:
				var victim = near[randi() % near.size()]
				victim.take_damage(value, true)
				add_battle_log("%s sparks! %s takes %d." % [ring.item_name, victim.enemy_name, value], Color(0.9, 0.85, 0.5))
		"stone_hide":
			buff_mgr.apply_buff(Buff.create_resilient(value, 15, ring.item_name, DamageTypes.ALL))
			add_battle_log("Stone skin! %d%% resistance to all damage for 15 tempo." % value, Color(0.7, 0.65, 0.55))
		"cleanse_self":
			buff_mgr.apply_buff(Buff.create_cleanse(value, ring.item_name))
			add_battle_log("The Harnessed Sun burns a debuff away.", Color(1.0, 0.8, 0.3))
		"captain_planet":
			stats.heal(15)
			for _d in range(3):
				deck_manager.draw_card()
			for cid in ["fireball", "rise"]:
				var cp_card := deck_manager._create_card_from_id(cid)
				if cp_card:
					# Conjured copies carry Erase 10: the fuse starts full (a
					# bare erase_tempo left the countdown at 0, so the copies
					# vanished at the next cycle).
					cp_card.erase_tempo = 10
					cp_card.erase_tempo_remaining = 10
					# A conjured copy is played from the hand: Fireball's Engrave
					# would leave it unplayable (it sits in no item slot).
					cp_card.requires_engraving = false
					deck_manager.add_card_to_hand(cp_card)
			add_battle_log("By your powers combined! Heal 15, draw 3, Fireball and Rise arrive (10 tempo).", Color(0.3, 0.8, 1.0))
		"cyclops_strengthen":
			buff_mgr.apply_buff(Buff.create_strengthen(value, 2, ring.item_name))
			ring.ring_counters["empowered"] = 2  # the ring's own hits sit out of the counter
			ring.ring_counters["str_mark"] = buff_mgr.strengthened_hits  # strengthened hits are counted from here
			add_battle_log("The Cyclops Ring swells: Strengthen %d for 2 hits." % value, Color(1.0, 0.6, 0.4))
		"thomas_regen":
			buff_mgr.apply_buff(Buff.create_regen(value, 15, ring.item_name))
			add_battle_log("The wheels turn: %d Regen." % value, Color(0.4, 0.75, 1.0))
		"thomas_heal":
			stats.heal(value)
			add_battle_log("Right on schedule — heal %d." % value, Color(0.4, 0.75, 1.0))
		"nibelung_curse":
			_conjure_nibelung_curse(ring, value)
		"shadow_form":
			_enter_shadow_form(ring)
		"draupnir_clone":
			_spawn_draupnir_clone(ring)

## The Nibelung Curse: one copy may exist across every zone; the L3 ring
## multiplies the stored total by 1.5.
func _conjure_nibelung_curse(ring: ItemData, total: int) -> void:
	for zone in [deck_manager.hand, deck_manager.draw_pile, deck_manager.discard_pile, deck_manager.jail_pile]:
		for c in zone:
			if c.card_id == "the_nibelung_curse":
				print("[MAIN] Nibelung Curse already exists — a new one is not made")
				return
	var cv: int = floori(total * (1.5 if ring.item_level >= 3 else 1.0))
	var card := deck_manager._create_card_from_id("the_nibelung_curse")
	if card == null:
		return
	card.set_meta("curse_value", cv)
	card.description = "Target yourself to take %d healing, or an enemy to deal %d damage. Erased after use." % [cv, cv]
	deck_manager.add_card_to_hand(card)
	add_battle_log("The Nibelung Curse arrives, carrying %d." % cv, Color(0.9, 0.7, 0.3))

## The Precious: enter shadow form and let the wraiths out. Surviving wraiths
## return exactly as they were left (state kept on the ring); killed ones
## come back fresh next time.
func _enter_shadow_form(ring: ItemData) -> void:
	var stats := player.get_stats()
	if stats.shadow_form_tempo > 0:
		return
	stats.enter_shadow_form(tempo_manager.global_tempo)
	player.get_buff_manager().apply_buff(Buff.create_invisible(10, "Shadow Form"))
	_set_player_invisible(true)
	add_battle_log("You slip into shadow form — and you are not alone here.", Color(0.6, 0.5, 0.85))
	var count: int = 2 if ring.item_level >= 3 else 3
	var stored: Array = ring.ring_counters.get("wraiths", [])
	var player_cell := grid_manager.world_to_grid(player.position)
	for i in range(count):
		var cell := _random_free_cell_near(player_cell, 10)
		var world := grid_manager.grid_to_world(cell)
		if dungeon_manager:
			world.y = dungeon_manager.get_elevation_world_y(cell)
		var wraith := enemy_spawner.spawn_enemy(Enemy.EnemyType.RING_WRAITH, world)
		if i < stored.size() and stored[i] is Dictionary:
			var s: Dictionary = stored[i]
			wraith.current_health = clampi(int(s.get("hp", wraith.max_health)), 1, wraith.max_health)
			for k in ["burn_stacks", "cold_stacks", "poison_stacks", "shock_stacks",
					"bleed_stacks", "weaken_stacks", "vulnerable_stacks", "slow_stacks"]:
				wraith.set(k, int(s.get(k, 0)))
			wraith._update_status_indicators()
		_wraiths.append(wraith)
	_refresh_unit_tracker()

## Shadow form ended (expiry or badge click): the wraiths vanish, remembering
## everything.
func _on_shadow_form_ended() -> void:
	var ring: ItemData = null
	if player.get_inventory():
		for r in player.get_inventory().equipped_rings:
			if r != null and r.item_name == "The Precious":
				ring = r
				break
	var stored: Array = []
	for w in _wraiths:
		if is_instance_valid(w) and w.is_alive():
			var s: Dictionary = {"hp": w.current_health}
			for k in ["burn_stacks", "cold_stacks", "poison_stacks", "shock_stacks",
					"bleed_stacks", "weaken_stacks", "vulnerable_stacks", "slow_stacks"]:
				s[k] = int(w.get(k))
			stored.append(s)
			enemy_spawner.despawn_enemy(w)
	_wraiths.clear()
	if ring:
		ring.ring_counters["wraiths"] = stored
	var bm := player.get_buff_manager()
	if bm and bm.is_invisible():
		bm.remove_buff(Buff.BuffType.INVISIBLE)
	_set_player_invisible(false)
	add_battle_log("The shadow lifts. The wraiths withdraw — for now.", Color(0.6, 0.5, 0.85))
	_refresh_unit_tracker()

## A random unoccupied cell within `radius` squares (falls back to beside the
## anchor when the shadow is crowded).
func _random_free_cell_near(anchor: Vector2i, radius: int) -> Vector2i:
	for _try in range(40):
		var off := Vector2i(randi_range(-radius, radius), randi_range(-radius, radius))
		if off == Vector2i.ZERO:
			continue
		var c := anchor + off
		if _cell_is_empty_for_summon(c):
			return c
	return anchor + Vector2i(1, 1)

## Draupnir: drip a duplicate of the bearer. Normally blocked while one
## walks; the one exception is Jeremy's doubled fire, which lands on the same
## frame as the first and is allowed through.
func _spawn_draupnir_clone(ring: ItemData) -> void:
	var stats := player.get_stats()
	if stats.draupnir_clone_alive and Engine.get_process_frames() != _draupnir_spawn_frame:
		return
	var player_cell := grid_manager.world_to_grid(player.position)
	var spawn_cell = player_cell + Vector2i(1, 0)
	for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1), Vector2i(1,1), Vector2i(-1,-1)]:
		var c = player_cell + off
		if _cell_is_empty_for_summon(c):
			spawn_cell = c
			break
	var hp: int = maxi(1, floori(stats.max_health * (0.5 if ring.item_level >= 3 else 0.25)))
	var clone := CloneScript.new()
	add_child(clone)
	clone.setup(grid_manager, grid_manager.grid_to_world(spawn_cell), hp,
		SpriteFigure.preset_for(stats.character_data) if stats.character_data else "Brad")
	clone.died.connect(func(c):
		_garmr_death_stack(c.position)
		_clones.erase(c)
		var st := player.get_stats()
		if st:
			st.draupnir_clone_alive = _clones.size() > 0
			player.get_buff_manager().apply_buff(Buff.create_strengthen(10, 2, "Draupnir"))
			add_battle_log("The duplicate shatters — Strengthen 10 for 2 attacks.", Color(0.9, 0.8, 0.4)))
	_clones.append(clone)
	stats.draupnir_clone_alive = true
	_draupnir_spawn_frame = Engine.get_process_frames()
	add_battle_log("Draupnir drips — a duplicate of you steps out (%d HP)." % hp, Color(0.9, 0.8, 0.4))

## Per-tempo clone AI: 2 tiles per 3 tempo toward the nearest enemy; swings
## every 7 tempo for a fraction of the bearer's basic attack, computed at the
## moment it lands. Its swings feed the bearer's attack-speed counter.
func _update_clones(amount: int) -> void:
	if _clones.is_empty():
		return
	_clones = _clones.filter(func(c): return is_instance_valid(c) and not c.is_dead)
	if not grid_manager or not enemy_spawner:
		return
	var stats := player.get_stats()
	var dmg_frac := 0.5
	if player.get_inventory():
		for r in player.get_inventory().equipped_rings:
			if r != null and r.item_name == "Draupnir" and r.item_level >= 3:
				dmg_frac = 0.75
	var enemies := enemy_spawner.get_living_enemies()
	var blocked := player.blocked_tiles
	var clone_cells: Array = []
	for c in _clones:
		clone_cells.append(c.get_cell())
	for c in _clones.duplicate():
		if not is_instance_valid(c) or c.is_dead:
			continue
		var target_enemy := _nearest_reachable_enemy_to(c.position, enemies)
		if target_enemy == null:
			continue
		var tcell := grid_manager.world_to_grid(target_enemy.position)
		c.attack_accum = mini(c.attack_accum + amount, c.ATTACK_INTERVAL)  # a walk never banks swings
		if _manhattan(c.get_cell(), tcell) <= 1:
			if c.attack_accum >= c.ATTACK_INTERVAL and c.can_attack_now():
				c.attack_accum -= c.ATTACK_INTERVAL
				var dmg: int = c.outgoing_damage(maxi(1, floori(stats.get_basic_attack_damage() * dmg_frac)))
				if dmg <= 0:
					add_battle_log("Your duplicate swings blindly and misses.", Color(0.7, 0.7, 0.7))
					continue
				target_enemy.take_damage(dmg, true)
				stats.register_attack(false)  # the echo advances the DEX counter, nothing else
				add_battle_log("Your duplicate strikes %s for %d!" % [target_enemy.enemy_name, dmg], Color(0.9, 0.8, 0.4))
				_belthronding_share(c.position, dmg)
			continue
		if not c.can_move_now():
			c.move_accum = 0
			continue
		c.move_accum += amount
		if c.move_accum >= c.MOVE_INTERVAL * c.move_cost_mult():
			c.move_accum -= c.MOVE_INTERVAL * c.move_cost_mult()
			var cur = c.get_cell()
			clone_cells.erase(cur)
			for _step in range(c.MOVE_STEPS):
				var tc := grid_manager.world_to_grid(target_enemy.position)
				if _manhattan(cur, tc) <= 1:
					break
				var nxt := _rat_step_toward(cur, tc, blocked, _living_enemy_cells(), clone_cells)
				if nxt == cur:
					break
				cur = nxt
			clone_cells.append(cur)
			if cur != c.get_cell():
				c.move_to_cell(cur)
	_clones = _clones.filter(func(c): return is_instance_valid(c) and not c.is_dead)
	if stats:
		stats.draupnir_clone_alive = _clones.size() > 0

## Marvolo Gaunt just saved the bearer — now the ring misunderstands. The
## debuff is real and purgeable; only NATURAL expiry detonates it.
## Marvolo's ring lives on one character: the refused death and the 25
## damage it comes back as both belong to its wearer, whoever is controlled.
## Bound per player so a partner's ring never lands on the active hero.
func _wire_marvolo_hooks(p: Player) -> void:
	if p == null or not is_instance_valid(p):
		return
	var on_gift: Callable = _on_marvolo_triggered.bind(p)
	var ps := p.get_stats()
	if ps and not ps.marvolo_triggered.is_connected(on_gift):
		ps.marvolo_triggered.connect(on_gift)
	var on_expiry: Callable = _on_player_debuff_expired.bind(p)
	var pdm := p.get_debuff_manager()
	if pdm and not pdm.debuff_expired.is_connected(on_expiry):
		pdm.debuff_expired.connect(on_expiry)
	_wire_dot_log(p)

## Damage-over-time ticks on a player go to the battle log (the enemy side
## logs its own in Enemy._dot_hit): a number with no swing behind it is
## explained ("Burn: you take 9 (last tick)").
func _wire_dot_log(p: Player) -> void:
	if p == null or not is_instance_valid(p) or p.get_debuff_manager() == null:
		return
	var cb: Callable = _on_player_dot_ticked.bind(p)
	if not p.get_debuff_manager().dot_ticked.is_connected(cb):
		p.get_debuff_manager().dot_ticked.connect(cb)

func _on_player_dot_ticked(kind: String, amount: int, note: String, carrier: Player) -> void:
	var who := "you"
	var takes := "take"
	if carrier != player and is_instance_valid(carrier) and carrier.get_stats() and carrier.get_stats().character_data:
		who = carrier.get_stats().character_data.character_name
		takes = "takes"
	var line: String
	match kind:
		"Drain":
			line = "Drain: %s lose%s %d mana" % [who, "" if who == "you" else "s", amount]
		"Elixir":
			line = "Elixir: %s heal%s %d" % [who, "" if who == "you" else "s", amount]
		_:
			line = "%s: %s %s %d" % [kind, who, takes, amount]
	if note != "":
		line += " (%s)" % note
	var color: Color = Enemy.DOT_LOG_COLORS.get(kind, Color(0.4, 0.6, 1.0) if kind == "Drain" else Color(0.5, 1.0, 0.6))
	add_battle_log(line[0].to_upper() + line.substr(1), color)

func _on_marvolo_triggered(wearer: Player = null) -> void:
	if wearer == null or not is_instance_valid(wearer):
		wearer = player
	var dm := wearer.get_debuff_manager()
	if dm:
		dm.apply_debuff(Debuff.create_generic("Marvolo's Misunderstanding",
			"The ring's gift, misunderstood: take 25 damage when this expires — unless it is purged first.",
			25, 7, "Marvolo Gaunt"))
	add_battle_log("Marvolo Gaunt refuses your death — but the ring misunderstands.", Color(0.7, 0.9, 0.5))

func _on_player_debuff_expired(debuff: Debuff, carrier: Player = null) -> void:
	if carrier == null or not is_instance_valid(carrier):
		carrier = player
	if debuff.debuff_type == Debuff.DebuffType.GENERIC and debuff.source_name == "Marvolo Gaunt":
		carrier.get_stats().take_direct_damage(debuff.value)
		add_battle_log("Marvolo's Misunderstanding lands: %d damage." % debuff.value, Color(0.9, 0.4, 0.4))

func _on_player_buff_applied_ring(buff: Buff) -> void:
	if player and player.get_inventory():
		player.get_inventory().on_player_buff_applied(buff.buff_type)

## Cyclops Ring: a single player hit of 25+ counts. Only the ring's OWN two
## empowered hits are excluded — a Strengthen from any other source counts
## fine. "The strengthened hits don't feed the counter": a hit sits out only
## when it actually drew Strengthen (BuffManager.strengthened_hits moved) while
## the ring's two charges are out — a spell, which neither spends nor gains
## Strengthen, feeds the counter as usual and leaves the charges waiting.
func _ring_note_big_hit(damage: int) -> void:
	if player == null or player.get_inventory() == null:
		return
	var rn_bm := player.get_buff_manager()
	for r in player.get_inventory().equipped_rings:
		if r != null and r.item_name == "Cyclops Ring" and int(r.ring_counters.get("empowered", 0)) > 0 and rn_bm:
			var spent: int = rn_bm.strengthened_hits - int(r.ring_counters.get("str_mark", rn_bm.strengthened_hits))
			r.ring_counters["str_mark"] = rn_bm.strengthened_hits
			if spent > 0:
				r.ring_counters["empowered"] = maxi(0, int(r.ring_counters["empowered"]) - spent)
				return
	if damage <= 0:
		return
	if damage < 25:
		return
	player.get_inventory().on_player_big_hit()

#endregion
#region SMOKE ZONES (smoke bomb) & GAUNTLET TRIGGERS
# ============================================
# SMOKE ZONES (smoke bomb) & GAUNTLET TRIGGERS
# ============================================

## Allies inside a cloud (2-square radius) stay invisible and hold +10% crit.
func _update_smoke_zones(amount: int) -> void:
	# Reset the smoke crit; re-applied below for anyone still inside a cloud.
	for p in _all_allies():
		if is_instance_valid(p) and p.get_stats():
			p.get_stats().aura_crit_bonus = 0.0
	if _smoke_zones.is_empty():
		return
	var survivors: Array = []
	for zone in _smoke_zones:
		zone["tempo"] -= amount
		for p in _all_allies():
			if not is_instance_valid(p) or not p.get_stats():
				continue
			if grid_manager.get_distance_in_cells(zone["position"], p.position) <= 2:
				p.get_stats().aura_crit_bonus = 10.0
				var bm = p.get_buff_manager()
				if bm:
					bm.apply_buff(Buff.create_invisible(2, "Smoke Bomb"))
		if zone["tempo"] > 0:
			survivors.append(zone)
		else:
			_free_smoke_nodes(zone)
	_smoke_zones = survivors

## A cloud that has a picture on the ground (Extinguish) takes it with it.
func _free_smoke_nodes(zone: Dictionary) -> void:
	for n in zone.get("nodes", []):
		if is_instance_valid(n):
			n.queue_free()

## Return Cut: armor just ate an entire enemy hit.
func _on_attack_fully_blocked() -> void:
	_shields_on_attack_blocked()
	if not deck_manager:
		return
	var triggered := deck_manager.trigger_reactions("on_attack_blocked")
	for card in triggered:
		card.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
	if triggered.size() > 0:
		_refresh_unit_tracker()

## Shields pass: armor swallowed an entire hit. The Sword Breaker taxes the
## melee swing that failed, and the Crooked Dueling Shield punishes the duelist
## who tried it.
func _shields_on_attack_blocked() -> void:
	if not player or not player.get_inventory():
		return
	var stats := player.get_stats()
	var attacker = stats.last_attacker if stats else null
	if attacker == null or not is_instance_valid(attacker):
		return
	var reach_diff: Vector3 = attacker.position - player.position
	var in_melee: bool = Vector3(reach_diff.x, 0, reach_diff.z).length() <= 1.5
	for shield in player.get_inventory().get_equipped_shields():
		if shield.blocked_melee_tempo_tax > 0 and in_melee and "next_melee_tempo_tax" in attacker:
			attacker.next_melee_tempo_tax = shield.blocked_melee_tempo_tax
			add_battle_log("%s: %s's next swing comes %d tempo late" % [shield.item_name,
				attacker.enemy_name, shield.blocked_melee_tempo_tax], Color(0.7, 0.8, 1.0))
		if shield.duelist_shield and attacker.has_method("apply_debuff"):
			# Weaken the attacker that isn't Weakened yet; punish the one that is.
			if "weaken_stacks" in attacker and attacker.weaken_stacks > 0:
				attacker.take_damage(5, true)
				add_battle_log("%s: 5 damage through the parry" % shield.item_name, Color(0.8, 0.85, 1.0))
			else:
				attacker.apply_debuff("weaken", 2)
				add_battle_log("%s: %s is Weakened 2" % [shield.item_name, attacker.enemy_name], Color(0.8, 0.85, 1.0))

## Spiked Mitts: bank armor gained; every threshold, gain thorns.
func _on_armor_gained_spiked(amount: int) -> void:
	if not player:
		return
	var inv := player.get_inventory()
	if not inv:
		return
	# Umbral Eclipse: every armor gain lashes out at an enemy in melee range.
	for ue_w in inv.equipped_weapons:
		if ue_w and ue_w.armor_gain_melee_damage > 0 and enemy_spawner and grid_manager:
			var ue_victim := _nearest_enemy_to(player.position, enemy_spawner.get_living_enemies())
			if ue_victim and grid_manager.get_distance_in_cells(player.position, ue_victim.position) <= 1.5:
				var ue_dmg: int = ue_w.rider_int(ue_w.armor_gain_melee_damage)  # off-hand modifier
				ue_victim.take_damage(ue_dmg, true)
				add_battle_log("%s: %d moonlit damage to %s" % [ue_w.item_name, ue_dmg, ue_victim.enemy_name], Color(0.6, 0.6, 0.9))
			break
	for g in inv.equipped_gauntlets:
		if g and g.armor_gain_thorns_threshold > 0:
			_spiked_armor_accum += amount
			while _spiked_armor_accum >= g.armor_gain_thorns_threshold:
				_spiked_armor_accum -= g.armor_gain_thorns_threshold
				var bm := player.get_buff_manager()
				if bm:
					bm.apply_buff(Buff.create_thorns(g.armor_gain_thorns_amount, 5, g.item_name))
					add_battle_log("%s: +%d thorns!" % [g.item_name, g.armor_gain_thorns_amount], Color(0.8, 0.7, 0.5))
			return

## World-scale gauntlet skills (need grid/enemies/tempo — routed from inventory).
func _on_gauntlet_world_skill(effect_id: String, gauntlet: ItemData, target) -> void:
	var stats := player.get_stats() if player else null
	match effect_id:
		"coming_in":
			# Pull yourself to the target from up to 5 squares.
			if target and is_instance_valid(target) and grid_manager:
				if grid_manager.get_distance_in_cells(player.position, target.position) > 5:
					add_battle_log("Coming in!: too far — 5 squares max", Color(1.0, 0.4, 0.4))
					return
				var tcell := grid_manager.world_to_grid(target.position)
				for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
					var c = tcell + off
					if not (c in player.blocked_tiles) and not (c in _living_enemy_cells()):
						player.blink_to(grid_manager.grid_to_world(c))
						progression_triggers._trigger_skill_tree_on_displacement()
						add_battle_log("Coming in!", Color(0.6, 0.8, 1.0))
						return
		"suck":
			# Pull every enemy within 2 squares of the cursor point toward it.
			var center := grid_manager.snap_to_grid(get_mouse_world_position())
			var pulled := 0
			for e in enemy_spawner.get_living_enemies():
				if not e or not is_instance_valid(e):
					continue
				if grid_manager.get_distance_in_cells(center, e.position) <= 2:
					var ccell := grid_manager.world_to_grid(center)
					for off in [Vector2i.ZERO, Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
						var c = ccell + off
						var taken := false
						for other in enemy_spawner.get_living_enemies():
							if other != e and is_instance_valid(other) and grid_manager.world_to_grid(other.position) == c:
								taken = true
								break
						if not taken and not (c in player.blocked_tiles):
							e.position = grid_manager.grid_to_world(c)
							pulled += 1
							break
			add_battle_log("Suck: %d enem%s pulled in!" % [pulled, "y" if pulled == 1 else "ies"], Color(0.6, 0.5, 0.9))
		"zeet":
			if target and is_instance_valid(target) and target.has_method("take_damage") and stats:
				var zdmg: int = int(stats.intelligence / 2.0)
				target.take_damage(zdmg, true, DamageTypes.Type.LIGHTNING)
				add_battle_log("Zeet! %d lightning damage" % zdmg, Color(0.5, 0.8, 1.0))
				# Lv.3: one bounce for quarter damage to an enemy near the target.
				if gauntlet.item_level >= 3:
					var bounce = null
					var bd := INF
					for e in enemy_spawner.get_living_enemies():
						if e != target and is_instance_valid(e) and grid_manager.get_distance_in_cells(target.position, e.position) <= 2:
							var d = target.position.distance_to(e.position)
							if d < bd:
								bd = d
								bounce = e
					if bounce:
						bounce.take_damage(maxi(1, zdmg / 4), true, DamageTypes.Type.LIGHTNING)
						add_battle_log("Zeet bounces to %s!" % bounce.enemy_name, Color(0.5, 0.8, 1.0))
		"slice":
			# A basic melee strike (fist formula: STR-scaled from 0 base), 2 tempo
			# TOTAL: the generic activation already charges 1, so add just 1 here.
			if target and is_instance_valid(target) and target.has_method("take_damage") and stats:
				var sdmg: int = stats.get_effective_physical_damage(0)
				var bm := player.get_buff_manager()
				if bm and bm.roll_crit():
					sdmg = Card.crit_multiply(sdmg, stats, target)
				target.take_damage(sdmg, true)
				tempo_manager.add_tempo(1)
				add_battle_log("Slice! %d damage (2 tempo)" % sdmg, Color(0.9, 0.7, 0.5))
		"lethal_poke":
			# 0-base melee; a crit is multiplied a further x1.5 on top.
			if target and is_instance_valid(target) and target.has_method("take_damage") and stats:
				var pdmg: int = stats.get_effective_physical_damage(0)
				var pbm := player.get_buff_manager()
				if pbm and pbm.roll_crit():
					pdmg = floori(float(Card.crit_multiply(pdmg, stats, target)) * 1.5)
					add_battle_log("Lethal Poke CRITS!", Color(1.0, 0.5, 0.5))
				target.take_damage(pdmg, true)
				add_battle_log("Lethal Poke: %d damage" % pdmg, Color(0.8, 0.8, 0.8))
		"well_placed_guard":
			var bm2 := player.get_buff_manager()
			if bm2:
				bm2.apply_buff(Buff.create_thorns(5, 5, "Well placed guard"))
				add_battle_log("Well placed guard: +5 thorns", Color(0.8, 0.7, 0.5))
		"imbue_tree":
			var bm3 := player.get_buff_manager()
			if bm3:
				bm3.apply_buff(Buff.create_regen(5, 15, "imbue tree"))
				bm3.apply_buff(Buff.create_thorns(10, 5, "imbue tree"))
				add_battle_log("imbue tree: +5 regen, +10 thorns", Color(0.5, 0.9, 0.5))
		_:
			print("[MAIN] Unknown gauntlet world skill: %s" % effect_id)

func _clear_fire_spots() -> void:
	for spot in _fire_spots:
		if is_instance_valid(spot["node"]):
			spot["node"].queue_free()
	_fire_spots.clear()

## Corset of Cure: a debuff leaving the player conjures the belt's tonic.
func _on_player_debuff_removed(_debuff) -> void:
	if not player or not deck_manager:
		return
	var inv := player.get_inventory()
	if not inv:
		return
	for belt in inv.equipped_belts:
		if belt and belt.debuff_removed_conjure_id != "":
			var tonic := deck_manager._create_card_from_id(belt.debuff_removed_conjure_id)
			if tonic:
				deck_manager.add_card_to_hand(tonic)
				add_battle_log("%s: a %s appears in your hand" % [belt.item_name, tonic.card_name], Color(0.9, 0.6, 0.7))
			return

## The player was Exposed: a hit broke through their armor with Exposed off
## cooldown (PlayerStats.try_expose is the one gate — a break inside the
## 10-tempo window never reaches here). Everything that reacts to Exposed
## hangs off this: Briarhide Plate / Adimantium, on_exposed reactions
## (Vengeful Shield). Reverberate Regrowth hangs off every break instead
## (_on_player_armor_broken_through).
func _on_player_armor_broken() -> void:
	if player and player.get_inventory():
		player.get_inventory().on_player_exposed()
	if deck_manager and player:
		var stats := player.get_stats()
		var exposed_reactions := deck_manager.trigger_reactions("on_exposed")
		for rcard in exposed_reactions:
			rcard.execute(null, stats, deck_manager, 0.0, 0.0, player.get_buff_manager())
			_fire_instant_site_effect(rcard, {"target": stats.last_attacker})
		if exposed_reactions.size() > 0:
			_refresh_unit_tracker()

## Reverberate Regrowth (Steve Rodgers, maintained): "when your armor is
## broken through, the armor that hit ate comes back 5 tempo later" — every
## break, Exposed cooldown or not, each with its own return queued.
func _on_player_armor_broken_through() -> void:
	if not player or not deck_manager or not deck_manager.has_method("get_maintained_cards"):
		return
	var rr_stats := player.get_stats()
	if rr_stats == null or rr_stats.last_exposed_armor <= 0:
		return
	for rr in deck_manager.get_maintained_cards():
		if rr and rr.card_id == "reverberate_regrowth":
			rr_stats.pending_armor_returns.append({"armor": rr_stats.last_exposed_armor, "tempo": 5})
			add_battle_log("Reverberate Regrowth: %d armor will echo back in 5 tempo" % rr_stats.last_exposed_armor,
				Color(0.6, 0.75, 1.0))
			return

## Coffin Lid's Curse of the Living: the halved heal's leftover is passed on to
## every ally. from_ally = true so nothing bounces back through the curse.
func _on_curse_of_the_living_shared(amount: int) -> void:
	if amount <= 0:
		return
	var healed_any := 0
	for ally in _all_allies():
		if ally == player or not is_instance_valid(ally) or not ally.get_stats():
			continue
		ally.get_stats().heal(amount, true)
		healed_any += 1
	if healed_any > 0:
		add_battle_log("Curse of the Living: %d ally(s) healed %d" % [healed_any, amount], Color(0.6, 0.5, 0.75))

## Shields pass: the per-cycle grants (Vanguard's Regen, Spiked Shield's Thorns).
func _shield_on_cycle_passives() -> void:
	if not player or not player.get_inventory():
		return
	var buff_mgr := player.get_buff_manager()
	if not buff_mgr:
		return
	for shield in player.get_inventory().get_equipped_shields():
		# Off-hand shields work at the off-hand modifier (rider_int).
		if shield.regen_per_cycle > 0:
			buff_mgr.apply_buff(Buff.create_regen(shield.rider_int(shield.regen_per_cycle), 15, shield.item_name))
		if shield.thorns_per_cycle > 0:
			buff_mgr.apply_buff(Buff.create_thorns(shield.rider_int(shield.thorns_per_cycle), 5, shield.item_name))

## A draw overflowed a full hand. Every equipped Overdraw rider collects.
#endregion
#region OVERDRAW & CYCLE PASSIVES
func _on_overdraw_processed(_card: Card) -> void:
	if not player or not player.get_inventory():
		return
	FeverfangCards.on_overdraw(self)  # Feverfang: 6 to a random enemy in melee range
	var stats := player.get_stats()
	var buff_mgr := player.get_buff_manager()
	for shield in player.get_inventory().get_equipped_shields():
		# Off-hand shields work at the off-hand modifier (rider_int).
		if shield.overdraw_heal > 0 and stats:
			stats.heal(shield.rider_int(shield.overdraw_heal))
		if shield.overdraw_regen > 0 and buff_mgr:
			var od_regen: int = shield.rider_int(shield.overdraw_regen)
			buff_mgr.apply_buff(Buff.create_regen(od_regen, 15, shield.item_name))
			add_battle_log("%s: Overdraw — +%d Regen" % [shield.item_name, od_regen], Color(0.5, 0.85, 0.5))
		if shield.overdraw_peak > 0:
			_overdraw_peak(shield)
		if shield.overdraw_card_id != "":
			_overdraw_conjure_to_manifest(shield)
		if shield.overdraw_spell_id != "":
			_overdraw_cast_spell(shield)

## Delfins: Peak reveals the top of the draw pile — up to X cards deep.
func _overdraw_peak(shield: ItemData) -> void:
	if not deck_manager or deck_manager.draw_pile.is_empty():
		return
	var depth: int = mini(shield.rider_int(shield.overdraw_peak), deck_manager.draw_pile.size())
	if depth <= 0:
		return
	var names: Array[String] = []
	for i in range(depth):
		var seen: Card = deck_manager.draw_pile[deck_manager.draw_pile.size() - 1 - i]
		names.append(seen.card_name)
	# The peaked slot shows the very next card; the rest are named in the log.
	deck_manager.peaked_card = deck_manager.draw_pile.back()
	deck_manager.card_peaked.emit(deck_manager.peaked_card)
	add_battle_log("%s: Peak %d — %s" % [shield.item_name, depth, ", ".join(names)], Color(0.7, 0.8, 1.0))

## Slotted Rope Half Sleeve: a Cinquedea drops into the manifest zone, and each
## one waiting there stiffens your block cards by 1.
func _overdraw_conjure_to_manifest(shield: ItemData) -> void:
	if not overflow_manager:
		return
	if shield.conjured_in_manifest >= shield.overdraw_card_max:
		return
	var blade := Card.create_by_id(shield.overdraw_card_id)
	if blade == null:
		return
	overflow_manager.manifest_zone.append({
		"card": blade,
		"effect": null,
		"manifest_name": blade.card_name,
		"manifest_id": shield.overdraw_card_id,
		"manifest_description": blade.description,
		"manifest_value": blade.base_damage,
		"mana_cost": blade.mana_cost,
		"tempo_cost": blade.tempo_cost,
		"source_item": shield,
	})
	shield.conjured_in_manifest += 1
	if shield.overdraw_card_block > 0 and player.get_stats():
		# Floored (not random): it is taken back blade by blade later.
		player.get_stats().equipment_defense_card_block += shield.rider_floor(shield.overdraw_card_block)
	overflow_manager.manifest_card_added.emit(blade.card_name, blade)
	overflow_manager.overflow_effects_changed.emit()
	add_battle_log("%s: a %s waits in the manifest zone (%d/%d)" % [shield.item_name,
		blade.card_name, shield.conjured_in_manifest, shield.overdraw_card_max], Color(0.8, 0.8, 0.6))

## Castle wall: Overdraw looses Rain of Arrows — it costs a charge AND its mana.
## Short of either, the heal still lands and the arrows simply don't fly.
func _overdraw_cast_spell(shield: ItemData) -> void:
	var stats := player.get_stats()
	if stats == null:
		return
	if shield.overdraw_charges_left <= 0:
		add_battle_log("%s: no Overdraw charge — the archers are reloading" % shield.item_name, Color(0.7, 0.6, 0.5))
		return
	if not stats.spend_mana(shield.overdraw_spell_mana):
		add_battle_log("%s: not enough mana for %s" % [shield.item_name, shield.overdraw_spell_id], Color(0.7, 0.6, 0.5))
		return
	shield.overdraw_charges_left -= 1
	match shield.overdraw_spell_id:
		"rain_of_arrows":
			var rained := enemy_spawner.get_enemies_in_radius(player.position, 3.0)
			for en in rained:
				if en and is_instance_valid(en):
					en.take_damage(10, true)
			_apply_misery_spread(rained)
			add_battle_log("Rain of Arrows! 10 damage to %d enem%s (%d charge(s) left)" % [rained.size(),
				"y" if rained.size() == 1 else "ies", shield.overdraw_charges_left], Color(0.85, 0.8, 0.5))
		_:
			print("[MAIN] Unknown Overdraw spell: %s" % shield.overdraw_spell_id)

## Boots of Speed: enough movement flash spent → shave 1 tempo off a hand card.
func _on_movement_flash_threshold() -> void:
	if not deck_manager or deck_manager.hand.is_empty():
		return
	# Prefer a card whose effective tempo can still drop. The reduction rides
	# temp_hand_tempo_reduction, so it lasts until the card is played or
	# discarded — never a permanent change to the card.
	var candidates: Array = []
	for c in deck_manager.hand:
		if c and c.get_burden_tempo_cost() > 0:
			candidates.append(c)
	if candidates.is_empty():
		return
	var pick = candidates[randi() % candidates.size()]
	pick.temp_hand_tempo_reduction += 1
	add_battle_log("Boots of Speed: -1 tempo on %s (until played or discarded)" % pick.card_name, Color(0.7, 0.9, 1.0))
	update_deck_info()

## Cyde Livingstons Sneakers: a run of consecutive attacks draws a card.
func _on_consecutive_attacks_reached() -> void:
	if not deck_manager:
		return
	deck_manager.draw_card()
	add_battle_log("Cyde Livingstons Sneakers: 5 attacks — draw a card!", Color(0.7, 0.9, 0.7))
	update_deck_info()

## Returns a random living enemy within `tiles` of the player, or null.
func _random_enemy_within(tiles: int):
	var candidates: Array = []
	for e in enemy_spawner.get_living_enemies():
		if e and is_instance_valid(e) and grid_manager.get_distance_in_cells(player.position, e.position) <= tiles:
			candidates.append(e)
	if candidates.is_empty():
		return null
	return candidates[randi() % candidates.size()]

## Feathered Hat: accumulate flash points spent; once the wearer has spent the
## helm's threshold, arm a guaranteed crit for the next ranged offensive card.
func _on_action_points_spent(pool: String, amount: int) -> void:
	if pool != "flash" or not player or amount <= 0:
		return
	var inv := player.get_inventory()
	var stats := player.get_stats()
	if not inv or not stats:
		return
	var threshold := 0
	for helm in inv.equipped_helms:
		if helm and helm.flash_crit_threshold > 0:
			threshold = helm.flash_crit_threshold
			break
	if threshold <= 0:
		return
	if stats.flash_crit_armed:
		return  # "resets to 0 on use": nothing banks while the crit waits
	stats.flash_crit_accum += amount
	if stats.flash_crit_accum >= threshold and not stats.flash_crit_armed:
		stats.flash_crit_accum = 0  # "resets to 0 on use" — no overflow carry
		stats.flash_crit_armed = true
		add_battle_log("Feathered Hat: your next ranged attack will crit!", Color(0.8, 0.9, 1.0))

## Helm passives that tick once per tempo cycle (5 tempo):
##   - Horned Nasal Helm: purge N random debuffs off the wearer.
##   - Mane of Narashimha: refresh a +damage "void resistance" aura on enemies
##     within radius, and clear it from those who left the aura.
func _helm_on_cycle_passives() -> void:
	if not player:
		return
	var inv := player.get_inventory()
	if not inv:
		return
	var purge_count := 0
	var purge_interval := 1
	var aura_percent := 0.0
	var aura_radius := 0
	var summon_heal := 0
	for helm in inv.equipped_helms:
		if not helm:
			continue
		if helm.auto_purge_per_cycle > 0:
			purge_count += helm.auto_purge_per_cycle
			purge_interval = maxi(purge_interval, helm.auto_purge_interval_cycles)
		if helm.void_resistance_percent > aura_percent:
			aura_percent = helm.void_resistance_percent
			aura_radius = helm.void_resistance_radius
		summon_heal = maxi(summon_heal, helm.summon_heal_aura)

	# Gauntlet cycle passives: Cuffs of Current free draw; 3 count cooldown tick.
	if _three_count_cd > 0:
		_three_count_cd -= 1
	var cuffs_every := 0
	for g in inv.equipped_gauntlets:
		if g and g.draw_every_cycles > 0:
			cuffs_every = g.draw_every_cycles
			break
	if cuffs_every > 0:
		_cuffs_cycle_accum += 1
		if _cuffs_cycle_accum >= cuffs_every:
			_cuffs_cycle_accum = 0
			if deck_manager:
				deck_manager.draw_card()
				add_battle_log("Cuffs of Current: free draw", Color(0.5, 0.8, 1.0))
	else:
		_cuffs_cycle_accum = 0

	# Auto-purge runs on its own cadence (Horned Nasal: every 3 cycles).
	if purge_count > 0:
		_purge_cycle_accum += 1
		if _purge_cycle_accum < purge_interval:
			purge_count = 0  # not this cycle
		else:
			_purge_cycle_accum = 0
	else:
		_purge_cycle_accum = 0

	# Frankensteins Screws: heal SUMMONS below 25% HP within 3 tiles of the
	# wearer — all summon types, not just Frankenstein's Monsters.
	if summon_heal > 0 and grid_manager:
		# Every healable summon: clones and specters were left out before.
		var fs_summons: Array = _all_summons()
		for sp in _specters:
			if is_instance_valid(sp) and sp.has_method("heal") and not sp in fs_summons:
				fs_summons.append(sp)
		for m in fs_summons:
			if m == null or not is_instance_valid(m) or m.is_dead:
				continue
			if m.get_health_percent() < 0.25 and grid_manager.get_distance_in_cells(player.position, m.position) <= 3:
				m.heal(summon_heal)

	# Auto-purge: remove up to purge_count random debuffs from the wearer.
	if purge_count > 0:
		var dm := player.get_debuff_manager()
		if dm and dm.debuffs.size() > 0:
			var list := dm.debuffs.duplicate()
			list.shuffle()
			var removed := 0
			for i in range(min(purge_count, list.size())):
				dm.remove_debuff(list[i].debuff_type)
				removed += 1
			if removed > 0:
				add_battle_log("Horned Nasal Helm purges %d debuff(s)" % removed, Color(0.7, 0.6, 0.9))

	# Boots: keep the high-ground flag current, and read Jordan's missing-life rate.
	var stats := player.get_stats()
	if stats:
		stats.on_high_ground = _is_on_high_ground(player.position)
	var jordan_rate := 0.0
	var jordan_threshold := 0
	var greaves_regen := 0
	var greaves_mana := 0
	var greaves_radius := 0
	var greaves_resist := 0.0
	for boot in inv.equipped_boots:
		if boot and boot.missing_life_damage_rate > 0.0 and jordan_rate == 0.0:
			jordan_rate = boot.missing_life_damage_rate
			jordan_threshold = boot.missing_life_threshold
		if boot and boot.ally_regen_per_cycle > 0 and greaves_regen == 0:
			greaves_regen = boot.ally_regen_per_cycle
			greaves_mana = boot.ally_mana_per_cycle
			greaves_radius = boot.ally_regen_radius
			greaves_resist = boot.ally_physical_resist

	# Guardian Greaves aura: allies (players and summons) within the radius are
	# healed and given mana each cycle; players also hold 5% physical resist
	# while inside. Resist is presence-based — reset first, then re-applied.
	for ally in _all_allies():
		if is_instance_valid(ally) and ally.get_stats():
			ally.get_stats().aura_physical_resist = 0.0
	if greaves_regen > 0 and grid_manager:
		for ally in _all_allies():
			if not is_instance_valid(ally) or grid_manager.get_distance_in_cells(player.position, ally.position) > greaves_radius:
				continue
			var a_st = ally.get_stats()
			if a_st:
				# Aura regen is not an "actual heal" — ring counters skip it.
				a_st._passive_heal = true
				a_st.heal(greaves_regen)
				a_st._passive_heal = false
				a_st.gain_mana(greaves_mana)
				a_st.aura_physical_resist = greaves_resist
		# "All allies": every friendly summon in reach is healed too, not only
		# Frankenstein's Monsters (summons have no mana pool or resist field).
		for m in _all_summons():
			if not bool(m.get("is_dead")) and grid_manager.get_distance_in_cells(player.position, m.position) <= greaves_radius:
				m.heal(greaves_regen)

	# Void-resistance aura (Mane): presence-based, refreshed every cycle so it
	# follows the player. Also stamp Jordan's missing-life rate on every enemy.
	if enemy_spawner and grid_manager:
		for e in enemy_spawner.get_living_enemies():
			if not e or not is_instance_valid(e):
				continue
			if aura_percent > 0.0 and grid_manager.get_distance_in_cells(player.position, e.position) <= aura_radius:
				e.void_resistance_percent = aura_percent
			else:
				e.void_resistance_percent = 0.0
			e.missing_life_damage_rate = jordan_rate
			e.missing_life_threshold = jordan_threshold

## Dragon Skull: on a landed crit, breathe a fire cone in front of the wearer.
## Damage = the helm's base + INT/2 (spell-style scaling), fire-typed.
func _helm_crit_fire_cone(target) -> void:
	if not player or not enemy_spawner or not grid_manager:
		return
	if target == null or not is_instance_valid(target):
		return  # need a target to orient the cone
	var inv := player.get_inventory()
	if not inv:
		return
	var stats := player.get_stats()
	var intel: int = stats.intelligence if stats else 0
	for helm in inv.equipped_helms:
		if not helm or helm.crit_fire_cone_damage <= 0:
			continue
		var dmg: int = helm.crit_fire_cone_damage + int(intel / 2.0)
		var direction: Vector3 = (target.position - player.position)
		direction.y = 0.0
		if direction.length() < 0.01:
			continue
		direction = direction.normalized()
		var length := float(helm.crit_fire_cone_range) * grid_manager.grid_size
		var hit := enemy_spawner.get_enemies_in_cone(player.position, direction, length, 45.0)
		for e in hit:
			if e and is_instance_valid(e) and e.has_method("take_damage"):
				e.take_damage(dmg, true, DamageTypes.Type.FIRE)
		if not hit.is_empty():
			add_battle_log("%s breathes fire! %d damage to %d enemies" % [helm.item_name, dmg, hit.size()], Color(1.0, 0.5, 0.1))

## A ranged card's full reach right now: the base 5, its own modifier and
## every in-play bonus (Tighten String, high ground, Scouted, sphere Range,
## helm). The range check and Eagle Eye both read this.
func _ranged_card_max_range(card: Card, in_play: bool = false) -> int:
	var max_range: int = 5 + card.range_modifier
	# Tighten String (+6) and High Ground (+2) are folded into the card's
	# range_modifier at play time, so a card being resolved already carries
	# them (`in_play`); the preview adds them here.
	var buff_mgr := player.get_buff_manager() if player else null
	if not in_play and buff_mgr and buff_mgr.tighten_string_charges > 0 and card.is_attack():
		max_range += 6
	if not in_play and card.is_ranged and card.is_offensive() and player and _is_on_high_ground(player.position):
		max_range += 2
	var st_stats := player.get_stats() if player else null
	# Scouted: rank-scaled bonus range (2..6) on next attack after 3 consecutive hits
	if st_stats and st_stats.st_scouted_bonus_active and card.is_attack():
		max_range += int(PassiveScaling.value("scouted", "range", st_stats.get_passive_level("scouted")))
	# Sphere grid "Range +X" nodes
	if st_stats and st_stats.sphere_bonus_range > 0:
		max_range += st_stats.sphere_bonus_range
	# Helm on-self range (Dragon Skull/Monocle) + 20/20 maintain
	max_range += _helm_range_bonus(card)
	return max_range

## A point card's aimed tile, empty of every unit right now? null when the
## card has no point aim (the play-time reading Seance takes).
func _aim_tile_empty(card: Card, aim):
	if not (aim is Vector3) or not ("point" in card.target_types) or grid_manager == null:
		return null
	return _cell_is_empty_for_summon(grid_manager.world_to_grid(aim))

## Whether an aimed tile lies within `reach` tiles of the active hero, as
## the range ring draws it: straight-line distance, half a tile of give
## (the same measure _is_target_in_card_range applies to a creature).
func _point_in_card_reach(at: Vector3, reach: int) -> bool:
	var d := Vector2(at.x - player.position.x, at.z - player.position.z).length() / grid_manager.grid_size
	return d <= float(reach) + 0.5

func _is_target_in_card_range(card: Card, target) -> bool:
	if not target or not target is Node3D:
		return true
	# Unseen (Specter, Cherub, Screecher): nothing to aim at.
	if target is Enemy and target.is_hidden():
		return false
	# Can't hit an enemy through a wall — needs clear line of sight.
	if target is Enemy and dungeon_manager and grid_manager:
		var from_cell := grid_manager.world_to_grid(player.position)
		var to_cell := grid_manager.world_to_grid(target.position)
		if not dungeon_manager.has_line_of_sight(from_cell, to_cell):
			return false
	var diff = player.position - target.position
	var flat_dist := Vector3(diff.x, 0, diff.z).length()
	var distance_tiles := flat_dist / grid_manager.grid_size
	if card.is_ranged:
		# (Shocked Attraction reaches further the more Shock the enemy carries.)
		return distance_tiles <= _ranged_card_max_range(card) + NewCardsF.range_bonus(card, target) + 0.5  # Small tolerance
	else:
		# Melee: must be adjacent (within ~1.5 tiles), Reach adds 1 square.
		# Dragon Skull's "+1 range on ANY offensive card" extends melee reach too
		# (the 20/20 and Monocle parts of the helper are ranged-gated internally).
		if card.card_id == "lunge":
			return NewCardsC.lunge_in_reach(self, target)  # a free walk of 3 tiles to a square beside it
		var melee_range = 1.5 + NewCardsC.melee_reach_bonus(card)  # Grapple Chain: Reach 2
		if card.has_reach:
			melee_range += 1.0
		# Spartan Spear: Reach while a shield is up.
		if player and player.get_stats():
			melee_range += float(player.get_stats().equipment_melee_reach)
		melee_range += float(_helm_range_bonus(card))
		# Crack of Mintaka: reach at targeting time is the hand — the most cards
		# the player COULD discard; the post-discard check is authoritative.
		if card.card_id == "crack_of_mintaka" and deck_manager:
			melee_range += float(deck_manager.hand.size())
		return distance_tiles <= melee_range

## The living enemy nearest a world point (the player's position when the
## point is null), or null with no enemies on the field.
func _nearest_living_enemy_to(where) -> Enemy:
	var from: Vector3 = where if where is Vector3 else (player.position if player else Vector3.ZERO)
	if not enemy_spawner:
		return null
	return _nearest_enemy_to(from, enemy_spawner.get_living_enemies())

func _get_nearest_enemy() -> Enemy:
	## Returns the nearest living enemy to the player, or null if none.
	if not enemy_spawner:
		return null
	var enemies := enemy_spawner.get_living_enemies()
	if enemies.is_empty():
		return null
	var nearest: Enemy = null
	var nearest_dist: float = INF
	for enemy in enemies:
		if enemy.is_hidden():
			continue  # unseen: not a target for the auto-aim
		var dist := player.position.distance_to(enemy.position)
		if dist < nearest_dist:
			nearest_dist = dist
			nearest = enemy
	return nearest

func _facing_dir_toward(target) -> CharacterAnimator.Direction:
	## Returns the CharacterAnimator.Direction the player should face to act on target
	## (the way he already faces when there is none, or it is himself).
	var dir = player.get_facing() if player and player.has_method("get_facing") else CharacterAnimator.Direction.SOUTH
	if target and target is Node3D and is_instance_valid(target):
		var to_target = target.position - player.position
		if Vector2(to_target.x, to_target.z).length() < 0.05:
			return dir
		if abs(to_target.x) > abs(to_target.z):
			dir = CharacterAnimator.Direction.EAST if to_target.x > 0 else CharacterAnimator.Direction.WEST
		else:
			dir = CharacterAnimator.Direction.SOUTH if to_target.z > 0 else CharacterAnimator.Direction.NORTH
	return dir

## Where a played card is aimed, for facing: the target creature's spot
## (not the caster's own), else the aimed point for a point / line card;
## null for a card with no direction (self buffs, all-around bursts).
## A character's midsection on screen, from their feet: under the plan-view
## camera "up the screen" is north (-Z), and a figure stands about a tile
## tall. Spells are cast from here, not from the feet.
const CAST_MIDSECTION := Vector3(0, 0, -0.45)

func _card_aim_point(card: Card, target, aim_world = null):
	if target is Node3D and is_instance_valid(target) and target != player:
		return (target as Node3D).position
	if "point" in card.target_types:
		# The tile the card was aimed at when played; the cursor only for a
		# play that carries none.
		var at: Vector3 = aim_world if aim_world is Vector3 else get_mouse_world_position()
		if Vector2(at.x - player.position.x, at.z - player.position.z).length() > 0.05:
			return at
	return null

## A thrown spell's missile, launched `wait` seconds on (the cast's blow
## frame); returns the seconds it flies, which the card's resolution waits
## for. 0 for a card with no missile.
func _launch_spell_missile(card: Card, target, data: Dictionary, wait: float) -> float:
	if card.card_id != "fireball":
		return 0.0
	var aim = _card_aim_point(card, target, data.get("aim_world", null))
	if aim == null:
		return 0.0
	var from: Vector3 = player.position + CAST_MIDSECTION
	var to: Vector3 = (aim as Vector3) + CAST_MIDSECTION
	card.set_meta("missile_thrown", true)   # the world effect does not throw a second
	get_tree().create_timer(wait).timeout.connect(func() -> void:
		if is_instance_valid(player):
			FireballFX.play(self, from, to))
	return FireballFX.impact_time(from, to)

## The drawn action a card's blow lands in (the hit wait): a Spell card's
## is the hero's spell cast, any other card's its own animation.
func _card_swing(card: Card) -> String:
	return SpriteFigure.DRAWN_SPELL if card.school == Card.CardSchool.SPELL else card.get_animation_action()

func _play_card_animation(card: Card, target, aim_world = null) -> void:
	if not player or not player.has_method("play_animation"):
		return
	# Face where the card goes: the creature it is cast at, or, for a card
	# aimed at a point or along a line (Fireball, A Snowball's Chance...),
	# the aimed spot — a point click passes the CASTER as the target, so
	# reading `target` alone left those casts facing south. A card on the
	# hero himself (Block, a heal) keeps the way he faces.
	var aim = _card_aim_point(card, target, aim_world)
	var dir: CharacterAnimator.Direction = player.get_facing() if player.has_method("get_facing") else CharacterAnimator.Direction.SOUTH
	if aim != null:
		var to_aim: Vector3 = aim - player.position
		if abs(to_aim.x) > abs(to_aim.z):
			dir = CharacterAnimator.Direction.EAST if to_aim.x > 0 else CharacterAnimator.Direction.WEST
		elif abs(to_aim.z) > 0.01:
			dir = CharacterAnimator.Direction.SOUTH if to_aim.z > 0 else CharacterAnimator.Direction.NORTH
	# Card defines its own animation action (shared with the Animation Lab);
	# a Spell card plays the hero's drawn cast with it (SpriteFigure.DRAWN_SPELL).
	player.play_animation(card.get_animation_action(), dir, card.school == Card.CardSchool.SPELL)
	# Then aim precisely so the cast lines up (the cardinal `dir` above only
	# feeds animations that key off a 4-way facing).
	if aim != null and player.has_method("face_toward"):
		player.face_toward(aim)
	# Worms Armageddon: only burst the Alaskan Bull Worm when its 10% summon hits.
	if card.card_id == "worms_armageddon" and card.rng_binary_succeeded() and player.has_method("show_worm_summon"):
		player.show_worm_summon()

func _get_card_play_target_pos(target) -> Vector2:
	## Returns a screen position to animate the card toward (in hand_container local coords).
	var cam := get_world_camera()
	if target is Enemy and is_instance_valid(target) and cam:
		var screen_pos := world_to_screen(target.position + Vector3(0, 0.5, 0))
		var container_global = hand_container.get_global_rect().position
		return screen_pos - container_global
	# Default: fly upward toward center of screen
	var vp_size := get_viewport().get_visible_rect().size
	var container_global = hand_container.get_global_rect().position
	return Vector2(vp_size.x * 0.5, vp_size.y * 0.3) - container_global

func _get_discard_pile_pos() -> Vector2:
	## Returns discard pile area position in hand_container local coords for discard animation.
	if discard_label:
		var label_global := discard_label.get_global_rect().position
		var container_global := hand_container.get_global_rect().position
		return label_global - container_global + Vector2(40, 0)
	return Vector2(-100, 0)

func _get_draw_pile_pos() -> Vector2:
	## The draw pile button's position in hand_container local coords, so drawn
	## cards visibly emerge from the pile (mirror of _get_discard_pile_pos).
	if _draw_pile_btn and is_instance_valid(_draw_pile_btn):
		var btn_global := _draw_pile_btn.get_global_rect().get_center()
		var container_global := hand_container.get_global_rect().position
		return btn_global - container_global
	return Vector2(-80, 0)

func _animate_shuffle() -> void:
	## Shakes the draw pile label to indicate a shuffle.
	if not draw_label:
		return
	var original_pos := draw_label.position
	var tween := create_tween()
	for i in range(4):
		var offset := Vector2(randf_range(-4, 4), randf_range(-2, 2))
		tween.tween_property(draw_label, "position", original_pos + offset, 0.05)
	tween.tween_property(draw_label, "position", original_pos, 0.05)
	# Flash color
	var color_tween := create_tween()
	color_tween.tween_property(draw_label, "modulate", Color(1.0, 0.9, 0.4), 0.1)
	color_tween.tween_property(draw_label, "modulate", Color(1, 1, 1), 0.2)

#endregion
#region CARD WORLD EFFECTS (PER-CARD MATCH)
## Where a point card lands: the enemy it was cast at, else the clicked tile.
## A point click passes the PLAYER as the target (play_selected_card(player)),
## so reading `target` alone landed every burst and line on the caster:
## Fireball, Peshtigo's Kiss and Sprinkle Bomb centred on the player, Spirit
## and Balistic Arrow fired a zero-length line, Roll rolled nowhere.
func _point_aim(target, mouse_pos: Vector3) -> Vector3:
	if target is Enemy and is_instance_valid(target):
		return target.position
	return grid_manager.snap_to_grid(mouse_pos)

## A card's world effects (knockback, movement, area and point damage…).
## A point or area play (no enemy target) lands its hits here, so its
## on-hit debuff riders and its life steal follow those hits: once on every
## enemy the effects actually damaged, from the health and armor they lost.
## A single-target play already ran both in Card.execute.
func _apply_card_world_effects(card: Card, target) -> void:
	if not card.is_offensive() or not card.is_world_resolved(target) or enemy_spawner == null:
		_apply_card_world_effects_inner(card, target)
		return
	var before := {}
	for e in enemy_spawner.get_living_enemies():
		if is_instance_valid(e):
			before[e] = int(e.current_health) + int(e.current_armor)
	_apply_card_world_effects_inner(card, target)
	var st: PlayerStats = player.get_stats() if player else null
	var total := 0
	for e in before:
		if not is_instance_valid(e):
			continue
		var lost: int = int(before[e]) - (int(e.current_health) + int(e.current_armor))
		if lost <= 0:
			continue
		total += lost
		if not e.is_dead:
			card.apply_on_hit_debuffs(e, st)
	if card.is_attack() and total > 0:
		card.apply_life_steal_for(total, st, player.get_buff_manager() if player else null, deck_manager)

func _apply_card_world_effects_inner(card: Card, target) -> void:
	var mouse_pos: Vector3 = _resolving_aim if _resolving_aim is Vector3 else get_mouse_world_position()

	# Generic helm on-self world effects (independent of card_id).
	_helm_card_world_effects(card, target)

	# Chewbaccas Bandolier: any ranged offensive card ejects a casing.
	_maybe_drop_bullet_casing(card)

	# Weapon riders that watch every resolved card (weapons pass 1).
	_weapon_post_card_effects(card, target)

	# New sheet cards, batch E (scripts/cards/new_cards_e.gd).
	if NewCardsE.world_effects(self, card, target, mouse_pos):
		return
	# The Shock cards (scripts/cards/new_cards_f.gd): Shocked Attraction's blink.
	if NewCardsF.world_effects(self, card, target, mouse_pos):
		return
	# The Burn cards (scripts/cards/new_cards_g.gd).
	if NewCardsG.world_effects(self, card, target):
		return
	# The Frost cards (scripts/cards/new_cards_h.gd).
	if NewCardsH.world_effects(self, card, target, mouse_pos):
		return

	# Slotted-item riders that need the world (ranged pass 1).
	_ranged_on_self_world_effects(card, target)

	# Colored slots (Mauls Sabre): the red slot's discard cost, player-chosen.
	_colored_slot_discard(card)

	# Shield on-self riders that need the world (shields pass 1).
	_shield_on_self_world_effects(card, target)

	# Mits of Chingiz "3 count": two offensive cards in a row add a Switch Kick
	# to the hand (then a 20-tempo cooldown).
	if card.is_offensive():
		_offensive_streak += 1
	else:
		_offensive_streak = 0
	if _offensive_streak >= 2 and _three_count_cd <= 0 \
			and deck_manager.inventory and deck_manager.inventory.has_passive_effect("three_count"):
		deck_manager.add_card_to_hand(Card.create_by_id("switch_kick"))
		# Cooldown comes from the gauntlet itself so the item and its tooltip
		# stay the single source of truth.
		_three_count_cd = 4
		for tc_g in deck_manager.inventory.equipped_gauntlets:
			if tc_g and tc_g.gauntlet_skill_effect_id == "three_count":
				_three_count_cd = maxi(1, tc_g.gauntlet_skill_cooldown)
				# Mirror onto the item so its circle in the skill bar shows the
				# recharge counter (both tick once per cycle, staying in sync).
				tc_g.current_cooldown = _three_count_cd
				break
		_offensive_streak = 0
		_update_gauntlet_skills_ui()
		add_battle_log("3 count! A Switch Kick slides into your hand", Color(0.9, 0.8, 0.5))

	# Shadow Obi: any card cheaper than 2 tempo zaps a random enemy.
	if player and player.get_inventory():
		for zap_belt in player.get_inventory().equipped_belts:
			if zap_belt and zap_belt.cheap_card_zap_damage > 0 and card.get_burden_tempo_cost() < 2:
				var zap_victim = _random_enemy_within(9999)
				if zap_victim:
					zap_victim.take_damage(zap_belt.cheap_card_zap_damage, true)
					add_battle_log("%s: %d damage to %s" % [zap_belt.item_name, zap_belt.cheap_card_zap_damage, zap_victim.enemy_name], Color(0.5, 0.4, 0.7))
				break

	match card.card_id:
		"its_alive":
			_resurrect_frankenstein(mouse_pos)

		"summon_skeleton", "skeleton_army", "summon_battle_turtle", "turtle_power", "summon_shadow_hound":
			_summon_from_card(card.card_id, mouse_pos)

		"stone_encase":
			# Strap of Stone: the armor landed in execute; the self-stun is ours.
			var se_dm := player.get_debuff_manager()
			if se_dm:
				se_dm.apply_debuff(Debuff.create(Debuff.DebuffType.STUN, 0, 5))
				add_battle_log("Stone Encase: encased — stunned for 5 tempo", Color(0.7, 0.65, 0.5))

		"poof_and_weave":
			var pw_bm := player.get_buff_manager()
			if pw_bm:
				pw_bm.apply_buff(Buff.create_invisible(5, "Poof and Weave"))
				_set_player_invisible(true)
			player.get_stats().add_armor(10)
			deck_manager.draw_card()
			add_battle_log("Poof and Weave: gone in a wisp (+10 armor, +1 card)", Color(0.7, 0.7, 0.9))

		"chain_lightning":
			if target and is_instance_valid(target):
				var cl_stats := player.get_stats()
				var cl_dmg: int = cl_stats.get_effective_spell_damage(10) if cl_stats else 10
				var cl_hit: Array = []
				var cl_current = target
				while cl_dmg > 0 and cl_current and is_instance_valid(cl_current):
					cl_current.take_damage(cl_dmg, true, DamageTypes.Type.LIGHTNING)
					cl_hit.append(cl_current)
					add_battle_log("Chain Lightning arcs: %d to %s" % [cl_dmg, cl_current.enemy_name], Color(0.5, 0.8, 1.0))
					cl_dmg -= 2
					var next_hop = null
					var hop_d := INF
					for ce in enemy_spawner.get_living_enemies():
						if ce and is_instance_valid(ce) and not (ce in cl_hit) \
								and grid_manager.get_distance_in_cells(cl_current.position, ce.position) <= 3:
							var d = cl_current.position.distance_to(ce.position)
							if d < hop_d:
								hop_d = d
								next_hop = ce
					cl_current = next_hop

		"ice_grenade":
			var ig_point := grid_manager.snap_to_grid(mouse_pos)
			var ig_stats := player.get_stats()
			var ig_dmg: int = ig_stats.get_effective_spell_damage(5) if ig_stats else 5
			var ig_hits := 0
			var ig_hit_list: Array = []
			for ie in enemy_spawner.get_living_enemies():
				if ie and is_instance_valid(ie) and grid_manager.get_distance_in_cells(ig_point, ie.position) <= 2:
					ie.take_damage(ig_dmg, true, DamageTypes.Type.ICE)
					if ie.has_method("apply_debuff"):
						ie.apply_debuff("cold", 2)
					ig_hits += 1
					ig_hit_list.append(ie)
			_apply_misery_spread(ig_hit_list)
			add_battle_log("Ice Grenade: %d enem%s chilled for %d" % [ig_hits, "y" if ig_hits == 1 else "ies", ig_dmg], Color(0.6, 0.85, 1.0))

		"poison_bomb":
			var pbm_point := grid_manager.snap_to_grid(mouse_pos)
			var pbm_hits := 0
			var pbm_list: Array = []
			for pe in enemy_spawner.get_living_enemies():
				if pe and is_instance_valid(pe) and grid_manager.get_distance_in_cells(pbm_point, pe.position) <= 2:
					if pe.has_method("apply_debuff"):
						pe.apply_debuff("poison", 6)
						pbm_hits += 1
						pbm_list.append(pe)
			_apply_misery_spread(pbm_list)
			last_poison_bomb_hits = pbm_list
			add_battle_log("Poison Bomb: %d enem%s poisoned (6)" % [pbm_hits, "y" if pbm_hits == 1 else "ies"], Color(0.4, 0.8, 0.3))

		"fire_punch":
			if target and is_instance_valid(target):
				var fp_stats := player.get_stats()
				var fp_dmg: int = fp_stats.get_effective_physical_damage(0) if fp_stats else 0
				var fp_bm := player.get_buff_manager()
				if fp_bm and fp_bm.roll_crit():
					fp_dmg = Card.crit_multiply(fp_dmg, fp_stats, target)
				target.take_damage(fp_dmg, true, DamageTypes.Type.FIRE)
				add_battle_log("Fire Punch: %d damage" % fp_dmg, Color(1.0, 0.5, 0.2))
				# The copy (designer, 2026-12-14): every Fire Punch puts a copy
				# of itself in the hand, its Erase one lower than the last — 5,
				# 4, 3, 2, 1 — and the Erase 1 copy makes none.
				var fp_next: int = NewCardsH.fire_punch_next_erase(card)
				if fp_next > 0:
					deck_manager.add_card_to_hand(NewCardsH.fire_punch_copy(fp_next))

		"berserkers_tithe", "fan_of_knives", "spine_release":
			NewCardsD.world_effects(self, card, target)  # sheet batch D

		"crack_of_mintaka":
			var cm_target = target
			var cm_lv3: bool = card.granted_by_item != null and card.granted_by_item.item_level >= 3
			show_hand_multi_picker("Crack of Mintaka — discard how many?", func(picked: Array):
				var cm_x: int = picked.size()
				for pc in picked:
					deck_manager.discard_card_from_hand(pc)
				if cm_target == null or not is_instance_valid(cm_target):
					add_battle_log("Crack of Mintaka: no target — %d card(s) spent" % cm_x, Color(1.0, 0.4, 0.4))
					return
				var cm_dist: int = grid_manager.get_distance_in_cells(player.position, cm_target.position)
				if cm_dist > cm_x:
					add_battle_log("Crack of Mintaka: the belt falls short (%d needed, %d discarded)" % [cm_dist, cm_x], Color(1.0, 0.4, 0.4))
					return
				var cm_stats := player.get_stats()
				var cm_dmg: int = cm_stats.get_effective_physical_damage(10)
				var cm_mult: int = 5 if cm_lv3 else 3
				var cm_bonus: float = float(cm_x * cm_mult) / 100.0
				cm_stats.temp_crit_damage_bonus += cm_bonus
				var cm_bm := player.get_buff_manager()
				if cm_bm and cm_bm.roll_crit():
					cm_dmg = Card.crit_multiply(cm_dmg, cm_stats, cm_target)
					add_battle_log("Crack of Mintaka CRITS!", Color(1.0, 0.6, 0.3))
				cm_stats.temp_crit_damage_bonus = maxf(0.0, cm_stats.temp_crit_damage_bonus - cm_bonus)
				cm_target.take_damage(cm_dmg, true)
				add_battle_log("Crack of Mintaka: %d damage at range %d" % [cm_dmg, cm_x], Color(0.9, 0.8, 0.5)))

		"smoke_bomb":
			var smoke_pos := grid_manager.snap_to_grid(mouse_pos)
			_smoke_zones.append({"position": smoke_pos, "tempo": 8})
			add_battle_log("Smoke bomb! Allies inside vanish (8 tempo)", Color(0.7, 0.7, 0.7))

		"shift":
			# Rollerblades: free move, but bounded — up to 2 tiles.
			var shift_pos := grid_manager.snap_to_grid(mouse_pos)
			var shift_cell := grid_manager.world_to_grid(shift_pos)
			var shift_dist := grid_manager.get_distance_in_cells(player.position, shift_pos)
			if shift_dist > 2:
				add_battle_log("shift: too far — 2 spaces max", Color(1.0, 0.4, 0.4))
			elif shift_cell in player.blocked_tiles:
				add_battle_log("shift: cannot move into a wall or obstacle!", Color(1.0, 0.4, 0.4))
			else:
				player.blink_to(shift_pos)
				progression_triggers._trigger_skill_tree_on_displacement()

		"escape_and_bewilder":
			# Houdinis Slippers: blink up to 5; stun everyone near the vacated tile.
			var eb_origin: Vector3 = player.position
			var eb_pos := grid_manager.snap_to_grid(mouse_pos)
			var eb_cell := grid_manager.world_to_grid(eb_pos)
			if grid_manager.get_distance_in_cells(eb_origin, eb_pos) > 5:
				add_battle_log("Escape and bewilder: too far — 5 spaces max", Color(1.0, 0.4, 0.4))
			elif eb_cell in player.blocked_tiles:
				add_battle_log("Escape and bewilder: cannot blink into a wall!", Color(1.0, 0.4, 0.4))
			else:
				player.blink_to(eb_pos)
				progression_triggers._trigger_skill_tree_on_displacement()
				var stunned := 0
				for e in enemy_spawner.get_living_enemies():
					if e and is_instance_valid(e) and grid_manager.get_distance_in_cells(eb_origin, e.position) <= 3:
						e.apply_debuff("stun", 3)  # 3 tempo, as the card says
						stunned += 1
				if stunned > 0:
					add_battle_log("Escape and bewilder: %d enem%s stunned!" % [stunned, "y" if stunned == 1 else "ies"], Color(0.7, 0.7, 0.95))

		"donate_cleats":
			# Cyde Livingstons Sneakers: lend an ally (or yourself) +5 AGI / +4 DEX for 5 tempo.
			var dc_node = target if (target and is_instance_valid(target) and target.has_method("get_stats")) else player
			var dc_stats = dc_node.get_stats()
			if dc_stats:
				dc_stats.base_agility += 5
				dc_stats.base_dexterity += 4
				dc_stats.lent_agility += 5
				dc_stats.lent_dexterity += 4
				dc_stats.recalculate_derived_stats()
				schedule_delayed_effect(5, func():
					if is_instance_valid(dc_node) and dc_node.get_stats():
						dc_stats.base_agility -= 5
						dc_stats.base_dexterity -= 4
						dc_stats.lent_agility -= 5
						dc_stats.lent_dexterity -= 4
						dc_stats.recalculate_derived_stats(), "donate_cleats")
				add_battle_log("Donate Cleats: +5 AGI, +4 DEX for 5 tempo", Color(0.6, 0.9, 0.6))

		"terrain_formation":
			# Mountain Boots: raise a walkable hill (works under units too); 5 tempo.
			var tf_cell := grid_manager.world_to_grid(grid_manager.snap_to_grid(mouse_pos))
			var tf_handle := dungeon_manager.build_high_ground(tf_cell, 1, 1) if dungeon_manager else {}
			if tf_handle.get("cells", []).is_empty():
				add_battle_log("Terrain formation: no ground to raise there", Color(1.0, 0.4, 0.4))
			else:
				schedule_delayed_effect(5, func():
					if dungeon_manager:
						dungeon_manager.remove_high_ground(tf_handle), "terrain_formation")
				add_battle_log("Terrain formation: a hill rises! (5 tempo)", Color(0.7, 0.6, 0.4))

		"mend":
			# Guardian Greaves: allies within 4 restore 20% HP/mana + armor = health
			# restored. At item Lv.3 the restore doubles to 40%/40%.
			var mend_pct := 0.4 if (card.granted_by_item and card.granted_by_item.item_level >= 3) else 0.2
			var mend_healed := 0
			for ally in _all_allies():
				if not is_instance_valid(ally) or grid_manager.get_distance_in_cells(player.position, ally.position) > 4:
					continue
				var a_st = ally.get_stats()
				if a_st:
					var heal_amt: int = maxi(1, floori(a_st.max_health * mend_pct))
					var mend_hp_before: int = a_st.current_health
					a_st.heal(heal_amt)
					a_st.gain_mana(maxi(1, floori(a_st.max_mana * mend_pct)))
					# Armor equals the health ACTUALLY restored — a full-health
					# ally gets none, per "armor based on health restored".
					var mend_armor: int = a_st.current_health - mend_hp_before
					if mend_armor > 0:
						a_st.add_armor(mend_armor)
					mend_healed += 1
			# "Allies" includes every friendly summon, not only Frankenstein's
			# Monsters (summons have no mana pool; their armor is not tracked).
			for m in _all_summons():
				if not bool(m.get("is_dead")) and grid_manager.get_distance_in_cells(player.position, m.position) <= 4:
					m.heal(maxi(1, floori(int(m.get("max_health")) * mend_pct)))
					mend_healed += 1
			add_battle_log("Mend: %d all%s restored" % [mend_healed, "y" if mend_healed == 1 else "ies"], Color(0.5, 0.9, 0.7))

		"spark":
			# Damage is dealt in execute(); here: shift hand tempo now + later.
			_adjust_random_hand_tempo(deck_manager, 2, -2)
			schedule_delayed_effect(15, _spark_delayed.bind(deck_manager), "spark")
			print("[MAIN] Spark: -2 tempo to 2 cards now, +2 to 2 cards in 15 tempo")

		"patience":
			schedule_delayed_effect(15, _patience_delayed.bind(deck_manager), "patience")
			print("[MAIN] Patience: will draw 3 cards in 15 tempo")

		"succumb":
			var caster = target if target is Player else player  # self or the targeted ally
			var bm = caster.get_buff_manager()
			if bm:
				bm.apply_buff(Buff.create_fortify(20, "Succumb"))
				bm.apply_buff(Buff.create_blessed(2, 4, "Succumb"))
				bm.apply_buff(Buff.create_strengthen_timed(5, 20, "Succumb"))
				bm.apply_buff(Buff.create_resilient(20, 20, "Succumb"))
			schedule_delayed_effect(10, _succumb_phase1.bind(caster), "succumb1")
			schedule_delayed_effect(20, _succumb_phase2.bind(caster), "succumb2")
			print("[MAIN] Succumb: buffs now; 10 dmg in 10t; 10 dmg + debuffs in 20t")

		"adrenaline_shot":
			# Target is the ally whose hand is manipulated.
			var tgt_deck := _deck_for_player(target) if target is Player else deck_manager
			_adjust_random_hand_tempo(tgt_deck, 2, -3)
			schedule_delayed_effect(5, _adrenaline_delayed.bind(tgt_deck), "adrenaline")
			print("[MAIN] Adrenaline Shot: -3 tempo to 2 cards now, +tempo in 5 tempo")

		"fireball":
			# AOE circle (4 squares) centred on the target; damage + 3 burn each.
			var center = _point_aim(target, mouse_pos)
			# The designer's fireball: ember, flight, blast — thrown from the
			# caster's midsection at the target's, so it reads as a cast.
			if card.has_meta("missile_thrown"):
				card.remove_meta("missile_thrown")
			else:
				FireballFX.play(self, player.position + CAST_MIDSECTION, center + CAST_MIDSECTION)
			var fb_dmg := card.last_damage_dealt
			var fb_hit := enemy_spawner.get_enemies_in_radius(center, card.aoe_range if card.aoe_range > 0 else 2.0)
			for en in fb_hit:
				en.take_damage(fb_dmg, true)
				en.apply_debuff("burn", 3)
			_apply_misery_spread(fb_hit)
			add_battle_log("Fireball! %d damage + 3 burn to %d enemies" % [fb_dmg, fb_hit.size()], Color(1.0, 0.5, 0.2))
			print("[MAIN] Fireball hit %d enemies for %d (+3 burn)" % [fb_hit.size(), fb_dmg])

		"peshtigos_kiss":
			# The floor around the point erupts: 10 (+5 per enemy in the
			# flames) to each enemy in them. Then the player is asked whether
			# to maintain the card; kept, the flames stay and burn each cycle.
			var pk_center = _point_aim(target, mouse_pos)
			var pk_cells := _flame_cells(grid_manager.world_to_grid(pk_center))
			var pk_hit := _enemies_in_cells(pk_cells)
			var pk_dmg: int = card.last_damage_dealt + 5 * pk_hit.size()
			for en in pk_hit:
				en.take_damage(pk_dmg, true)
			_apply_misery_spread(pk_hit)
			add_battle_log("Peshtigo's Kiss! %d damage to %d enemies in the flames" % [pk_dmg, pk_hit.size()], Color(1.0, 0.45, 0.15))
			print("[MAIN] Peshtigo's Kiss: %d enemies in %d flame tiles, %d damage each" % [pk_hit.size(), pk_cells.size(), pk_dmg])
			_offer_to_maintain(card, pk_cells)

		"crops":
			# Shepherds Crook: 5 berry bushels at random open cells within 8
			# squares. They last until an ally eats them; enemies trample past.
			var cr_cells: Array = []
			var cr_pcell: Vector2i = grid_manager.world_to_grid(player.position)
			# "An ally who walks over one eats it": a bushel never grows under an
			# ally already standing there (it was eaten on the spot).
			var cr_ally_cells: Array = []
			for cr_a in _all_allies():
				if is_instance_valid(cr_a):
					cr_ally_cells.append(grid_manager.world_to_grid(cr_a.position))
			var cr_tries := 0
			while cr_cells.size() < 5 and cr_tries < 200:
				cr_tries += 1
				var cr_off := Vector2i(randi_range(-8, 8), randi_range(-8, 8))
				if absi(cr_off.x) + absi(cr_off.y) > 8 or cr_off == Vector2i.ZERO:
					continue
				var cr_cell: Vector2i = cr_pcell + cr_off
				if cr_cell in player.blocked_tiles or cr_cell in cr_cells or cr_cell in cr_ally_cells:
					continue
				var cr_dup := false
				for cr_b in _berry_bushels:
					if cr_b["cell"] == cr_cell:
						cr_dup = true
						break
				if not cr_dup:
					cr_cells.append(cr_cell)
			for cr_c in cr_cells:
				_berry_bushels.append({"cell": cr_c, "node": _make_bushel_visual(cr_c)})
			add_battle_log("Crops! %d berry bushels take root." % cr_cells.size(), Color(0.5, 0.9, 0.4))

		"clear_mind":
			# Wand of Clarity: purge 3 random debuffs — whole stacks — and
			# draw 1 card for each actually purged.
			var cm_dm := player.get_debuff_manager()
			var cm_purged := 0
			if cm_dm:
				for _cm_i in range(3):
					if cm_dm.debuffs.is_empty():
						break
					var cm_pick := cm_dm.debuffs[randi() % cm_dm.debuffs.size()]
					cm_dm.remove_debuff(cm_pick.debuff_type)
					cm_purged += 1
			for _cm_d in range(cm_purged):
				deck_manager.draw_card()
			if cm_purged > 0:
				add_battle_log("Clear Mind: %d debuff(s) purged, %d card(s) drawn." % [cm_purged, cm_purged], Color(0.7, 0.9, 1.0))
			else:
				add_battle_log("Clear Mind: nothing clouding you.", Color(0.7, 0.9, 1.0))

		"grounding":
			# Reaction Rod: absorb every Shock within 10 squares — enemies,
			# allies and the wielder — then 10 damage to each enemy in radius,
			# shocked or not. (The -5 mana per Shock landed at cost time.)
			var gr_absorbed := 0
			var gr_hit: Array = []
			for gr_e in enemy_spawner.get_living_enemies():
				if gr_e and is_instance_valid(gr_e) \
						and grid_manager.get_distance_in_cells(player.position, gr_e.position) <= 10:
					gr_hit.append(gr_e)
					if gr_e.shock_stacks > 0:
						gr_absorbed += gr_e.shock_stacks
						gr_e.shock_stacks = 0
						if gr_e.has_method("_update_status_indicators"):
							gr_e._update_status_indicators()
			for gr_ally in _all_allies():
				if not is_instance_valid(gr_ally) or not gr_ally.has_method("get_debuff_manager"):
					continue
				if grid_manager.get_distance_in_cells(player.position, gr_ally.position) > 10:
					continue
				var gr_adm = gr_ally.get_debuff_manager()
				if gr_adm:
					var gr_sh = gr_adm.get_debuff(Debuff.DebuffType.SHOCKED)
					if gr_sh:
						gr_absorbed += maxi(gr_sh.value, 1)
						gr_adm.remove_debuff(Debuff.DebuffType.SHOCKED)
			for gr_e2 in gr_hit:
				gr_e2.take_damage(10, true, DamageTypes.Type.LIGHTNING)
			_apply_misery_spread(gr_hit)
			add_battle_log("Grounding! %d Shock absorbed — 10 damage to %d enemies." % [gr_absorbed, gr_hit.size()], Color(1.0, 1.0, 0.4))

		"from_the_ashes":
			# Wand of the Phoenix Feather: purge every self-Burn stack; enemies
			# within 3 squares take 5 damage per stack, the wielder heals 5 per
			# stack (Lv.3: 8) and gains Regen worth half the stacks (Lv.3: 3/4).
			var fta_dm := player.get_debuff_manager()
			var fta_burn := 0
			if fta_dm:
				var fta_d := fta_dm.get_debuff(Debuff.DebuffType.BURN)
				if fta_d:
					fta_burn = maxi(fta_d.value, 0)
					fta_dm.remove_debuff(Debuff.DebuffType.BURN)
			if fta_burn > 0:
				var fta_lv3: bool = card.granted_by_item != null and card.granted_by_item.item_level >= 3
				var fta_hit := enemy_spawner.get_enemies_in_radius(player.position, 3.0)
				for fta_e in fta_hit:
					fta_e.take_damage(fta_burn * 5, true, DamageTypes.Type.FIRE)
				_apply_misery_spread(fta_hit)
				var fta_stats := player.get_stats()
				if fta_stats:
					fta_stats.heal(fta_burn * (8 if fta_lv3 else 5))
				var fta_regen: int = ceili(fta_burn * (0.75 if fta_lv3 else 0.5))
				var fta_bm := player.get_buff_manager()
				if fta_bm and fta_regen > 0:
					fta_bm.apply_buff(Buff.create_regen(fta_regen, -1, "From the Ashes"))
				add_battle_log("From the Ashes! %d Burn purged — %d damage to %d enemies, healed %d." % [fta_burn, fta_burn * 5, fta_hit.size(), fta_burn * (8 if fta_lv3 else 5)], Color(1.0, 0.5, 0.2))
			else:
				add_battle_log("From the Ashes fizzles — no Burn to purge.", Color(1.0, 0.5, 0.2))

		"sprinkle_bomb":
			# Bladed Doughnut Lv.3: the Sprinkle detonates as an AOE circle.
			var sb_center = _point_aim(target, mouse_pos)
			var sb_dmg := card.last_damage_dealt
			var sb_hit := enemy_spawner.get_enemies_in_radius(sb_center, card.aoe_range if card.aoe_range > 0 else 2.0)
			for en in sb_hit:
				en.take_damage(sb_dmg, true)
			_apply_misery_spread(sb_hit)
			add_battle_log("Sprinkle Bomb! %d damage to %d enemies" % [sb_dmg, sb_hit.size()], Color(1.0, 0.6, 0.85))
			print("[MAIN] Sprinkle Bomb hit %d enemies for %d" % [sb_hit.size(), sb_dmg])

		"spirit_arrow", "balistic_arrow":
			# Pierce every enemy along the line from the player through the target.
			var sa_dmg := card.last_damage_dealt
			var aim = _point_aim(target, mouse_pos)
			var sa_dir := Vector3(aim.x - player.position.x, 0, aim.z - player.position.z)
			var sa_far = aim
			if sa_dir.length() > 0.01:
				sa_far = player.position + sa_dir.normalized() * 100.0
			var sa_hit := enemy_spawner.get_enemies_in_line(player.position, sa_far, 0.8)
			for en in sa_hit:
				en.take_damage(sa_dmg, true)
			_apply_misery_spread(sa_hit)
			add_battle_log("%s pierced %d enemies for %d" % [card.card_name, sa_hit.size(), sa_dmg], Color(0.7, 0.9, 1.0))
			print("[MAIN] %s pierced %d enemies for %d" % [card.card_name, sa_hit.size(), sa_dmg])

		"internal_combustion":
			# Shed half your armor; deal that much to everything around you.
			var ic_stats := player.get_stats()
			var ic_amount = 0
			if ic_stats:
				ic_amount = ic_stats.current_armor / 2
				ic_stats.current_armor -= ic_amount
				ic_stats.armor_changed.emit(ic_stats.current_armor)
			var ic_hit := enemy_spawner.get_enemies_in_radius(player.position, 3.0)
			for en in ic_hit:
				en.take_damage(ic_amount, true)
			_apply_misery_spread(ic_hit)
			add_battle_log("Internal Combustion! %d damage to %d enemies" % [ic_amount, ic_hit.size()], Color(1.0, 0.6, 0.2))
			print("[MAIN] Internal Combustion: shed %d armor, hit %d enemies" % [ic_amount, ic_hit.size()])

		"detonova":
			# Supernova Cuirass: purge the banked stacks and vent them as fire
			# damage 2 squares around the wearer. Flat banked total — no INT.
			var dn_item = card.granted_by_item
			if dn_item:
				var dn_amount: int = floori(dn_item.banked_damage)
				dn_item.banked_damage = 0.0
				dn_item.banked_stacks = 0
				if dn_amount > 0:
					var dn_hit := enemy_spawner.get_enemies_in_radius(player.position, 2.0)
					for dn_en in dn_hit:
						dn_en.take_damage(dn_amount, true, DamageTypes.Type.FIRE)
					_apply_misery_spread(dn_hit)
					add_battle_log("Detonova! %d fire damage to %d enemies" % [dn_amount, dn_hit.size()], Color(1.0, 0.5, 0.1))
				else:
					add_battle_log("Detonova fizzles — nothing banked", Color(0.7, 0.6, 0.5))

		"huck":
			# Castle wall: throw the wall. Everything you were hiding behind,
			# delivered at once — and then you have nothing behind.
			var hk_stats := player.get_stats()
			var hk_armor: int = hk_stats.current_armor if hk_stats else 0
			if hk_armor <= 0:
				add_battle_log("Huck: no armor to throw", Color(0.7, 0.6, 0.5))
			elif target and is_instance_valid(target) and target.has_method("take_damage"):
				hk_stats.current_armor = 0
				hk_stats.armor_changed.emit(0)
				target.take_damage(hk_armor, true)
				add_battle_log("Huck! %d damage to %s — the wall is gone" % [hk_armor, target.enemy_name],
					Color(0.8, 0.7, 0.5))

		"life_swap":
			# The HP the swap cost goes to an enemy in melee range the player
			# chooses: one candidate hits at once, several arm a click.
			var ls_dmg: int = card.pending_life_swap
			card.pending_life_swap = 0
			if ls_dmg > 0:
				var ls_adjacent: Array = []
				for ls_en in enemy_spawner.get_living_enemies():
					if ls_en and is_instance_valid(ls_en) and _get_distance_to_target(ls_en) <= 1:
						ls_adjacent.append(ls_en)
				if ls_adjacent.is_empty():
					add_battle_log("Life Swap: no enemy in melee range to take the %d." % ls_dmg, Color(0.7, 0.6, 0.5))
				elif ls_adjacent.size() == 1:
					_life_swap_strike(ls_adjacent[0], ls_dmg)
				else:
					_pending_enemy_pick = {"damage": ls_dmg, "allowed": ls_adjacent, "what": "Life Swap"}
					add_battle_log("Life Swap: click an enemy in melee range to take the %d." % ls_dmg, Color(1.0, 0.85, 0.4))

		"bouncing_shield":
			# Steve Rodgers: the shield leaves your arm (half your armor goes
			# with it), then chains from body to body, each one sending back
			# block and temporary mana.
			var bs_stats := player.get_stats()
			var bs_lost: int = 0
			if bs_stats and bs_stats.current_armor > 0:
				bs_lost = floori(bs_stats.current_armor / 2.0)
				bs_stats.current_armor -= bs_lost
				bs_stats.armor_changed.emit(bs_stats.current_armor)
			# The shield is in the air BASTION_FLIGHT_TEMPO: the card is held
			# until it returns, and the armor comes back with it.
			_throw_bastion(bs_lost)
			var bs_hit: Array = []
			var bs_from = target
			while bs_from != null and is_instance_valid(bs_from) and bs_hit.size() < 5:
				# Remember where it struck before the hit, so a kill still tells
				# the shield where to bounce from.
				var bs_at: Vector3 = bs_from.position
				bs_from.take_damage(5, true)
				bs_hit.append(bs_from)
				var bs_next = null
				var bs_best := 99.0
				for bs_en in enemy_spawner.get_living_enemies():
					if bs_en == null or not is_instance_valid(bs_en) or bs_en in bs_hit:
						continue
					var bs_d: float = grid_manager.get_distance_in_cells(bs_at, bs_en.position)
					if bs_d <= 5.0 and bs_d < bs_best:
						bs_best = bs_d
						bs_next = bs_en
				bs_from = bs_next
			if bs_hit.size() > 0 and bs_stats:
				# A forged Bastion holds its temp mana 20 tempo instead of 15.
				var bs_tempo: int = 20 if (card.granted_by_item and card.granted_by_item.item_level >= 2) else 15
				bs_stats.add_armor(5 * bs_hit.size())
				bs_stats.add_temp_mana(10 * bs_hit.size(), bs_tempo)
				add_battle_log("Bouncing Shield! %d target(s) — +%d block, +%d temp mana for %d tempo" % [
					bs_hit.size(), 5 * bs_hit.size(), 10 * bs_hit.size(), bs_tempo], Color(0.6, 0.75, 1.0))
			else:
				add_battle_log("Bouncing Shield: it comes straight back", Color(0.7, 0.6, 0.5))

		"earth_rattle":
			# Bessy: smash the ground — a quake around the impact tile.
			var er_center: Vector3 = target.position if (target != null and is_instance_valid(target)) else grid_manager.snap_to_grid(mouse_pos)
			var er_hit := enemy_spawner.get_enemies_in_radius(er_center, 3.0)
			for er_en in er_hit:
				if er_en and is_instance_valid(er_en):
					er_en.take_damage(40, true)
					if er_en.has_method("apply_debuff"):
						er_en.apply_debuff("slow", 2)
						er_en.apply_debuff("weaken", 2)
			_apply_misery_spread(er_hit)
			add_battle_log("Earth Rattle! %d enem%s quake — Slowed and Weakened" % [er_hit.size(), "y" if er_hit.size() == 1 else "ies"], Color(0.7, 0.5, 0.3))

		"wrath_of_the_sea":
			# Poseidons Trident: blink, then the sea bursts in a 4x4 around the
			# landing — damage = the mana the card drank, through the STR pipeline.
			var ws_pos := grid_manager.snap_to_grid(mouse_pos)
			var ws_cell := grid_manager.world_to_grid(ws_pos)
			if ws_cell in player.blocked_tiles:
				add_battle_log("Wrath of the Sea: cannot land there!", Color(1.0, 0.4, 0.4))
			else:
				player.blink_to(ws_pos)
				progression_triggers._trigger_skill_tree_on_displacement()
				var ws_stats := player.get_stats()
				var ws_dmg: int = ws_stats.get_effective_physical_damage(card.last_percent_mana_paid) if ws_stats else card.last_percent_mana_paid
				var ws_lv3: bool = card.granted_by_item != null and card.granted_by_item.item_level >= 3
				var ws_hits := 0
				var ws_hit_list: Array = []
				for ws_en in enemy_spawner.get_living_enemies():
					if ws_en and is_instance_valid(ws_en):
						var ws_ec: Vector2i = grid_manager.world_to_grid(ws_en.position)
						if ws_ec.x >= ws_cell.x - 1 and ws_ec.x <= ws_cell.x + 2 \
								and ws_ec.y >= ws_cell.y - 1 and ws_ec.y <= ws_cell.y + 2:
							ws_en.take_damage(ws_dmg, true)
							if is_instance_valid(ws_en) and not ws_en.is_dead:
								_shove_to_burst_edge(ws_en, Vector2i(ws_cell.x - 1, ws_cell.y - 1), Vector2i(ws_cell.x + 2, ws_cell.y + 2))
							ws_hits += 1
							ws_hit_list.append(ws_en)
				_apply_misery_spread(ws_hit_list)
				if ws_hits > 0 and ws_stats:
					ws_stats.gain_mana((18 if ws_lv3 else 15) * ws_hits)
				add_battle_log("Wrath of the Sea! %d damage to %d — the tide throws them back" % [ws_dmg, ws_hits], Color(0.3, 0.6, 0.9))

		"god_of_thunder":
			# Drain all shock from enemies within a diameter of 8 around the
			# target, then bolt the target for the total.
			var total_shock = 0
			var got_center: Vector3 = target.position if target is Node3D else player.position
			var got_drawn := false
			for en in enemy_spawner.get_enemies_in_radius(got_center, 4.0):
				# The absorbed Shock jumps to the target as the designer's blue arcs...
				if en.shock_stacks > 0 and en != target:
					LightningFX.arc(self, en.position, got_center)
					got_drawn = true
				total_shock += en.shock_stacks
				en.shock_stacks = 0
			# ...then the gold bolt strikes down on it and bursts across the ground.
			LightningFX.thunder(self, got_center, 0.25 if got_drawn else 0.0)
			if target and target.has_method("take_damage") and total_shock > 0:
				target.take_damage(total_shock, true)
			add_battle_log("God of Thunder! Absorbed %d shock, struck for %d" % [total_shock, total_shock], Color(0.8, 0.8, 1.0))
			print("[MAIN] God of Thunder: absorbed %d shock" % total_shock)

		"vines":
			# Hold the target for 3 cycles, dealing base damage at the end of each.
			if target and target.has_method("apply_debuff"):
				target.apply_debuff("root", 15)  # held in place — it can still swing
				# Deal what the card face shows — the full stat-scaled number.
				var vine_dmg := _card_player_damage(card)
				for cyc in range(1, 4):
					schedule_delayed_effect(cyc * 5, _vines_tick.bind(target, vine_dmg), "vines")
				add_battle_log("Vines! Held the enemy for 3 cycles (%d dmg/cycle)" % vine_dmg, Color(0.4, 0.8, 0.3))
				print("[MAIN] Vines: held target, %d damage x3 cycles" % vine_dmg)

		"release_tension":
			# Remove one stack of the player-chosen debuff (falls back to the first
			# present one) and heal 3 per stack removed. Any debuff qualifies.
			var rt_removed = 0
			if target:
				for rt in RELEASE_TENSION_DEBUFFS:
					if card.rt_chosen_debuff != "" and rt[0] != card.rt_chosen_debuff:
						continue
					var v = target.get(rt[1])
					if v == null or int(v) <= 0:
						continue
					if rt[1] in RT_TIMED_FIELDS:
						target.set(rt[1], 0)
						if rt[2] != "":
							target.set(rt[2], false)
						if rt[1] == "narashimha_tempo":
							target.set("narashimha_heal_cap", -1)  # the heal ceiling goes with it
					else:
						target.set(rt[1], int(v) - 1)
					if target.has_method("_update_status_indicators"):
						target._update_status_indicators()
					rt_removed = 1
					break
			var rt_stats := player.get_stats()
			if rt_stats and rt_removed > 0:
				rt_stats.heal(rt_removed * 3)
			add_battle_log("Release Tension! Removed %d debuff, healed %d" % [rt_removed, rt_removed * 3], Color(0.6, 0.9, 0.7))
			print("[MAIN] Release Tension: removed %d %s stack, healed %d" % [rt_removed, card.rt_chosen_debuff, rt_removed * 3])

		"roll":
			# Roll up to min(tempo_cost, 5) tiles toward the aim point, stopping on
			# the first character hit. An enemy takes 10 damage and is disarmed.
			var roll_aim = _point_aim(target, mouse_pos)
			var roll_start := player.position
			var roll_diff := Vector3(roll_aim.x - roll_start.x, 0, roll_aim.z - roll_start.z)
			var roll_dir := roll_diff.normalized() if roll_diff.length() > 0.01 else Vector3.ZERO
			var roll_max = min(card.get_burden_tempo_cost(), 5)  # the tempo actually paid
			var roll_final = roll_start
			for step in range(1, roll_max + 1):
				if roll_dir == Vector3.ZERO:
					break
				var np := grid_manager.snap_to_grid(roll_start + roll_dir * (step * grid_manager.grid_size))
				if grid_manager.world_to_grid(np) in player.blocked_tiles:
					break  # a wall or obstacle ends the roll
				# Only an enemy ON the next square ends the roll there: the default
				# 1.0 reach also caught one a square beyond, stopping the roller
				# a square short of the character it never touched.
				var hit_enemy := enemy_spawner.get_enemy_at_position(np, grid_manager.grid_size * 0.5)
				if hit_enemy:
					hit_enemy.take_damage(10, true)
					hit_enemy.apply_debuff("disarmed", 5)
					add_battle_log("Roll into %s! 10 damage + disarm" % hit_enemy.enemy_name, Color(0.9, 0.8, 0.4))
					break
				if is_multiplayer and _p2_player and grid_manager.world_to_grid(_p2_player.position) == grid_manager.world_to_grid(np):
					break  # bumped the partner — stop
				roll_final = np
			player.position = roll_final
			player.target_position = roll_final
			print("[MAIN] Roll: moved to %s (max %d tiles)" % [roll_final, roll_max])
			if roll_final != roll_start:
				progression_triggers._trigger_skill_tree_on_displacement()  # Now You See Me: a roll is a displacement

		"misery_loves_company":
			_misery_active = true
			add_battle_log("Misery Loves Company! Your next AOE spreads debuffs.", Color(0.8, 0.5, 0.9))
			print("[MAIN] Misery Loves Company armed.")

		"improvised_ammo":
			# Wrist Rocket: the played copy also weakens its target.
			if target and is_instance_valid(target) and target.has_method("apply_debuff"):
				target.apply_debuff("weaken", 3)
				add_battle_log("Improvised Ammo weakens %s (3 stacks)." % target.enemy_name, Color(0.8, 0.7, 0.5))

		"cupids_golden_arrow":
			# Cupids Bow: 2 Vulnerable always; 50% (pre-rolled) taunt; golden mark.
			if target and is_instance_valid(target) and not card.blind_missed:  # a Blind miss never struck it
				if target.has_method("apply_debuff"):
					target.apply_debuff("vulnerable", 2)
				if card.rng_binary_succeeded() and target.has_method("apply_taunt"):
					target.apply_taunt(player, 5)
					add_battle_log("%s is drawn helplessly toward you!" % target.enemy_name, Color(1.0, 0.75, 0.5))
				if target.has_method("apply_cupid_mark") and target.apply_cupid_mark(true):
					add_battle_log("%s turns into a tree!" % target.enemy_name, Color(0.4, 0.8, 0.4))

		"cupids_lead_arrow":
			# Cupids Bow: 2 Weaken always; 50% (pre-rolled) fear; lead mark.
			if target and is_instance_valid(target) and not card.blind_missed:  # a Blind miss never struck it
				if target.has_method("apply_debuff"):
					target.apply_debuff("weaken", 2)
				if card.rng_binary_succeeded() and target.has_method("apply_fear"):
					target.apply_fear(player, 5)
					add_battle_log("%s flees from you in dread!" % target.enemy_name, Color(0.75, 0.55, 0.95))
				if target.has_method("apply_cupid_mark") and target.apply_cupid_mark(false):
					add_battle_log("%s turns into a tree!" % target.enemy_name, Color(0.4, 0.8, 0.4))

		"territorial_mark":
			# Bow of Arash: the flight corridor glistens blue for 25 tempo;
			# enemies inside it are Weakened until they leave.
			if target and is_instance_valid(target) and grid_manager:
				var tm_from := grid_manager.world_to_grid(player.position)
				var tm_to := grid_manager.world_to_grid(target.position)
				_create_mark_zone(_territorial_mark_cells(tm_from, tm_to), 25)
				_update_mark_zones(0)
				add_battle_log("The arrow's path glistens with blue smoke — the land is marked.", Color(0.45, 0.65, 0.95))

		"spirit_bow":
			_summon_spirit_bow()

		"tricks_of_alberich":
			# Ring of Nibelung: taunt 4 squares; profit from every enemy caught.
			var toa_caught := enemy_spawner.get_enemies_in_radius(player.position, 4.0)
			for te in toa_caught:
				if te.has_method("apply_taunt"):
					te.apply_taunt(player, 5)  # the spec's 5 tempo
			var toa_stats := player.get_stats()
			var toa_bm := player.get_buff_manager()
			if toa_bm:
				toa_bm.apply_buff(Buff.create_might(10, 5, "Tricks of Alberich"))
			if toa_stats and toa_caught.size() > 0:
				toa_stats.add_armor(4 * toa_caught.size())
			if toa_bm and toa_caught.size() > 0:
				toa_bm.apply_buff(Buff.create_regen(2 * toa_caught.size(), 15, "Tricks of Alberich"))
			add_battle_log("Tricks of Alberich! %d enem%s taunted — +10 STR, +%d armor, %d Regen." % [
				toa_caught.size(), "y" if toa_caught.size() == 1 else "ies",
				4 * toa_caught.size(), 2 * toa_caught.size()], Color(0.9, 0.7, 0.3))

		"the_nibelung_curse":
			# The stored total goes wherever it's pointed: an enemy takes it as
			# damage; yourself (or no valid enemy target) takes it as healing.
			var nc_value: int = int(card.get_meta("curse_value", 0))
			if target != null and is_instance_valid(target) and target is Enemy:
				target.take_damage(nc_value, true)
				add_battle_log("The Nibelung Curse strikes %s for %d!" % [target.enemy_name, nc_value], Color(0.9, 0.7, 0.3))
			else:
				player.get_stats().heal(nc_value)
				add_battle_log("You embrace the Nibelung Curse: heal %d." % nc_value, Color(0.9, 0.7, 0.3))

		"if_pigs_could_fly":
			# The pig bursts on the target (execute hit it); the blast also
			# catches enemies around it. Diameter INT / 8, never smaller than
			# the target's own tile.
			if target is Enemy and is_instance_valid(target) and card.last_damage_dealt > 0:
				var pig_stats := player.get_stats()
				var pig_diam: int = int(pig_stats.intelligence / 8) if pig_stats else 1
				var pig_radius: float = maxf(0.5, pig_diam / 2.0)
				var pig_hit: Array = [target]
				for en in enemy_spawner.get_enemies_in_radius(target.position, pig_radius):
					if en != target:
						en.take_damage(card.last_damage_dealt, true)
						pig_hit.append(en)
				_apply_misery_spread(pig_hit)
				print("[MAIN] If Pigs Could Fly: blast diameter %d hit %d enemies" % [pig_diam, pig_hit.size()])

		"worms_armageddon":
			# One massive meteor: stat-scaled damage (matching the card face) to
			# the single target; on the 10% proc, summon two REAL Alaskan Bull Worms.
			var wa_dmg := _card_player_damage(card)
			if target is Enemy and is_instance_valid(target):
				target.take_damage(wa_dmg, true)
				add_battle_log("Worms Armageddon! %d damage to %s" % [wa_dmg, target.enemy_name], Color(0.6, 0.4, 0.2))
				print("[MAIN] Worms Armageddon hit %s for %d" % [target.enemy_name, wa_dmg])
			if card.rng_binary_succeeded():
				_spawn_bull_worms(2)

		"harness_lightning":
			# Orb: 4 damage every 5 tempo for 30 tempo to a random enemy within 3.
			for tick in range(1, 7):
				schedule_delayed_effect(tick * 5, _harness_lightning_tick, "harness_lightning")
			add_battle_log("Harness Lightning! An orb crackles for 30 tempo.", Color(0.7, 0.8, 1.0))
			print("[MAIN] Harness Lightning orb created.")

		"try_this":
			# Ally +3 mana pool / +2 hand size for 10 tempo (10% backfires, permanent).
			# Backfire uses the pre-rolled outcome so it matches the card preview.
			var tt_stats = target.get_stats() if target is Player else player.get_stats()
			if tt_stats:
				var tt_backfired: bool = card.rng_binary_succeeded() if card.has_been_rolled() else randf() < 0.1
				if tt_backfired:
					# The reverse is the same TEMPORARY effect, mirrored — it
					# reverts after the same 10 tempo (tracking the actual cut
					# so the 10-mana floor never over-refunds).
					var tt_mana_cut: int = tt_stats.max_mana - max(10, tt_stats.max_mana - 30)
					tt_stats.max_mana -= tt_mana_cut
					tt_stats.adjust_temp_hand(-2)
					var tt_restore := func():
						if is_instance_valid(tt_stats):
							tt_stats.max_mana += tt_mana_cut
							tt_stats.adjust_temp_hand(2)
					schedule_delayed_effect(10, tt_restore, "try_this")
					add_battle_log("Try This backfired! -30 mana pool, -2 hand size for 10 tempo", Color(1.0, 0.5, 0.4))
				else:
					tt_stats.max_mana += 30
					tt_stats.adjust_temp_hand(2)
					schedule_delayed_effect(10, _try_this_revert.bind(tt_stats), "try_this")
					add_battle_log("Try This! +30 mana pool, +2 hand size for 10 tempo", Color(0.6, 1.0, 0.6))

		"shuriken":
			# Deal 3 damage to a RANDOM living enemy within the card's range (3).
			var sk_enemies: Array = []
			for sk_e in enemy_spawner.get_living_enemies():
				if grid_manager.get_distance_in_cells(player.position, sk_e.position) <= card.get_effective_range():
					sk_enemies.append(sk_e)
			if sk_enemies.size() > 0:
				var sk_target = sk_enemies[randi() % sk_enemies.size()]
				var sk_dmg := _card_player_damage(card)
				sk_target.take_damage(sk_dmg, true)
				add_battle_log("Shuriken hit %s for %d!" % [sk_target.enemy_name, sk_dmg], Color(0.8, 0.9, 1.0))
			else:
				add_battle_log("Shuriken thrown, but no enemy within range.", Color(0.7, 0.7, 0.7))

		"item_mastery":
			# Move every item card — the ones items GRANT and the ones slotted
			# INTO items — from the draw and discard piles into your hand. The
			# real cards move; nothing is duplicated.
			var inv := player.get_inventory()
			var moved = 0
			var im_cards: Array = []
			if inv:
				if inv.has_method("get_all_slotted_cards"):
					im_cards += inv.get_all_slotted_cards()
				for im_list in [inv.equipped_helms, inv.equipped_chests, inv.equipped_rings, inv.equipped_belts,
						inv.equipped_boots, inv.equipped_gauntlets, inv.equipped_weapons]:
					for im_item in im_list:
						if im_item:
							im_cards += im_item.granted_card_instances
			for im_card in im_cards:
				if im_card == null or deck_manager.hand.has(im_card):
					continue
				if deck_manager.draw_pile.has(im_card):
					deck_manager.draw_pile.erase(im_card)
				elif deck_manager.discard_pile.has(im_card):
					deck_manager.discard_pile.erase(im_card)
				else:
					continue  # jailed, maintained or elsewhere: leave it
				deck_manager.hand.append(im_card)
				moved += 1
			if moved > 0:
				deck_manager.hand_updated.emit()
			add_battle_log("Item Mastery! Pulled %d item card(s) into hand." % moved, Color(0.8, 0.7, 0.4))
			print("[MAIN] Item Mastery moved %d cards to hand." % moved)

		"cryonics":
			# Encase an ally in ice: untargetable + cannot act for 15 tempo, healing
			# 3 every 5 tempo.
			var ice_target = target if target is Player else player
			var ice_idx := 1 if ice_target == _p2_player else 0
			ice_target.untargetable = true
			CryonicsIceFX.encase(ice_target)  # the designer's ice spike, widened around them, see-through
			# "Cannot act" is a real 15-tempo Stun on the iced character, so the
			# ice's trade-off holds in solo play too — not just via the co-op
			# active-player switch below.
			var ice_dm = ice_target.get_debuff_manager()
			if ice_dm:
				ice_dm.apply_debuff(Debuff.create(Debuff.DebuffType.STUN, 0, 15))
			for cyc in range(1, 4):
				schedule_delayed_effect(cyc * 5, _cryonics_heal.bind(ice_target, PlayerStats.heal_to_damage), "cryonics")
			schedule_delayed_effect(15, _cryonics_end.bind(ice_target), "cryonics_end")
			if is_multiplayer and _active_index == ice_idx and not _downed.get(1 - ice_idx, false):
				_switch_active_player()
			add_battle_log("Cryonics! Ally encased in ice (untargetable, +3 HP/5t) for 15 tempo.", Color(0.6, 0.85, 1.0))
			print("[MAIN] Cryonics: iced player %d for 15 tempo" % ice_idx)

		"friendship":
			# The two allies the player chose (the clicked one and the one
			# picked); the caster is one only when chosen (designer, 2026-12-14).
			var fr_a = target if (target is Player and is_instance_valid(target)) else null
			var fr_b = card.picked_ally
			card.picked_ally = null
			if fr_a != null and fr_b != null and is_instance_valid(fr_b) and fr_b != fr_a:
				_link_friendship(fr_a, fr_b)
				add_battle_log("Friendship! Heals are shared and damage is split.", Color(1.0, 0.8, 0.5))
			else:
				add_battle_log("Friendship needs a second ally.", Color(1.0, 0.6, 0.4))
			print("[MAIN] Friendship link: %s" % _friendship_linked)

		"roar":
			# Knock all nearby enemies back 1 space
			var nearby = enemy_spawner.get_enemies_in_radius(player.position, card.aoe_range)
			for enemy in nearby:
				enemy.knockback(player.position, 1)
			print("[MAIN] Roar knocked back %d enemies" % nearby.size())

		"taunt":
			# Force enemies within the 6-square diameter to target / move toward
			# this player for 10 tempo
			var nearby = enemy_spawner.get_enemies_in_radius(player.position, card.aoe_range)
			for enemy in nearby:
				enemy.apply_taunt(player, 10)
			print("[MAIN] Taunted %d enemies for 10 tempo" % nearby.size())

		"charge":
			# Move player forward 5 spaces, damaging enemies and interacting with obstacles
			# Aimed at an enemy: charge at them. Point-click on open ground
			# (the click handler passes the player as the target): charge
			# toward the clicked tile.
			# No target needed: the charge runs toward wherever the player aimed.
			var charge_dest = target.position if (target and target != player) else grid_manager.snap_to_grid(mouse_pos)
			var start_pos := player.position
			var charge_diff = charge_dest - start_pos
			var charge_dir := Vector3(charge_diff.x, 0, charge_diff.z).normalized()
			var charge_distance := 5
			var final_pos = start_pos
			var charge_stopped = false
			var charge_hit: Array = []

			for step in range(1, charge_distance + 1):
				if charge_stopped:
					break
				var next_pos := grid_manager.snap_to_grid(start_pos + charge_dir * (step * grid_manager.grid_size))

				# Check for obstacles (barricades) at this position
				var hit_obstacle = false
				for i in range(barricade_obstacles.size() - 1, -1, -1):
					var obs = barricade_obstacles[i]
					var obs_grid := grid_manager.world_to_grid(obs["position"])
					var next_grid := grid_manager.world_to_grid(next_pos)
					if obs_grid == next_grid:
						obs["health"] -= card.last_damage_dealt
						if obs["health"] <= 0:
							obs["node"].queue_free()
							barricade_obstacles.remove_at(i)
							_sync_blocked_tiles()
							print("[MAIN] Charge smashed through obstacle!")
						else:
							obs["label"].text = "HP: %d" % obs["health"]
							print("[MAIN] Charge stopped by obstacle! Obstacle HP: %d" % obs["health"])
							charge_stopped = true
							hit_obstacle = true
						break
				if hit_obstacle and charge_stopped:
					break

				# Check for enemies at this position and push them back
				var enemies_at_pos := enemy_spawner.get_enemies_in_radius(next_pos, 0.6)
				for enemy in enemies_at_pos:
					# "Deal 8 damage to all enemies hit": once each. A knocked-back
					# enemy lands further along the path and used to be struck
					# again there; it is still shoved, but takes no second hit.
					if not enemy in charge_hit:
						enemy.take_damage(card.last_damage_dealt, true)
						charge_hit.append(enemy)
					enemy.knockback(start_pos, 2)

				final_pos = next_pos

			# Move player to final position
			final_pos = grid_manager.snap_to_grid(final_pos)
			player.position = final_pos
			player.target_position = final_pos
			_apply_misery_spread(charge_hit)
			print("[MAIN] Charge: moved to %s, hit %d enemies for %d damage" % [final_pos, charge_hit.size(), card.last_damage_dealt])

		"heroic_leap":
			# Jump to click position based on STR, deal AOE damage on landing
			# Leaps up to the character's full strength in tiles, passing through all units
			var stats = player.get_stats()
			var leap_distance = 3
			if stats:
				leap_distance = max(2, stats.strength)
			var diff := mouse_pos - player.position
			var direction = Vector3(diff.x, 0, diff.z).normalized()
			# Clamp leap to the actual distance to mouse if closer than max leap
			var mouse_dist := Vector3(diff.x, 0, diff.z).length()
			var actual_leap = mini(leap_distance, ceili(mouse_dist / grid_manager.grid_size))
			if actual_leap < 1:
				actual_leap = 1
			var leap_target = player.position + direction * (actual_leap * grid_manager.grid_size)
			leap_target = grid_manager.snap_to_grid(leap_target)
			# Teleport player to landing spot (passes through all units freely)
			player.position = leap_target
			progression_triggers._trigger_skill_tree_on_displacement()  # Now You See Me: a leap is a displacement
			player.target_position = leap_target
			# Damage scales with the distance ACTUALLY leaped (3 per tile), not the
			# max STR leap — a short hop hits softer, as the card describes.
			var leap_damage = card.last_damage_dealt
			if leap_distance > 0 and actual_leap < leap_distance:
				leap_damage = maxi(1, floori(card.last_damage_dealt * float(actual_leap) / float(leap_distance)))
			# Deal AOE damage to enemies at landing
			var landing_enemies := enemy_spawner.get_enemies_in_radius(leap_target, 1.5)
			for enemy in landing_enemies:
				enemy.take_damage(leap_damage, true)
			_apply_misery_spread(landing_enemies)
			print("[MAIN] Heroic Leap: jumped %d/%d tiles to %s, hit %d enemies for %d damage" % [actual_leap, leap_distance, leap_target, landing_enemies.size(), leap_damage])

		"grapple_chain", "back_pedal", "deliberate_arch":
			NewCardsC.world_effects(self, card, target)  # the pull, the step, the swing around the hero

		"surrounding_ice":
			# AOE circle around player - uses the pre-rolled per-enemy outcomes
			# so Loaded Die / House Money chance boosts actually apply.
			var nearby = enemy_spawner.get_enemies_in_radius(player.position, card.aoe_range)
			var ice_hit: Array = []
			var misses = 0
			for enemy in nearby:
				if card.get_rng_outcome(enemy):
					enemy.take_damage(card.last_damage_dealt, true)
					ice_hit.append(enemy)
				else:
					misses += 1
			_apply_misery_spread(ice_hit)
			# The designer's ice spikes erupt around the caster; the spared go without.
			var ice_struck: Array = []
			var ice_spared: Array = []
			for enemy in nearby:
				var ice_cell := grid_manager.world_to_grid(enemy.position)
				if enemy in ice_hit:
					ice_struck.append(ice_cell)
				else:
					ice_spared.append(ice_cell)
			SurroundingIceFX.play(self, grid_manager, player.position, card.aoe_range, ice_struck, ice_spared)
			print("[MAIN] Surrounding Ice: %d hits, %d misses out of %d enemies" % [ice_hit.size(), misses, nearby.size()])

		"snowballs_chance":
			# Searing fire line 3 spaces forward - always hits
			var sbc_diff := mouse_pos - player.position
			var direction = Vector3(sbc_diff.x, 0, sbc_diff.z).normalized()
			var fire_end = player.position + direction * card.aoe_range
			SearingFireFX.play(self, player.position + CAST_MIDSECTION, direction, card.aoe_range)  # the designer's searing fire, from the midsection
			var fire_enemies := enemy_spawner.get_enemies_in_line(player.position, fire_end, 0.8)
			var sbc_hit: Array = []
			for enemy in fire_enemies:
				enemy.take_damage(card.last_damage_dealt, true)
				sbc_hit.append(enemy)
			print("[MAIN] Snowball's Chance: fire line hit %d enemies for %d damage" % [fire_enemies.size(), card.last_damage_dealt])
			# 50% to also spread 5 snowballs — uses the pre-rolled outcome so the
			# result matches the card preview.
			var sbc_cone: bool = card.rng_binary_succeeded() if card.has_been_rolled() else randf() < 0.5
			if sbc_cone:
				var sb_hits := _throw_snowballs(direction)
				for sb_en in sb_hits:
					if not sb_en in sbc_hit:
						sbc_hit.append(sb_en)
				print("[MAIN] Snowball's Chance: snowballs hit %d enemies" % sb_hits.size())
			_apply_misery_spread(sbc_hit)

		"sky_fall":
			# Store position for delayed 2-turn landing
			var landing_pos := grid_manager.snap_to_grid(mouse_pos)
			pending_sky_falls.append({
				"position": landing_pos,
				"damage": card.last_damage_dealt,
				"tempo_remaining": 10
			})
			print("[MAIN] Sky Fall: arrow launched! Will land at %s in 10 tempo for %d damage" % [landing_pos, card.last_damage_dealt])

		"round_em_up":
			# Pull enemies within the 5-square pull diameter 1 square toward the point
			var center = grid_manager.snap_to_grid(mouse_pos)
			var reu_radius := card.aoe_range * grid_manager.grid_size
			var nearby = enemy_spawner.get_enemies_in_radius(center, reu_radius)
			for enemy in nearby:
				var reu_diff = center - enemy.position
				var dir_to_center := Vector3(reu_diff.x, 0, reu_diff.z).normalized()
				var new_pos = enemy.position + dir_to_center * grid_manager.grid_size
				new_pos = grid_manager.snap_to_grid(new_pos)
				enemy.position = new_pos
				enemy.target_position = new_pos
			print("[MAIN] Round 'Em Up: pulled %d enemies toward %s" % [nearby.size(), center])
		"pole_vault", "whirling_dash":
			YariCards.world_effects(self, card, mouse_pos)
		"redline":
			FeverfangCards.play_redline(self)
		"blink":
			var blink_pos := grid_manager.snap_to_grid(mouse_pos)
			var blink_cell := grid_manager.world_to_grid(blink_pos)
			# Prevent blinking into walls or obstacles
			if blink_cell in player.blocked_tiles:
				add_battle_log("Cannot blink into a wall or obstacle!", Color(1.0, 0.4, 0.4))
				print("[MAIN] Blink blocked: target tile is a wall/obstacle")
			elif dungeon_manager and not dungeon_manager.blink_clear(grid_manager.world_to_grid(player.position), blink_cell):
				add_battle_log("The mountains are too high to blink across!", Color(1.0, 0.4, 0.4))
				print("[MAIN] Blink blocked: high mountains in the way")
			else:
				player.blink_to(blink_pos)
				progression_triggers._trigger_skill_tree_on_displacement()
		"push":
			# Push the unit 2 squares away (plus any range bonus the card picked up).
			var push_dist = 2 + max(0, int(card.range_modifier))
			if target and target.has_method("knockback"):
				target.knockback(player.position, push_dist)
			print("[MAIN] Push: enemy pushed %d spaces away" % push_dist)

		"hold_the_line":
			# All allies gain 5 armor, +2 determination, +2 strength.
			for ally in _all_allies():
				var a_st = ally.get_stats() if is_instance_valid(ally) else null
				if a_st:
					a_st.add_armor(5)
					# A rally, not a permanent stat: +2 DET and +2 STR (Might) for 15 tempo.
					a_st.add_temp_determination(2, 15)
					var htl_bm = ally.get_buff_manager() if ally.has_method("get_buff_manager") else null
					if htl_bm:
						htl_bm.apply_buff(Buff.create_might(2, 15, "Hold the Line"))
			add_battle_log("Hold the Line! All allies +5 armor, +2 DET, +2 STR for 15 tempo", Color(0.3, 0.7, 1.0))

		"war_shout":
			NewCardsA.war_shout(self, card)

		"swap":
			# Swap positions between player and target
			if target and target is Node3D:
				NewCardsB.swap_positions(self, player, target)  # shared with Not So Fast

		"slow_and_steady_wins", "self_admission", "reverse_reverse", "foresight":
			NewCardsB.world_effect(self, card, target)

		"defensive_awareness":
			# Gain 3 armor per enemy within 2 spaces of the player
			var da_radius := 2.0
			var da_nearby := enemy_spawner.get_enemies_in_radius(player.position, da_radius)
			var enemy_count := da_nearby.size()
			var armor_gain := 3 * enemy_count
			if armor_gain > 0:
				var stats = player.get_stats()
				if stats:
					stats.add_armor(armor_gain)
			print("[MAIN] Defensive Awareness: %d enemies within 2 spaces, gained %d armor" % [enemy_count, armor_gain])

		"sweeping_disarm":
			# Deal damage and disarm all enemies within melee range (1 space)
			var sd_radius := 1.5
			var sd_nearby := enemy_spawner.get_enemies_in_radius(player.position, sd_radius)
			for enemy in sd_nearby:
				enemy.take_damage(card.last_damage_dealt, true)
				enemy.apply_debuff("disarmed", 5)
			_apply_misery_spread(sd_nearby)
			print("[MAIN] Sweeping Disarm: hit %d nearby enemies for %d damage, disarmed" % [sd_nearby.size(), card.last_damage_dealt])

		"shadows":
			_set_player_invisible(true)

		"barricade":
			_spawn_barricade()

		"rise":
			var rise_pos := grid_manager.snap_to_grid(mouse_pos)  # the aimed tile
			_spawn_pillar(rise_pos)

		"absorb_essence":
			# A flat 1 damage to ALL things with health on the battlefield
			# (enemies, obstacles, allies, summons) — deliberately NOT stat-scaled. The payoff scales
			# through Energy Ball, which does take the caster's amplifications.
			var absorb_total_damage = 0
			var all_enemies := enemy_spawner.get_living_enemies()
			for enemy in all_enemies:
				enemy.take_damage(1, true)
				absorb_total_damage += 1
			_apply_misery_spread(all_enemies)
			# Damage obstacles (barricades)
			for i in range(barricade_obstacles.size() - 1, -1, -1):
				var obs = barricade_obstacles[i]
				obs["health"] -= 1
				absorb_total_damage += 1
				if obs["health"] <= 0:
					obs["node"].queue_free()
					barricade_obstacles.remove_at(i)
					_sync_blocked_tiles()
				else:
					obs["label"].text = "HP: %d" % obs["health"]
			# Every ally with health too: you, the co-op partner, the dojo's
			# practice allies, and every summon on the board.
			for abs_ally in _all_allies():
				var abs_stats = abs_ally.get_stats() if is_instance_valid(abs_ally) else null
				if abs_stats:
					abs_stats.take_direct_damage(1)
					absorb_total_damage += 1
			for abs_summon in _all_summons():
				abs_summon.take_damage(1)
				absorb_total_damage += 1
			# Queue delayed Energy Ball creation
			pending_absorb_essences.append({
				"total_damage": absorb_total_damage,
				"tempo_remaining": 10
			})
			print("[MAIN] Absorb Essence: dealt 1 damage to %d things. Energy Ball in 10 tempo (damage: %d)" % [absorb_total_damage, absorb_total_damage])

		"communal_donation":
			_donation_heal_to_damage = PlayerStats.heal_to_damage
			_open_donation_panel()

	# Premeditated: a card that targeted the exposed enemy but dealt it no
	# damage still delivers the +15 it carried.
	# Empower's mark is spent once the play (and this damage) has resolved.
	card.draw_empowered = false
	NewCardsD.end_feint(card)  # Feint's rider is spent with the play, like Empower's
	Card.elixir_poison_heals = false
	Card.elixir_caster_stats = null
	PlayerStats.heal_to_damage = false
	var pm_t = card.premeditated_target
	card.premeditated_target = null
	if pm_t != null and is_instance_valid(pm_t) and pm_t.bonus_damage_next_hit > 0 and not pm_t.is_dead:
		pm_t.take_damage(0, true)
		add_battle_log("Premeditated: +15 damage to %s" % pm_t.enemy_name, Color(1.0, 0.6, 0.3))

	# Feral Evocation: the play and its world effects have fully resolved —
	# drop the element remap so nothing later inherits it.
	Card.active_element_remap = ""

#endregion
#region INPUT ROUTING & UI GATES
## Menus pause the clock: while any window is open (the ones
## _is_ui_window_open lists) pending card ticks wait, and the tempo bar says
## so (designer, 2026-10-30). Nothing else changes: with no ticks pending
## the clock was already still.
func _update_menu_tempo_hold() -> void:
	if tempo_manager == null:
		return
	var hold := _is_ui_window_open()
	if hold == tempo_manager.menu_hold:
		return
	tempo_manager.menu_hold = hold
	if _tick_bar_label and is_instance_valid(_tick_bar_label):
		if hold and tempo_manager.is_ticking():
			_tick_bar_label.text = "(%d) Paused while a menu is open" % tempo_manager.get_global_tempo()
		elif not hold and _tick_bar_label.text.ends_with("Paused while a menu is open"):
			_tick_bar_label.text = "(%d) Resumed" % tempo_manager.get_global_tempo()

func _is_ui_window_open() -> bool:
	## True when any scrollable HUD window is open. Mouse-wheel/drag over the
	## battlefield should not zoom/orbit the camera while the player is reading
	## or scrolling one of these windows.
	if character_panel and character_panel.is_open():
		return true
	if trade_ui and trade_ui.visible:
		return true
	if enemy_inspect_ui and enemy_inspect_ui.visible:
		return true
	if help_panel and help_panel.visible:
		return true
	if _deck_panels and _deck_panels.is_showing():
		return true
	if _maintained_list and _maintained_list.is_showing():
		return true
	if _pile_popup and _pile_popup.is_showing():
		return true
	if _donation_panel and _donation_panel.visible:
		return true
	if skill_tree_ui and skill_tree_ui.visible:
		return true
	if manifest_ui and manifest_ui.visible:
		return true
	if quiver_ui and quiver_ui.visible:
		return true
	if _chest_modal_open:
		return true
	if _tab_menu_panel and _tab_menu_panel.visible:
		return true
	if sandbox_ui and sandbox_ui.visible and sandbox_ui.has_method("is_menu_open") and sandbox_ui.is_menu_open():
		return true
	return false

## Whether the pointer is over a GUI control that takes the mouse (a menu,
## panel, button, the log...): the open battlefield has none.
func _pointer_over_gui() -> bool:
	var c := get_viewport().gui_get_hovered_control()
	return c != null and c.is_visible_in_tree()

func _input(event: InputEvent) -> void:
	# Both heroes are down — the defeat overlay takes over.
	if _co_op_defeated:
		return

	# Block game input while donation panel is open
	if _donation_active:
		return

	# Block game input while waypoint menu is open
	if _waypoint_menu_visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			waypoint_mgr._close_waypoint_menu()
		return

	# Block game input while chest modal is open
	if _chest_modal_open:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			chest_loot_ui._close_chest_modal()
		return

	# Right click on a hand card: it up close (not a move order).
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _hand_right_click():
			get_viewport().set_input_as_handled()
			return
		_closeup_pick = null   # a right-click off the hand puts the close look away

	# Typing into a menu's text box (a search field, a number spinner) is the
	# box's, not a hotkey for the game behind it.
	if event is InputEventKey:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit or focus is SpinBox:
			return

	if event is InputEventKey and event.pressed and not event.echo:
		# Chest / waypoint / cave / building interaction (Shift key)
		if event.keycode == KEY_SHIFT:
			if _try_reclaim_soul_mourning():
				return
			if _try_interact_town_portal():
				return
			if _try_climb_tree():
				return
			if _try_interact_site():
				return
			if waypoint_mgr._try_interact_waypoint():
				return
			if _try_interact_fountain():
				return
			if _try_interact_shrine():
				return
			if _try_interact_rescue_npc():
				return
			if _try_disarm_trap():
				return
			chest_loot_ui._try_interact_chest()
			return

		# Space: the quick way to the basic attack (arms it like the button;
		# pressing again disarms).
		if event.keycode == KEY_SPACE:
			_on_attack_pressed()
			get_viewport().set_input_as_handled()
			return

		# TAB: in co-op, switch which character you control; otherwise quest/map menu.
		if event.keycode == KEY_TAB:
			if is_multiplayer and _p2_player:
				_switch_active_player()
			else:
				minimap_tab_ui._toggle_tab_menu()
			return

		# Character panel toggle
		if event.keycode == KEY_I:
			character_panel.toggle_panel()
			return

		# Level progress panel toggle (skill tree + sphere grid tabs)
		if event.keycode == KEY_L:
			if not _dojo_blocks_progression():
				_open_progression_screen()
			return

		# Burden relief: J jails the selected Burden card from hand (1m + 1t),
		# resetting its accumulated cost. It sits in jail for 30 tempo.
		if event.keycode == KEY_J:
			if selected_card_index >= 0 and selected_card_index < deck_manager.hand.size():
				var bcard := deck_manager.hand[selected_card_index]
				if bcard.has_burden:
					if deck_manager.jail_burden_card(selected_card_index):
						tempo_manager.add_tempo(bcard.burden_jail_cost_tempo)
						selected_card_index = -1
						if range_indicator:
							range_indicator.hide_range()
						add_battle_log("%s jailed to shed its burden (back in %d tempo)." % [bcard.card_name, bcard.burden_jail_duration], Color(0.8, 0.6, 1.0))
					else:
						add_battle_log("Cannot jail — no burden built up (or not enough mana).", Color(1.0, 0.5, 0.4))
			return

		# Help panel toggle
		if event.keycode == KEY_H:
			if help_panel.visible:
				help_panel.visible = false
				help_panel.closed.emit()
			else:
				help_panel.show_panel(0)
			return

		# Camera scroll: arrow keys nudge the view; Home re-centres on the character.
		match event.keycode:
			KEY_LEFT:
				_pan_camera(Vector3(-CAMERA_PAN_KEY_STEP, 0, 0))
				return
			KEY_RIGHT:
				_pan_camera(Vector3(CAMERA_PAN_KEY_STEP, 0, 0))
				return
			KEY_UP:
				_pan_camera(Vector3(0, 0, -CAMERA_PAN_KEY_STEP))
				return
			KEY_DOWN:
				_pan_camera(Vector3(0, 0, CAMERA_PAN_KEY_STEP))
				return
			KEY_HOME:
				_camera_pan = Vector3.ZERO
				_update_camera()
				return

		# Camera zoom: < (comma) = zoom in, > (period) = zoom out
		if event.keycode == KEY_COMMA:
			_camera_distance = min(CAMERA_ZOOM_MAX, _camera_distance + CAMERA_ZOOM_STEP)
			_update_camera()
			return
		if event.keycode == KEY_PERIOD:
			_camera_distance = max(CAMERA_ZOOM_MIN, _camera_distance - CAMERA_ZOOM_STEP)
			_update_camera()
			return

		# WASD: step one grid cell in the camera-relative direction. A quick
		# alternative to right-clicking for short hops; right-click still works.
		# Held down, the hero keeps walking (see _update_held_move).
		if HeldMoveKeys.is_move_key(event.keycode):
			_held_move.press(event.keycode)
			_wasd_step(HeldMoveKeys.dir_for(event.keycode))
			return

		# Card selection — keys map to persistent number-row slots, not hand order.
		for i in range(CARD_KEYS.size()):
			if event.keycode == CARD_KEYS[i]:
				_select_slot(i)
				return
		
		if event.keycode == KEY_ESCAPE:
			_closeup_pick = null
			if player and player.is_moving:
				player.cancel_movement()
				add_battle_log("Movement stopped.", Color(1.0, 0.85, 0.4))
			selected_card_index = -1
			_set_basic_attack_pending(false)
			_pending_gauntlet_skill = null
			_pending_quiver_card = null
			_pending_quiver_index = -1
			_pending_quiver_target_type = ""
			if range_indicator:
				range_indicator.hide_range()
			if aoe_indicator:
				aoe_indicator.hide_indicator()
			update_card_highlights()
			move_dialog.hide_dialog()
			_hide_card_confirm_dialog()
			if enemy_inspect_ui:
				enemy_inspect_ui.hide_panel()
			character_panel.hide_panel()
			skill_tree_ui.hide_panel()
			if trade_ui:
				trade_ui.close()
	
	# Over a menu or panel (the log, the sandbox, a tooltip, any HUD window):
	# the mouse belongs to it — its wheel scrolls it, a drag drags in it, a
	# click clicks it — and never zooms, pans or orders the battlefield
	# behind it (designer, 2026-10-31).
	if event is InputEventMouseButton and _pointer_over_gui():
		if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_camera_panning = false
		return

	# Left click - play card or use gauntlet skill
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Mythic reveal sequence: clicking the present opens it; clicking the
		# revealed icon claims the item.
		if _try_click_mythic_reveal():
			return

		# Gauntlet skill armed: this click picks its target.
		if _pending_gauntlet_skill != null:
			var gsk: ItemData = _pending_gauntlet_skill
			if gsk.gauntlet_skill_effect_id in POINT_TARGET_GAUNTLET_SKILLS:
				_pending_gauntlet_skill = null
				_fire_gauntlet_skill(gsk, null)  # Suck reads the clicked point via the mouse
			else:
				var gsk_enemy := enemy_under_mouse()
				if gsk_enemy == null:
					add_battle_log("No enemy at that position!", Color(1.0, 0.6, 0.3))
				elif _validate_gauntlet_skill_target(gsk, gsk_enemy):
					_pending_gauntlet_skill = null
					_fire_gauntlet_skill(gsk, gsk_enemy)
			return

		# Basic attack armed: this click picks the enemy to swing at.
		# A card waiting for its enemy (Life Swap): the click picks one of the
		# candidates it offered; a click elsewhere is simply ignored.
		if not _pending_enemy_pick.is_empty():
			var pick_enemy := enemy_under_mouse()
			if pick_enemy and pick_enemy in _pending_enemy_pick.get("allowed", []):
				var pick := _pending_enemy_pick
				_pending_enemy_pick = {}
				if pick.has("on_pick"):
					pick["on_pick"].call(pick_enemy)  # a card with its own use for the choice (Flame Thrower)
				else:
					_life_swap_strike(pick_enemy, int(pick["damage"]))
			elif _pending_enemy_pick.has("hint"):
				add_battle_log(str(_pending_enemy_pick["hint"]), Color(1.0, 0.6, 0.3))
			else:
				add_battle_log("%s: pick one of the enemies in melee range." % str(_pending_enemy_pick.get("what", "")), Color(1.0, 0.6, 0.3))
			return
		if _basic_attack_pending:
			var atk_enemy := enemy_under_mouse()
			if atk_enemy:
				_execute_basic_attack(atk_enemy)
			else:
				add_battle_log("No enemy at that position!", Color(1.0, 0.6, 0.3))
				print("[MAIN] Basic Attack - no enemy clicked")
			return

		# Quiver card pending targeting
		if _pending_quiver_card != null:
			var mouse_pos = get_mouse_world_position()
			if _pending_quiver_target_type == "enemy":
				var enemy = enemy_under_mouse()
				if enemy:
					play_quiver_card(_pending_quiver_card, _pending_quiver_index, enemy)
				else:
					add_battle_log("Click an enemy to fire %s." % _pending_quiver_card.card_name, Color(1.0, 0.6, 0.3))
			elif _pending_quiver_target_type == "point":
				play_quiver_card(_pending_quiver_card, _pending_quiver_index, player)
			return

		if selected_card_index >= 0:
			var card := deck_manager.hand[selected_card_index]
			var mouse_pos = get_mouse_world_position()

			var tt := card.target_types.duplicate()

			# Poison Blood: heal cards can also target enemies
			var buff_mgr := player.get_buff_manager() if player else null
			if buff_mgr and buff_mgr.has_poisoned_blood() and card.heal_amount > 0:
				if "enemy" not in tt:
					tt.append("enemy")

			var _card_played = false

			# Try enemy targeting first if card supports it
			if "enemy" in tt:
				var enemy = enemy_under_mouse()
				if enemy:
					_card_played = true
					if card.requires_high_ground and not _has_high_ground(player.position, enemy):
						add_battle_log("%s needs high ground over the target." % card.card_name, Color(1.0, 0.4, 0.4))
					elif _is_target_in_card_range(card, enemy):
						if card.card_id == "release_tension":
							_show_release_tension_picker(card, enemy)
						elif card.card_id == "sky_attack":
							# Choose the card to discard; its damage is the shot's.
							var sa_hand: Array = deck_manager.hand.filter(func(hc): return hc != card)
							show_full_card_picker("Sky Attack — discard a card for its damage", sa_hand, 1,
								func(picks: Array):
									card.picked_card = picks[0] if picks.size() > 0 else null
									play_selected_card(enemy))
						else:
							play_selected_card(enemy)
					else:
						var range_type := "ranged" if card.is_ranged else "melee"
						var dist := _get_distance_to_target(enemy)
						if card.is_ranged:
							var max_r := _ranged_card_max_range(card) + NewCardsF.range_bonus(card, enemy)  # the reach the check used
							add_battle_log("Out of range! %s is %d tiles away (max range: %d)" % [enemy.enemy_name, dist, max_r], Color(1.0, 0.4, 0.4))
						else:
							add_battle_log("Out of melee range! %s is %d tiles away (need adjacent)" % [enemy.enemy_name, dist], Color(1.0, 0.4, 0.4))
						print("[INPUT] Enemy is out of %s range!" % range_type)

			# Fall through to other target types if no enemy was clicked
			if not _card_played:
				if "self" in tt or "ally" in tt:
					# Co-op: clicking the partner targets them (heal/buff an ally);
					# clicking yourself or empty ground defaults to self.
					var tgt_player := _player_at_position(mouse_pos)
					var tgt = tgt_player if tgt_player else player
					if tgt_player == null and "ally" in tt:
						# A summon on the tile is an ally too (Shepherd's Mark on a wolf).
						var tgt_summon := _summon_at_position(mouse_pos)
						if tgt_summon:
							tgt = tgt_summon
					if card.card_id == "acro_medic" and not NewCardsC.acro_medic_can_play(self, tgt):
						pass  # refused, the reason logged: yourself, or no free spot beside the ally
					elif not (tgt is Player) and not (card.card_id in SUMMON_ALLY_CARDS):
						# Resolves on a hero's stats; a summon pick used to land on
						# the caster instead. Refuse it, nothing spent.
						add_battle_log("%s must target a hero, not a summon." % card.card_name, Color(1.0, 0.6, 0.4))
					elif card.card_id == "cauterize_wound" and tgt != player and not _is_target_in_card_range(card, tgt):
						add_battle_log("Out of melee range! %s is too far for Cauterize Wound." % tgt.name, Color(1.0, 0.4, 0.4))
					elif tgt != player and card.is_ranged and not _is_target_in_card_range(card, tgt):
						add_battle_log("Out of range! %s is too far (max range: %d)" % [tgt.name, card.get_effective_range()], Color(1.0, 0.4, 0.4))
					elif card.card_id == "friendship" and tgt_player == null:
						# You are not one of the pair by default (designer,
						# 2026-12-14): the first is the ally you click — click
						# yourself to be one — not whoever stands on empty ground.
						add_battle_log("Friendship: click the first ally (or yourself), then choose the second.", Color(1.0, 0.6, 0.4))
					elif card.card_id == "friendship":
						# The clicked ally (range 5) is the first; pick the second
						# from every other ally within range 10 — yourself included.
						var fr_first = tgt
						var fr_pool: Array = []
						for fa in _all_allies():
							if fa == fr_first or not is_instance_valid(fa):
								continue
							if grid_manager.get_distance_in_cells(player.position, fa.position) <= FRIENDSHIP_SECOND_RANGE:
								fr_pool.append(fa)
						if fr_pool.is_empty():
							add_battle_log("Friendship needs a second ally within 10.", Color(1.0, 0.6, 0.4))
						else:
							var fr_labels: Array = []
							for fa in fr_pool:
								fr_labels.append("You" if fa == player else _ally_display_name(fa))
							_show_choice_picker("Friendship — link %s with whom?" % ("yourself" if fr_first == player else _ally_display_name(fr_first)), fr_labels,
								func(idx: int):
									card.picked_ally = fr_pool[idx]
									play_selected_card(fr_first))
					elif card.card_id == "mirror_mirror":
						var mm_hand: Array = deck_manager.hand.filter(func(hc): return hc != card and hc.card_id != "mirror_mirror")
						show_full_card_picker("Mirror Mirror — duplicate which card?", mm_hand, 1,
							func(picks: Array):
								card.picked_card = picks[0] if picks.size() > 0 else null
								play_selected_card(tgt))
					elif card.card_id == "collect_arrows":
						var ca_pool: Array = deck_manager.discard_pile.filter(func(dc): return dc.is_attack())  # attacks, not spells
						show_full_card_picker("Collect Arrows — take back two attack cards", ca_pool, 2,
							func(picks: Array):
								card.picked_cards = picks
								play_selected_card(tgt))
					elif card.card_id == "self_admission":
						show_hand_card_picker("Self Admission — jail which card?",
							func(chosen):
								card.picked_card = chosen
								play_selected_card(tgt),
							card)
					elif card.card_id == "reposition":
						# Let the player choose which card to discard, then play.
						show_hand_card_picker("Reposition — discard which card?",
							func(chosen):
								card.picked_card = chosen
								play_selected_card(tgt),
							card)
					else:
						play_selected_card(tgt)
				elif "all_nearby" in tt:
					play_selected_card(player)
				elif "point" in tt:
					# Remember the aimed tile for riders that need it (Seance).
					_last_aim_world = grid_manager.snap_to_grid(mouse_pos)
					# A card that LANDS at the clicked tile (Blink, a circle burst,
					# a ranged point effect) has its range as a hard cap; aim-only
					# point cards — lines, cones — take any click.
					var pc_capped: bool = card.card_id == "blink" or YariCards.point_reach(card) > 0 \
							or (card.is_ranged and card.range_modifier < Card.INFINITE_RANGE \
								and (not card.is_aoe or _aoe_follows_cursor(card)))
					# The reach is the range ring's (select_card): straight-line
					# tiles, and every bonus the ring counts (helm / 20/20, sphere
					# Range, high ground, Scouted) — the same test a click on an
					# enemy passes (_is_target_in_card_range). Counted in steps
					# (dx + dy) a tile well inside the ring was refused "Out of
					# range" on a diagonal (the dojo's far dummy, 8 tiles off).
					var pc_reach: int = _ranged_card_max_range(card) if card.is_ranged \
							else card.get_effective_range() + _helm_range_bonus(card)
					if YariCards.point_reach(card) > 0:
						pc_reach = YariCards.point_reach(card)  # Pole Vault / Whirling Dash: 3 spaces
					if pc_capped and not _point_in_card_reach(grid_manager.snap_to_grid(mouse_pos), pc_reach):
						add_battle_log("Out of range! %s reaches %d spaces." % [card.card_name, pc_reach], Color(1.0, 0.4, 0.4))
					else:
						play_selected_card(player)
				elif "enemy" in tt:
					# Enemy-only card but no enemy was clicked
					add_battle_log("No enemy at that position!", Color(1.0, 0.6, 0.3))
					print("[INPUT] No enemy at that position!")
				else:
					play_selected_card(null)
	
	# Right click - movement (or, mid-move, stop the current movement)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if player.is_moving:
			# Cancel the remainder of the path: the player halts on the next tile
			# (no position revert) and stops spending movement tempo.
			player.cancel_movement()
			add_battle_log("Movement stopped.", Color(1.0, 0.85, 0.4))
		else:
			var mouse_pos = get_mouse_world_position()

			# Co-op: right-clicking your partner opens the ally menu (Trade)
			# instead of being treated as a move order.
			if is_multiplayer and _p2_player:
				var clicked_ally: Player = _player_at_position(mouse_pos)
				if clicked_ally and clicked_ally != player:
					_show_ally_menu(clicked_ally, event.position)
					return

			# Right-clicking an enemy opens its side window (the same one a
			# click on its portrait in the enemy list opens), not a move order.
			if _inspect_enemy_under_mouse():
				return

			# Glued while your own action ticks — no new move orders.
			if _movement_locked():
				_notify_movement_locked()
				return

			# A move order walks the whole route to the clicked tile: the tempo
			# it costs is the route's real length, not the straight-line
			# distance, so a winding cave corridor or a detour round a tree
			# never leaves the character stranded short of where they clicked.
			var spaces := _route_length(mouse_pos)
			if spaces == 0:
				if grid_manager.world_to_grid(mouse_pos) == grid_manager.world_to_grid(player.position):
					print("[INPUT] Already at that location")
				elif not player.get_debuff_manager().can_move():
					add_battle_log("Cannot move — Stunned or Rooted!", Color(1.0, 0.4, 0.4))
				else:
					add_battle_log("No path there.", Color(1.0, 0.6, 0.3))
			elif is_multiplayer and _p2_player:
				# Co-op: always offer the dialog (even a single step) so the move can
				# be locked in and executed together with the partner's.
				move_dialog.show_dialog(mouse_pos, spaces, true)
			elif spaces == 1:
				player.move_to_grid(mouse_pos, 1)
			else:
				move_dialog.show_dialog(mouse_pos, spaces)

	# Mouse wheel zoom — skip while a UI window is open so scrolling its
	# contents doesn't also zoom/move the battlefield behind it.
	if event is InputEventMouseButton and event.pressed and not _is_ui_window_open():
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_camera_distance = min(CAMERA_ZOOM_MAX, _camera_distance + CAMERA_ZOOM_STEP)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_camera_distance = max(CAMERA_ZOOM_MIN, _camera_distance - CAMERA_ZOOM_STEP)
			_update_camera()

	# Camera scroll: left-drag pans the view (the angle is fixed — see
	# CameraView — so the old orbit drag became a scroll). Same gating as the
	# orbit had: no card/attack armed, no UI window capturing the drag.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if selected_card_index < 0 and _pending_quiver_card == null and not _basic_attack_pending \
					and _pending_gauntlet_skill == null and not _is_ui_window_open():
				_camera_panning = true
		else:
			_camera_panning = false
	if event is InputEventMouseMotion and _camera_panning:
		# Screen pixels -> world units at the current zoom, north-up: drag
		# right scrolls the world right (the view moves with the hand).
		var ratio := _world_scale_ratio()
		var upp: float = CameraView.units_per_pixel(_camera_distance, CameraView.screen_scale(get_viewport())) * ratio.y
		var d: Vector2 = event.relative
		_pan_camera(Vector3(-d.x * upp, 0, -d.y * upp))

#endregion
#region DUNGEON SYSTEM
# ============================================
# DUNGEON SYSTEM
# ============================================

func _setup_dungeon() -> void:
	dungeon_manager = DungeonManager.new()
	dungeon_manager.name = "DungeonManager"
	dungeon_manager.prompts_changed.connect(_mark_prompts_dirty)
	_prompts_dirty = true
	dungeon_manager._opened_chests_ref = opened_chests
	# Act-1 mythic cap: once this character's act-1 mythic dropped, act-1
	# chests stop offering mythics too.
	dungeon_manager.block_act1_mythics = DropRates.act1_mythic_locked(current_character)
	# Chest rolls are salted per character so no two characters open the
	# same chests (sandbox has no character — fresh rolls every time).
	dungeon_manager.loot_salt = current_character.get_loot_seed() if current_character else randi()
	# A boss already slain by this character stays slain: its room opens
	# with the exit in place and the door outside reads as cleared.
	# (The sandbox / Boss Simulator never treats a room as cleared, so every
	# boss can be fought again and again.)
	dungeon_manager.cleared_bosses = [] if sandbox_mode else \
		(current_character.defeated_bosses.duplicate() if current_character else [])
	add_child(dungeon_manager)
	dungeon_manager.initialize(grid_manager, self, current_world_level, current_interior_id)
	# Ground already walked here stays revealed: a trip to town, into a cave
	# or back through a portal never puts the fog back.
	var explored: Dictionary = player_progression.get("explored", {})
	if explored.has(_explored_key()):
		dungeon_manager.restore_revealed(explored[_explored_key()])

	# Move player to dungeon start (or back to the entrance of the interior we
	# just left — the overworld's site, or a boss room's door inside an interior)
	var start_pos = dungeon_manager.get_player_start_world()
	if return_from_interior_id != "":
		var site_idx := dungeon_manager.get_site_by_id(return_from_interior_id)
		if site_idx >= 0:
			var entrance: Vector2i = dungeon_manager.site_nodes[site_idx]["grid_pos"]
			start_pos = grid_manager.grid_to_world(entrance)
			start_pos.y = dungeon_manager.get_elevation_world_y(entrance)
			dungeon_manager.reveal_around(entrance)
		return_from_interior_id = ""
	player.position = start_pos
	player.target_position = start_pos

	# Sync wall tiles as blocked tiles for pathfinding
	_sync_dungeon_blocked_tiles()

	# Center camera on player start
	_camera_focus = start_pos + Vector3(3, 0, 0)
	_camera_pan = Vector3.ZERO
	_update_camera()

	# Ensure town waypoint is always in discovered list
	var has_town = false
	for d in discovered_waypoints:
		if d["target"] == "town":
			has_town = true
			break
	if not has_town:
		discovered_waypoints.append({
			"world": current_world_level,
			"target": "town",
			"display_name": "Town Portal"
		})

	# Restore previously discovered waypoints for this world
	waypoint_mgr._restore_discovered_waypoints()

	# Setup quest manager
	if not quest_manager:
		quest_manager = QuestManager.new()
		quest_manager.name = "QuestManager"
		quest_manager.world_level = current_world_level
		add_child(quest_manager)
		# Restore quest state from previous scene (persists kills across worlds)
		if not quest_state.is_empty():
			quest_manager.load_state(quest_state)
		elif sandbox_mode:
			# Sandbox boots straight into battle: take every offer so the
			# quest log has something to show. Real play accepts via Olorin.
			# (Test mode: the log lists them all, locked or not.)
			quest_manager.log_shows_all = true
			for quest_id in quest_manager.available_quests.keys():
				quest_manager.accept_quest(quest_id)
	quest_manager.world_level = current_world_level
	# Quest NPCs live in the world only while their quest needs them.
	_place_quest_npcs()
	_place_field_olorin()
	_place_soul_mourning_markers()

	# Setup minimap
	minimap_tab_ui._setup_minimap()

	# Setup tab menu
	minimap_tab_ui._setup_tab_menu()

	# Build ground plane to match world size
	_build_ground_plane()

	# Tune lighting and atmosphere for this world / interior
	_apply_world_ambience()

	print("[MAIN] Dungeon initialized (%s), player at %s" % [get_location_label(), start_pos])

func _player_blocked_tiles() -> Array[Vector2i]:
	## Walls + pits + barricades + tree trunks — impassable for the player.
	## Climbable trees are blocked too: the player scrambles up from an
	## ADJACENT tile with [Shift], never by walking into the trunk.
	var tiles: Array[Vector2i] = []
	if dungeon_manager:
		tiles.append_array(dungeon_manager.get_wall_tiles())
		for p in dungeon_manager.pit_tiles.keys():
			tiles.append(p)
		tiles.append_array(dungeon_manager.get_obstacle_tiles())
	for obs in barricade_obstacles:
		tiles.append(grid_manager.world_to_grid(obs["position"]))
	return tiles

func _enemy_blocked_tiles() -> Array[Vector2i]:
	## Everything the player is blocked by — trees included (obstacle tiles
	## cover every trunk, climbable or not).
	return _player_blocked_tiles()

## The same, less the rock faces of the Mountain Pass's cliffs
## (DungeonManager.cliff_face_tiles): what a climber (PlayerStats.
## climbs_cliffs) or a flier (Enemy.immune_to_high_ground) is blocked by.
func _climber_blocked_tiles(tiles: Array[Vector2i]) -> Array[Vector2i]:
	if dungeon_manager == null or dungeon_manager.cliff_face_tiles.is_empty():
		return tiles
	var out: Array[Vector2i] = []
	for c in tiles:
		if not dungeon_manager.cliff_face_tiles.has(c):
			out.append(c)
	return out

func _blocked_tiles_for_enemy(enemy, tiles: Array[Vector2i], climber_tiles: Array[Vector2i]) -> Array[Vector2i]:
	return climber_tiles if enemy.immune_to_high_ground else tiles

func _sync_dungeon_blocked_tiles() -> void:
	## Combines dungeon walls + barricades + pits + tree trunks for pathfinding.
	var tiles := _player_blocked_tiles()
	var climber_tiles := _climber_blocked_tiles(tiles)
	var climbs: bool = player.get_stats() != null and player.get_stats().climbs_cliffs
	player.blocked_tiles = climber_tiles if climbs else tiles
	# Up or down one level a step: every hero walks by the terrain's rule.
	for p in _all_players():
		if p != null and is_instance_valid(p):
			p.step_check = Callable(dungeon_manager, "can_step")
			p.blink_check = Callable(dungeon_manager, "blink_clear")
	var enemy_tiles := _enemy_blocked_tiles()
	var enemy_climb_tiles := _climber_blocked_tiles(enemy_tiles)
	for enemy in enemy_spawner.get_living_enemies():
		enemy.blocked_tiles = _blocked_tiles_for_enemy(enemy, enemy_tiles, enemy_climb_tiles)

func _check_dungeon_zones() -> void:
	## Check if player has entered any new spawn zones.
	if not dungeon_manager:
		return
	var player_grid := grid_manager.world_to_grid(player.position)
	dungeon_manager.update_chest_prompts(player_grid)

	var triggered := dungeon_manager.check_player_position(player_grid)
	for zone_idx in triggered:
		_spawn_dungeon_zone(zone_idx)

func _spawn_dungeon_zone(zone_index: int) -> void:
	var zone := dungeon_manager.get_spawn_zone(zone_index)
	if zone.is_empty():
		return

	var spawn_points: Array = zone["spawn_points"]
	var enemy_types: Array = zone["enemy_types"]
	var count := mini(spawn_points.size(), enemy_types.size())

	# Track cells used by already-spawned enemies to avoid stacking
	var used_cells: Array[Vector2i] = []
	for enemy in enemy_spawner.get_living_enemies():
		used_cells.append(grid_manager.world_to_grid(enemy.position))
	# Also include player cell
	used_cells.append(grid_manager.world_to_grid(player.position))

	for i in range(count):
		var cell = spawn_points[i] as Vector2i
		# Validate spawn point is on a floor tile and not already occupied
		cell = _find_valid_spawn_cell(cell, used_cells)
		used_cells.append(cell)
		var world_pos := grid_manager.grid_to_world(cell)
		if dungeon_manager:
			world_pos.y = dungeon_manager.get_elevation_world_y(cell)
		enemy_spawner.spawn_enemy(enemy_types[i], world_pos)

	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_sync_pillar_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()

	# Hide newly spawned enemies that are in fog
	if dungeon_manager:
		dungeon_manager.update_enemy_fog_visibility(
			enemy_spawner.get_living_enemies(), grid_manager
		)

	add_battle_log("Enemies appear!", Color(1.0, 0.4, 0.4))
	print("[MAIN] Dungeon zone %d triggered! Spawned %d enemies." % [zone_index, count])

func _find_valid_spawn_cell(desired: Vector2i, used_cells: Array[Vector2i]) -> Vector2i:
	## Returns desired cell if it's a walkable floor and not occupied.
	## Otherwise searches nearby cells in expanding rings for a valid alternative.
	if dungeon_manager and dungeon_manager.is_floor(desired) and desired not in used_cells:
		return desired
	# BFS outward to find nearest valid floor tile
	for radius in range(1, 8):
		for dx in range(-radius, radius + 1):
			for dz in range(-radius, radius + 1):
				if absi(dx) != radius and absi(dz) != radius:
					continue  # Only check the ring perimeter
				var candidate := desired + Vector2i(dx, dz)
				if dungeon_manager and dungeon_manager.is_floor(candidate) and candidate not in used_cells:
					print("[MAIN] Spawn nudged from %s to %s (original was wall/occupied)" % [desired, candidate])
					return candidate
	# Fallback: return desired anyway (shouldn't happen with well-designed maps)
	print("[MAIN] WARNING: Could not find valid spawn near %s!" % desired)
	return desired

func _update_fog_of_war() -> void:
	if not dungeon_manager:
		return
	var player_grid := grid_manager.world_to_grid(player.position)
	dungeon_manager.reveal_around(player_grid)
	# Update enemy visibility based on revealed tiles
	dungeon_manager.update_enemy_fog_visibility(
		enemy_spawner.get_living_enemies(), grid_manager
	)

#endregion
#region ENTERABLE SITES (CAVES & BUILDINGS)
# ============================================
# ENTERABLE SITES (CAVES & BUILDINGS)
# ============================================

func _try_interact_site() -> bool:
	## Handles Shift near a cave/building entrance (or an interior exit).
	if not dungeon_manager:
		return false
	var player_grid := grid_manager.world_to_grid(player.position)
	var site_idx := dungeon_manager.get_nearby_site(player_grid)
	if site_idx < 0:
		return false
	var site = dungeon_manager.site_nodes[site_idx]
	if site["kind"] == "exit":
		if dojo_mode:
			_travel_to_town()  # the dojo's door opens onto the town plaza
		else:
			_exit_interior()
	elif site["kind"] == "descend" or site["kind"] == "ascend":
		# Through Hell's broken door down to the next world — or up through
		# the Breach, out of the Underworld, to the one after it (arriving
		# where the way back down stands), or down through the Rent, out of
		# Heaven, to the one after that (arriving where the way back up
		# stands).
		_deliver_follower()
		var arrive := ""
		if site["kind"] == "ascend" and current_world_level == 2:
			arrive = DungeonManager.HEAVEN_ARRIVAL_ID
		elif site["kind"] == "descend" and current_world_level == 3:
			arrive = DungeonManager.EARTH_ARRIVAL_ID
		_travel_to_world(current_world_level + 1, arrive)
	elif site["kind"] == DungeonManager.HEAVEN_ARRIVAL_ID:
		# Heaven's way back down: into the Breach at the top of the Ashen
		# Stair, at its gate (leaving it returns to the Stair, as ever).
		_deliver_follower()
		_travel_to_world(current_world_level - 1, "ascend", "breach", "ascent_0")
	elif site["kind"] == DungeonManager.EARTH_ARRIVAL_ID:
		# The Earth's way back up: into the Rent at the end of the Sundered
		# Causeway, at its lip (leaving it returns to the Causeway).
		_deliver_follower()
		_travel_to_world(current_world_level - 1, "descend", "rent", "causeway_0")
	else:
		_enter_interior(site["id"], site["display_name"])
	return true

func _enter_interior(interior_id: String, display_name: String = "", keep_parent: bool = false) -> void:
	## `keep_parent`: the new room returns to THIS room's parent rather than
	## to this room (the Boss Simulator hopping from one boss room straight
	## into another, or restarting the one it is in).
	print("[MAIN] Entering %s (%s) in World %d" % [display_name, interior_id, current_world_level])
	var saved_quest_state := quest_manager.save_state() if quest_manager else {}
	var saved_progression := _save_player_progression()
	var main_scene = load("res://scenes/core/main.tscn").instantiate()
	main_scene.starting_character = starting_character
	main_scene.player2_character = player2_character
	main_scene.is_multiplayer = is_multiplayer
	main_scene.sandbox_mode = sandbox_mode  # the sandbox's tools follow the player through every door
	main_scene.current_world_level = current_world_level
	main_scene.current_interior_id = interior_id
	# A room entered from inside an interior (the Rat King's Lair off the
	# sewer) remembers where its door is: leaving returns there.
	main_scene.parent_interior_id = parent_interior_id if keep_parent else current_interior_id
	if DungeonManager.is_boss_room(interior_id):
		# Boss rules: the hand rides along in the deck state; every buff and
		# debuff on the player rides along too (the managers die with this
		# scene, so the effects themselves are handed over).
		main_scene.carried_statuses = _collect_carried_statuses()
	main_scene.discovered_waypoints = discovered_waypoints
	main_scene.quest_state = saved_quest_state
	main_scene.player_progression = saved_progression
	main_scene.opened_chests = opened_chests
	get_tree().root.add_child(main_scene)
	queue_free()

func _exit_interior() -> void:
	print("[MAIN] Leaving %s, returning to %s" % [current_interior_id,
		("World %d" % current_world_level) if parent_interior_id == "" else parent_interior_id])
	_deliver_follower()
	var saved_quest_state := quest_manager.save_state() if quest_manager else {}
	var saved_progression := _save_player_progression()
	var main_scene = load("res://scenes/core/main.tscn").instantiate()
	main_scene.starting_character = starting_character
	main_scene.player2_character = player2_character
	main_scene.is_multiplayer = is_multiplayer
	main_scene.sandbox_mode = sandbox_mode
	main_scene.current_world_level = current_world_level
	# Back out to the parent interior (a boss room's door) or the overworld.
	main_scene.current_interior_id = parent_interior_id
	main_scene.return_from_interior_id = current_interior_id
	main_scene.discovered_waypoints = discovered_waypoints
	main_scene.quest_state = saved_quest_state
	main_scene.player_progression = saved_progression
	main_scene.opened_chests = opened_chests
	get_tree().root.add_child(main_scene)
	queue_free()

func get_location_label() -> String:
	## Human-readable current location, e.g. "World 2" or "World 2 — Cave 1".
	if not dungeon_manager:
		return "World %d" % current_world_level
	if current_interior_id == "":
		return "World %d" % current_world_level
	return "World %d — %s" % [current_world_level, dungeon_manager.get_location_name()]

func _desired_ground_y(world_pos: Vector3) -> float:
	## The Y a unit standing at world_pos should rest at (pillar, tree, or terrain).
	## Player and enemies glide toward this each frame for smooth climbs.
	if is_on_pillar(world_pos):
		return 2.0
	if _is_climbed_tree(world_pos):
		return TREE_CANOPY_Y
	if dungeon_manager and grid_manager:
		var cell := grid_manager.world_to_grid(world_pos)
		var y := dungeon_manager.get_elevation_world_y(cell)
		# Waypoints sit on a raised dirt mound: stand on top of it, not in it.
		if dungeon_manager.get_waypoint_on_tile(cell) >= 0:
			y += DungeonManager.WAYPOINT_MOUND_HEIGHT
		return y
	return 0.0

func _apply_world_ambience() -> void:
	## Adjusts environment lighting, fog, and sun per world palette so each
	## world (and cave/building interior) has its own atmosphere.
	if not dungeon_manager:
		return
	var pal: Dictionary = dungeon_manager.get_palette()
	var in_cave := current_interior_id.begins_with("cave") or current_interior_id.begins_with("hellgate") \
		or current_interior_id.begins_with("labyrinth") or current_interior_id.begins_with("closet") \
		or current_interior_id.begins_with("thanatoshall")
	var in_building := current_interior_id.begins_with("building")
	var in_sewer := current_interior_id.begins_with("sewer") or current_interior_id.begins_with("ratking")
	var in_forest := current_interior_id.begins_with("forest")
	# A frozen cave (the Ice Caves, the Ice Troll Lair): the ice holds some
	# light, but the hero still carries a torch.
	var in_ice := current_interior_id.begins_with("icecave") or current_interior_id.begins_with("trolllair")
	# The Ruined Library: dim as the crypts, lit by its desk candles and a
	# few sconces; the hero carries a torch through the stacks.
	var in_library := current_interior_id.begins_with("library")

	var world_env := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env and world_env.environment:
		var env := world_env.environment
		env.ambient_light_color = pal.get("ambient", Color(0.3, 0.3, 0.35))
		if in_ice:
			env.ambient_light_energy = 0.45  # ice glows faintly in the dark
		elif in_library:
			env.ambient_light_energy = 0.3  # candlelight between the cases
		elif in_cave:
			env.ambient_light_energy = 0.14  # darker even than the sewers
		elif in_sewer:
			env.ambient_light_energy = 0.32  # dim; torches do most of the work
		elif in_forest:
			env.ambient_light_energy = 0.90  # bright, sun-dappled woodland
		else:
			# High ambient fill: 16-bit terrain is painted mostly flat, so
			# shadowed cliff faces stay a readable warm tan instead of black.
			env.ambient_light_energy = 1.0
		# No volumetric distance fog: depth haze is a modern rendering cue the
		# 16-bit style forbids. Underground gloom comes from ambient + torches.
		env.fog_enabled = false
		# No SSAO: soft screen-space AO is a modern rendering tell the 16-bit
		# style spec forbids — contact shading is painted into sprites instead.
		env.ssao_enabled = false

	var sun := get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun:
		sun.light_color = pal.get("sun", Color(1, 0.95, 0.9))
		var energy: float = pal.get("sun_energy", 1.2)
		if in_ice:
			energy = 0.3
		elif in_library:
			energy = 0.2
		elif in_cave:
			energy = 0.16
		elif in_sewer:
			energy = 0.22
		elif in_building:
			energy = 0.8
		elif in_forest:
			energy = pal.get("sun_energy", 1.35)  # full dappled daylight
		else:
			# Compress lit-vs-shadow range outdoors: painted 16-bit terrain
			# carries its own shading, so the sun only needs to suggest form.
			energy *= 0.75
		sun.light_energy = energy

	# Underground (sewers and caves), each player carries their own pool of light.
	_ensure_player_torch(in_sewer or in_cave or in_ice or in_library)

func _ensure_player_torch(enable: bool) -> void:
	## Gives each player a warm point light (the "lit circle" around the
	## character) while underground in the sewers; removes it elsewhere.
	for p in _all_players():
		if p == null or not is_instance_valid(p):
			continue
		var existing = p.get_node_or_null("PlayerTorch")
		if enable:
			if existing == null:
				var torch := OmniLight3D.new()
				torch.name = "PlayerTorch"
				torch.light_color = Color(1.0, 0.86, 0.62)
				torch.light_energy = 2.8
				torch.omni_range = 9.0
				torch.omni_attenuation = 2.0  # tighter falloff, less modern gradient
				torch.shadow_enabled = false
				torch.position = Vector3(0, 1.2, 0)
				p.add_child(torch)
		elif existing:
			existing.queue_free()


#endregion
#region CHEST LOOT MODAL
# ============================================
# CHEST LOOT MODAL
# ============================================


# Chest interaction and loot modal moved to
# scripts/ui/chest_loot_ui.gd

#endregion
#region TEST UI HANDLERS
# ============================================
# TEST UI HANDLERS
# ============================================

func _on_spawn_wave() -> void:
	enemy_spawner.spawn_test_arena()
	_sync_blocked_tiles()
	_sync_pillar_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	print("[MAIN] Spawned new wave!")

func _on_give_item(item_name: String) -> void:
	var item: ItemData = null
	
	match item_name:
		"Wooden Sword": item = ItemData.create("wooden_sword")
		"Bladed Doughnut": item = ItemData.create("bladed_doughnut")
		_:
			# Any other item (all helms, etc.) resolves by name via factory discovery.
			item = ItemData.create_by_name(item_name)

	if item:
		var inv := player.get_inventory()
		# Find first empty equipment slot
		var slot_array := inv._get_slot_array(item.item_type)
		var max_slots := inv._get_max_slots(item.item_type)

		for i in range(max_slots):
			if slot_array[i] == null:
				# Can fail (carry gate / a hand locked by two-handing) — fall through to storage
				if inv.equip_item(item, i):
					print("[MAIN] Gave item: %s (equipped)" % item_name)
					return

		# No equipment slot available - store in inventory
		if inv.store_item(item):
			print("[MAIN] Gave item: %s (stored in inventory)" % item_name)
		else:
			print("[MAIN] Cannot give %s - equipment and storage full!" % item_name)

func _on_manifest_card_clicked(index: int) -> void:
	# Spending a manifest (a Quiver card, a blade, a summon, a mushroom) is
	# an action: refused under Stun before anything is popped or paid.
	if _stun_refuses("use the Manifest"):
		return
	# Bottomless Quiver attacks sit in the zone as real cards: they play at
	# full cost through the quiver flow (target click, mana, tempo).
	if index >= 0 and index < overflow_manager.manifest_zone.size() \
			and str(overflow_manager.manifest_zone[index].get("manifest_id", "")) == "quiver_card":
		var q_card: Card = overflow_manager.manifest_zone[index]["card"]
		var q_type := "self"
		if "enemy" in q_card.target_types:
			q_type = "enemy"
		elif "point" in q_card.target_types:
			q_type = "point"
		_on_quiver_card_targeting_selected(q_card, -1, q_type)
		return
	# Slotted Rope Half Sleeve: spending a Cinquedea takes its +1 block with it.
	# Read before activate_manifest pops the entry.
	var sleeve: ItemData = null
	if index >= 0 and index < overflow_manager.manifest_zone.size():
		var entry: Dictionary = overflow_manager.manifest_zone[index]
		sleeve = entry.get("source_item", null)
		# Cinquedea needs a victim within 4 squares — check BEFORE any cost is
		# paid or the blade consumed, so a whiff costs nothing.
		if str(entry.get("manifest_id", "")) == "cinquedea":
			var cq_check := _nearest_enemy_to(player.position, enemy_spawner.get_living_enemies())
			if cq_check == null or grid_manager.get_distance_in_cells(player.position, cq_check.position) > 4:
				add_battle_log("Cinquedea: nothing within 4 squares", Color(0.7, 0.6, 0.5))
				return
		# Item-conjured blades keep their own mana cost; the zone's own
		# manifests (skeletons, mushrooms) remain free as they always were.
		if sleeve != null and int(entry.get("mana_cost", 0)) > 0:
			if not player.get_stats().spend_mana(int(entry["mana_cost"])):
				add_battle_log("Not enough mana for %s" % entry.get("manifest_name", "that"), Color(1.0, 0.4, 0.4))
				return

	var result := overflow_manager.activate_manifest(index)

	if result.is_empty():
		return

	# Unequipping the source already gave its block back, so only a blade that
	# is still counted takes a point with it.
	if sleeve != null and sleeve.conjured_in_manifest > 0:
		sleeve.conjured_in_manifest -= 1
		if sleeve.overdraw_card_block > 0 and player.get_stats():
			player.get_stats().equipment_defense_card_block -= sleeve.rider_floor(sleeve.overdraw_card_block)

	# Execute manifest effect
	match result["manifest_id"]:
		"cinquedea":
			# Range 4, 6 damage, 1 Weaken — the nearest enemy in reach.
			var cq_victim := _nearest_enemy_to(player.position, enemy_spawner.get_living_enemies())
			if cq_victim and grid_manager.get_distance_in_cells(player.position, cq_victim.position) <= 4:
				cq_victim.take_damage(6, true)
				if is_instance_valid(cq_victim) and cq_victim.has_method("apply_debuff"):
					cq_victim.apply_debuff("weaken", 1)
				add_battle_log("Cinquedea: 6 damage and 1 Weaken to %s" % cq_victim.enemy_name, Color(0.85, 0.85, 0.7))
			else:
				add_battle_log("Cinquedea: nothing within 4 squares", Color(0.7, 0.6, 0.5))
		"summon_skeleton":
			for i in range(maxi(1, int(result["manifest_value"]))):
				_spawn_summon(15, player.position, "skeleton")
		"summon_spirit":
			for i in range(maxi(1, int(result["manifest_value"]))):
				_spawn_summon(8, player.position, "spirit")
		"summon_golem":
			for i in range(maxi(1, int(result["manifest_value"]))):
				_spawn_summon(30, player.position, "golem")
		"use_mushroom":
			player.get_stats().heal(result["manifest_value"])
			print("[MAIN] Used Mushroom: Healed %d" % result["manifest_value"])
		"deal_damage":
			var enemies = enemy_spawner.get_living_enemies()
			if enemies.size() > 0:
				enemies[0].take_damage(result["manifest_value"], true)
		"shuriken":
			# Deal 3 damage to a random enemy; counts as a ranged attack
			var enemies = enemy_spawner.get_living_enemies()
			if enemies.size() > 0:
				var rand_enemy = enemies[randi() % enemies.size()]
				rand_enemy.take_damage(result["manifest_value"], true)
				# Count as an attack towards the attack counter
				var stats := player.get_stats()
				if stats:
					stats.register_attack()
					if stats.consume_free_hand_echo() and is_instance_valid(rand_enemy):
						rand_enemy.take_damage(result["manifest_value"], true)
						add_battle_log("Free hand echo! The shuriken strikes twice.", Color(1.0, 0.9, 0.4))
				print("[MAIN] Shuriken! Dealt %d damage to %s" % [result["manifest_value"], rand_enemy.enemy_name])
			else:
				print("[MAIN] Shuriken thrown but no enemies present")
		_:
			print("[MAIN] Unknown manifest effect: %s" % result["manifest_id"])
	
	# Add tempo cost
	if result["tempo_cost"] > 0:
		tempo_manager.add_tempo(result["tempo_cost"])
	
	manifest_ui.refresh()

func _on_quiver_card_targeting_selected(card: Card, index: int, target_type: String) -> void:
	# Refuse up front so a stunned player is not left holding an armed card
	# (play_quiver_card checks again when it fires).
	if _stun_refuses("play %s" % card.card_name):
		return
	# "self" targeting plays immediately; enemy/point wait for a click
	if target_type == "self":
		play_quiver_card(card, index, player)
	else:
		_pending_quiver_card = card
		_pending_quiver_index = index
		_pending_quiver_target_type = target_type
		print("[MAIN] Quiver: waiting for %s target click for %s" % [target_type, card.card_name])

#endregion
#region QUIVER & OVERCHARGE HANDLERS
func play_quiver_card(card: Card, index: int, target) -> void:
	var stats := player.get_stats()
	if not stats:
		return
	_phoenix_singed_this_play = false  # Phoenix Feather backlash: once per play (Quiver / Manifest plays too)

	var buff_mgr := player.get_buff_manager()
	var debuff_mgr := player.get_debuff_manager()

	# Debuff checks - quiver cards are always attacks
	if _stun_refuses("play %s" % card.card_name):
		return
	# Lead Arrow: "Requires high ground" — from the quiver as from the hand.
	if card.requires_high_ground and not _has_high_ground(player.position, target):
		add_battle_log("%s needs high ground over the target." % card.card_name, Color(1.0, 0.4, 0.4))
		return
	if debuff_mgr:
		if not debuff_mgr.can_play_cards():
			add_battle_log("Cannot play %s — Stunned or Frozen!" % card.card_name, Color(1.0, 0.4, 0.4))
			return
		if not debuff_mgr.can_play_attack_cards():
			add_battle_log("Cannot play %s — Disarmed (no attacks)!" % card.card_name, Color(1.0, 0.4, 0.4))
			return

	# Check and deduct mana (with Staggered debuff modifier)
	var mana_cost = card.mana_cost
	if debuff_mgr and card.is_attack():
		mana_cost += debuff_mgr.get_attack_mana_increase()
	mana_cost = max(0, mana_cost)

	# Demonic Rage: quiver mana costs use health instead
	var quiver_demonic_rage = buff_mgr and buff_mgr.has_demonic_rage() and mana_cost > 0
	# 1 health per (design) mana: the same 10-mana-per-HP price as a hand play.
	var quiver_dr_hp := maxi(1, ceili(mana_cost / 10.0))
	if quiver_demonic_rage:
		if stats.current_health <= quiver_dr_hp:
			add_battle_log("Demonic Rage: not enough health to pay %d for %s." % [quiver_dr_hp, card.card_name], Color(1.0, 0.4, 0.4))
			return
	elif not stats.has_mana(mana_cost):
		add_battle_log("Not enough mana for %s: needs %d, you have %d." % [card.card_name, mana_cost, int(stats.current_mana)], Color(1.0, 0.4, 0.4))
		return
	if mana_cost > 0:
		if quiver_demonic_rage:
			# "Use health instead": straight out of health, armor never soaks it.
			stats.take_direct_damage(quiver_dr_hp)
			buff_mgr.consume_demonic_rage()
			print("[MAIN] Quiver: Demonic Rage paid %d health instead of %d mana" % [quiver_dr_hp, mana_cost])
		else:
			stats.spend_mana(mana_cost)

	# Execute the card
	var damage_reduction := debuff_mgr.get_damage_reduction_percent() if debuff_mgr else 0.0
	var self_damage := debuff_mgr.get_self_damage_percent() if debuff_mgr else 0.0
	PlayerStats.hit_source_offensive = card.is_offensive()
	PlayerStats.hit_source_direct = true
	Card.play_scope_open = true
	Card.play_damage_dealt = 0
	progression_triggers.arm_pre_attack_passives(card, target)
	if buff_mgr:
		buff_mgr.crit_hits = 0
	card.execute(target, stats, deck_manager, damage_reduction, self_damage, buff_mgr)

	# Register attack for attack speed counter (DEX proc): attacks, not spells
	if card.is_attack():
		stats.register_attack()
		# Free hand: the 12th attack echoes — the card runs again, free.
		if stats.consume_free_hand_echo():
			card.execute(target, stats, deck_manager, damage_reduction, self_damage, buff_mgr)
			add_battle_log("Free hand echo: %s strikes twice!" % card.card_name, Color(1.0, 0.9, 0.4))

	# Crit passives (Eye Scrape: "every Nth critical strike") see a Quiver /
	# Manifest card's crits as they do a hand card's.
	if buff_mgr and buff_mgr.last_crit_hit:
		buff_mgr.last_crit_hit = false
		progression_triggers._trigger_skill_tree_on_crit(target, maxi(1, buff_mgr.crit_hits))

	# Apply tempo. A Quiver / Manifest play IS a card play, so Weighted both
	# taxes it and burns a stack for it — read the surcharge first, then burn,
	# in the same order deck_manager.play_card does for a hand play.
	var tempo_cost = card.get_burden_tempo_cost()
	if debuff_mgr:
		tempo_cost += debuff_mgr.get_tempo_increase()
		if card.is_offensive():
			tempo_cost += debuff_mgr.get_offensive_tempo_increase()  # Cold: +1 tempo per 10 stacks
		debuff_mgr.on_card_played(card.is_attack(), card.is_offensive())
	tempo_manager.add_card_tempo(tempo_cost)

	# Apply card world effects
	_apply_card_world_effects(card, target)
	progression_triggers.clear_pre_attack_passives()
	_settle_life_steal(Card.play_damage_dealt)
	Card.close_play_scope(stats)
	PlayerStats.hit_source_offensive = false
	PlayerStats.hit_source_direct = false
	# A Manifest play is a card play: the per-character card-play passives
	# (The Way of the Plate, Self Reliance, Budding...) see it too.
	if card.card_type == Card.CardType.DEFENSE:
		progression_triggers._trigger_skill_tree_brad_on_defense_card_play(card)
	progression_triggers._trigger_skill_tree_on_card_play(card, target)
	progression_triggers._trigger_skill_tree_stephen_on_card_play(card)
	progression_triggers._trigger_skill_tree_cory_on_card_play(card)
	progression_triggers._trigger_skill_tree_jeremy_on_card_play(card, target, null)

	# Notify inventory
	if deck_manager.inventory:
		deck_manager.inventory.on_card_played(card)

	# Remove the card from the Manifest zone (or the legacy quiver) and discard it
	if not overflow_manager.remove_manifest_card(card):
		overflow_manager.remove_quiver_card(index)
	deck_manager.discard_pile.append(card)
	if manifest_ui:
		manifest_ui.refresh()

	_pending_quiver_card = null
	_pending_quiver_index = -1
	_pending_quiver_target_type = ""

	quiver_ui.refresh()
	update_deck_info()
	_refresh_unit_tracker()
	print("[MAIN] Quiver: played %s from quiver (cost %d mana, %d tempo)" % [card.card_name, mana_cost, tempo_cost])

func _on_overcharge_triggered(effect_id: String, value: int) -> void:
	match effect_id:
		"composed_reaction":
			# Composed Response: the overflow becomes a reaction card in hand.
			deck_manager.add_card_to_hand(Card.create_by_id("composed_reaction"))
			add_battle_log("Whirling Weapon readied.", Color(0.7, 0.85, 1.0))
		"damage_all":
			var enemies := enemy_spawner.get_living_enemies()
			for enemy in enemies:
				enemy.take_damage(value, true)
			print("[MAIN] Overcharge: Dealt %d damage to %d enemies" % [value, enemies.size()])

#endregion
#region ALASKAN BULL WORMS (Worm's Armageddon summon)
# ============================================
# ALASKAN BULL WORMS (Worm's Armageddon summon)
# ============================================

func _spawn_bull_worms(count: int) -> void:
	## Summon burrowed worm allies on free tiles beside the player.
	if not grid_manager:
		return
	var player_cell := grid_manager.world_to_grid(player.position)
	var blocked := player.blocked_tiles
	var enemy_cells := _living_enemy_cells()
	var offsets := [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, -1), Vector2i(2, 0), Vector2i(0, 2),
	]
	var spawned = 0
	var used: Array = []
	for off in offsets:
		if spawned >= count:
			break
		var cell = player_cell + off
		if cell == player_cell or cell in blocked or cell in enemy_cells or cell in used or not _cell_is_empty_for_summon(cell):
			continue
		used.append(cell)
		var worm := SummonedWormScript.new()
		add_child(worm)
		worm.setup(grid_manager, grid_manager.grid_to_world(cell))
		worm.died.connect(func(w): _garmr_death_stack(w.position); _summoned_worms.erase(w))
		_summoned_worms.append(worm)
		spawned += 1
	if spawned > 0:
		add_battle_log("The ground rumbles — %d Alaskan Bull Worm(s) burrow up!" % spawned, Color(0.85, 0.75, 0.9))

func _clear_summoned_worms() -> void:
	for worm in _summoned_worms:
		if is_instance_valid(worm):
			worm.queue_free()
	_summoned_worms.clear()

func _update_summoned_worms() -> void:
	## Per-tempo worm AI: burrowed worms crawl 1 tile toward the nearest enemy
	## (untargetable); on contact they surface and bite for 6 each tempo.
	## Surfaced worms can be swatted by adjacent enemies.
	if _summoned_worms.is_empty():
		return
	_summoned_worms = _summoned_worms.filter(func(w): return is_instance_valid(w) and not w.is_dead)
	if not grid_manager or not enemy_spawner:
		return
	var enemies := enemy_spawner.get_living_enemies()
	var blocked := player.blocked_tiles

	# Enemies swat adjacent SURFACED worms (burrowed = untargetable).
	for enemy in enemies:
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		var ecell := grid_manager.world_to_grid(enemy.position)
		for worm in _summoned_worms.duplicate():
			if not is_instance_valid(worm) or worm.is_dead or worm.burrowed:
				continue
			if _manhattan(worm.get_destination_cell(), ecell) == 1:
				worm.take_damage(enemy.attack_damage)
				break

	var worm_cells: Array = []
	for worm in _summoned_worms:
		if is_instance_valid(worm) and not worm.is_dead:
			worm_cells.append(worm.get_destination_cell())

	for worm in _summoned_worms.duplicate():
		if not is_instance_valid(worm) or worm.is_dead:
			continue
		var target_enemy := _nearest_reachable_enemy_to(worm.position, enemies)
		if target_enemy == null:
			continue
		var wcell = worm.get_destination_cell()
		var tcell := grid_manager.world_to_grid(target_enemy.position)
		if _manhattan(wcell, tcell) <= 1:
			if not worm.can_attack_now():
				continue
			# Bite! Surfacing ends the burrow (worm becomes targetable).
			if worm.burrowed:
				worm.surface()
				add_battle_log("A Bull Worm erupts from the ground!", Color(0.85, 0.75, 0.9))
			var bite: int = worm.outgoing_damage(worm.CONTACT_DAMAGE)
			if bite <= 0:
				add_battle_log("A Bull Worm bites blindly and misses.", Color(0.7, 0.7, 0.7))
				continue
			target_enemy.take_damage(bite, true)
			add_battle_log("Bull Worm bites %s for %d!" % [target_enemy.enemy_name, bite], Color(0.85, 0.75, 0.9))
			_belthronding_share(worm.position, bite)
			continue
		if not worm.can_move_now():
			continue
		# Slowed: a step every few tempo instead of every one.
		worm.move_accum += 1
		if worm.move_accum < worm.move_cost_mult():
			continue
		worm.move_accum = 0
		# 1 movement per tempo while hunting.
		var next_cell := _rat_step_toward(wcell, tcell, blocked, _living_enemy_cells(), worm_cells)
		if next_cell != wcell:
			worm_cells.erase(wcell)
			worm_cells.append(next_cell)
			worm.move_to_cell(next_cell)

	_summoned_worms = _summoned_worms.filter(func(w): return is_instance_valid(w) and not w.is_dead)

func _living_enemy_cells() -> Array:
	var cells: Array = []
	if not grid_manager or not enemy_spawner:
		return cells
	for e in enemy_spawner.get_living_enemies():
		cells.append(grid_manager.world_to_grid(e.position))
	return cells

func _ally_unit_cells() -> Array:
	## Tiles held by the player side right now: every player (current tile AND
	## the tile their move will end on) plus living summons. Enemies use this so
	## no route ever finishes on top of a unit.
	var cells: Array = []
	if not grid_manager:
		return cells
	var units: Array = []
	if _p1_player and is_instance_valid(_p1_player):
		units.append(_p1_player)
	if _p2_player and is_instance_valid(_p2_player):
		units.append(_p2_player)
	if player and is_instance_valid(player) and not (player in units):
		units.append(player)
	for u in units:
		cells.append(grid_manager.world_to_grid(u.position))
		if u.has_method("intended_cell"):
			var ic: Vector2i = u.intended_cell()
			if not (ic in cells):
				cells.append(ic)
	if enemy_spawner:
		for s in enemy_spawner._living_summons():
			cells.append(grid_manager.world_to_grid(s.position))
	return cells

#endregion
#region FRANKENSTEINS MONSTER (ITS ALIVE!!!!! summon)
# ============================================
# FRANKENSTEINS MONSTER (ITS ALIVE!!!!! summon)
# ============================================

## Raise the corpse nearest the AIMED point (within ITS_ALIVE_REACH tiles of
## it) into a Frankensteins Monster. Called by the its_alive card's world
## effect. No corpse in reach → the card fizzles.
const ITS_ALIVE_REACH := 3

func _resurrect_frankenstein(aim: Vector3) -> void:
	if not grid_manager or not player:
		return
	# Drop any corpses whose tile is now occupied by a living enemy or the player.
	var player_cell := grid_manager.world_to_grid(player.position)
	var enemy_cells := _living_enemy_cells()
	# Pick the corpse closest to the aimed point, within reach of it.
	var best_idx := -1
	var best_dist := INF
	for i in range(_corpses.size()):
		var d := grid_manager.get_distance_in_cells(aim, _corpses[i]["position"])
		if d <= ITS_ALIVE_REACH and d < best_dist:
			best_dist = d
			best_idx = i
	if best_idx < 0:
		add_battle_log("ITS ALIVE!!!!! fizzles — no corpse within %d squares of that spot." % ITS_ALIVE_REACH, Color(0.7, 0.7, 0.7))
		return
	var corpse = _corpses[best_idx]
	_corpses.remove_at(best_idx)
	# Find a free tile at/near the corpse (its own cell first).
	var spawn_cell: Vector2i = corpse["cell"]
	var blocked := player.blocked_tiles
	if spawn_cell == player_cell or spawn_cell in enemy_cells or spawn_cell in blocked or not _cell_is_empty_for_summon(spawn_cell):
		var placed := false
		for off in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var c = corpse["cell"] + off
			if c != player_cell and not (c in enemy_cells) and not (c in blocked) and _cell_is_empty_for_summon(c):
				spawn_cell = c
				placed = true
				break
		if not placed:
			add_battle_log("ITS ALIVE!!!!! fizzles — no room to raise the corpse.", Color(0.7, 0.7, 0.7))
			return
	var stats := player.get_stats()
	var summoner_int: int = stats.intelligence if stats else 0
	var monster := FrankensteinScript.new()
	add_child(monster)
	monster.setup(grid_manager, grid_manager.grid_to_world(spawn_cell), summoner_int)
	monster.died.connect(func(m): _garmr_death_stack(m.position); _frankensteins.erase(m))
	_frankensteins.append(monster)
	add_battle_log("ITS ALIVE!!!!! A Frankensteins Monster rises (%d HP)!" % monster.max_health, Color(0.6, 0.9, 0.6))

func _clear_frankensteins() -> void:
	for m in _frankensteins:
		if is_instance_valid(m):
			m.queue_free()
	_frankensteins.clear()
	_corpses.clear()

## Per-tempo Frankenstein AI. Moves MOVE_STEPS tiles every MOVE_INTERVAL tempo
## toward the nearest enemy, and attacks every ATTACK_INTERVAL tempo when adjacent.
func _update_frankensteins(amount: int) -> void:
	if _frankensteins.is_empty():
		return
	_frankensteins = _frankensteins.filter(func(m): return is_instance_valid(m) and not m.is_dead)
	if not grid_manager or not enemy_spawner:
		return
	var enemies := enemy_spawner.get_living_enemies()
	var blocked := player.blocked_tiles

	# NOTE: enemies treat the monster like any other unit. Today enemy AI only
	# targets players, so nothing here makes enemies attack it — making summons
	# real targets in enemy target-selection is an enemy-AI pass.

	var mon_cells: Array = []
	for m in _frankensteins:
		if is_instance_valid(m) and not m.is_dead:
			mon_cells.append(m.get_cell())

	for m in _frankensteins.duplicate():
		if not is_instance_valid(m) or m.is_dead:
			continue
		var target_enemy := _nearest_reachable_enemy_to(m.position, enemies)
		if target_enemy == null:
			continue
		var tcell := grid_manager.world_to_grid(target_enemy.position)
		# Attack on cadence when adjacent.
		m.attack_accum = mini(m.attack_accum + amount, m.ATTACK_INTERVAL)  # a walk never banks swings
		if _manhattan(m.get_cell(), tcell) <= 1:
			if m.attack_accum >= m.ATTACK_INTERVAL and m.can_attack_now():
				m.attack_accum -= m.ATTACK_INTERVAL
				var smash: int = m.outgoing_damage(m.attack_damage)
				if smash <= 0:
					add_battle_log("Frankensteins Monster flails blindly and misses.", Color(0.7, 0.7, 0.7))
					continue
				target_enemy.take_damage(smash, true)
				add_battle_log("Frankensteins Monster smashes %s for %d!" % [target_enemy.enemy_name, smash], Color(0.6, 0.9, 0.6))
				_belthronding_share(m.position, smash)
			continue
		# Move on cadence: MOVE_STEPS tiles per MOVE_INTERVAL tempo. get_cell()
		# only updates once _process lerps the body, so walk the path locally and
		# issue a single move to the end tile. One move action per tick (overflow
		# stays banked in move_accum) keeps cadence stable if amount is large.
		if not m.can_move_now():
			m.move_accum = 0
			continue
		m.move_accum += amount
		if m.move_accum >= m.MOVE_INTERVAL * m.move_cost_mult():
			m.move_accum -= m.MOVE_INTERVAL * m.move_cost_mult()
			var cur = m.get_cell()
			mon_cells.erase(cur)
			for _step in range(m.MOVE_STEPS):
				var tc := grid_manager.world_to_grid(target_enemy.position)
				if _manhattan(cur, tc) <= 1:
					break
				var nxt := _rat_step_toward(cur, tc, blocked, _living_enemy_cells(), mon_cells)
				if nxt == cur:
					break
				cur = nxt
			mon_cells.append(cur)
			if cur != m.get_cell():
				m.move_to_cell(cur)

	_frankensteins = _frankensteins.filter(func(m): return is_instance_valid(m) and not m.is_dead)

## For summons (designer, 2026-10-28): the enemy closest on foot from
## `pos` — walking distance round the walls — skipping any it cannot reach
## (behind a wall with no way round). Null when none is reachable.
func _nearest_reachable_enemy_to(pos: Vector3, enemies: Array) -> Enemy:
	var walk := _summon_walk_map(grid_manager.world_to_grid(pos))
	var best: Enemy = null
	var best_d := INF
	for e in enemies:
		if not is_instance_valid(e) or not e.is_alive() or e.is_hidden():
			continue
		var steps: int = Enemy.steps_to(walk, grid_manager.world_to_grid(e.position))
		if steps < 0:
			continue
		var d: float = steps * 1000.0 + pos.distance_to(e.position)
		if d < best_d:
			best_d = d
			best = e
	return best

## Walking distances from `from` over the squares a summon could walk on
## (floor, no wall or obstacle; units ignored — they move). {cell: steps}
func _summon_walk_map(from: Vector2i) -> Dictionary:
	var dist := {from: 0}
	var queue: Array = [from]
	var head := 0
	var blocked := {}
	if player:
		for c in player.blocked_tiles:
			blocked[c] = true
	while head < queue.size() and dist.size() < 4000:
		var cur: Vector2i = queue[head]
		head += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + d
			if dist.has(n):
				continue
			if n.x < 0 or n.y < 0 or n.x >= grid_manager.grid_width or n.y >= grid_manager.grid_height:
				continue
			if blocked.has(n) or (dungeon_manager and not dungeon_manager.is_floor(n)):
				continue
			dist[n] = int(dist[cur]) + 1
			queue.append(n)
	return dist

func _nearest_enemy_to(pos: Vector3, enemies: Array) -> Enemy:
	var nearest: Enemy = null
	var nearest_dist := INF
	for e in enemies:
		if not is_instance_valid(e) or not e.is_alive() or e.is_hidden():
			continue  # the unseen are skipped by summons and auto-aim alike
		var d := pos.distance_to(e.position)
		if d < nearest_dist:
			nearest_dist = d
			nearest = e
	return nearest

func _rat_step_toward(cell: Vector2i, target: Vector2i, blocked: Array, enemy_cells: Array, rat_cells: Array) -> Vector2i:
	var player_cell := grid_manager.world_to_grid(player.position)
	var best = cell
	var best_dist = _manhattan(cell, target)
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var cand = cell + d
		if cand == target or cand == player_cell:
			continue
		if cand in blocked or cand in enemy_cells or cand in rat_cells:
			continue
		if dungeon_manager and not dungeon_manager.can_step(cell, cand):
			continue  # a cliff face (DungeonManager.can_step)
		var dist := _manhattan(cand, target)
		if dist < best_dist:
			best_dist = dist
			best = cand
	return best

func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

#endregion
#region COMMUNAL DONATION UI
# ============================================
# COMMUNAL DONATION UI
# ============================================

func _setup_donation_panel() -> void:
	var ui := $UI as CanvasLayer
	_donation_panel = PanelContainer.new()
	_donation_panel.name = "DonationPanel"
	window_layer().add_child(_donation_panel)
	_donation_panel.set_anchors_preset(Control.PRESET_CENTER)
	_donation_panel.offset_left = -180.0
	_donation_panel.offset_top = -160.0
	_donation_panel.offset_right = 180.0
	_donation_panel.offset_bottom = 160.0
	_donation_panel.custom_minimum_size = Vector2(360, 320)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12, 0.95)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.8, 0.3, 0.3)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	_donation_panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_donation_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Communal Donation"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.0))
	vbox.add_child(title)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var desc := Label.new()
	desc.text = "Choose how much HP to sacrifice.\nHealing is split among your allies."
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	vbox.add_child(desc)

	# HP donation slider
	var slider_hbox := HBoxContainer.new()
	slider_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(slider_hbox)

	var slider_label := Label.new()
	slider_label.text = "HP to donate:"
	slider_label.add_theme_font_size_override("font_size", 14)
	slider_hbox.add_child(slider_label)

	_donation_slider = HSlider.new()
	_donation_slider.min_value = 1
	_donation_slider.max_value = 10
	_donation_slider.step = 1
	_donation_slider.value = 1
	_donation_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_donation_slider.custom_minimum_size = Vector2(150, 0)
	_donation_slider.value_changed.connect(_on_donation_slider_changed)
	slider_hbox.add_child(_donation_slider)

	_donation_amount_label = Label.new()
	_donation_amount_label.text = "1"
	_donation_amount_label.add_theme_font_size_override("font_size", 16)
	_donation_amount_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	_donation_amount_label.custom_minimum_size = Vector2(30, 0)
	slider_hbox.add_child(_donation_amount_label)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# Ally allocation section (populated when panel opens)
	_donation_ally_container = VBoxContainer.new()
	_donation_ally_container.add_theme_constant_override("separation", 6)
	vbox.add_child(_donation_ally_container)

	# Buttons
	var btn_hbox := HBoxContainer.new()
	btn_hbox.add_theme_constant_override("separation", 12)
	btn_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_hbox)

	var confirm_btn := Button.new()
	confirm_btn.text = "Donate"
	confirm_btn.add_theme_font_size_override("font_size", 14)
	confirm_btn.custom_minimum_size = Vector2(100, 30)
	confirm_btn.pressed.connect(_on_donation_confirmed)
	btn_hbox.add_child(confirm_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.add_theme_font_size_override("font_size", 14)
	cancel_btn.custom_minimum_size = Vector2(100, 30)
	cancel_btn.pressed.connect(_on_donation_cancelled)
	btn_hbox.add_child(cancel_btn)

	_donation_panel.visible = false

var _donation_heal_to_damage: bool = false  # Communal Donation was cast under Poisoned Blood

## Everyone Communal Donation can heal: the co-op partner, the dojo's practice
## allies, and every summon on the board ("allies" = NPCs, summons and other
## player-managed characters). {name, node}. Self only when there is no one.
func _donation_targets() -> Array:
	var out: Array = []
	for a in _all_allies():
		if a == player or not a.has_method("get_stats") or a.get_stats() == null:
			continue
		var s = a.get_stats()
		var nm: String = s.character_data.character_name if s.character_data else str(a.name)
		out.append({"name": nm, "node": a})
	var seen := {}
	for u in _all_summons():
		var base_nm: String = str(u.get("display_name")) if u.get("display_name") != null else str(u.name)
		seen[base_nm] = int(seen.get(base_nm, 0)) + 1
		var nm2: String = base_nm if seen[base_nm] == 1 else "%s %d" % [base_nm, seen[base_nm]]
		out.append({"name": nm2, "node": u})
	if out.is_empty():
		out.append({"name": "Self", "node": player})
	return out

func _open_donation_panel() -> void:
	var stats := player.get_stats()
	if not stats:
		return
	_donation_active = true

	# Set slider max to current HP - 1 (can't kill yourself)
	var max_donate = max(1, stats.current_health - 1)
	_donation_slider.max_value = max_donate
	_donation_slider.value = min(5, max_donate)
	_donation_amount_label.text = str(int(_donation_slider.value))

	# Build ally allocation rows
	for child in _donation_ally_container.get_children():
		child.queue_free()
	_donation_ally_sliders.clear()

	var ally_names: Array = []
	var ally_nodes: Array = []
	for dt in _donation_targets():
		ally_names.append(dt["name"])
		ally_nodes.append(dt["node"])
	for ally_name in ally_names:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_donation_ally_container.add_child(row)

		var name_lbl := Label.new()
		name_lbl.text = ally_name
		name_lbl.custom_minimum_size = Vector2(100, 0)
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		row.add_child(name_lbl)

		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = int(_donation_slider.value)
		slider.step = 1
		slider.value = int(_donation_slider.value) / ally_names.size()
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size = Vector2(120, 0)
		row.add_child(slider)

		var val_lbl := Label.new()
		val_lbl.text = str(int(slider.value))
		val_lbl.custom_minimum_size = Vector2(25, 0)
		val_lbl.add_theme_font_size_override("font_size", 13)
		val_lbl.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
		row.add_child(val_lbl)

		slider.value_changed.connect(func(v): val_lbl.text = str(int(v)))

		_donation_ally_sliders.append({"slider": slider, "label": val_lbl, "name": ally_name, "node": ally_nodes[ally_names.find(ally_name)]})

	_donation_panel.visible = true

func _on_donation_slider_changed(value: float) -> void:
	_donation_amount_label.text = str(int(value))
	# Update ally slider maximums to match total pool
	for entry in _donation_ally_sliders:
		entry["slider"].max_value = int(value)

func _on_donation_confirmed() -> void:
	_donation_panel.visible = false
	_donation_active = false

	var stats := player.get_stats()
	if not stats:
		return

	var self_damage := int(_donation_slider.value)
	if self_damage <= 0:
		return

	# Deal self-damage (ignores armor)
	stats.take_direct_damage(self_damage)
	add_battle_log("Communal Donation: sacrificed %d HP!" % self_damage, Color(1.0, 0.3, 0.3))
	print("[MAIN] Communal Donation: player took %d self-damage" % self_damage)

	# Distribute healing to allies (as damage, if cast under Poisoned Blood)
	PlayerStats.heal_to_damage = _donation_heal_to_damage
	var total_healed = 0
	# The sliders split ONE pool, the health given: each slider can reach the
	# whole pool, so the confirmed heals are capped by what is left of it.
	var pool_left := self_damage
	for entry in _donation_ally_sliders:
		var heal_amount := mini(int(entry["slider"].value), pool_left)
		if heal_amount <= 0:
			continue
		pool_left -= heal_amount
		var ally_name: String = entry["name"]
		var ally_node = entry.get("node", null)
		if ally_node == player or ally_name == "Self":
			stats.heal(heal_amount)
			add_battle_log("Communal Donation: healed self for %d" % heal_amount, Color(0.3, 1.0, 0.3))
		elif is_instance_valid(ally_node):
			# Party members heal through their stats; summons heal directly.
			if ally_node.has_method("get_stats") and ally_node.get_stats():
				ally_node.get_stats().heal(heal_amount)
			elif ally_node.has_method("heal"):
				ally_node.heal(heal_amount)
			add_battle_log("Communal Donation: healed %s for %d" % [ally_name, heal_amount], Color(0.3, 1.0, 0.3))
		total_healed += heal_amount
		print("[MAIN] Communal Donation: healed %s for %d" % [ally_name, heal_amount])

	PlayerStats.heal_to_damage = false
	_donation_heal_to_damage = false
	var wasted = self_damage - total_healed
	if wasted > 0:
		add_battle_log("Communal Donation: %d HP unallocated (wasted)" % wasted, Color(0.7, 0.7, 0.3))

func _on_donation_cancelled() -> void:
	_donation_panel.visible = false
	_donation_active = false
	add_battle_log("Communal Donation cancelled.", Color(0.7, 0.7, 0.7))

#endregion
#region INVISIBILITY
# ============================================
# INVISIBILITY
# ============================================

var _player_translucent: bool = false  # the figure is faded for Invisible

func _set_player_invisible(invisible: bool) -> void:
	## Fade the actual 3D figure while Invisible is active. (The old code faded
	## player.mesh — the hidden prototype capsule — so nothing showed on screen.)
	if player and player.has_method("set_translucent"):
		player.set_translucent(invisible)
		_player_translucent = invisible
		print("[MAIN] Player invisibility %s" % ("on (translucent)" if invisible else "off"))

## The figure fades for Invisible and must come back the moment the buff is
## gone — expired, broken by an attack, cleansed, or the player down. (It
## used to read the hidden prototype capsule's material to decide, which
## never read as faded, so the figure stayed translucent for good.)
func _restore_player_visibility_if_seen() -> void:
	if not _player_translucent or not player:
		return
	var buff_mgr = player.get_buff_manager()
	if buff_mgr == null or not buff_mgr.is_invisible():
		_set_player_invisible(false)

#endregion
#region BARRICADE OBSTACLES
# ============================================
# BARRICADE OBSTACLES
# ============================================

func _spawn_barricade() -> void:
	## Spawns 3 brown obstacle boxes in the 3 tiles directly in front of the player
	## (based on the direction from player to mouse cursor), completing a wall.
	var mouse_pos := get_mouse_world_position()
	var diff := mouse_pos - player.position
	var forward := Vector3(diff.x, 0, diff.z).normalized()

	# Get the perpendicular direction for the wall spread
	var right := Vector3(-forward.z, 0, forward.x)

	# Place the center block 1 tile forward, then one on each side
	var center := player.position + forward * grid_manager.grid_size
	var positions := [
		grid_manager.snap_to_grid(center - right * grid_manager.grid_size),
		grid_manager.snap_to_grid(center),
		grid_manager.snap_to_grid(center + right * grid_manager.grid_size),
	]

	for pos in positions:
		var obstacle := _create_obstacle_box(pos, 3)
		barricade_obstacles.append(obstacle)

	_sync_blocked_tiles()
	print("[MAIN] Barricade: spawned 3 obstacles in front of player")

func _create_obstacle_box(pos: Vector3, health: int) -> Dictionary:
	## One barricade segment: the forest pack's fallen log, cut down to a
	## tile across, lying on the blocked cell. (No pack draws a crate or
	## palisade: the treasure pack's "goods" cuts are bags and ingots.)
	var marker := Node3D.new()
	marker.name = "Barricade"
	marker.position = Vector3(pos.x, 0.0, pos.z)
	var log_cfg: Dictionary = CraftpixProps.PROPS["forest_log"]
	var log_w: float = float(log_cfg["variants"][0]["w"]) * float(log_cfg["scale"])   # in pack texels
	marker.add_child(CraftpixProps.make_sprite("forest_log", 34.0 / log_w, 0))   # 34 texels across
	add_child(marker)

	var label := Label3D.new()
	label.text = "HP: %d" % health
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.position = Vector3(0, 1.0, 0)
	WorldText.crisp(label)
	marker.add_child(label)

	return {"node": marker, "health": health, "position": pos, "label": label}

func _on_enemy_barricade_attacked(enemy, cell: Vector2i) -> void:
	## Enemies smash barricades: two swings fell one. Walls, pits and trees are
	## also in blocked_tiles but hold no obstacle entry, so they shrug it off.
	for i in range(barricade_obstacles.size() - 1, -1, -1):
		var obs = barricade_obstacles[i]
		if grid_manager.world_to_grid(obs["position"]) != cell:
			continue
		obs["enemy_hits"] = int(obs.get("enemy_hits", 0)) + 1
		if obs["enemy_hits"] >= 2:
			add_battle_log("%s smashes through the barricade!" % enemy.enemy_name, Color(0.9, 0.6, 0.3))
			obs["node"].queue_free()
			barricade_obstacles.remove_at(i)
			_sync_blocked_tiles()
		else:
			add_battle_log("%s slams the barricade — it splinters!" % enemy.enemy_name, Color(0.9, 0.7, 0.4))
		return

func _sync_blocked_tiles() -> void:
	## Syncs blockers to the player and all enemies for pathfinding. Defers to
	## the full dungeon sync (walls + pits + barricades + tree trunks) so no
	## call site silently un-blocks hazards; outside a dungeon only barricades
	## exist.
	if dungeon_manager:
		_sync_dungeon_blocked_tiles()
		return
	var tiles: Array[Vector2i] = []
	for obs in barricade_obstacles:
		tiles.append(grid_manager.world_to_grid(obs["position"]))
	player.blocked_tiles = tiles
	player.step_check = Callable()
	player.blink_check = Callable()
	for enemy in enemy_spawner.get_living_enemies():
		enemy.blocked_tiles = tiles

func _sync_occupied_tiles() -> void:
	## Tells each enemy where every OTHER enemy currently stands so they don't stack.
	var living := enemy_spawner.get_living_enemies()
	var all_cells: Array[Vector2i] = []
	for enemy in living:
		all_cells.append(grid_manager.world_to_grid(enemy.position))
	for i in range(living.size()):
		var other_cells: Array[Vector2i] = []
		for j in range(all_cells.size()):
			if j != i:
				other_cells.append(all_cells[j])
		living[i].occupied_tiles = other_cells

#endregion
#region TOWN PORTAL (Return Scroll)
# ============================================
# TOWN PORTAL (Return Scroll)
# ============================================

var _town_portal_node: Node3D = null
# Set by town when the player steps back through their portal: the world spot
# to restore them to. The portal is spent then and does not re-open.
var portal_return_position = null

func spawn_town_portal(at = null) -> void:
	## Right-clicking the Return Scroll conjures a purple portal on the tile
	## beside the player (or exactly at `at`).
	## [Shift] next to it travels home to town — where its twin awaits.
	if is_instance_valid(_town_portal_node):
		_town_portal_node.queue_free()

	var portal_root := Node3D.new()
	portal_root.name = "TownPortal"
	var spot
	if at != null:
		spot = at
	else:
		spot = grid_manager.snap_to_grid(player.position + Vector3(grid_manager.grid_size, 0, 0))
	portal_root.position = Vector3(spot.x, 0, spot.z)

	# Swirling purple oval — a flattened torus standing upright, with the
	# glowing film inside (its twin in town shares the look).
	portal_root.add_child(DungeonManager.make_town_portal_visual())

	var label := Label3D.new()
	label.text = "Town Portal"
	label.modulate = Color(0.85, 0.6, 1.0)
	label.position = Vector3(0, 2.3, 0)
	WorldText.crisp(label, 18)
	portal_root.add_child(label)

	var interact_label := Label3D.new()
	interact_label.text = "[Shift] Enter"
	interact_label.modulate = Color(1.0, 0.9, 0.4)
	interact_label.position = Vector3(0, 2.0, 0)
	WorldText.crisp(interact_label, 14)
	portal_root.add_child(interact_label)

	_town_portal_node = portal_root
	add_child(portal_root)
	add_battle_log("A town portal shimmers open beside you.", Color(0.8, 0.55, 1.0))
	print("[MAIN] Town portal opened at %s" % portal_root.position)

func _try_interact_town_portal() -> bool:
	if not is_instance_valid(_town_portal_node):
		return false
	var flat_dist := Vector2(player.position.x - _town_portal_node.position.x,
			player.position.z - _town_portal_node.position.z).length()
	if flat_dist > grid_manager.grid_size * 1.6:
		return false
	# Going through the scroll's portal: its twin opens in town, remembering
	# this spot so stepping back through returns the player right here.
	_pending_portal_return = _portal_return_anchor()
	_travel_to_town()
	return true

## Where a town portal leads back to: the world, the interior it was opened
## in (a cave, a sewer, a boss room — and that room's parent), and the tile.
## Without the interior, stepping back through a portal opened in a cave
## used to drop the player on the overworld at the cave's spot.
func _portal_return_anchor() -> Dictionary:
	return {
		"world_level": current_world_level,
		"interior_id": current_interior_id,
		"parent_interior_id": parent_interior_id,
		"position": _town_portal_node.position if is_instance_valid(_town_portal_node) else player.position,
	}

var _pending_portal_return: Dictionary = {}

#endregion
#region RISE PILLAR
# ============================================
# RISE PILLAR
# ============================================

func _spawn_pillar(pos: Vector3) -> void:
	## Creates a brown cylinder pillar at the target position.
	## If a character is on that tile, they get elevated on top.
	## Pillar disappears after 5 tempo.
	var pillar_root := Node3D.new()
	pillar_root.position = Vector3(pos.x, 0, pos.z)
	add_child(pillar_root)

	var pillar_mesh := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.4
	cylinder.bottom_radius = 0.4
	cylinder.height = 2.0
	cylinder.radial_segments = 8  # faceted, not smooth-round
	pillar_mesh.mesh = cylinder
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.62, 0.45)  # warm cast over the rock tiles
	mat.albedo_texture = load(dungeon_manager.wall_texture_path() if dungeon_manager else DungeonManager.GROUND_TEX + "/field_wall.png")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.25, 0.25, 0.25)
	mat.roughness = 1.0
	pillar_mesh.material_override = mat
	pillar_mesh.position = Vector3(0, 1.0, 0)  # Center of cylinder at Y=1
	pillar_root.add_child(pillar_mesh)

	var label := Label3D.new()
	label.text = "Pillar"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.position = Vector3(0, 2.3, 0)
	WorldText.crisp(label)
	pillar_root.add_child(label)

	var pillar_data := {"node": pillar_root, "position": pos, "tempo_remaining": 5}
	active_pillars.append(pillar_data)

	# Check if player is on this tile and elevate them
	var pillar_grid := grid_manager.world_to_grid(pos)
	var player_grid := grid_manager.world_to_grid(player.position)
	if pillar_grid == player_grid:
		player.position.y = 2.0
		player.target_position.y = 2.0
		print("[MAIN] Rise: player elevated on pillar!")

	# Check if any enemy is on this tile and elevate them
	var enemies := enemy_spawner.get_living_enemies()
	for enemy in enemies:
		var enemy_grid := grid_manager.world_to_grid(enemy.position)
		if enemy_grid == pillar_grid:
			enemy.position.y = 2.0
			enemy.target_position = enemy.position
			print("[MAIN] Rise: %s elevated on pillar!" % enemy.enemy_name)

	_sync_pillar_tiles()
	print("[MAIN] Rise: pillar created at %s (5 tempo duration)" % pos)

func _process_pillars(tempo_amount: int) -> void:
	var any_removed = false
	for i in range(active_pillars.size() - 1, -1, -1):
		var pillar = active_pillars[i]
		pillar["tempo_remaining"] -= tempo_amount
		if pillar["tempo_remaining"] <= 0:
			_remove_pillar(pillar)
			active_pillars.remove_at(i)
			any_removed = true
	if any_removed:
		_sync_pillar_tiles()

func _remove_pillar(pillar: Dictionary) -> void:
	var pos = pillar["position"]
	var pillar_grid := grid_manager.world_to_grid(pos)

	# Lower any characters that were on the pillar
	var player_grid := grid_manager.world_to_grid(player.position)
	if pillar_grid == player_grid and player.position.y > 0.1:
		player.position.y = 0.0
		player.target_position.y = 0.0
		print("[MAIN] Pillar expired: player lowered")

	var enemies := enemy_spawner.get_living_enemies()
	for enemy in enemies:
		var enemy_grid := grid_manager.world_to_grid(enemy.position)
		if enemy_grid == pillar_grid and enemy.position.y > 0.1:
			enemy.position.y = 0.0
			enemy.target_position = enemy.position
			print("[MAIN] Pillar expired: %s lowered" % enemy.enemy_name)

	pillar["node"].queue_free()
	print("[MAIN] Pillar at %s expired and removed" % pos)

func _sync_pillar_tiles() -> void:
	## Syncs active pillar positions to all enemies so they stay trapped on pillars.
	var tiles: Array[Vector2i] = []
	for pillar in active_pillars:
		tiles.append(grid_manager.world_to_grid(pillar["position"]))
	for enemy in enemy_spawner.get_living_enemies():
		enemy.pillar_tiles = tiles

func is_on_pillar(world_pos: Vector3) -> bool:
	var check_grid := grid_manager.world_to_grid(world_pos)
	for pillar in active_pillars:
		var pillar_grid := grid_manager.world_to_grid(pillar["position"])
		if pillar_grid == check_grid:
			return true
	return false

func _is_on_high_ground(world_pos: Vector3) -> bool:
	## Returns true if the position is elevated (pillar, climbed tree, or terrain).
	if is_on_pillar(world_pos):
		return true
	if _is_climbed_tree(world_pos):
		return true
	if dungeon_manager:
		var grid_pos := grid_manager.world_to_grid(world_pos)
		return dungeon_manager.get_elevation(grid_pos) > 0
	return false

func _has_high_ground(attacker_pos: Vector3, target) -> bool:
	## Returns true if attacker is at higher elevation than target.
	# Flying enemies (e.g. Giant Hawk) are never below the player's high ground.
	if target and is_instance_valid(target) and "immune_to_high_ground" in target and target.immune_to_high_ground:
		return false
	if is_on_pillar(attacker_pos):
		return true
	if _is_climbed_tree(attacker_pos):
		return true
	if dungeon_manager and target and is_instance_valid(target):
		var attacker_grid := grid_manager.world_to_grid(attacker_pos)
		var target_grid := grid_manager.world_to_grid(target.position)
		return dungeon_manager.get_elevation(attacker_grid) > dungeon_manager.get_elevation(target_grid)
	return false

#endregion
#region DEBUG: OVERFLOW & REACTION HANDLERS
func _on_player_damage_taken(_amount: int) -> void:
	var triggered := deck_manager.trigger_reactions("on_damage_taken")
	for card in triggered:
		card.execute(null, player.get_stats(), deck_manager, 0.0, 0.0, player.get_buff_manager())
		if card.card_id == "composed_reaction":
			# The other half of the reaction: 5 damage to an enemy in melee range.
			var cr_nearest: Enemy = null
			var cr_best := INF
			for e in enemy_spawner.get_enemies_in_radius(player.position, 1.5):
				var d: float = (e.position - player.position).length()
				if d < cr_best:
					cr_best = d
					cr_nearest = e
			if cr_nearest:
				cr_nearest.take_damage(card.damage, true)
				add_battle_log("Whirling Weapon: +%d armor, %d damage to %s" % [card.block, card.damage, cr_nearest.enemy_name], Color(0.7, 0.85, 1.0))
	# Tight Rope: fires only on the hit that dropped the player below 20% health.
	var tr_stats := player.get_stats()
	if tr_stats and tr_stats.max_health > 0:
		var pct := float(tr_stats.current_health) / float(tr_stats.max_health)
		# Judged on the health the hit actually took, not the blow before armor.
		var prev_pct := float(tr_stats.current_health + tr_stats.last_health_lost) / float(tr_stats.max_health)
		if pct < 0.2 and prev_pct >= 0.2:
			var low_triggered := deck_manager.trigger_reactions("on_health_below_20")
			for card in low_triggered:
				card.execute(null, tr_stats, deck_manager, 0.0, 0.0, player.get_buff_manager())
			if low_triggered.size() > 0:
				_refresh_unit_tracker()
		# Tight Rope (Boots of the Balancer, designer 2026-11-22): any hit that
		# leaves you within 10% of half health (40%-60%) walks the rope.
		if pct >= 0.4 and pct <= 0.6:
			var bal_triggered := deck_manager.trigger_reactions("on_hit_balanced")
			for card in bal_triggered:
				card.execute(null, tr_stats, deck_manager, 0.0, 0.0, player.get_buff_manager())
			if bal_triggered.size() > 0:
				add_battle_log("Tight Rope! +20 temp health, Strengthen 15.", Color(0.9, 0.8, 0.5))
				_refresh_unit_tracker()
		# Preemptive Answer (Divine Resistance): fires on the hit that dropped
		# the player to 25% health or below.
		if pct <= 0.25 and prev_pct > 0.25:
			var pa_triggered := deck_manager.trigger_reactions("on_hp_below_25")
			for card in pa_triggered:
				card.execute(null, tr_stats, deck_manager, 0.0, 0.0, player.get_buff_manager())
			if pa_triggered.size() > 0:
				add_battle_log("Preemptive Answer! Debuffs purged; the next 3 are negated.", Color(0.9, 0.9, 0.6))
				_refresh_unit_tracker()
		# Hammer of Ajax: taking a hit below 30% health feeds the pain.
		if pct < 0.3 and deck_manager:
			var fitp := deck_manager.trigger_reactions("on_damage_taken_low")
			for fitp_card in fitp:
				fitp_card.execute(null, tr_stats, deck_manager, 0.0, 0.0, player.get_buff_manager())
			if fitp.size() > 0:
				_refresh_unit_tracker()
		# Psionic Flow, guard mode: you (an ally to yourself) were struck.
		if deck_manager and tr_stats.last_attacker and is_instance_valid(tr_stats.last_attacker):
			var pf_guard := deck_manager.trigger_reactions("psionic_flow")
			for pfg_card in pf_guard:
				_fire_instant_site_effect(pfg_card, {"mode": "guard", "victim": player, "attacker": tr_stats.last_attacker})
		# Wooden Plank: the hit that drops you below half health starts a
		# trickle of Regen.
		if pct < 0.5 and prev_pct >= 0.5:
			var wp_inv := player.get_inventory()
			var wp_bm := player.get_buff_manager()
			if wp_inv and wp_bm:
				for wp_chest in wp_inv.equipped_chests:
					if wp_chest and wp_chest.low_health_regen > 0:
						wp_bm.apply_buff(Buff.create_regen(wp_chest.low_health_regen, 15, wp_chest.item_name))
						add_battle_log("%s: +%d Regen" % [wp_chest.item_name, wp_chest.low_health_regen], Color(0.5, 0.9, 0.5))
	# Cover mitigates before the hit lands (see _cover_mitigation).
	if triggered.size() > 0:
		_refresh_unit_tracker()

## Cover: PlayerStats.incoming_mitigation_hook. Before a hit lands on any
## ally (the player and summons included), each defender within 2 squares holding Cover
## fires it and soaks the hit by their hand size — Cover itself counted.
## Returns the total soaked; straight damage reduction, not a heal.
func _cover_mitigation(victim_ref, amount: int) -> int:
	if amount <= 0 or victim_ref == null:
		return 0
	var victim = null
	if victim_ref is PlayerStats:
		for a in _all_allies():
			if a.has_method("get_stats") and a.get_stats() == victim_ref:
				victim = a
				break
	elif victim_ref is Node3D and victim_ref in _all_summons():
		victim = victim_ref  # a summon: allies include NPCs and summons
	if victim == null:
		return 0
	var soaked := 0
	for defender in _all_players():
		if not is_instance_valid(defender):
			continue
		var d_deck := _deck_for_player(defender)
		if d_deck == null:
			continue
		var diff = defender.position - victim.position
		if Vector3(diff.x, 0, diff.z).length() > 2.0:
			continue
		var hand_before: int = d_deck.hand.size()
		var covers := d_deck.trigger_reactions("on_ally_damage_taken")
		for i in range(covers.size()):
			soaked += maxi(0, hand_before - i)
			_last_played_card = covers[i]
			_last_played_target = null
			# The reflex costs its tempo once the hit has resolved (deferred so
			# enemies never act inside the damage call).
			if covers[i].tempo_cost > 0 and tempo_manager:
				tempo_manager.call_deferred("add_tempo", covers[i].tempo_cost)
	NewCardsB.on_ally_hit(self, victim)  # Not So Fast
	if soaked > 0:
		add_battle_log("Cover! %d damage soaked." % mini(soaked, amount), Color(0.5, 0.85, 1.0))
		call_deferred("_refresh_unit_tracker")
	return soaked

func _on_ally_damage_taken(_amount: int, victim) -> void:
	## An ALLY took damage: the co-op partner, or a dojo practice ally.
	## (Cover mitigates before the hit — see _cover_mitigation.)
	if not is_instance_valid(victim):
		return
	var defender = null
	var defender_deck = null
	if victim in _dojo_allies:
		defender = player
		defender_deck = deck_manager
	else:
		defender = _p1_player if victim == _p2_player else _p2_player
		defender_deck = _p1_deck_manager if defender == _p1_player else _p2_deck_manager
	if defender == null or not is_instance_valid(defender) or defender_deck == null:
		return
	var diff = defender.position - victim.position
	if Vector3(diff.x, 0, diff.z).length() > 3.0:
		return
	# Psionic Flow, guard mode: "when an ally takes damage within 3 squares".
	if Vector3(diff.x, 0, diff.z).length() <= 3.0:
		var pf_guard = defender_deck.trigger_reactions("psionic_flow")
		var v_stats = victim.get_stats() if victim.has_method("get_stats") else null
		for pfg_card in pf_guard:
			_fire_instant_site_effect(pfg_card, {"mode": "guard", "victim": victim, "attacker": v_stats.last_attacker if v_stats else null})
		if pf_guard.size() > 0:
			_refresh_unit_tracker()

## The trigger-site half of an instant: what fires alongside the card's own
## execute() when its reaction goes off. Every site routes through here so
## Lethal Recall can replay the whole effect, not just the execute half.
## ctx: target (Enemy / Player / null), mode ("attack"/"guard" for Psionic
## Flow), victim + attacker (guard mode), replay (true from Lethal Recall).
func _fire_instant_site_effect(card: Card, ctx: Dictionary) -> void:
	if card == null:
		return
	var target = ctx.get("target")
	if not is_instance_valid(target):
		target = null  # (a freed enemy compares equal to null, so test validity alone)
	if card.card_id != "lethal_recall" and not bool(ctx.get("replay", false)):
		_last_played_card = card
		_last_played_target = target
	var stats := player.get_stats()
	match card.card_id:
		"healthy_bliss":
			_healthy_bliss_heal(card)
		"vengeful_shield":
			# The armor lands in execute; the counter-stun is the site's.
			_stun_nearest_enemy(1.5)  # melee range, per the card text
		"hard_helmet":
			# "deal 2 damage to the closest enemy" — the closest, not whatever
			# the utility card that set it off was aimed at.
			var hh_victim: Enemy = _get_nearest_enemy()
			if hh_victim:
				hh_victim.take_damage(2, true)
				add_battle_log("Hard Helmet clonks %s for 2!" % hh_victim.enemy_name, Color(0.8, 0.7, 0.4))
		"reapers_taking":
			# Teleport beside the victim and cut for 20 (35 at Lv.3). A replay
			# with no victim picks the weakest enemy within 5 squares.
			var rt_enemy: Enemy = target if target is Enemy else _weakest_enemy_within(5)
			if rt_enemy == null or rt_enemy.is_dead or not grid_manager:
				return
			var rt_cell: Vector2i = grid_manager.world_to_grid(rt_enemy.position)
			for rt_off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var rt_c: Vector2i = rt_cell + rt_off
				if not (rt_c in player.blocked_tiles) and not (rt_c in _living_enemy_cells()):
					if player.has_method("blink_to"):
						player.blink_to(grid_manager.grid_to_world(rt_c))
						progression_triggers._trigger_skill_tree_on_displacement()
					break
			var rt_dmg: int = 35 if (card.granted_by_item and card.granted_by_item.item_level >= 3) else 20
			rt_enemy.take_damage(rt_dmg, true)
			add_battle_log("Reaper's Taking! The scythe crosses the field — %d damage to %s!" % [rt_dmg, rt_enemy.enemy_name], Color(0.4, 0.7, 1.0))
		"death_vortex":
			var spun := enemy_spawner.get_enemies_in_radius(player.position, 1.5)
			var dv_kills := 0
			for dv_en in spun:
				if dv_en and is_instance_valid(dv_en) and not dv_en.is_dead:
					dv_en.take_damage(15, true)
					if dv_en.is_dead:
						dv_kills += 1
			_apply_misery_spread(spun)
			add_battle_log("Death Vortex! 15 damage to %d enem%s" % [spun.size(), "y" if spun.size() == 1 else "ies"], Color(0.9, 0.3, 0.3))
			if dv_kills > 0 and deck_manager.discard_pile.has(card):
				deck_manager.discard_pile.erase(card)
				deck_manager.add_card_to_hand(card)
				add_battle_log("The Vortex returns to your hand!", Color(0.9, 0.5, 0.3))
		"polymorph":
			var pm_enemy: Enemy = target if target is Enemy else _get_nearest_enemy()
			if pm_enemy and not pm_enemy.is_dead:
				pm_enemy.apply_debuff("polymorph", 5)
				add_battle_log("Polymorph! %s is a pig for 1 cycle!" % pm_enemy.enemy_name, Color(1.0, 0.6, 0.8))
		"psionic_flow":
			var mode: String = str(ctx.get("mode", "attack" if target is Enemy else "guard"))
			if mode == "attack":
				var pf_target: Enemy = target if target is Enemy else _get_nearest_enemy()
				if pf_target and not pf_target.is_dead:
					pf_target.take_damage(8, true)
					if pf_target.has_method("knockback"):
						pf_target.knockback(player.position, 1)
					add_battle_log("Psionic Flow: +8 damage, target shoved back!", Color(0.6, 0.7, 1.0))
			else:
				var victim = ctx.get("victim", player)
				if victim == null or not is_instance_valid(victim):
					victim = player
				var v_stats = victim.get_stats() if victim.has_method("get_stats") else stats
				if v_stats:
					v_stats.heal(8)
				var attacker = ctx.get("attacker")
				if attacker and is_instance_valid(attacker) and attacker.has_method("knockback"):
					attacker.knockback(victim.position, 1)
				add_battle_log("Psionic Flow guards: 8 restored, attacker shoved!", Color(0.6, 0.7, 1.0))
		"soul_consumption", "not_so_fast", "spiteful_sting", "pocket_shiv":
			NewCardsB.instant_site_effect(self, card, ctx)
		_:
			pass  # execute() carries the whole effect (Feed into the Pain, Preemptive Answer, Tight Rope…)

## The lowest-health living enemy within `tiles` of the player (null if none).
func _weakest_enemy_within(tiles: int) -> Enemy:
	var best: Enemy = null
	var best_hp := INF
	if not grid_manager or not enemy_spawner:
		return null
	for e in enemy_spawner.get_living_enemies():
		if grid_manager.get_distance_in_cells(player.position, e.position) <= tiles and e.current_health < best_hp:
			best_hp = e.current_health
			best = e
	return best

func _on_card_on_draw_triggered(card: Card) -> void:
	match card.on_draw_effect:
		"deal_4_random_enemy":
			var enemies := enemy_spawner.get_living_enemies()
			if enemies.size() > 0:
				var random_enemy := enemies[randi() % enemies.size()]
				random_enemy.take_damage(4, true)
				print("[MAIN] %s On Draw: dealt 4 damage to %s" % [card.card_name, random_enemy.enemy_name])
			else:
				print("[MAIN] %s On Draw: no enemies to damage" % card.card_name)
		"deal_2_self":
			var stats = player.get_stats()
			if stats:
				stats.take_damage(2)
				add_battle_log("Minor Wounds: took 2 damage!", Color(1.0, 0.3, 0.3))
				print("[MAIN] %s On Draw: dealt 2 damage to self" % card.card_name)
		"draw_3_cards":
			if deck_manager:
				for i in range(3):
					deck_manager.draw_card()
				add_battle_log("%s On Draw: drew 3 cards!" % card.card_name, Color(0.5, 0.9, 0.5))
				print("[MAIN] %s On Draw: drew 3 cards" % card.card_name)
		"gain_3_armor_cleanse_1":
			var stats = player.get_stats()
			var buff_mgr := player.get_buff_manager()
			if stats:
				stats.add_armor(3)
			if buff_mgr:
				buff_mgr.apply_buff(Buff.create_cleanse(1, card.card_name))
			add_battle_log("%s: +3 armor, cleanse 1!" % card.card_name, Color(0.5, 0.7, 1.0))
			print("[MAIN] %s On Draw: gained 3 armor, cleansed 1 debuff" % card.card_name)

func _on_card_erased(card: Card) -> void:
	# Disintegrate the card's UI in place BEFORE the hand rebuild frees it.
	_animate_card_erase(card)
	add_battle_log("%s erased from deck!" % card.card_name, Color(0.7, 0.7, 0.7))
	update_deck_info()
	_on_hand_updated()

## Any erasure: the Blueringed Skitter lets its wielder shift — the next
## tiles of movement are free (the Shadow Cowl's shift). `dm` says whose
## deck the card left (co-op: the shift goes to that hero).
func _on_erase_counted(_card: Card, dm) -> void:
	NewCardsG.note_erased(self, dm, _card)  # Phoenix Whelming remembers what was erased, and when
	# The discard pile's menu lists what was erased in the last 60 tempo.
	if dm != null and tempo_manager != null:
		dm.log_erased(_card, tempo_manager.global_tempo)
		_pile_popup.refresh_if_open()
	var who = _p2_player if (dm != null and dm == _p2_deck_manager and _p2_player) else (_p1_player if _p1_player else player)
	if who == null or who.get_inventory() == null or who.get_stats() == null:
		return
	for w in who.get_inventory().equipped_weapons:
		if w != null and w.erase_shift_tiles > 0:
			who.get_stats().free_move_tiles += w.erase_shift_tiles
			add_battle_log("%s: an erased card — shift %d" % [w.item_name, w.erase_shift_tiles], Color(0.45, 0.6, 1.0))

func _on_shepherds_mark_triggered() -> void:
	# The 8-HP cost is paid inside PlayerStats._pay_whispers_cost() (routed to the
	# actual caster, non-lethal on a self-cast) — this handler just narrates.
	add_battle_log("Shepherd's Mark: Lethal damage prevented! Survived at 1 HP with bonus armor!", Color(0.3, 0.7, 1.0))
	add_battle_log("Shepherd's Mark: the caster pays 8 HP.", Color(0.9, 0.3, 0.3))

#endregion
#region LOOT DROP SYSTEM
# ============================================
# LOOT DROP SYSTEM
# ============================================

func _on_loot_dropped(loot: Dictionary, pos: Vector3) -> void:
	## Enemies drop their loot ON THE GROUND: a glinting pile appears on the
	## tile where they died, and whoever walks onto it scoops it up. Looting is
	## TEMPO-FREE — nothing in the pickup path adds tempo; only the walk to
	## reach the pile costs the usual movement tempo.
	if _pending_doughnut_drop:
		# First-room tutorial: this rat carried the Bladed Doughnut. Olorin
		# steps in to explain item levels while it glints on the ground.
		_pending_doughnut_drop = false
		loot["item"] = ItemData.create("bladed_doughnut")
		if olorin:
			olorin.show_item_levels_intro()
	elif _pending_mythic_item:
		# The act-mythic layer fired on this kill (see _on_enemy_killed).
		loot["item"] = _pending_mythic_item
		_pending_mythic_item = null
		add_battle_log("A MYTHIC drops: %s!" % loot["item"].item_name, Color(0.9, 0.35, 0.9))
	# Early-game pity: a new character's first few kills lean generous so the
	# deck and kit start growing right away (see DropRates.apply_early_pity).
	if current_character and not sandbox_mode:
		DropRates.apply_early_pity(current_character, loot)
	_spawn_loot_drop(loot, pos)

func _spawn_loot_drop(loot: Dictionary, pos: Vector3) -> void:
	var has_any: bool = int(loot.get("gold", 0)) > 0 or int(loot.get("holy_water", 0)) > 0 \
		or loot.get("item") != null or loot.get("card") != null \
		or loot.get("card_pack") != null \
		or int(loot.get("culling_stones", 0)) > 0
	if not has_any:
		return
	var cell: Vector2i = grid_manager.world_to_grid(pos)
	var world: Vector3 = grid_manager.grid_to_world(cell)
	world.y = pos.y
	var drop := Node3D.new()
	drop.name = "LootDrop"
	drop.position = world
	add_child(drop)
	_build_loot_visual(drop, loot)
	_loot_drops.append({"node": drop, "cell": cell, "loot": loot})
	# If someone is already standing on that tile (a pass-through kill or a
	# melee finish on their own cell), scoop it up immediately.
	_check_loot_pickup()

const LOOT_BAG_TEXTURE := "res://assets/textures/ui_icons/icon_bag.png"   # the designer's (tools/cut_icon_boards.py), 64 texels

func _build_loot_visual(drop: Node3D, loot: Dictionary) -> void:
	## One money bag marks every drop — the sign that an enemy left loot —
	## with a small glint pulsing above it and a gentle bob. What is inside
	## is listed by the hover tooltip and the loot menu.
	drop.add_child(_money_bag_sprite())
	# A mythic in the sack glows purple, a pack shows its tier, anything else gold.
	var glint_color := Color(1.0, 0.95, 0.6)
	var item: ItemData = loot.get("item")
	if item and item.rarity == ItemData.Rarity.MYTHIC:
		glint_color = Color(0.85, 0.45, 1.0)
	elif loot.get("card_pack") != null:
		glint_color = CardPack.create(loot["card_pack"]).get_tier_color()
	var glint := _loot_mesh(drop, MeshUtil.sphere(0.035), Vector3(0, 1.1, 0), glint_color, true)
	var tw := drop.create_tween().set_loops()
	tw.tween_property(glint, "scale", Vector3.ONE * 1.6, 0.5).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(drop, "position:y", drop.position.y + 0.04, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(glint, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(drop, "position:y", drop.position.y, 0.5).set_trans(Tween.TRANS_SINE)
	drop.set_meta("bob_tween", tw)

## The designer's loot bag as a ground billboard, one tile wide whatever its
## texel size (64 texels, so half the world's texel).
func _money_bag_sprite() -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = load(LOOT_BAG_TEXTURE)
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.shaded = false
	var w: float = float(sprite.texture.get_width())
	sprite.pixel_size = CameraView.PIXEL_SIZE * 32.0 / w
	sprite.centered = false
	sprite.offset = Vector2(-w * 0.5, 0.0)
	sprite.position = Vector3(0, CameraView.SPRITE_LIFT, 0)
	# Behind whoever stands on the tile: at the figures' own lift the bag
	# and a hero on its tile sat at one depth and traded places frame to
	# frame (designer, 2026-11-01). The hero is always in front.
	sprite.sorting_offset = -0.5
	return sprite

func _loot_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color, emissive := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	if emissive:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 0.8
	mi.material_override = mat
	parent.add_child(mi)
	return mi

## Loot keys scooped up the moment a player steps on the pile (currency and
## consumables); everything else waits in the loot menu for a click.
const LOOT_AUTO_KEYS := ["gold", "culling_stones", "holy_water"]
const LOOT_CHOICE_KEYS := ["item", "card", "card_pack"]

## Every hero standing on a gold pile (DungeonManager.gold_piles) scoops it
## up — tempo-free, like a loot pile's gold.
func _check_gold_pile_pickup() -> void:
	if dungeon_manager == null or dungeon_manager.gold_piles.is_empty():
		return
	for p in _all_players():
		if not is_instance_valid(p):
			continue
		var amount: int = dungeon_manager.take_gold_pile(grid_manager.world_to_grid(p.position))
		if amount > 0:
			_collect_loot({"gold": amount}, p)

func _check_loot_pickup() -> void:
	## Any player standing on a loot pile's tile takes its gold and
	## consumables at once; items, cards and packs open the loot menu so the
	## player chooses what to carry. Tempo-free by design: there is
	## deliberately no add_tempo anywhere in this path.
	if _loot_drops.is_empty():
		return
	for p in _all_players():
		if not is_instance_valid(p):
			continue
		var pcell: Vector2i = grid_manager.world_to_grid(p.position)
		var i := 0
		while i < _loot_drops.size():
			var entry: Dictionary = _loot_drops[i]
			if entry["cell"] == pcell:
				var loot: Dictionary = entry["loot"]
				var auto: Dictionary = {}
				for k in LOOT_AUTO_KEYS:
					if int(loot.get(k, 0)) > 0:
						auto[k] = loot[k]
						loot.erase(k)
				if not auto.is_empty():
					_collect_loot(auto, p)
				if _loot_has_choices(loot):
					_open_loot_menu(entry, p)
					i += 1
				else:
					_loot_drops.remove_at(i)
					if _loot_menu_entry == entry:
						_close_loot_menu()
					_pop_loot_drop(entry["node"])
			else:
				i += 1

func _loot_has_choices(loot: Dictionary) -> bool:
	for k in LOOT_CHOICE_KEYS:
		if loot.get(k) != null:
			return true
	return false

# ---- Loot menu: pick what to carry off a pile -------------------------------

var _loot_menu: PanelContainer = null
var _loot_menu_list: VBoxContainer = null
var _loot_menu_entry: Dictionary = {}
var _loot_menu_looter: Player = null

func _open_loot_menu(entry: Dictionary, looter: Player) -> void:
	_ensure_loot_menu()
	_loot_menu_entry = entry
	_loot_menu_looter = looter
	_refresh_loot_menu()
	_loot_menu.visible = true

func _close_loot_menu() -> void:
	_loot_menu_entry = {}
	_loot_menu_looter = null
	if _loot_menu and is_instance_valid(_loot_menu):
		_loot_menu.visible = false
		for child in _loot_menu_list.get_children():
			StatusHoverPopup.hide_for(child)

func _ensure_loot_menu() -> void:
	if _loot_menu and is_instance_valid(_loot_menu):
		return
	var ui := $UI as CanvasLayer
	_loot_menu = PanelContainer.new()
	_loot_menu.name = "LootMenu"
	_loot_menu.z_index = 250
	window_layer().add_child(_loot_menu)
	# Dead centre of the screen, growing outward from the middle.
	_loot_menu.set_anchors_preset(Control.PRESET_CENTER)
	_loot_menu.offset_left = -150.0
	_loot_menu.offset_top = -40.0
	_loot_menu.offset_right = 150.0
	_loot_menu.offset_bottom = 40.0
	_loot_menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_loot_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.09, 0.06, 0.96)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.85, 0.7, 0.3)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_loot_menu.add_theme_stylebox_override("panel", style)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_loot_menu.add_child(vbox)
	var title := Label.new()
	title.text = "Loot"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))
	vbox.add_child(title)
	_loot_menu_list = VBoxContainer.new()
	_loot_menu_list.add_theme_constant_override("separation", 4)
	vbox.add_child(_loot_menu_list)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	vbox.add_child(row)
	var all_btn := Button.new()
	all_btn.text = "Loot All"
	all_btn.focus_mode = Control.FOCUS_NONE
	all_btn.pressed.connect(_loot_take_all)
	row.add_child(all_btn)
	var leave_btn := Button.new()
	leave_btn.text = "Leave"
	leave_btn.focus_mode = Control.FOCUS_NONE
	leave_btn.pressed.connect(_close_loot_menu)
	row.add_child(leave_btn)
	_loot_menu.visible = false

func _refresh_loot_menu() -> void:
	for child in _loot_menu_list.get_children():
		StatusHoverPopup.hide_for(child)
		child.queue_free()
	if _loot_menu_entry.is_empty():
		return
	var loot: Dictionary = _loot_menu_entry["loot"]
	for key in LOOT_CHOICE_KEYS:
		if loot.get(key) == null:
			continue
		var info: Dictionary = _loot_entry_info(key, loot[key])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		var name_lbl := Label.new()
		name_lbl.text = info["name"]
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.add_theme_color_override("font_color", info["color"])
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_lbl)
		var take := Button.new()
		take.text = "Loot"
		take.focus_mode = Control.FOCUS_NONE
		take.pressed.connect(_loot_take.bind(key))
		row.add_child(take)
		# Hovering the row explains the thing before it is taken.
		row.mouse_entered.connect(func(): StatusHoverPopup.show_for(row, info["name"], info["color"], info["desc"], Callable(), info.get("extra", "")))
		row.mouse_exited.connect(func(): StatusHoverPopup.hide_for(row))
		_loot_menu_list.add_child(row)

## Name, colour and description for one loot entry.
func _loot_entry_info(key: String, value) -> Dictionary:
	match key:
		"item":
			var item: ItemData = value
			var stats_text: String = chest_loot_ui._build_chest_item_stats(item) if chest_loot_ui else ""
			return {"name": "%s (%s %s)" % [item.get_display_name(), item.get_rarity_name(), item.get_type_name()],
				"color": item.get_rarity_color(), "desc": item.description, "extra": stats_text}
		"card":
			var card: Card = value
			return {"name": "%s (%s card)" % [card.card_name, card.get_rarity_name()],
				"color": Color(0.85, 0.9, 1.0), "desc": card.description,
				"extra": "%s · %d mana · %d tempo" % [card.card_type_name, card.mana_cost, card.tempo_cost]}
		"card_pack":
			var pack := CardPack.create(value)
			return {"name": pack.get_display_name(), "color": pack.get_tier_color(),
				"desc": "A sealed pack of cards. It rips open when looted and the cards go to your inventory."}
	return {"name": str(key), "color": Color.WHITE, "desc": ""}

func _loot_take(key: String) -> void:
	if _loot_menu_entry.is_empty() or _loot_menu_looter == null or not is_instance_valid(_loot_menu_looter):
		_close_loot_menu()
		return
	var loot: Dictionary = _loot_menu_entry["loot"]
	if loot.get(key) == null:
		return
	var piece: Dictionary = {key: loot[key]}
	loot.erase(key)
	_collect_loot(piece, _loot_menu_looter)
	if _loot_has_choices(loot):
		_refresh_loot_menu()
	else:
		var entry := _loot_menu_entry
		_loot_drops.erase(entry)
		_pop_loot_drop(entry["node"])
		_close_loot_menu()

func _loot_take_all() -> void:
	for key in LOOT_CHOICE_KEYS:
		if _loot_menu_entry.is_empty():
			return
		if _loot_menu_entry["loot"].get(key) != null:
			_loot_take(key)

## The menu belongs to the tile: walking off it puts the menu away (the pile
## stays where it was, still holding whatever was not taken).
func _update_loot_menu_presence() -> void:
	if _loot_menu_entry.is_empty():
		return
	if _loot_menu_looter == null or not is_instance_valid(_loot_menu_looter) \
			or grid_manager.world_to_grid(_loot_menu_looter.position) != _loot_menu_entry["cell"]:
		_close_loot_menu()

# ---- Mythic reveal ceremony -------------------------------------------------

var _mythic_reveals: Array = []  # active MythicReveal nodes

func _start_mythic_reveal(item: ItemData, looter: Player) -> void:
	## Looting a mythic kicks off the ceremony (glow → present → icon) instead
	## of a quiet inventory insert; _finish_mythic_reveal stores it on claim.
	var reveal := MythicReveal.start(item, looter.position)
	# The present always lands one tile from the player, never somewhere random.
	reveal.land_at(_mythic_landing_offset(looter))
	add_child(reveal)
	reveal.claimed.connect(func(claimed_item): _finish_mythic_reveal(claimed_item, looter))
	reveal.tree_exited.connect(func(): _mythic_reveals.erase(reveal))
	_mythic_reveals.append(reveal)
	add_battle_log("A MYTHIC reveals itself: %s!" % item.item_name, Color(0.9, 0.35, 0.9))

## The open tile beside the looter where the mythic's present lands: the
## first floor tile (no wall, pit, tree or enemy) going east, south, west,
## north, then the diagonals; straight east if all are taken.
func _mythic_landing_offset(looter: Player) -> Vector3:
	var here: Vector2i = grid_manager.world_to_grid(looter.position)
	var occupied: Array[Vector2i] = []
	if enemy_spawner:
		for e in enemy_spawner.get_living_enemies():
			occupied.append(grid_manager.world_to_grid(e.position))
	var dirs := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	var pick: Vector2i = dirs[0]
	for d in dirs:
		var t: Vector2i = here + d
		if dungeon_manager == null:
			break
		if dungeon_manager.is_floor(t) and not dungeon_manager.pit_tiles.has(t) \
				and not dungeon_manager.is_obstacle(t) and t not in occupied:
			pick = d
			break
	return grid_manager.grid_to_world(here + pick) - grid_manager.grid_to_world(here)

func _finish_mythic_reveal(item: ItemData, looter: Player) -> void:
	var inv := looter.get_inventory() if is_instance_valid(looter) else (player.get_inventory() if player else null)
	if inv == null:
		return
	if inv.store_item(item) or inv.stash_item(item):
		add_battle_log("MYTHIC claimed: %s!" % item.item_name, Color(0.9, 0.35, 0.9))
		# Mythic ownership history: Mythic Molds can only recreate mythics the
		# character has actually held.
		if current_character and not current_character.owned_mythic_names.has(item.item_name):
			current_character.owned_mythic_names.append(item.item_name)
		_maybe_open_mythic_find(item)
	else:
		add_battle_log("Inventory AND stash full! %s slipped away..." % item.item_name, Color(1.0, 0.4, 0.4))

## First-room tutorial: claiming the Bladed Doughnut opens "A Mythic Find" —
## the player decides they cannot wield it yet and resolves to show Olorin.
func _maybe_open_mythic_find(item: ItemData) -> void:
	if sandbox_mode or item.item_name != "Bladed Doughnut" or quest_manager == null:
		return
	if not quest_manager.available_quests.has("mythic_find"):
		return  # already opened (or finished) for this character
	quest_manager.accept_quest("mythic_find")
	add_battle_log("New quest: A Mythic Find", Color(1.0, 0.85, 0.3))
	if olorin:
		olorin.show_doughnut_keep_thought(current_character.character_name if current_character else "")

func _try_click_mythic_reveal() -> bool:
	if _mythic_reveals.is_empty():
		return false
	var mouse_pos := get_mouse_world_position()
	for reveal in _mythic_reveals.duplicate():
		if is_instance_valid(reveal) and reveal.try_click(mouse_pos):
			return true
	return false

func _pop_loot_drop(node: Node3D) -> void:
	## Little pickup flourish: the pile hops up, shrinks and vanishes.
	if not is_instance_valid(node):
		return
	# Stop the idle bob so it doesn't fight the pickup pop.
	var bob = node.get_meta("bob_tween") if node.has_meta("bob_tween") else null
	if bob is Tween and bob.is_valid():
		bob.kill()
	var tw := create_tween().set_trans(Tween.TRANS_QUAD)
	tw.tween_property(node, "position:y", node.position.y + 0.5, 0.18).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(node, "scale", Vector3.ZERO, 0.18).set_ease(Tween.EASE_IN)
	tw.tween_callback(node.queue_free)

func _loot_summary(loot: Dictionary) -> String:
	var parts: Array[String] = []
	var gold := int(loot.get("gold", 0))
	if gold > 0:
		parts.append("+%d Gold" % gold)
	var stones := int(loot.get("culling_stones", 0))
	if stones > 0:
		parts.append("+%d Culling Stone%s" % [stones, "s" if stones > 1 else ""])
	var vials := int(loot.get("holy_water", 0))
	if vials > 0:
		parts.append("+%d Holy Water" % vials)
	var item: ItemData = loot.get("item")
	if item:
		parts.append("Item: %s" % item.item_name)
	var card: Card = loot.get("card")
	if card:
		parts.append("Card: %s" % card.card_name)
	if loot.get("card_pack") != null:
		parts.append("%s" % CardPack.create(loot["card_pack"]).get_display_name())
	return "\n".join(parts)

## Hovering a loot pile shows what's inside it (called every frame from
## _process; cheap — bails immediately unless loot exists on the ground).
func _update_loot_hover() -> void:
	if _loot_drops.is_empty():
		if _loot_tooltip:
			_loot_tooltip.visible = false
		return
	# An enemy standing on a loot pile takes precedence: the bag hides under
	# it (so the tile reads as the enemy, not as loot) and its tooltip stays
	# shut; both come back the moment the tile is clear again.
	var enemy_cells := {}
	for e in enemy_spawner.get_living_enemies():
		enemy_cells[grid_manager.world_to_grid(e.position)] = true
	for entry in _loot_drops:
		var node = entry.get("node")
		if node and is_instance_valid(node):
			node.visible = not enemy_cells.has(entry["cell"])
	var mouse_world := get_mouse_world_position()
	var hovered: Dictionary = {}
	if mouse_world != Vector3.ZERO:
		var cell: Vector2i = grid_manager.world_to_grid(mouse_world)
		for entry in _loot_drops:
			if entry["cell"] == cell and not enemy_cells.has(cell):
				hovered = entry
				break
	if hovered.is_empty():
		if _loot_tooltip:
			_loot_tooltip.visible = false
		return
	_ensure_loot_tooltip()
	_loot_tooltip_label.text = "Loot\n" + _loot_summary(hovered["loot"])
	_loot_tooltip.visible = true
	# Beside the cursor, kept on screen
	var mouse_pos := get_viewport().get_mouse_position()
	_loot_tooltip.reset_size()
	var pos := mouse_pos + Vector2(18, -12)
	var screen := get_viewport().get_visible_rect().size
	if pos.x + _loot_tooltip.size.x > screen.x:
		pos.x = mouse_pos.x - _loot_tooltip.size.x - 12
	if pos.y + _loot_tooltip.size.y > screen.y:
		pos.y = screen.y - _loot_tooltip.size.y - 8
	_loot_tooltip.position = pos

func _ensure_loot_tooltip() -> void:
	if _loot_tooltip and is_instance_valid(_loot_tooltip):
		return
	var ui := $UI as CanvasLayer
	_loot_tooltip = PanelContainer.new()
	_loot_tooltip.name = "LootTooltip"
	_loot_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.09, 0.06, 0.94)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.85, 0.7, 0.3)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	_loot_tooltip.add_theme_stylebox_override("panel", style)
	_loot_tooltip_label = Label.new()
	_loot_tooltip_label.add_theme_font_size_override("font_size", 18)
	_loot_tooltip_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))
	_loot_tooltip.add_child(_loot_tooltip_label)
	window_layer().add_child(_loot_tooltip)

func _collect_loot(loot: Dictionary, looter: Player) -> void:
	## Apply a loot bundle to the player who picked it up.
	var messages: Array[String] = []

	# Gold
	var gold = loot.get("gold", 0)
	if gold > 0:
		looter.get_stats().gain_gold(gold)
		messages.append("+%d Gold" % gold)

	# Culling stones
	var culling_stones = loot.get("culling_stones", 0)
	if culling_stones > 0:
		var inventory = looter.get_inventory()
		if inventory:
			inventory.culling_stones += culling_stones
			messages.append("+%d Culling Stone" % culling_stones)

	# Holy Water vials — poured into a Healing Fountain to bless it again.
	var vials := int(loot.get("holy_water", 0))
	if vials > 0:
		looter.get_stats().gain_holy_water(vials)
		messages.append("+%d Holy Water" % vials)
		if quest_manager:
			quest_manager.sync_held({"holy_water": looter.get_stats().holy_water})

	# Item drop
	var item: ItemData = loot.get("item")
	if item and item.rarity == ItemData.Rarity.MYTHIC:
		# Mythics don't slip quietly into the bag: the reveal sequence takes
		# over (expanding glow → present → icon), and the item lands in the
		# inventory when the player clicks the revealed icon.
		_start_mythic_reveal(item, looter)
		item = null
	if item:
		var inventory = looter.get_inventory()
		if inventory:
			if inventory.store_item(item):
				messages.append("Item: %s" % item.item_name)
				# Mythic ownership history: Mythic Molds can only recreate
				# mythics the character has actually held.
				if item.rarity == ItemData.Rarity.MYTHIC and current_character \
						and not current_character.owned_mythic_names.has(item.item_name):
					current_character.owned_mythic_names.append(item.item_name)
			else:
				messages.append("Item dropped (inventory full): %s" % item.item_name)

	# Card drop - goes to INVENTORY, not deck
	var card: Card = loot.get("card")
	if card:
		var inventory = looter.get_inventory()
		if inventory:
			if inventory.store_card(card):
				messages.append("Card: %s (inventory)" % card.card_name)
			else:
				messages.append("Card dropped (inventory full): %s" % card.card_name)

	# Card pack - rips open on pickup, cards go to inventory
	if loot.get("card_pack") != null:
		var pack := CardPack.create(loot["card_pack"])
		var inventory = looter.get_inventory()
		if inventory:
			var pulled: Array[String] = []
			for pc in pack.open():
				if inventory.store_card(pc):
					pulled.append(pc.card_name)
				else:
					messages.append("Card dropped (inventory full): %s" % pc.card_name)
			messages.append("%s: %s" % [pack.get_display_name(), ", ".join(pulled)])
			add_battle_log("Ripped open a %s!" % pack.get_display_name(), pack.get_tier_color())

	if messages.size() > 0:
		var loot_text := "Looted: " + ", ".join(messages)
		add_battle_log(loot_text, Color(1.0, 0.85, 0.2))
		print("[MAIN] %s" % loot_text)

#endregion
#region WAYPOINT TRAVEL
# ============================================
# WAYPOINT TRAVEL
# ============================================


# Waypoint discovery, menu, and teleportation moved to
# scripts/core/waypoint_manager.gd

func _restore_player_progression(progression: Dictionary) -> void:
	## Restore persistent player state after a world transition.
	var stats := player.get_stats()

	# Restore stats (level, XP, base stats, sphere bonuses, skill tree passives)
	if stats and progression.has("stats"):
		stats.restore_progression(progression["stats"])

	# Restore skill tree with all previous choices intact
	if progression.has("skill_tree") and progression["skill_tree"] != null:
		skill_tree_ui.set_skill_tree(progression["skill_tree"])
		skill_tree_ui.set_player_level(stats.current_level if stats else 1)
	elif progression.has("skill_tree_choices") and skill_tree_ui.skill_tree:
		# Disk load: the tree was rebuilt for the character in select_character;
		# put the saved choices back onto it.
		skill_tree_ui.skill_tree.apply_choices(progression["skill_tree_choices"])
		skill_tree_ui.set_skill_tree(skill_tree_ui.skill_tree)
		skill_tree_ui.set_player_level(stats.current_level if stats else 1)

	# Restore sphere grid with all unlocked nodes intact
	if progression.has("sphere_grid") and progression["sphere_grid"] != null:
		sphere_grid_ui.sphere_grid = progression["sphere_grid"]

	# Restore sphere inventory counts
	if progression.has("sphere_inventory"):
		var inv_data = progression["sphere_inventory"]
		sphere_inventory.load_spheres(inv_data.get("spheres", {}))
		sphere_inventory.retrospective_tokens = inv_data.get("retrospective_tokens", 0)

	# Restore deck state (preserves hand, draw, discard piles exactly)
	if progression.has("deck_state") and not progression["deck_state"].is_empty():
		deck_manager.restore_deck_state(progression["deck_state"])
		_on_hand_updated()
		update_deck_info()

	# Restore equipped and stored items
	if progression.has("inventory"):
		var inv := player.get_inventory()
		var inv_data = progression["inventory"]
		if inv:
			inv.equipped_helms = inv_data.get("equipped_helms", inv.equipped_helms)
			inv.equipped_chests = inv_data.get("equipped_chests", inv.equipped_chests)
			inv.equipped_rings = inv_data.get("equipped_rings", inv.equipped_rings)
			inv.equipped_belts = inv_data.get("equipped_belts", inv.equipped_belts)
			inv.equipped_boots = inv_data.get("equipped_boots", inv.equipped_boots)
			inv.equipped_gauntlets = inv_data.get("equipped_gauntlets", inv.equipped_gauntlets)
			inv.equipped_weapons = inv_data.get("equipped_weapons", inv.equipped_weapons)
			inv.stored_items = inv_data.get("stored_items", inv.stored_items)
			inv.rack_items = inv_data.get("rack_items", inv.rack_items)
			inv.rack_cooldown_tempo = inv_data.get("rack_cooldown_tempo", 0)
			inv.rack_deploy_tempo = inv_data.get("rack_deploy_tempo", 0)
			inv.rack_parked = inv_data.get("rack_parked", [])
			inv.rack_parked_two_hand = inv_data.get("rack_parked_two_hand", -1)
			inv.stored_cards = inv_data.get("stored_cards", inv.stored_cards)
			inv.stash_items = inv_data.get("stash_items", inv.stash_items)
			inv.culling_stones = inv_data.get("culling_stones", inv.culling_stones)
			inv.origami_swans = inv_data.get("origami_swans", inv.origami_swans)
			inv.mythic_molds = inv_data.get("mythic_molds", inv.mythic_molds)
			inv.mythic_pieces = inv_data.get("mythic_pieces", inv.mythic_pieces)
			inv.ensure_return_scroll()  # older saves predate the scroll
			# Bring item-owned cards back into the deck. On an in-memory
			# transition the restored piles hold the items' own instances, so
			# this is a no-op; on a disk load (fresh copies / missing cards) it
			# re-grants what equipped items own.
			inv.apply_equipped_item_card_effects()
			inv.equipment_changed.emit()
			# Disk load: items carry slotted card ids — point them at the rebuilt deck.
			inv.relink_slotted_cards(deck_manager)

	# Update UI displays
	_on_player_health_changed(stats.current_health, stats.max_health)
	_on_player_mana_changed(stats.current_mana, stats.max_mana)
	_update_xp_display()
	print("[MAIN] Player progression restored: Level %d, World %d" % [stats.current_level, current_world_level])

## Explored ground is kept per place — "w2" for a world, "w2/cave_1" for an
## interior — as one byte per tile, in the progression bundle (and so in
## the save file), so the fog of war never returns over ground the player
## has walked, whichever way they left and came back.
func _explored_key() -> String:
	if current_interior_id == "":
		return "w%d" % current_world_level
	return "w%d/%s" % [current_world_level, current_interior_id]

func _explored_snapshot() -> Dictionary:
	var explored: Dictionary = player_progression.get("explored", {}).duplicate()
	if dungeon_manager and not sandbox_mode:
		var bytes := dungeon_manager.get_revealed_bytes()
		if not bytes.is_empty():
			explored[_explored_key()] = bytes
	return explored

func _save_player_progression(return_stolen: bool = true) -> Dictionary:
	## Capture all persistent player state before a world transition.
	## `return_stolen` off (a save from the ? menu, the game carries on): the
	## harpies keep the cards they carry, and the snapshot holds them in hand.
	_bind_progression(0)  # the screen holds Player 1's tree and grid again
	var stats := player.get_stats()
	var progression := {}
	if stats:
		progression["stats"] = stats.save_progression()
	# Skill tree with all chosen options (RefCounted — survives scene change)
	progression["skill_tree"] = skill_tree_ui.skill_tree
	# Sphere grid with all unlocked nodes (Resource — survives scene change)
	progression["sphere_grid"] = sphere_grid_ui.sphere_grid
	# Sphere inventory counts (Node gets destroyed, so snapshot the data)
	var sphere_inv: SphereInventory = sphere_inventory
	progression["sphere_inventory"] = {
		"spheres": sphere_inv.spheres.duplicate(),
		"retrospective_tokens": sphere_inv.retrospective_tokens,
	}
	# A card an Ash Harpy is still carrying comes home first: the enemies
	# are freed with the scene, after this snapshot, so it would be lost.
	if enemy_spawner and return_stolen:
		for harpy in enemy_spawner.enemies:
			if is_instance_valid(harpy) and harpy.has_method("_harpy_return_card"):
				harpy._harpy_return_card()
	# Deck state (each pile saved separately to preserve hand exactly)
	progression["deck_state"] = deck_manager.save_deck_state()
	if enemy_spawner and not return_stolen:
		for harpy in enemy_spawner.enemies:
			if not is_instance_valid(harpy) or not ("_stolen_card" in harpy):
				continue
			var card: Card = harpy._stolen_card
			if card == null or harpy._stolen_from != player:
				continue
			progression["deck_state"]["hand"].append(deck_manager._card_to_state(card))
			progression["deck_state"]["live"]["hand"].append(card)
	# Explored ground, here and everywhere visited before.
	progression["explored"] = _explored_snapshot()
	# Equipped items and stored items (Resource objects survive scene change)
	var inv := player.get_inventory()
	if inv:
		progression["inventory"] = {
			"equipped_helms": inv.equipped_helms.duplicate(),
			"equipped_chests": inv.equipped_chests.duplicate(),
			"equipped_rings": inv.equipped_rings.duplicate(),
			"equipped_belts": inv.equipped_belts.duplicate(),
			"equipped_boots": inv.equipped_boots.duplicate(),
			"equipped_gauntlets": inv.equipped_gauntlets.duplicate(),
			"equipped_weapons": inv.equipped_weapons.duplicate(),
			"stored_items": inv.stored_items.duplicate(),
			"stored_cards": inv.stored_cards.duplicate(),
			"stash_items": inv.stash_items.duplicate(),
			"culling_stones": inv.culling_stones,
			"origami_swans": inv.origami_swans,
			"mythic_molds": inv.mythic_molds,
			"mythic_pieces": inv.mythic_pieces,
			"rack_items": inv.rack_items.duplicate(),
			"rack_cooldown_tempo": inv.rack_cooldown_tempo,
			"rack_deploy_tempo": inv.rack_deploy_tempo,
			"rack_parked": inv.rack_parked.duplicate(),
			"rack_parked_two_hand": inv.rack_parked_two_hand,
		}
	var deck_state = progression["deck_state"]
	var total_cards = deck_state.get("hand", []).size() + deck_state.get("draw_pile", []).size() + deck_state.get("discard_pile", []).size() + deck_state.get("jail_pile", []).size()
	print("[MAIN] Saved player progression: Level %d, %d passives, %d cards" % [
		stats.current_level if stats else 0,
		stats.skill_tree_passives.size() if stats else 0,
		total_cards,
	])
	return progression

## Saving from the world: anything but the sandbox arena, with a character.
func _can_save_here() -> bool:
	return not sandbox_mode and starting_character != null

## The ? menu's save: the character as they are right now, out in the world.
## A loaded save always wakes up in town (load_character.gd), like arriving
## home; the snapshot is Player 1's even while TAB drives the partner, and
## training in the dojo saves what the character walked in with.
func _build_save_data(slot: int) -> SaveData:
	if not _can_save_here() or player == null or not is_instance_valid(player):
		return null
	var progression: Dictionary
	var quests: Dictionary
	if dojo_mode and not _dojo_entry_progression.is_empty():
		progression = _dojo_entry_progression
		quests = _dojo_entry_quest_state
	else:
		var prev_p := player
		var prev_d := deck_manager
		if _p1_player and is_instance_valid(_p1_player):
			player = _p1_player
			deck_manager = _p1_deck_manager
		progression = _save_player_progression(false)
		player = prev_p
		deck_manager = prev_d
		quests = quest_manager.save_state() if quest_manager else {}
	var p1: Player = _p1_player if _p1_player and is_instance_valid(_p1_player) else player
	var stats := p1.get_stats()
	var data := SaveData.new()
	data.save_slot = slot
	data.character_data = starting_character
	data.player2_character = player2_character
	data.character_name = starting_character.character_name
	data.current_location = "Town"
	data.world_level = current_world_level
	data.character_level = stats.current_level if stats else 1
	var stats_snapshot: Dictionary = progression.get("stats", stats.save_progression() if stats else {})
	data.progression = ProgressionIO.to_disk(progression, stats_snapshot)
	data.progression["quest_state"] = quests
	data.progression["discovered_waypoints"] = discovered_waypoints.duplicate(true)
	data.progression["opened_chests"] = opened_chests.duplicate(true)
	# Display snapshots for the load screen.
	var inv := p1.get_inventory()
	var equipped: Array[String] = []
	if inv:
		for lst in [inv.equipped_weapons, inv.equipped_helms, inv.equipped_chests, inv.equipped_gauntlets,
				inv.equipped_belts, inv.equipped_boots, inv.equipped_rings]:
			for item in lst:
				if item is ItemData:
					equipped.append("%s (Lv %d)" % [item.item_name, item.item_level])
	data.equipped_item_names = equipped
	var ids: Array[String] = []
	var deck_state: Dictionary = progression.get("deck_state", {})
	for pile in ["hand", "draw_pile", "discard_pile", "jail_pile", "maintained"]:
		for entry in deck_state.get(pile, []):
			ids.append(str(entry.get("id", "")) if entry is Dictionary else str(entry))
	data.deck_card_ids = ids
	return data

func _travel_to_town() -> void:
	_deliver_follower()
	print("[MAIN] Traveling to town!")
	var saved_quest_state = quest_manager.save_state() if quest_manager else {}
	var saved_progression = _save_player_progression()
	if dojo_mode:
		# Training changes nothing: town gets the entry snapshot back, so a
		# stacked hand, dragged bars or a spent card never leave the hall.
		saved_quest_state = _dojo_entry_quest_state
		saved_progression = _dojo_entry_progression
	var town_scene = load("res://scenes/menus/town.tscn").instantiate()
	town_scene.starting_character = starting_character
	if "player2_character" in town_scene:
		town_scene.player2_character = player2_character
	if "return_world_level" in town_scene:
		town_scene.return_world_level = current_world_level
	if "discovered_waypoints" in town_scene:
		town_scene.discovered_waypoints = discovered_waypoints
	if "quest_state" in town_scene:
		town_scene.quest_state = saved_quest_state
	if "player_progression" in town_scene:
		town_scene.player_progression = saved_progression
	if "opened_chests" in town_scene:
		town_scene.opened_chests = opened_chests
	# Arriving via the Return Scroll portal: hand town the twin's anchor.
	if not _pending_portal_return.is_empty() and "portal_return" in town_scene:
		town_scene.portal_return = _pending_portal_return
	get_tree().root.add_child(town_scene)
	queue_free()

## `arrive_at`: the site id the hero arrives at (as returning from an
## interior does) instead of the world's start; `interior` / `parent`: an
## interior of that world to arrive in (Heaven's way back down lands in the
## Breach, whose way out leads to the Ashen Stair).
func _travel_to_world(level: int, arrive_at: String = "", interior: String = "", parent: String = "") -> void:
	print("[MAIN] Traveling to World %d!" % level)
	var saved_quest_state := quest_manager.save_state() if quest_manager else {}
	var saved_progression := _save_player_progression()
	var main_scene = load("res://scenes/core/main.tscn").instantiate()
	main_scene.starting_character = starting_character
	main_scene.player2_character = player2_character
	main_scene.is_multiplayer = is_multiplayer
	main_scene.current_world_level = level
	main_scene.current_interior_id = interior
	main_scene.parent_interior_id = parent
	main_scene.return_from_interior_id = arrive_at
	main_scene.discovered_waypoints = discovered_waypoints
	main_scene.quest_state = saved_quest_state
	main_scene.player_progression = saved_progression
	main_scene.opened_chests = opened_chests
	get_tree().root.add_child(main_scene)
	queue_free()

func _build_ground_plane() -> void:
	# Remove existing ground if any and build one matching world size
	var existing := get_node_or_null("GroundPlane")
	if existing:
		existing.queue_free()

	var ground := MeshInstance3D.new()
	ground.name = "GroundPlane"
	var plane_mesh := PlaneMesh.new()
	plane_mesh.size = Vector2(dungeon_manager.GRID_W + 40, dungeon_manager.GRID_H + 40)
	ground.mesh = plane_mesh
	var mat := StandardMaterial3D.new()
	# Full-color tiles: keep only a dim theme cast so out-of-bounds terrain
	# reads as darker painted ground rather than a solid tint.
	var ground_cast: Color = dungeon_manager.get_palette().get("ground", Color(0.15, 0.12, 0.1))
	# Same pixel tile style as the arena floor (tinted darker by the ground
	# colour) so the world beyond the walls matches the sprite art style.
	# Grass swaps to the accent-free far variant: flowers/tufts under the dark
	# tint would read as scattered noise specks across the whole backdrop.
	var tex_path: String = dungeon_manager.far_floor_texture_path()
	# The purchased fills are bright finished colour, so they need a much
	# heavier cast than our darker generated sheets to sink into the void
	# (the backdrop must sit close to the fog of war, never outshine the arena).
	var far_dim := Color(0.55, 0.55, 0.55)
	if DungeonManager.is_colour_authored(tex_path):
		far_dim = Color(0.3, 0.3, 0.3)
	mat.albedo_color = far_dim.lerp(ground_cast, 0.35)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.roughness = 1.0
	mat.albedo_texture = load(tex_path)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.25, 0.25, 0.25)  # 4x4 variant sheet: 1 tile/unit
	ground.material_override = mat
	ground.position = Vector3(dungeon_manager.GRID_W / 2.0, -0.12, dungeon_manager.GRID_H / 2.0)
	add_child(ground)

#endregion
#region MINIMAP
# ============================================
# MINIMAP
# ============================================


# Minimap, tab menu, quest log, and expanded map moved to
# scripts/ui/minimap_tab_ui.gd
#endregion

#region THE DOJO
# ============================================
# THE DOJO — town's training hall
# ============================================

## A copy of a progression bundle safe to hand back untouched after the dojo:
## deep-copied so nothing main aliases in the meantime (inventory piles, the
## deck's live card lists) leaks in, and with the deck's "live" card objects
## dropped so the deck is rebuilt from ids exactly as a disk load would.
static func dojo_snapshot(progression: Dictionary) -> Dictionary:
	var snap: Dictionary = progression.duplicate(true)
	if snap.has("deck_state") and snap["deck_state"] is Dictionary:
		snap["deck_state"].erase("live")
	return snap

func _setup_dojo() -> void:
	# The hand the player walked in with is the reset baseline.
	_dojo_entry_deck_state = deck_manager.save_deck_state()
	_dojo_entry_deck_state.erase("live")

	var cells: Dictionary = dungeon_manager.DOJO_DUMMY_CELLS
	for cell in cells["enemy"]:
		_spawn_dojo_dummy(cell)
	for cell in cells["ally"]:
		_spawn_dojo_ally(cell)
	_build_dojo_side_marker(cells["enemy"], "ENEMY DUMMIES", Color(0.85, 0.3, 0.3))
	_build_dojo_side_marker(cells["ally"], "ALLY DUMMIES", Color(0.3, 0.6, 0.95))
	_sync_dungeon_blocked_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()

	_setup_dojo_reset_button()
	_setup_dojo_bar_dragging()
	add_battle_log("The Dojo: hit the chickens, heal the dogs. Nothing here follows you out.", Color(0.8, 0.8, 0.95))

func _spawn_dojo_dummy(cell: Vector2i) -> void:
	var world := grid_manager.grid_to_world(cell)
	world.y = dungeon_manager.get_elevation_world_y(cell)
	enemy_spawner.spawn_enemy(Enemy.EnemyType.DUMMY, world)

#endregion
#region BOSS ROOMS (the Rat King's Lair)
# ============================================
# BOSS ROOMS — the Rat King's Lair
# Boss fights are cutscene rooms: the door seals behind the player, the hand
# and every buff/debuff carry in unchanged, and the exit appears when the
# boss dies. The lair's layout (cliffs, nests, placements) comes from
# DungeonManager; main stands the units up and runs the nests.
# ============================================

func _boss_cleared(room_key: String) -> bool:
	if sandbox_mode:
		return false  # the Boss Simulator fights every boss fresh, every time
	return current_character != null and current_character.has_defeated_boss(room_key)

func _boss_room_boss_type() -> int:
	## The unit whose death clears the room: the boss — or, at Hell's Gate,
	## the door (Cerberus need not die).
	match DungeonManager.boss_room_key(current_interior_id):
		"ratking": return Enemy.EnemyType.RAT_KING
		"boneyard": return Enemy.EnemyType.BONE_DRAGON
		"hellgate": return Enemy.EnemyType.HELL_DOOR
		"labyrinth": return Enemy.EnemyType.INFLAMED_MINOTAUR
		"thanatoshall": return Enemy.EnemyType.THANATOS
	return -1

func _setup_boss_room() -> void:
	match DungeonManager.boss_room_key(current_interior_id):
		"ratking": _setup_rat_king_lair()
		"boneyard": _setup_boneyard()
		"hellgate": _setup_hellgate()
		"labyrinth": _setup_labyrinth()
		"thanatoshall": _setup_thanatos_hall()
		_:
			if DungeonManager.is_guardian_room(current_interior_id):
				_setup_guardian_room()   # Act 2's and Act 3's sealed rooms

# ---- The Labyrinth: the Inflamed Minotaur ----
# The bull waits in the open court at the heart of the maze (see
# DungeonManager._generate_labyrinth_layout). His kit lives on the Enemy
# (Attack + Burn, Labyrinth Leap on any hit over 20, Bull Rush a cycle
# later, fire in his wake that heals him). The room itself has one trick:
# every 25 tempo the player is Lost in the Labyrinth for 15 — the hand is
# scrambled, must be played left to right, and nothing can be drawn
# (Debuff LOST; Card.world_block_reason enforces the order). The curse
# stops, and lifts, when the Minotaur dies.
const LABYRINTH_LOST_EVERY := 25
const LABYRINTH_LOST_TEMPO := 15

func _setup_labyrinth() -> void:
	_labyrinth_tempo = 0
	if _boss_cleared("labyrinth"):
		add_battle_log("The Labyrinth is still — the Minotaur's fires are out.", Color(1.0, 0.7, 0.45))
		return
	_spawn_lair_unit(Enemy.EnemyType.INFLAMED_MINOTAUR, dungeon_manager.labyrinth_minotaur_cell)
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("The Labyrinth. The passages close behind you; something is burning at its heart.", Color(1.0, 0.7, 0.45))

# ---- Thanatos's Hall: the bottom of Thanatos Closet ----
# Death waits on his dais at the east end, between two rows of pillars
# (DungeonManager._generate_thanatos_hall_layout); his kit is on the Enemy
# (Reap, Death Bolt, Raise the Dead). First pass: he wears the Corrupted
# Archangel until his own art is made.
func _setup_thanatos_hall() -> void:
	if _boss_cleared("thanatoshall"):
		add_battle_log("The hall is empty. Death has gone elsewhere — for now.", Color(0.7, 0.95, 0.75))
		return
	_spawn_lair_unit(Enemy.EnemyType.THANATOS, dungeon_manager.thanatos_cell)
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("Thanatos's Hall. The door seals behind you. At the far end, Death turns to look.", Color(0.7, 0.95, 0.75))

func _labyrinth_minotaur() -> Enemy:
	for e in enemy_spawner.get_living_enemies():
		if e.enemy_type == Enemy.EnemyType.INFLAMED_MINOTAUR:
			return e
	return null

func _tick_labyrinth(amount: int) -> void:
	## The maze's clock: while the Minotaur lives, every 25 raw tempo in the
	## room casts Lost in the Labyrinth on every living player.
	if not boss_room_mode or DungeonManager.boss_room_key(current_interior_id) != "labyrinth":
		return
	if _labyrinth_minotaur() == null:
		return
	_labyrinth_tempo += amount
	while _labyrinth_tempo >= LABYRINTH_LOST_EVERY:
		_labyrinth_tempo -= LABYRINTH_LOST_EVERY
		_cast_lost_in_labyrinth()

func _cast_lost_in_labyrinth() -> void:
	for p in _all_players():
		if not is_instance_valid(p):
			continue
		var pdm = p.get_debuff_manager()
		if pdm:
			pdm.apply_debuff(Debuff.create(Debuff.DebuffType.LOST, 0, LABYRINTH_LOST_TEMPO))
	# The hand is dealt again in a random order; the curse's order is whatever
	# comes up (hexes and locks belong to their cards, so they follow them).
	deck_manager.scramble_hand()
	add_battle_log("Lost in the Labyrinth! Your hand is scrambled — play it left to right. No draws for %d tempo." % LABYRINTH_LOST_TEMPO, Color(1.0, 0.65, 0.3))

func _lift_lost_in_labyrinth() -> void:
	## The Minotaur is dead: the maze lets go of everyone at once.
	var lifted := false
	for p in _all_players():
		if not is_instance_valid(p):
			continue
		var pdm = p.get_debuff_manager()
		if pdm and pdm.is_lost():
			pdm.remove_debuff(Debuff.DebuffType.LOST)
			lifted = true
	if lifted:
		add_battle_log("The Labyrinth's hold breaks.", Color(1.0, 0.8, 0.5))
	_sync_labyrinth_lost()

func _sync_labyrinth_lost() -> void:
	## Keep Card's Lost-in-the-Labyrinth statics in step with the active
	## player: whether the curse holds, and which card is next in line (the
	## leftmost card that is not a pure instant and is not otherwise barred —
	## jailed, Locked, or blocked by the world — so a dead card at the front
	## never traps the whole hand). A change in whether the curse holds
	## re-renders the hand, since the curse lays it out in order.
	var dm := player.get_debuff_manager() if player and is_instance_valid(player) else null
	var lost := _apply_labyrinth_statics(dm)
	if lost != _labyrinth_lost_shown and deck_manager:
		_on_hand_updated()  # sets _labyrinth_lost_shown

func _apply_labyrinth_statics(dm) -> bool:
	## Point Card's Lost-in-the-Labyrinth statics at the active player's state;
	## returns whether the curse holds.
	var lost: bool = dm != null and dm.has_method("is_lost") and dm.is_lost()
	var next: Card = null
	if lost and deck_manager:
		for i in range(deck_manager.hand.size()):
			var c: Card = deck_manager.hand[i]
			if c.card_type == Card.CardType.REACTION or c.is_jailed() or c._own_world_block_reason() != "" \
					or dm.is_card_locked(i):
				continue
			next = c
			break
	Card.labyrinth_lost = lost
	Card.labyrinth_next_card = next
	return lost

# ---- Act 2's guardian rooms: the Crucible, the Throne of Dis, the Breach ----
# Sealed rooms held by a band rather than one boss (DungeonManager.
# GUARDIAN_ROOMS): the layout says who stands where (guardian_placements);
# the room opens when the last of them falls (a demon's mimics and any
# structure do not count). At the Breach that also opens the way up.
const GUARDIAN_ROOM_LOGS := {
	"crucible": ["The Crucible. The door seals behind you; two ifrits rise from the fire.",
		"The Crucible's fires sink — its ifrits are gone."],
	"throne": ["The Throne of Dis. The doors close; the court of Dis turns to look.",
		"The Throne of Dis stands empty — its court is fallen."],
	"breach": ["The Breach. The way back down seals; its wardens bar the way up.",
		"The Breach stands open — its wardens are fallen."],
	# Act 3, the corrupted Heaven (2026-11-09).
	"altar": ["The Desecrated Altar. The doors close; a djinn turns on the altar.",
		"The Desecrated Altar is still — its keepers are fallen."],
	"font": ["The Sickened Font. The hedges close behind you; its keepers rise from the bog.",
		"The Sickened Font lies quiet — its keepers are fallen."],
	"belfry": ["The Belfry. The stair seals below you; something waits where the bells hung.",
		"The Belfry stands empty — its keepers are fallen."],
	"rent": ["The Rent. The way back seals; its wardens stand at the tear.",
		"The Rent lies open — its wardens are fallen."],
	# Act 4, the Earth returned to (2026-11-09).
	"green": ["The Blighted Green. The hedges close behind you; its keepers turn from the burning well.",
		"The Blighted Green lies quiet — its keepers are fallen."],
	"hellmouth": ["The Hellmouth. The way back seals; Hell's keepers rise from the fire.",
		"The Hellmouth's fires sink — its keepers are fallen."],
	"reliquary": ["The Fallen Reliquary. The doors close; a djinn turns on the relic.",
		"The Fallen Reliquary is still — its keepers are fallen."],
	# The Confluence's final boss is [TBD] (STORY.md section 4): its guard
	# holds the chamber, and the dais's last keepers stand in for the boss
	# (DAIS_KEEPER_LOGS) until the designer names it.
	"confluence": ["The Confluence. The stair seals below you; its guard stands before the empty dais.",
		"The Confluence lies quiet — its keepers are fallen. The dais stands empty."],
}
## The Confluence's second rank (designer, 2026-12-21: "final boss
## stand-in"): said when the dais's keepers take the dais, and when the last
## of them falls — the end of the road as it is built.
const DAIS_KEEPER_LOGS := [
	"The guard is fallen — and the dais is empty no longer. A wyvern drops onto it; an ifrit rises from the fire, a djinn from the fallen light.",
	"The last keepers of the Confluence are fallen. The three planes lie quiet, and the road through the four Acts is walked to its end.",
]
var _dais_keepers_risen := false

func _setup_guardian_room() -> void:
	var key := DungeonManager.boss_room_key(current_interior_id)
	var logs: Array = GUARDIAN_ROOM_LOGS.get(key, ["", ""])
	if _boss_cleared(key):
		add_battle_log(logs[1], Color(1.0, 0.75, 0.55))
		return
	_dais_keepers_risen = false
	for g in dungeon_manager.guardian_placements:
		_spawn_lair_unit(g["type"], g["cell"])
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log(logs[0], Color(1.0, 0.65, 0.45))

## The Confluence only: when the last of the gauntlet falls, the dais's
## keepers take the dais (once a visit). True when they did — the room stays
## sealed until they fall too.
func _raise_dais_keepers() -> bool:
	if _dais_keepers_risen or DungeonManager.boss_room_key(current_interior_id) != "confluence" \
			or dungeon_manager.confluence_dais_placements.is_empty():
		return false
	_dais_keepers_risen = true
	for g in dungeon_manager.confluence_dais_placements:
		_spawn_lair_unit(g["type"], g["cell"])
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log(DAIS_KEEPER_LOGS[0], Color(1.0, 0.65, 0.45))
	return true

## Whether `dying` was the last guardian standing (mimics and structures
## aside).
func _guardians_fallen(dying: Enemy) -> bool:
	if dying.is_mimic or dying.is_structure:
		return false
	for e in enemy_spawner.get_living_enemies():
		if e == dying or e.is_mimic or e.is_structure:
			continue
		return false
	return true

# ---- Hell's Gate: Cerberus and the door ----
# The objective is the door (150 HP; seals itself for 10 tempo at 75/50/33%),
# not the hound. When it breaks, the way down opens where it stood and the
# way back opens too. Cerberus is simply very hard (see Enemy: Guardian of
# Death, Deathyard Dog, Roar, Venom Tail); the door is his ally, so its
# drop below half feeds his Guardian of Death.

func _setup_hellgate() -> void:
	if _boss_cleared("hellgate"):
		add_battle_log("Hell's Gate stands broken — the way down is open.", Color(1.0, 0.6, 0.5))
		return
	_spawn_lair_unit(Enemy.EnemyType.HELL_DOOR, dungeon_manager.hellgate_door_cell)
	_spawn_lair_unit(Enemy.EnemyType.CERBERUS, dungeon_manager.hellgate_cerberus_cell)
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("Hell's Gate. Cerberus guards the door; break it to get through.", Color(1.0, 0.6, 0.5))

func _setup_rat_king_lair() -> void:
	_rat_nests.clear()
	if _boss_cleared("ratking"):
		add_battle_log("The Rat King's Lair lies empty — the king is dead.", Color(0.8, 0.8, 0.95))
		return
	var placements: Dictionary = dungeon_manager.rat_king_placements
	# The nests first, so the king can be pointed at them.
	for n in dungeon_manager.rat_nests:
		var nest := _spawn_lair_unit(Enemy.EnemyType.RAT_NEST, n["cell"])
		if nest:
			nest.nest_heal_pct = n["heal_pct"]
			nest.nest_label = n["label"]
			nest.nest_perch = n["perch"]
			nest.nest_perch_approach = n.get("approach", Vector2i(-1, -1))
			_rat_nests.append(nest)
	var king := _spawn_lair_unit(Enemy.EnemyType.RAT_KING, placements["king"])
	if king:
		king.nest_provider = Callable(self, "_living_rat_nests")
	for cell in placements["rats"]:
		_spawn_lair_unit(Enemy.EnemyType.WERERAT, cell)
	for cell in placements["archers"]:
		_spawn_lair_unit(Enemy.EnemyType.ARCHER_RAT, cell)
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("The Rat King's Lair. The door seals behind you.", Color(1.0, 0.75, 0.6))

func _spawn_lair_unit(type: Enemy.EnemyType, cell: Vector2i) -> Enemy:
	var used: Array[Vector2i] = []
	for e in enemy_spawner.get_living_enemies():
		used.append(grid_manager.world_to_grid(e.position))
	used.append(grid_manager.world_to_grid(player.position))
	cell = _find_valid_spawn_cell(cell, used)
	var world := grid_manager.grid_to_world(cell)
	world.y = dungeon_manager.get_elevation_world_y(cell)
	return enemy_spawner.spawn_enemy(type, world)

func _living_rat_nests() -> Array:
	## The nests still standing (the king picks among the untouched ones).
	var out: Array = []
	for n in _rat_nests:
		if is_instance_valid(n) and n.is_alive():
			out.append(n)
	return out

func _check_rat_nest_step(cell: Vector2i) -> void:
	## Treading on a nest disturbs it: its Archer Rat leaves and walks up to
	## the top of the nest's cliff, where it holds the high ground.
	if not boss_room_mode:
		return
	for nest in _rat_nests:
		if not is_instance_valid(nest) or not nest.is_alive() or nest.nest_archer_released:
			continue
		if grid_manager.world_to_grid(nest.position) != cell:
			continue
		nest.nest_archer_released = true
		var archer := _spawn_lair_unit(Enemy.EnemyType.ARCHER_RAT, cell)
		if archer:
			archer.perch_cell = nest.nest_perch
			archer.perch_approach = nest.nest_perch_approach
			archer.enemy_name = "Nest Archer"
			archer.update_name_display()
		_sync_dungeon_blocked_tiles()
		_sync_occupied_tiles()
		_refresh_unit_tracker()
		add_battle_log("An Archer Rat bursts from the %s nest and scrambles for the high ground!" % nest.nest_label, Color(1.0, 0.6, 0.45))

func _open_boss_room_exit() -> void:
	if DungeonManager.boss_room_key(current_interior_id) == "hellgate":
		dungeon_manager._place_hell_descent()
		add_battle_log("Hell's Door breaks. The way down lies open — and the way back.", Color(1.0, 0.7, 0.5))
	if DungeonManager.boss_room_key(current_interior_id) == "breach" and dungeon_manager.get_site_by_id("ascend") < 0:
		dungeon_manager._place_breach_ascent()
		add_battle_log("The Breach's wardens are fallen. The way up lies open — and the way back down.", Color(1.0, 0.92, 0.75))
	if DungeonManager.boss_room_key(current_interior_id) == "rent" and dungeon_manager.get_site_by_id("descend") < 0:
		dungeon_manager._place_rent_descent()
		add_battle_log("The Rent's wardens are fallen. The way down lies open — and the way back.", Color(0.9, 0.8, 1.0))
	if dungeon_manager.get_site_by_id("exit") >= 0:
		return
	dungeon_manager._place_exit_site()
	if DungeonManager.boss_room_key(current_interior_id) == "labyrinth":
		add_battle_log("The Minotaur falls. The passages open — the way out lies back the way you came.", Color(1.0, 0.8, 0.5))
	elif not DungeonManager.boss_room_key(current_interior_id) in ["hellgate", "breach", "rent"]:
		if DungeonManager.boss_room_key(current_interior_id) == "confluence":
			add_battle_log(DAIS_KEEPER_LOGS[1], Color(1.0, 0.9, 0.7))
		add_battle_log("The way out opens.", Color(0.7, 1.0, 0.7))

# ---- The Boneyard: the Bone Dragon, twelve gravestones, three grave diggers ----
# The dragon regenerates 1 health a cycle per standing gravestone (never
# fades). Breaking a stone (10 HP) lowers it, but a grave digger (20 HP)
# walks out of the crypt to the broken stone, takes 8 tempo to set it back
# to full, and is gone. Three diggers, one out at a time. The Necromancer
# prelude that is meant to leave these stones behind is not built yet (the
# designer has not settled it); the yard opens in its post-prelude state.

func _setup_boneyard() -> void:
	_gravestones.clear()
	_grave_diggers_left = 0
	_active_digger = null
	if _boss_cleared("boneyard"):
		add_battle_log("The Boneyard is quiet — the dragon's bones lie still.", Color(0.8, 0.8, 0.95))
		return
	for cell in dungeon_manager.gravestone_cells:
		_gravestones.append({"cell": cell, "enemy": _spawn_gravestone(cell)})
	var dragon := _spawn_lair_unit(Enemy.EnemyType.BONE_DRAGON, dungeon_manager.boneyard_dragon_cell)
	if dragon:
		dragon.gravestone_provider = Callable(self, "_standing_gravestones")
	_grave_diggers_left = 3
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("The Boneyard. The gate shuts behind you; twelve stones feed the dragon.", Color(0.75, 1.0, 0.8))

func _spawn_gravestone(cell: Vector2i) -> Enemy:
	var stone := _spawn_lair_unit(Enemy.EnemyType.GRAVESTONE, cell)
	if stone:
		stone.died.connect(_on_gravestone_destroyed)
	return stone

func _standing_gravestones() -> int:
	var n := 0
	for g in _gravestones:
		var e = g["enemy"]
		if e != null and is_instance_valid(e) and e.is_alive():
			n += 1
	return n

func _broken_gravestones() -> Array:
	var out: Array = []
	for g in _gravestones:
		var e = g["enemy"]
		if e == null or not is_instance_valid(e) or not e.is_alive():
			out.append(g)
	return out

func _on_gravestone_destroyed(stone: Enemy) -> void:
	for g in _gravestones:
		if g["enemy"] == stone:
			g["enemy"] = null
	add_battle_log("A gravestone breaks. The dragon's regen falls to %d." % _standing_gravestones(), Color(0.85, 0.95, 0.85))
	call_deferred("_maybe_send_grave_digger")

func _maybe_send_grave_digger() -> void:
	## One digger at a time, three in all: whenever a stone lies broken and
	## no digger is out, the next one walks out of the crypt to it.
	if not boss_room_mode or _grave_diggers_left <= 0:
		return
	if _active_digger != null and is_instance_valid(_active_digger) and _active_digger.is_alive():
		return
	var dragon_alive := false
	for e in enemy_spawner.get_living_enemies():
		if e.enemy_type == Enemy.EnemyType.BONE_DRAGON:
			dragon_alive = true
	if not dragon_alive:
		return
	var broken := _broken_gravestones()
	if broken.is_empty():
		return
	var crypt: Vector2i = dungeon_manager.boneyard_crypt_cell
	# The nearest broken stone to the crypt door.
	var target: Dictionary = broken[0]
	for g in broken:
		if (g["cell"] - crypt).length() < (target["cell"] - crypt).length():
			target = g
	var digger := _spawn_lair_unit(Enemy.EnemyType.GRAVE_DIGGER, crypt)
	if digger == null:
		return
	digger.repair_cell = target["cell"]
	digger.repair_handler = Callable(self, "_on_grave_repaired")
	_active_digger = digger
	_grave_diggers_left -= 1
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_refresh_unit_tracker()
	add_battle_log("A grave digger comes out of the crypt. (%d left)" % _grave_diggers_left, Color(1.0, 0.85, 0.6))

func _on_grave_repaired(digger: Enemy) -> void:
	## The digger's 8 tempo are up: the stone stands again at full health,
	## and the digger is gone (no kill, no loot).
	var cell: Vector2i = digger.repair_cell
	for g in _gravestones:
		if g["cell"] == cell and (g["enemy"] == null or not is_instance_valid(g["enemy"]) or not g["enemy"].is_alive()):
			g["enemy"] = _spawn_gravestone(cell)
			add_battle_log("The gravestone stands again. The dragon's regen rises to %d." % _standing_gravestones(), Color(1.0, 0.8, 0.6))
	if _active_digger == digger:
		_active_digger = null
	enemy_spawner.despawn_enemy(digger)
	_sync_dungeon_blocked_tiles()
	_sync_occupied_tiles()
	_refresh_unit_tracker()
	call_deferred("_maybe_send_grave_digger")

func _collect_carried_statuses() -> Dictionary:
	var bm := player.get_buff_manager()
	var dm := player.get_debuff_manager()
	return {
		"buffs": bm.buffs.duplicate() if bm else [],
		"debuffs": dm.debuffs.duplicate() if dm else [],
	}

func _restore_carried_statuses() -> void:
	## Put the effects handed over by _enter_interior back on the player, as
	## they were (no re-application: no amps, no refresh, no stacking).
	if carried_statuses.is_empty():
		return
	var bm := player.get_buff_manager()
	var dm := player.get_debuff_manager()
	if bm:
		for b in carried_statuses.get("buffs", []):
			if b is Buff and not bm.buffs.has(b):
				bm.buffs.append(b)
		bm._recompute_might()
		bm.buffs_changed.emit()
	if dm:
		for d in carried_statuses.get("debuffs", []):
			if d is Debuff and not dm.debuffs.has(d):
				dm.debuffs.append(d)
		dm.debuffs_changed.emit()
	var carried: int = carried_statuses.get("buffs", []).size() + carried_statuses.get("debuffs", []).size()
	carried_statuses = {}
	if carried > 0:
		print("[MAIN] Carried %d status effect(s) into %s" % [carried, current_interior_id])

func _spawn_dojo_ally(cell: Vector2i) -> void:
	## An ally dummy is a real Player (so every self/ally card, heal, buff and
	## armor path treats it as one) wearing the NPC dog sheet, parked on its
	## tile. It never moves, never acts, and refills when it drops to 0.
	var ally = load("res://scenes/character/player.tscn").instantiate()
	ally.name = "DojoAlly%d" % _dojo_allies.size()
	add_child(ally)
	ally.set_grid_manager(grid_manager)
	ally.ground_y_provider = Callable(self, "_desired_ground_y")
	var data := CharacterData.new()
	data.character_name = "Ally Dummy"
	data.base_character = "Dog"
	data.base_health = 500
	data.base_mana = 100
	ally.initialize_character(data)
	var world := grid_manager.grid_to_world(cell)
	world.y = dungeon_manager.get_elevation_world_y(cell)
	ally.position = world
	ally.target_position = world
	_dojo_allies.append(ally)

	# Numbers float over the dog exactly as they do over the player.
	var stats = ally.get_stats()
	stats.health_damage_taken.connect(ally.spawn_damage_number)
	stats.healed.connect(ally.spawn_heal_number)
	# The dog is an ally: Cover and Psionic Flow (guard) answer its wounds.
	stats.damage_taken.connect(_on_ally_damage_taken.bind(ally))

	# Health / armor readout over its head; a lethal hit refills it.
	var readout := Label3D.new()
	readout.name = "DummyReadout"
	readout.font_size = 14
	readout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	readout.no_depth_test = true
	readout.modulate = Color(0.75, 0.85, 1.0)
	readout.outline_size = 6
	readout.position = Vector3(0, 1.6, 0)
	WorldText.crisp(readout)
	ally.add_child(readout)
	var refresh := func():
		if stats.current_health <= 0:
			stats.current_health = stats.max_health
			stats.health_changed.emit(stats.current_health, stats.max_health)
		readout.text = "Ally Dummy\nHP %d/%d   ARM %d" % [stats.current_health, stats.max_health, stats.get_total_armor()]
	stats.health_changed.connect(func(_c, _m): refresh.call())
	stats.armor_changed.connect(func(_a): refresh.call())
	refresh.call()

func _build_dojo_side_marker(cells: Array, text: String, color: Color) -> void:
	## A tinted floor plate under each side's dummies and a title above them.
	var root := Node3D.new()
	root.name = "DojoSide_" + text.replace(" ", "_")
	add_child(root)
	var sum := Vector3.ZERO
	for cell in cells:
		var p := grid_manager.grid_to_world(cell)
		sum += p
		var plate := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(1.6, 0.02, 1.6)
		plate.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color.r, color.g, color.b, 0.35)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		plate.material_override = mat
		plate.position = Vector3(p.x, 0.02, p.z)
		root.add_child(plate)
	var center := sum / float(maxi(1, cells.size()))
	var title := Label3D.new()
	title.text = text
	title.font_size = 30
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.modulate = color
	title.outline_size = 10
	title.position = Vector3(center.x, 2.6, center.z)
	WorldText.crisp(title)
	root.add_child(title)

func _setup_dojo_reset_button() -> void:
	## Reset sits beside Wait, at the end of the attack row.
	var row := _action_vbox.get_node_or_null("AttackRow") if _action_vbox else null
	if row == null:
		return
	var btn := Button.new()
	btn.name = "DojoResetButton"
	btn.text = "Reset"
	btn.custom_minimum_size = Vector2(0, 34)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn.tooltip_text = "Dojo: full health, mana and armor, buffs and debuffs cleared, tempo back to 0, the hand you walked in with, dummies restored"
	btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	btn.pressed.connect(_dojo_reset)
	row.add_child(btn)

func _dojo_reset() -> void:
	if not dojo_mode:
		return
	var stats := player.get_stats()
	# Cards first: maintained cards give their reserved mana back.
	deck_manager.break_all_maintained_cards()
	deck_manager.restore_deck_state(_dojo_entry_deck_state.duplicate(true))
	var inv := player.get_inventory()
	if inv:
		inv.apply_equipped_item_card_effects()
		inv.relink_slotted_cards(deck_manager)
	_on_hand_updated()
	update_deck_info()
	_maintained_list.refresh()
	# The character: clean slate.
	_dojo_reset_unit(player)
	stats.current_attack_counter = 0
	# The clock.
	tempo_manager.initialize(stats)
	draw_timer.reset()
	_update_tick_bar(0, 0, 0, "")
	update_tempo_display()
	# The dummies: fresh chickens, refilled dogs.
	enemy_spawner.clear_enemies()
	for cell in dungeon_manager.DOJO_DUMMY_CELLS["enemy"]:
		_spawn_dojo_dummy(cell)
	for ally in _dojo_allies:
		if is_instance_valid(ally):
			_dojo_reset_unit(ally)
	_sync_dungeon_blocked_tiles()
	_update_enemy_count()
	_refresh_unit_tracker()
	add_battle_log("Dojo reset.", Color(1.0, 0.85, 0.3))

func _dojo_reset_unit(unit: Player) -> void:
	var stats := unit.get_stats()
	var bm := unit.get_buff_manager()
	if bm:
		for buff in bm.buffs.duplicate():
			bm.remove_buff(buff.buff_type)
	var dm := unit.get_debuff_manager()
	if dm:
		dm.clear_all_debuffs()
	stats.current_armor = 0
	stats.unerring_armor = 0
	stats.current_health = stats.max_health
	stats.current_mana = float(stats.get_available_max_mana())
	stats.health_changed.emit(stats.current_health, stats.max_health)
	stats.mana_changed.emit(stats.current_mana, stats.max_mana)
	stats.unerring_changed.emit(0, stats.get_unerring_cap())
	stats.armor_changed.emit(stats.current_armor)

func _setup_dojo_bar_dragging() -> void:
	## Click or drag along the HP / mana bar to set the value — for testing
	## Determination thresholds, low-HP reactions, mana-gated effects.
	for pair in [[_hp_bar, "hp"], [_mana_bar, "mana"]]:
		var bar: Range = pair[0]
		if bar == null:
			continue
		bar.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		bar.tooltip_text = "Dojo: click or drag to set"
		bar.gui_input.connect(_on_dojo_bar_input.bind(bar, pair[1]))

func _on_dojo_bar_input(event: InputEvent, bar: Range, which: String) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dojo_bar_drag = which
			_dojo_apply_bar_drag(bar, which, event.position)
		else:
			_dojo_bar_drag = ""
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dojo_bar_drag == which:
		_dojo_apply_bar_drag(bar, which, event.position)
		get_viewport().set_input_as_handled()

func _dojo_apply_bar_drag(bar: Range, which: String, local_pos: Vector2) -> void:
	var ratio: float = clampf(local_pos.x / maxf(1.0, bar.size.x), 0.0, 1.0)
	var stats := player.get_stats()
	match which:
		"hp":
			# Never to 0: that is a death, not a test.
			stats.current_health = clampi(roundi(ratio * stats.max_health), 1, stats.max_health)
			stats.health_changed.emit(stats.current_health, stats.max_health)
		"mana":
			stats.current_mana = clampf(ratio * stats.max_mana, 0.0, float(stats.get_available_max_mana()))
			stats.mana_changed.emit(stats.current_mana, stats.max_mana)
	# Determination reads the live resource percent; card faces print
	# stat-adjusted numbers, so re-render them for the new state.
	_refresh_hand_card_values()

func _dojo_blocks_progression() -> bool:
	## The skill tree and sphere grid are read-only in the dojo: spending here
	## would be undone on exit and desync the panel from the character.
	if not dojo_mode:
		return false
	add_battle_log("The skill tree and sphere grid are locked in the dojo — spend points out in the world or in town.", Color(0.8, 0.6, 0.6))
	return true

#endregion
