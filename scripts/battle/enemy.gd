class_name Enemy
extends CharacterBody3D

## Enemy with per-species skills, tempo-driven action selection, and visual tempo bar.
## Each enemy chooses ONE action at the start of its turn. Global tempo accumulates on
## the enemy's personal counter. When it reaches the chosen action's tempo cost, the
## action fires, the counter resets, and a new action is chosen.

signal damaged(amount: int)
signal died(enemy: Enemy)
signal turn_completed  # Kept for compat
signal debuff_applied(enemy: Enemy, debuff_name: String, value: int)
signal debuff_expired(enemy: Enemy, debuff_name: String)
signal exposed(enemy: Enemy)
signal attacked_player(enemy: Enemy, victim)
signal attacking_player(enemy: Enemy, victim)  # about to hit `victim`: reactions that mitigate the blow fire here
signal barricade_attacked(enemy, cell: Vector2i)  # blocked: swings at a barricade toward its target
signal movement_completed(enemy: Enemy)

enum EnemyType { MINION, ELITE, BOSS, WERERAT, SKELETON, ARMORED_TROLL, ARCHER_RAT, HYDRA, FIRE_GOBLIN_SOLDIER, FIRE_GOBLIN_MAGE, FIRE_GOBLIN_SHAMAN,
	# Forest act
	GIANT_BEAVER, MINI_BEAR, LARGE_BEAR, WOLF, COYOTE, BUGBEAR, INFECTED_HUNTER, GIANT_HAWK, TREANT, ICE_MAGE, FIRE_MAGE, SPARK_MAGE, AIR_MAGE, EARTH_MAGE,
	# Graveyard act
	ZOMBIE, WEREWOLF, TREASURE_BUNNY, VAMPIRE, NECROMANCER, BONE_DRAGON, SPIRIT_COLLECTOR, GRAVE_TITAN, CRYPT_CRAWLER, SCREECHER, CONSUMED,
	# Sewer act
	SLUDGE, PIPE_CRAWLER, SEWER_CROC, RAT_KING, SWARM,
	# Mountains act (design mock-ups — stats & moves TBD)
	WEREGOAT, WYVERN, ROC, ICE_TROLL, SNOW_WRAITH, GRANITE_COLOSSUS, WHITE_MANTICORE, SABERTOOTH,
	# Underworld act (design mock-ups — stats & moves TBD)
	CERBERUS, SUCCUBUS, DEMON, IFRIT, MIND_EATER, SPECTER, MAGMA_SPIDER, PIT_FIEND, ASH_HARPY, INFLAMED_MINOTAUR,
	# Heavens act (design mock-ups — stats & moves TBD)
	CHERUB, DJINN, CORRUPTED_ARCHANGEL,
	# The Precious (ring pass 1): hostile hunters that appear in shadow form.
	# Appended at the tail — enum order is save-compat-sensitive.
	RING_WRAITH,
	# The dojo's training dummy: never acts, never wanders, never dies (a
	# lethal hit refills it). Appended at the tail for the same reason.
	DUMMY,
	# The Rat King's nests: a destructible structure (15 HP) that heals the
	# king when he reaches it and releases an Archer Rat when the player
	# steps on it. Never acts or moves. Tail-appended (save-compat).
	RAT_NEST,
	# The Boneyard: a gravestone (10 HP structure; every standing one feeds
	# the Bone Dragon's regen) and the grave digger who walks out to repair
	# a broken one (20 HP, 8 tempo of work, then gone). Tail-appended.
	GRAVESTONE, GRAVE_DIGGER,
	# Hell's Door: the gate Cerberus guards (a structure the player breaks
	# through; seals itself for 10 tempo at 75/50/33%). Tail-appended.
	HELL_DOOR,
	# Thanatos, death itself: the boss at the bottom of Thanatos Closet
	# (the Underworld, 2026-11-05). Tail-appended.
	THANATOS,
	# The five mages' totems (designer, 2026-11-06): each mage raises its
	# element's totem, a structure that pulses its element round it until it
	# is broken. Tail-appended.
	AIR_TOTEM, EARTH_TOTEM, LIGHTNING_TOTEM, FIRE_TOTEM, ICE_TOTEM }


## Intended player level for this type (EnemyDefs "intended_level") — the
## anchor for the level-gap XP falloff (PlayerStats.get_xp_multiplier) and
## passive_power_scale. 0 = no band (mock-ups, XP-less enemies). Raised to
## `band_floor` where the ground sets one (Act 4: every creature met on the
## corrupted Earth stands at Act 4's band, DungeonManager.spawn_band_floor).
func get_intended_level() -> int:
	var band := int(EnemyDefs.DEFS.get(EnemyType.keys()[enemy_type], {}).get("intended_level", 0))
	if band > 0 and band_floor > band:
		return band_floor
	return band

## The lowest band this enemy stands at, set by the spawner before
## initialize() from where it is met (0: its type's own band). Act 4's
## ground raises its whole host — the Earth's corrupted creatures, the
## Underworld's and Heaven's — above Act 3's (DungeonManager.ACT4_BAND).
var band_floor: int = 0

## Rebalance multipliers for the 15-point passive rework. The hand-tuned base
## stats were set against the old FLAT passives, whose values sat around the
## middle of the new rank tables. Under the rework a player near an enemy's
## intended level is WEAKER than that old baseline early (few passive points,
## low ranks) and considerably STRONGER late (a maxed lane tops the old flat
## values across the board: 8% lifesteal vs 5%, 11.5% resists vs 10%, 800%
## Swing vs 100%, ...). Level ~8 is the crossover where old flat power roughly
## equals the expected new rank, so enemies scale off their intended level:
## early enemies ease off slightly, later enemies grow into the player's
## compounding ranks. Band 0 (unbanded, e.g. Ring Wraith) is untouched.
static func passive_power_scale(band: int) -> Dictionary:
	if band <= 0:
		return {"hp": 1.0, "dmg": 1.0}
	return {
		"hp": clampf(1.0 + (band - 8) * 0.05, 0.9, 1.45),
		"dmg": clampf(1.0 + (band - 8) * 0.035, 0.9, 1.3),
	}

@export var enemy_name: String = "Enemy"
@export var enemy_type: EnemyType = EnemyType.MINION
@export var max_health: int = 30
@export var move_speed: float = 2.5   # Units per second
@export var attack_damage: int = 2
@export var attack_range: float = 1.5  # In world units (grid cells)
@export var aggro_range: float = 8.0   # In world units
@export var move_distance: float = 1.0 # Units per action (1 grid cell)
var xp_reward: int = 5                 # XP granted to player on kill

var current_health: int = 30
var _pps_dmg: float = 1.0  # Cached passive_power_scale damage multiplier (for hardcoded attack numbers)
var max_armor: int = 0
var current_armor: int = 0
var is_exposed: bool = false          # True once armor has been broken to 0
var exposed_cooldown_tempo: int = 0   # raw tempo before a break can Expose this enemy again (designer: 10 after every Exposed)
var last_hit_total: int = 0   # the last hit's damage to health and armor together
var last_player_hit_damage: int = 0   # Raw damage of the player's most recent hit (for on-expose passives)
var player_hit_modifier: Callable       # (enemy, amount) -> amount: skill-tree % mods on the player's direct hits (set by main)
var has_been_damaged: bool = false      # any damage from any source has landed (Surprise Opener's first-source check)
var last_hit_from_player: bool = false  # the most recent hit was the player's own (card, gauntlet skill, auto attack), not a tick or summon
var last_hit_direct: bool = false  # ...and from the player's own action (card, skill, auto attack), not a summon or zone tick
## Kill credit (designer, 2026-11-12: "have the game track that"): true when
## the blow that felled it was the players' side's — a card, an attack, a
## summon's hit passed as from_player, or a damage-over-time tick (Poison,
## Burn, Bleed, Shock, Choke: only the players put those on an enemy). False
## for a self-destruct, a fallen master or another enemy's blow. "When you
## kill an enemy" effects read it (Soul Consumption).
var kill_credit_player: bool = false
## Tempo since this enemy last carried out an action (an attack, a move, a
## cast): it climbs every tempo and returns to 0 when an action lands. A
## stunned or frozen enemy sits idle. The Tenderizer reads it.
var idle_tempo: int = 0
var _dot_tick_in_flight: bool = false
var killed_by_player: bool = false  # the killing blow was the player's (from_player) — not a self-destruct, a fallen master, or an enemy's own blow
var next_action_tempo_tax: int = 0      # Haunted Rebuke: the next action (sync or async) winds up this much longer
var bonus_damage_next_hit: int = 0    # Applied on the next take_damage call, then cleared
var premeditated_card_bonus: int = 0  # Premeditated: +15 onto the next card that targets this enemy
var target: Node3D = null
var is_moving: bool = false
var target_position: Vector3
var _move_path: Array[Vector3] = []  # Remaining tile-center waypoints for the current move
var is_dead: bool = false

# Ambient idling. An enemy with nobody in aggro range doesn't stand frozen at
# its spawn point: every few seconds it shuffles one tile within a short
# leash of home (a camp reads as alive from across the map). Once someone
# IS in range it stops pacing and turns to face them while it waits for its
# tempo action. Wander steps are cosmetic — no tempo, no turn bookkeeping —
# but they walk the real grid (walls, other enemies, pits all respected).
const WANDER_LEASH: int = 2               # max tiles from home, per axis
var _wandering: bool = false              # current glide is an idle shuffle
var _wander_timer: float = 2.0            # seconds until the next shuffle
var _home_cell: Vector2i = Vector2i(-9999, -9999)
var _last_seen_target: Node3D = null      # whoever the spawner last pointed us at

var grid_manager: GridManager
var dungeon_manager = null  # Set by main.gd for elevation lookups
var ground_y_provider: Callable = Callable()  # Set by main.gd: world_pos -> desired ground Y
var blocked_tiles: Array[Vector2i] = []  # Set by main.gd for barricade obstacles
var pillar_tiles: Array[Vector2i] = []   # Set by main.gd for rise pillars (traps enemy on top)
var occupied_tiles: Array[Vector2i] = [] # Set by main.gd: tiles occupied by other enemies
# Set by main.gd: () -> Array of Vector2i tiles held by players/summons right
# now (current tile + where their move ends). Queried live, so a route never
# finishes on a unit that stepped in after the route was planned.
var unit_cells_provider: Callable = Callable()

# Armor Break: set by card.execute() before attack, cleared after
var armor_break_incoming: bool = false

# Status effects applied by player cards (duration in tempo cycles, 1 cycle = 5 global tempo)
var taunt_target: Node3D = null
var taunt_tempo: int = 0       # Remaining tempo cycles for taunt
# Lowered Physical Defense (Mad Scientist, Defense→Poison): grouped stacks.
# Each application is its own group {percent, stacks, clock}; a group sheds
# one stack per STACK_TEMPO on its own clock, and the reduction in force is
# the HIGHEST percent among the groups that still hold a stack (the sheet's
# example: 4 stacks at 10% + 2 at 50% → 50% until those two run out, then 10%
# for what the first group has left).
var phys_defense_groups: Array = []
# The sheet's "a stack is 5 tempo": every stack-clocked status below sheds one
# stack per STACK_TEMPO of its OWN raw-tempo clock, never by use.
const STACK_TEMPO := 5
## Designer's rule: once Exposed triggers on a unit, that unit cannot be
## Exposed again for this many raw tempo — a break inside the window is just
## armor lost (no flag, no flash, no on-expose effects). Each enemy keeps its
## own clock; PlayerStats.EXPOSED_COOLDOWN mirrors it for the players.
const EXPOSED_COOLDOWN := 10
var attack_reduction: int = 0
# Wear Down (enemy side): the player's hits under Wear Down raise
# attack_reduction; the reduction holds for this many enemy ATTACKS (the
# sheet: 2), refreshed by every hit, spent by every swing.
var wear_down_attacks: int = 0
const WEAR_DOWN_ATTACKS := 2
# Slowed (enemy version): while any stack remains, each MOVEMENT ACTION costs
# extra tempo (+Debuff.SLOWED_TEMPO_PER_TILE - 1) regardless of how many tiles
# it covers — unlike the player, who pays per tile. Stacks fall on their own
# clock (one per STACK_TEMPO); moving never burns them.
var slow_stacks: int = 0
var slow_clock: int = 0
# Cursed (matches the player's): deals 20% less damage and takes 20% of the
# damage it deals as self-damage — both boosted by the player's Curse Amp /
# Curse Pain sphere nodes. Counts in raw tempo; applications add up.
var cursed_tempo: int = 0
var is_disarmed: bool = false   # Cannot attack when disarmed
var disarmed_tempo: int = 0    # Remaining raw tempo of disarm; applications add up
var is_marked: bool = false    # Takes extra damage from player attacks
var marked_tempo: int = 0      # Remaining tempo for mark
const MARKED_BONUS_PERCENT := 15  # Mark: the player's attacks deal +15% to a marked target
var is_silenced: bool = false  # Cannot cast spells/ranged special attacks when silenced
var silenced_tempo: int = 0    # Remaining tempo cycles for silence
var choke_dot_stacks: int = 0  # Choke: take choke_dot_damage per stack at the next cycle, then clear
var choke_dot_damage: int = 3  # Set at cast (Choke sets a flat 2)
var cold_stacks: int = 0       # Cold: +1 tempo on offensive actions per 10 stacks; performing one deals it stacks / 2 and sheds 15 (Debuff's Cold notes). No freeze at 5, no thaw
const COLD_THAW_PER_CYCLE := 3  # the old per-cycle thaw; unused since 2026-11-24
var is_frozen: bool = false    # Cannot act when frozen
var frozen_tempo: int = 0      # Remaining tempo for frozen
var is_stunned: bool = false   # Cannot act when stunned
var stun_tempo: int = 0        # Remaining tempo cycles for stun
var burn_stacks: int = 0       # Burn: every 2 tempo take stacks + 3 (+2 to armor), then 5 stacks are used; each stack is -0.5% to every resistance (Debuff's Burn and Poison notes)
var _dot_clock: int = 0        # tempo banked toward the next Burn / Poison tick (Debuff.DOT_TICK_TEMPO); runs only while either is on
var cold_damage_next: int = 1  # Element Pollination: Cold's doubling tick while the Weaver maintain is up
var polymorph_tempo: int = 0   # Polymorph (Circe's Wand): cycles left as a pig — walk and basic melee only
var poison_stacks: int = 0     # Poison: every 2 tempo take X damage and lose 1; healing is cut 25% while poisoned
var shock_stacks: int = 0      # Shock: the stack Shock cards feed on; loses 1 per cycle. Its damage is dormant (shock_ticks_damage, shock_arcs)
const SHOCK_ARC_RANGE := 2
## Shock's arc to a second enemy, switched OFF (designer, 2026-11-22): Shock
## is now the stack that Shock cards feed on (appliers like Spark, pay-offs
## like God of Thunder), not splash damage. The arc itself is kept whole
## behind this switch — set it true to bring back "arcs the same damage to
## the nearest other enemy within SHOCK_ARC_RANGE".
static var shock_arcs: bool = false
## Shock's own per-cycle damage on the enemy carrying it, also switched OFF
## (designer, 2026-11-24: "not sure I want it to do that"). Dormant, not
## removed — set it true and a shocked enemy takes its stacks each cycle
## again (and, with shock_arcs, arcs them). The stacks still fall by 1 a cycle.
static var shock_ticks_damage: bool = false
var bleed_stacks: int = 0      # Bleed: 1 damage per tile moved; each damage removes a stack
var vulnerable_stacks: int = 0   # Vulnerable: every player hit lands +30% while a stack remains; stacks fall on their own clock
var vulnerable_clock: int = 0
var weaken_stacks: int = 0       # Weaken: deals -30% damage while a stack remains; stacks fall on their own clock
var weaken_clock: int = 0
var rooted_tempo: int = 0        # Rooted (Gravity Gauntlets): cannot move, can still attack/cast; applications add up
# sheet: "Disarm — skips its next attack for 5 tempo per stack". The old
# attack-skip counter is gone: a "disarm_attacks" application now adds
# DISARM_TEMPO_PER_STACK tempo of ordinary Disarm per stack. The field stays
# (always 0) so Misery / Release Tension / count_debuff_kinds keep reading.
var disarmed_attacks: int = 0
const DISARM_TEMPO_PER_STACK := 5
var narashimha_tempo: int = 0    # Narashimha (Mane of Narashimha): cycles the heal cap holds for
var narashimha_heal_cap: int = -1  # health ceiling while active — the NMnB damage cannot be healed back (-1 = unset)
# Ranged pass (Cupids Bow / Bow of Arash)
var ignores_invisibility: bool = false  # Ring wraiths: act even when the player is invisible/shadow-formed
var fear_source: Node3D = null   # Feared (Lead arrow): run AWAY from this node while it lasts
var fear_tempo: int = 0          # Remaining tempo cycles for fear
var cupid_golden: bool = false   # Struck by Cupids golden arrow — half the tree condition
var cupid_lead: bool = false     # Struck by Cupids lead arrow — the other half
var tree_tempo: int = 0          # Tree form (Cupids Bow): raw TEMPO remaining; cannot act, keeps all buffs/debuffs
var tree_regen_ticks: int = 0    # Tree form: heals 3 on each of its first 3 tempo
var zone_weakened: bool = false  # Standing in a Territorial Mark: -30% damage, no stack consumed; refreshed per tick by main
var void_resistance_percent: float = 0.0  # Mane aura: take this % extra player damage (refreshed each cycle)
# Per-type damage resistances: DamageTypes.Type -> percent reduction. Empty by
# default (no enemy resists anything yet); Blue Robe's adaptive damage type
# reads this table via get_lowest_resistance_type().
var damage_resistances: Dictionary = {}

## The damage type this enemy resists LEAST. Fire is checked first, so ties
## break toward fire (Blue Robe's ruling: "fire is always the first check").
func get_lowest_resistance_type() -> int:
	var order: Array = [DamageTypes.Type.FIRE, DamageTypes.Type.PHYSICAL,
		DamageTypes.Type.LIGHTNING, DamageTypes.Type.POISON, DamageTypes.Type.ICE,
		DamageTypes.Type.WIND, DamageTypes.Type.EARTH]
	var best: int = DamageTypes.Type.FIRE
	var best_val: float = INF
	for t in order:
		var v: float = float(damage_resistances.get(t, 0.0))
		if v < best_val:
			best_val = v
			best = t
	return best
var missing_life_damage_rate: float = 0.0  # Jordan 1s: +rate × missing-health% bonus player damage
var missing_life_threshold: int = 0        # Jordan 1s: only while below this health %
var invisible_to_players: Array = []  # Serial Killer: player nodes this enemy ignores

# Hydra: grows stronger with every hit it takes. After the 4th hit it gains bulk
# and unlocks its full-heal move.
var strength: int = 0
var hits_taken: int = 0

# --- Forest-act trait state ---
var damage_type: int = DamageTypes.Type.PHYSICAL  # Element this enemy's attacks deal
var immune_to_high_ground: bool = false           # Giant Hawk: ignores the player's high-ground bonus
var pack_attack_bonus: int = 0                     # Mini Bear: +damage gained when a packmate is hurt
var bleed_on_attack: int = 0                       # Large Bear: bleed stacks applied on hit
var armor_per_hit: int = 0                         # Earth Mage: armor gained whenever it is hit
var attack_burn: int = 0                           # Fire Mage: burn stacks applied on hit
var attack_shock: int = 0                          # Spark Mage: shock stacks applied on hit
var attack_blind_chance: float = 0.0               # Giant Hawk: chance to Blind on hit
var _beaver_followup: bool = false                 # Giant Beaver: chomp queues a Tail Whip
var _hook_recharge: int = 0                        # Infected Hunter: raw tempo until Hook is ready again (sheet: "starts charged" — 0 at spawn)
var _net_cooldown: int = 0                         # Infected Hunter: raw tempo until Net Throw is ready again (sheet: cooldown 8)
var _drops_to_all_fours: bool = false              # Large Bear: posture change below 20% HP (visual)
var hydra_heal_unlocked: bool = false
var hydra_hits_since_heal: int = 0  # Hydra: hits since her last Heal — the heads she has lost (HYDRA_HEADS)

# --- Elite first-pass trait state ---
var strengthen_stacks: int = 0        # Large Bear: +1 attack damage per stack (gained while Mini Bears watch)
var _bear_hide_toughened: bool = false  # Large Bear: 30% phys resist below 50% HP — never lost, even if healed
var _roar_cooldown: int = 0           # Large Bear: raw tempo until Roar is ready again
var _ww_last_target: Node3D = null    # Werewolf: ramping rhythm — same target speeds the next claw
var _ww_streak: int = 0
var _bat_form_charges: int = 2        # Vampire: bat-form escapes remaining (no way to recharge)
var _vamp_absorb_pending: bool = false  # Vampire: Absorb always casts right after bat form
# Vampire: one Absorb owed per Bat Form, in order — its base drain (20 for
# the first escape, 10 for the second), so two escapes before the first
# Absorb fires still get two Absorbs, the first for 20.
var _vamp_absorbs_owed: Array = []
var _necro_summons_alive: int = 0     # Necromancer: his Summon retinue (capped at 3 by the chooser)
var raised_by: Enemy = null           # the Necromancer whose Summon raised this one (its death costs him 10)
var necro_risen: bool = false         # a Skeleton risen from a corpse by a Necromancer: rises no further, echoes nothing
var _treant_thorn_accumulator: int = 0  # Treant: every 10 tempo, strips enemy thorns and heals
var _stinger_cooldown: int = 0        # White Manticore: raw tempo until Stinger is ready
var _talon_cooldown: int = 0          # Wyvern: raw tempo until Talon Grab is ready
var _minotaur_rush_pending: bool = false  # Inflamed Minotaur: Bull Rush queued 5-15 tempo after the leap
var _minotaur_leap_spaces: int = 0
var _minotaur_damage_taken: int = 0  # Inflamed Minotaur: damage from the player since his last leap (over 20 -> Labyrinth Leap)
var _wake_prev_cell: Vector2i = Vector2i(-9999, -9999)  # Inflamed Minotaur: fire-trail bookkeeping
var _treasure_bunny_tempo: int = 0            # Treasure Bunny: flees 3 cycles (15 tempo), then vanishes
var _crawler_attack_streak: int = 0       # Crypt Crawler: webs after 3 consecutive bites

#region TEMPO ACTION SYSTEM
# ============================================
# TEMPO ACTION SYSTEM
# ============================================

## Independent per-enemy tempo counter. Increments with global tempo.
var action_tempo_counter: int = 0
## The Archer Rat draws its string DRAW_TEMPO tempo before its shot fires
## (designer, 2026-10-31): the figure nocks, draws and holds at full draw
## until the shot. Set while the draw is shown for the current shot.
const DRAW_TEMPO := 2
var _bow_drawn := false

## Accumulator for tracking tempo cycles (used for status effect durations).
var _cycle_accumulator: int = 0

## All available actions for this enemy species.
## Each entry: { "name": String, "tempo_cost": int }
var actions: Array[Dictionary] = []

## Currently chosen action on the SYNC clock. The enemy commits to it and
## waits for tempo (see the keyword notes below).
var chosen_action: Dictionary = {}

## ---- Action keywords (full write-up: docs/ENEMY_ACTION_KEYWORDS.md) ----
## Optional keys on an action entry:
##   "async": true      Async — the action runs on its own clock. Firing it
##                      never resets any other clock. Sync (the default) is
##                      one shared clock, one action at a time; a Sync action
##                      may only START ticking on a tempo where no Async clock
##                      is mid-count (right after every Async action fired).
##   "channel": N       Channel — the last N tempo of the action are spent
##                      channeling: the enemy cannot move or act, and every
##                      other clock pauses. N >= tempo_cost is a stand-alone
##                      channel with no wind-up. Default: Immediate.
##   "disrupt": N       Disruptable — taking N damage while the action counts
##                      (or channels) restarts its clock from 0. Default:
##                      Non-interruptible.
##   "trigger": "evt"   Trigger — fires on the event instead of a clock. Events:
##                      "damaged", "exposed", "ally_died", "half_health".
##   "label": "Name"    Display name (defaults to name.capitalize()).
signal action_fired(enemy: Enemy, action_name: String)
## An attack swing began on the figure and runs this many seconds: Main
## holds the tick clock for it (TempoManager.hold_for, the swing hold).
signal swing_started(enemy: Enemy, seconds: float)
## The action that action_fired announced has run (its sync effects are in);
## the battle log closes its line here.
signal action_finished(enemy: Enemy)
## A blow landed on `victim` (the player, the partner, a summon): `damage`
## as swung, `health_lost` what got past armor. The battle log reads it.
signal hit_landed(enemy: Enemy, victim: Node, attack_name: String, damage: int, health_lost: int)
## The display name of the action now running (Enemy.action_label), for the log.
var last_action_label: String = ""
signal channel_broken(enemy: Enemy, action_name: String)  # a Channel collapsed (disrupted)
var _async_counters: Dictionary = {}     # action name -> tempo counted on its own clock
var _async_gap: bool = true              # true when no Async clock was mid-count at the end of the last tempo
var _channel_action: Dictionary = {}     # the action being channeled ({} = none)
var _channel_remaining: int = 0          # channel tempo left before it resolves
var _channel_kind: String = ""           # "sync" / "async" / "trigger": whose clock the channel came from
var _action_damage: Dictionary = {}      # action name -> damage taken since its clock started (Disruptable)

## Sword Breaker: tempo added to this enemy's NEXT melee attack, spent when that
## attack finally lands. Everything an enemy does from arm's length counts as a
## melee attack except the actions named here — repositioning, fleeing, healing,
## and the ranged/utility casts.
const NON_MELEE_ACTIONS := {
	"move": true, "hydra_move": true, "goblin_move": true, "scurry": true,
	"seek_nest": true, "nest_heal": true, "dig_walk": true, "repair": true, "cerberus_roar": true,
	"scurry_away": true, "get_into_range": true, "flee": true, "vanish": true,
	"hydra_heal": true, "treant_heal": true, "sear_wounds": true,
	"collect_soul": true, "summon_skeleton": true, "fire_wall": true, "raise_totem": true,
	"shoot": true, "ember": true, "dark_bolt": true, "frost_bolt": true, "death_bolt": true,
	"fire_bolt": true, "spark_bolt": true, "sludge_spit": true, "web": true,
	"hook": true, "net_throw": true, "breath_swarm": true, "screech": true, "gust": true,
	"roar": true, "absorb": true, "chain_lightning": true, "fire_breath": true, "breathe_on": true,
	"boulder_roll": true,
	# second pass (the enemy sheet)
	"goat_charge": true, "dive_bomb": true, "roc_retreat": true, "track": true,
	"snowball": true, "ice_blast": true, "mimic": true, "demon_cuff": true,
	"card_steal": true, "fire_web": true, "mind_slow": true, "mind_cuff": true,
	"spirit_spit": true, "specter_vanish": true, "mana_drain": true,
	"damaging_snap": true, "loves_arrow": true,
	# Act 1a (the enemy sheet): the Rat King's brood, the cobra's spray
	"infest": true, "venom_spray": true,
	"fire_bounce": true,
}
var next_melee_tempo_tax: int = 0

# Movement actions, for the debuffs that tax or scramble movement (Slowed,
# Inebriate) — mirrors how the same debuffs treat the player's moves.
## Bugbear's First Strike: +8 damage while it has not been hit yet.
const BUGBEAR_FIRST_STRIKE := 8

## The actions that are NOT offensive abilities: moving, healing, hiding,
## raising help, readying itself. Everything else an enemy does is one —
## Cold taxes it and bites the enemy for performing it (is_offensive_action).
const NON_OFFENSIVE_ACTIONS := {
	"move": true, "hydra_move": true, "goblin_move": true, "scurry": true,
	"scurry_away": true, "get_into_range": true, "flee": true, "roc_retreat": true,
	"fire_bounce": true, "seek_nest": true, "dig_walk": true, "track": true,
	"nest_heal": true, "hydra_heal": true, "treant_heal": true, "sear_wounds": true,
	"repair": true, "cerberus_roar": true, "vanish": true, "specter_vanish": true,
	"summon_skeleton": true, "raise_totem": true, "mimic": true,
}

static func is_offensive_action(action_name: String) -> bool:
	return action_name != "" and not NON_OFFENSIVE_ACTIONS.has(action_name)

const MOVEMENT_ACTIONS := {
	"move": true, "hydra_move": true, "goblin_move": true, "scurry": true,
	"scurry_away": true, "get_into_range": true, "flee": true, "roc_retreat": true,
	"fire_bounce": true,
}

## Armored Troll passive: accumulator for regeneration (heals 3 HP every 6 global tempo).
var regen_accumulator: int = 0

#endregion
#region TEMPO BAR VISUALS
# ============================================
# TEMPO BAR VISUALS
# ============================================

var _tempo_bar_bg: MeshInstance3D
var _tempo_bar_fg: MeshInstance3D
var _action_label: Label3D
var _tempo_bar_width: float = 0.85
var _health_bar_bg: MeshInstance3D
var _health_bar_fg: MeshInstance3D
var _health_bar_width: float = 0.85
var _status_z: float = HOVER_STATUS.z  # where the status badge row sits (set by _layout_head_up)
## Where the head-up bits sit under the plan camera (CameraView): "above
## the head" is north of the feet on screen, and 0.5 of height puts them
## nearer the camera than the body sprite so they draw over it.
# Head-up stack, bottom to top on screen: armor bar, health bar, tempo bar,
# then (hover only) the action word and the name; status badges on top.
const HOVER_ARMOR := Vector3(0, 0.5, -0.75 * CameraView.HEIGHT_ON_SCREEN)
const HOVER_HEALTH := Vector3(0, 0.5, -1.05 * CameraView.HEIGHT_ON_SCREEN)
const HOVER_TEMPO := Vector3(0, 0.5, -1.4 * CameraView.HEIGHT_ON_SCREEN)
const HOVER_ACTION := Vector3(0, 0.5, -1.75 * CameraView.HEIGHT_ON_SCREEN)
const HOVER_NAME := Vector3(0, 0.5, -2.05 * CameraView.HEIGHT_ON_SCREEN)
const HOVER_STATUS := Vector3(0, 0.5, -2.45 * CameraView.HEIGHT_ON_SCREEN)

# Armor bar visuals (gray bar below health, only for armored enemies)
var _armor_bar_sprite: Sprite3D
var _armor_label: Label3D
var _armor_bar_width: float = 0.6

# Damage preview label (shown when hovering with a card selected)
var _damage_preview_label: Label3D = null

# Sprite animation (replaces BoxMesh for enemies with sprite sheets)
var _enemy_sprite: Sprite3D = null
var _enemy_animator: CharacterAnimator = null
# Billboard sprite figure (play_action, flash, set_walking, …); null for
# types without a figure_kind, which keep the coloured box.
var _enemy_figure: SpriteEnemyFigure = null
var _action_map: Dictionary = {}

@onready var mesh: MeshInstance3D = $MeshInstance3D
@onready var health_label: Label3D = $HealthLabel
@onready var name_label: Label3D = $NameLabel
@onready var outline: MeshInstance3D = $Outline

func _ready() -> void:
	current_health = max_health
	target_position = position
	update_health_display()
	update_name_display()
	update_outline()

func initialize(type: EnemyType, gm: GridManager = null) -> void:
	enemy_type = type
	grid_manager = gm

	var def: Dictionary = EnemyDefs.DEFS.get(EnemyType.keys()[enemy_type], {})
	if def.is_empty() or def.get("mockup", false):
		# Design mock-ups (stats & moves TBD) have no stats yet. Name them so
		# a stray spawn is identifiable instead of an anonymous default box;
		# with no actions defined it will simply stand idle.
		enemy_name = EnemyType.keys()[enemy_type].capitalize()
		push_warning("[ENEMY] %s is a design mock-up — stats & moves TBD" % enemy_name)
	else:
		_apply_def(def)

	# Passive-rework rebalance: scale the hand-tuned stats by the enemy's
	# intended level (see passive_power_scale). XP is deliberately untouched —
	# progression pacing is its own dial. The damage multiplier is cached for
	# the attacks that hardcode their numbers (Kick/Smash/Tail Whip/Death Burst).
	var pps := passive_power_scale(get_intended_level())
	_pps_dmg = pps["dmg"]
	if max_health > 0:
		max_health = maxi(1, roundi(max_health * pps["hp"]))
		max_armor = roundi(max_armor * pps["hp"])
		if attack_damage > 0:
			attack_damage = maxi(1, roundi(attack_damage * pps["dmg"]))

	current_health = max_health
	current_armor = max_armor
	update_health_display()
	update_name_display()
	update_outline()
	_setup_actions()
	_setup_tempo_bar()
	_setup_health_bar()
	_setup_armor_bar()
	_setup_sprite()
	_layout_head_up()

	# Custom/generic-tier enemies keep the coloured box, which never had a
	# contact shadow — the strongest grounding cue — so they read as floating.
	# Figure kinds attach their own inside SpriteEnemyFigure.
	if _enemy_figure == null and not has_node("Shadow"):
		BlobShadow.attach(self, 0.62)

	# The Screecher hunts unseen (sheet: "Invisible until it strikes").
	if enemy_type == EnemyType.SCREECHER:
		set_hidden(-1)

	if grid_manager:
		position = grid_manager.snap_to_grid(position)
		target_position = position

## Copy one EnemyDefs entry onto this enemy. Only the keys the entry carries
## are written, exactly as the old per-type arms only assigned what they listed
## (an absent "armor" leaves max_armor at its default, and so on).
func _apply_def(def: Dictionary) -> void:
	enemy_name = def["name"]
	max_health = def["health"]
	if def.has("armor"):
		max_armor = def["armor"]
	attack_damage = def["damage"]
	if def.has("range"):
		attack_range = def["range"]
	move_distance = def["move"]
	if def.has("aggro"):
		aggro_range = def["aggro"]
	xp_reward = def["xp"]
	if def.has("damage_type"):
		damage_type = def["damage_type"]
	for flag in ["ignores_invisibility", "immune_to_high_ground", "is_training_dummy", "is_structure",
			"bleed_on_attack", "attack_blind_chance", "attack_burn", "attack_shock", "armor_per_hit"]:
		if def.has(flag):
			set(flag, def[flag])
	if def.has("resists"):
		var r: Array = def["resists"]
		_set_first_pass_resists(r[0], r[1], r[2])
	_set_mesh_color(def["color"])

## Elite first-pass resist columns from the design sheet: Physical / Fire /
## Lightning. The other damage types (ice, poison, wind, earth) stay at 0
## until the sheet grows columns for them. Negative values are
## vulnerabilities (the hit lands harder — e.g. Treant vs fire).
func _set_first_pass_resists(phys: float, fire: float, lightning: float) -> void:
	if phys != 0.0:
		damage_resistances[DamageTypes.Type.PHYSICAL] = phys
	if fire != 0.0:
		damage_resistances[DamageTypes.Type.FIRE] = fire
	if lightning != 0.0:
		damage_resistances[DamageTypes.Type.LIGHTNING] = lightning

func _set_mesh_color(color: Color) -> void:
	if mesh:
		var mat := mesh.get_surface_override_material(0) as StandardMaterial3D
		if mat:
			mat.albedo_color = color

var figure_kind: String = ""  # SpriteEnemyFigure kind this enemy renders as ("" = coloured box)
var is_training_dummy: bool = false  # dojo dummy: absorbs hits and statuses, never acts or dies
var is_structure: bool = false       # a hittable object on the grid (rat nest): never acts, never wanders, the wave does not wait on it

# --- Rat King's Lair: nests and the king's flight to them ---
# On a RAT_NEST: how much of the king's max health it restores (left 20%,
# middle 30%, right 50%), whether it has been drained, and its perch — the
# cliff-top cell the nest's Archer Rat climbs to when the player disturbs it.
var nest_heal_pct: float = 0.0
var nest_used: bool = false
var nest_label: String = ""
var nest_perch: Vector2i = Vector2i(-1, -1)
var nest_perch_approach: Vector2i = Vector2i(-1, -1)
var nest_archer_released: bool = false
# On an ARCHER_RAT released from a nest: the cliff top it walks up to and
# then holds (shooting from the high ground instead of kiting). The cliff
# face is a wall, so it first rounds the cliff's side (perch_approach) and
# climbs on from there.
var perch_cell: Vector2i = Vector2i(-1, -1)
var perch_approach: Vector2i = Vector2i(-1, -1)
var _perch_approach_done: bool = false
# Set once it has stood on its perch: from then on it fights like any Archer
# Rat (the tooltip: scurry at ≤2, shoot at 3-6, close in past 6).
var _perch_reached: bool = false
# On the RAT_KING: main hands over the live nests; the king flees to a
# random untouched one at 50%, then 30%, then 30% again (after healing).
var nest_provider: Callable = Callable()
const NEST_FLIGHT_THRESHOLDS := [0.5, 0.3, 0.3]
var _nest_flights_done: int = 0
var _nest_target: Enemy = null
var _nest_stuck: int = 0

# --- The Boneyard: gravestones, grave diggers and the dragon's regen ---
# On a GRAVE_DIGGER: the broken gravestone's cell it walks to, and main's
# handler that rebuilds the stone (and sends the digger away) when its
# 8-tempo repair fires.
var repair_cell: Vector2i = Vector2i(-1, -1)
var repair_handler: Callable = Callable()
# On the BONE_DRAGON in its yard: main's count of standing gravestones —
# each one is 1 health of regen a cycle, and it never fades.
var gravestone_provider: Callable = Callable()

# --- Hell's Gate: Cerberus and the door ---
# Cerberus: Guardian of Death (Brace 30% for the next N hits, +5 each time
# he first drops below half, or any unit — foe or ally, the door included —
# within 8 squares drops below half); Deathyard Dog (a foe healing within 5
# squares gives him 15 Strengthen); Roar's thorns (damage back to the
# player's direct hits, one thorn spent per hit); Venom Tail's aftermath
# (when the 15-tempo stun ends the victim gains 2 Vulnerable and 10 tempo
# of Cuffed).
var _brace_charges: int = 0
var _guardian_self_used: bool = false
var _guardian_watch: Dictionary = {}     # unit instance id -> was below half
var _deathyard_hooked: bool = false
var enemy_thorns: int = 0
var _venom_countdown: int = 0
var _venom_victim: Node3D = null
const GUARDIAN_RADIUS := 8.0
const DEATHYARD_RADIUS := 5.0
# Hell's Door: tempo left on its seal, and which thresholds have fired.
var door_sealed_tempo: int = 0
var _door_thresholds_hit: Array = []
const DOOR_SEAL_THRESHOLDS := [0.75, 0.5, 0.33]
const DOOR_SEAL_TEMPO := 10

## The Hydra's heads (designer, 2026-11-03): every hit she takes costs her
## heads — the first leaves eight, the second five, the third three — and
## her Heal regrows them all. The figure kind she wears, by hits since her
## last Heal; past the end of the list she keeps her last three.
const HYDRA_HEADS := ["hydra", "hydra_8", "hydra_5", "hydra_3"]

func _hydra_wear_heads() -> void:
	if enemy_type != EnemyType.HYDRA or _enemy_figure == null:
		return
	var kind: String = HYDRA_HEADS[mini(hydra_hits_since_heal, HYDRA_HEADS.size() - 1)]
	if kind != figure_kind:
		figure_kind = kind
		_enemy_figure.reskin(kind)

func _setup_sprite() -> void:
	## Builds the figure for enemy types that have one (EnemyDefs "figure_kind"),
	## replacing the box mesh. Types without a kind keep their coloured box.
	var kind: String = str(EnemyDefs.DEFS.get(EnemyType.keys()[enemy_type], {}).get("figure_kind", ""))
	if kind == "":
		return  # Unknown types keep their coloured box

	figure_kind = kind
	_enemy_figure = SpriteEnemyFigure.new()
	add_child(_enemy_figure)
	_enemy_figure.setup(kind)

	# The figure replaces the prototype box + outline
	if mesh:
		mesh.visible = false
	if outline:
		outline.visible = false

## The enemy's picture as it stands on the field (null for the generic brute
## tiers, which have no sprite).
func get_portrait_texture() -> Texture2D:
	if _enemy_figure and _enemy_figure.has_method("portrait_texture"):
		return _enemy_figure.portrait_texture()
	return null

func get_portrait_tint() -> Color:
	if _enemy_figure and _enemy_figure.has_method("portrait_tint"):
		return _enemy_figure.portrait_tint()
	return Color.WHITE

func is_portrait_flipped() -> bool:
	return _enemy_figure != null and _enemy_figure.has_method("portrait_flipped") and _enemy_figure.portrait_flipped()

func _play_enemy_animation(action: String) -> void:
	## Play an animation by action name (procedural figure, or legacy sprite sheet).
	if _enemy_figure:
		_enemy_figure.play_action(action)
		if _enemy_figure.last_swing_time > 0.0:
			swing_started.emit(self, _enemy_figure.last_swing_time)
		return
	if not _enemy_animator or not _enemy_animator.sprite_sheet_loaded:
		return
	var anim_name = _action_map.get(action, action)
	if _enemy_animator.animations.has(anim_name):
		_enemy_animator.play(anim_name, CharacterAnimator.Direction.SOUTH, true)

func _setup_actions() -> void:
	actions = actions_for_type(enemy_type)
	_reset_action_clocks()

static func actions_for_type(type: EnemyType) -> Array[Dictionary]:
	## The action table per enemy species (also read by the compendium).
	var actions: Array[Dictionary] = []
	match type:
		EnemyType.MINION:
			actions = [
				{"name": "attack", "tempo_cost": 3},
				{"name": "move",   "tempo_cost": 5},
			]
		EnemyType.RING_WRAITH:
			actions = [
				{"name": "attack", "tempo_cost": 2},
				{"name": "move",   "tempo_cost": 4},
			]
		EnemyType.ELITE:
			actions = [
				{"name": "attack", "tempo_cost": 4},
				{"name": "move",   "tempo_cost": 6},
			]
		EnemyType.BOSS:
			actions = [
				{"name": "attack", "tempo_cost": 5},
				{"name": "move",   "tempo_cost": 8},
			]
		EnemyType.WERERAT:
			actions = [
				{"name": "move",   "tempo_cost": 2},
				{"name": "bite",   "tempo_cost": 2},
				{"name": "scurry", "tempo_cost": 4},
			]
		EnemyType.SKELETON:
			actions = [
				{"name": "move",   "tempo_cost": 5},
				{"name": "attack", "tempo_cost": 4},
			]
		EnemyType.ARMORED_TROLL:
			actions = [
				{"name": "move",  "tempo_cost": 4},
				{"name": "kick",  "tempo_cost": 3},
				{"name": "smash", "tempo_cost": 5},
			]
		EnemyType.ARCHER_RAT:
			actions = [
				{"name": "shoot",          "tempo_cost": 5},
				{"name": "scurry_away",    "tempo_cost": 2},
				{"name": "get_into_range", "tempo_cost": 2},
			]
		EnemyType.HYDRA:
			actions = [
				{"name": "hydra_attack", "tempo_cost": 8},
				{"name": "hydra_move",   "tempo_cost": 6},
				{"name": "hydra_heal",   "tempo_cost": 5},
			]
		EnemyType.FIRE_GOBLIN_SOLDIER:
			actions = [
				{"name": "goblin_attack", "tempo_cost": 3},
				{"name": "goblin_move",   "tempo_cost": 2},
			]
		EnemyType.FIRE_GOBLIN_MAGE:
			actions = [
				{"name": "ember",       "tempo_cost": 4},
				{"name": "goblin_move", "tempo_cost": 3},
			]
		EnemyType.FIRE_GOBLIN_SHAMAN:
			actions = [
				# Fire Wall is the game's teaching Channel: the last 4 of its 8
				# tempo are spent channeling, and 8 damage in that window breaks it.
				{"name": "fire_wall",   "tempo_cost": 8, "channel": 4, "disrupt": 8},
				{"name": "sear_wounds", "tempo_cost": 6},
				{"name": "goblin_move", "tempo_cost": 3},
			]

		# ===================== FOREST ACT =====================
		EnemyType.GIANT_BEAVER:
			actions = [
				{"name": "chomp",     "tempo_cost": 4},
				{"name": "tail_whip", "tempo_cost": 2},
				{"name": "move",      "tempo_cost": 6},
			]
		EnemyType.MINI_BEAR:
			actions = [
				{"name": "mini_bear_attack", "tempo_cost": 3},
				{"name": "move",             "tempo_cost": 5},
			]
		EnemyType.LARGE_BEAR:
			actions = [
				{"name": "maul", "tempo_cost": 4},
				{"name": "roar", "tempo_cost": 3},
				{"name": "move", "tempo_cost": 7},
			]
		EnemyType.WOLF:
			actions = [
				{"name": "wolf_bite", "tempo_cost": 5},
				{"name": "move",      "tempo_cost": 3},
			]
		EnemyType.COYOTE:
			actions = [
				{"name": "coyote_nip", "tempo_cost": 4},
				{"name": "move",       "tempo_cost": 3},
			]
		EnemyType.BUGBEAR:
			actions = [
				{"name": "bugbear_strike", "tempo_cost": 5},
				{"name": "move",           "tempo_cost": 4},
			]
		EnemyType.INFECTED_HUNTER:
			actions = [
				{"name": "hook",      "tempo_cost": 8},
				{"name": "cleave",    "tempo_cost": 3},
				{"name": "net_throw", "tempo_cost": 2},  # sheet: 2 tempo, cooldown 8 (_net_cooldown)
				{"name": "move",      "tempo_cost": 3},
			]
		EnemyType.GIANT_HAWK:
			actions = [
				{"name": "swoop", "tempo_cost": 4},
				{"name": "move",  "tempo_cost": 3},
			]
		EnemyType.TREANT:
			actions = [
				{"name": "treant_slam", "tempo_cost": 10},
				{"name": "root",        "tempo_cost": 8},
				{"name": "treant_heal", "tempo_cost": 5},
				{"name": "move",        "tempo_cost": 10},
			]
		EnemyType.ICE_MAGE:
			actions = [
				{"name": "frost_bolt", "tempo_cost": 3},
				{"name": "move",       "tempo_cost": 5},
				{"name": "raise_totem", "tempo_cost": TOTEM_RAISE_TEMPO},
			]
		EnemyType.FIRE_MAGE:
			actions = [
				{"name": "fire_bolt", "tempo_cost": 3},
				{"name": "move",      "tempo_cost": 3},
				{"name": "raise_totem", "tempo_cost": TOTEM_RAISE_TEMPO},
			]
		EnemyType.SPARK_MAGE:
			actions = [
				{"name": "spark_bolt", "tempo_cost": 2},
				{"name": "move",       "tempo_cost": 3},
				{"name": "raise_totem", "tempo_cost": TOTEM_RAISE_TEMPO},
			]
		EnemyType.AIR_MAGE:
			actions = [
				{"name": "gust", "tempo_cost": 5},
				{"name": "move", "tempo_cost": 3},
				{"name": "raise_totem", "tempo_cost": TOTEM_RAISE_TEMPO},
			]
		EnemyType.EARTH_MAGE:
			actions = [
				{"name": "boulder", "tempo_cost": 6},
				{"name": "move",    "tempo_cost": 5},
				{"name": "raise_totem", "tempo_cost": TOTEM_RAISE_TEMPO},
			]

		# ===================== GRAVEYARD ACT =====================
		EnemyType.ZOMBIE:
			actions = [
				{"name": "attack", "tempo_cost": 6},
				{"name": "move",   "tempo_cost": 8},
			]
		EnemyType.WEREWOLF:
			actions = [
				{"name": "werewolf_claw", "tempo_cost": 5},
				{"name": "move",          "tempo_cost": 3},
			]
		EnemyType.TREASURE_BUNNY:
			actions = [
				{"name": "flee",   "tempo_cost": 1},
				{"name": "vanish", "tempo_cost": 1},
			]
		EnemyType.VAMPIRE:
			actions = [
				{"name": "vampire_bite", "tempo_cost": 5},
				{"name": "absorb",       "tempo_cost": 3},
				{"name": "move",         "tempo_cost": 5},
			]
		EnemyType.NECROMANCER:
			actions = [
				{"name": "dark_bolt",        "tempo_cost": 5},
				{"name": "summon_skeleton",  "tempo_cost": 8},
				{"name": "move",             "tempo_cost": 6},
			]
		EnemyType.THANATOS:
			# First pass (designer, 2026-11-05: his kit is still being made).
			actions = [
				{"name": "thanatos_reap",    "tempo_cost": 5},
				{"name": "death_bolt",       "tempo_cost": 6},
				{"name": "summon_skeleton",  "tempo_cost": 10},
				{"name": "move",             "tempo_cost": 5},
			]
		EnemyType.BONE_DRAGON:
			actions = [
				{"name": "dragon_bite",  "tempo_cost": 5},
				{"name": "breath_swarm", "tempo_cost": 6},
				{"name": "move",         "tempo_cost": 5},
			]
		EnemyType.SPIRIT_COLLECTOR:
			actions = [
				{"name": "collector_swing", "tempo_cost": 3},
				{"name": "collect_soul",    "tempo_cost": 8},
				{"name": "move",            "tempo_cost": 4},
			]
		EnemyType.GRAVE_TITAN:
			actions = [
				{"name": "titan_smash", "tempo_cost": 8},
				{"name": "boulder_roll","tempo_cost": 5},
				{"name": "move",        "tempo_cost": 8},
			]
		EnemyType.CRYPT_CRAWLER:
			actions = [
				{"name": "crawler_bite", "tempo_cost": 3},
				{"name": "web",          "tempo_cost": 3},
				{"name": "move",         "tempo_cost": 4},
			]
		EnemyType.SCREECHER:
			actions = [
				{"name": "screech", "tempo_cost": 5},
				{"name": "move",    "tempo_cost": 2},
			]
		EnemyType.CONSUMED:
			actions = [
				{"name": "attack", "tempo_cost": 5},
				{"name": "move",   "tempo_cost": 3},
			]

		# ===================== SEWER ACT =====================
		EnemyType.SLUDGE:
			actions = [
				{"name": "sludge_melee", "tempo_cost": 5},
				{"name": "sludge_spit",  "tempo_cost": 6},
				{"name": "move",         "tempo_cost": 5},
			]
		EnemyType.PIPE_CRAWLER:
			actions = [
				{"name": "pipe_attack", "tempo_cost": 5},
				{"name": "move",        "tempo_cost": 2},
			]
		EnemyType.SEWER_CROC:
			actions = [
				{"name": "croc_bite",   "tempo_cost": 6},
				# sheet: Venom Spray, 15 tempo, Async — it runs on its own
				# clock from the first tempo; Bite (Sync) may only START
				# counting on a tempo where this clock is back at 0
				# (docs/ENEMY_ACTION_KEYWORDS.md).
				{"name": "venom_spray", "tempo_cost": 15, "async": true, "label": "Venom Spray"},
				{"name": "move",        "tempo_cost": 5},
			]
		EnemyType.RAT_KING:
			actions = [
				{"name": "bite",   "tempo_cost": 3},
				# sheet: Infest, 5 tempo — an Infest card per rat within 10
				# squares (see _try_infest; the hand-side fuse is in
				# DeckManager._process_hatch_timers).
				{"name": "infest", "tempo_cost": 5},
				{"name": "move",   "tempo_cost": 2},
				# The lair: run for a nest, then feed on it (see _choose_rat_king_action).
				{"name": "seek_nest", "tempo_cost": 2, "label": "Flees to a nest"},
				{"name": "nest_heal", "tempo_cost": 2, "label": "Feeds on the nest"},
			]
		EnemyType.SWARM:
			actions = [
				{"name": "attack", "tempo_cost": 2},
				{"name": "move",   "tempo_cost": 3},
			]
		EnemyType.GRAVE_DIGGER:
			actions = [
				{"name": "dig_walk", "tempo_cost": 2, "label": "Walks to the broken stone"},
				{"name": "repair",   "tempo_cost": 8, "label": "Repairing the gravestone"},
			]
		EnemyType.CERBERUS:
			actions = [
				# sheet: Bite and Venom Tail are Async — their own clocks; the
				# Sync clock carries only Swipe / Roar / Move.
				{"name": "cerberus_bite", "tempo_cost": 5, "label": "Bite", "async": true},
				{"name": "swipe",         "tempo_cost": 8, "label": "Swipe"},
				{"name": "venom_tail",    "tempo_cost": 15, "label": "Venom Tail", "async": true},
				{"name": "cerberus_roar", "tempo_cost": 12, "label": "Roar"},
				{"name": "move",          "tempo_cost": 3},
			]

		# ===================== MOUNTAINS ACT =====================
		EnemyType.ICE_TROLL:
			actions = [
				{"name": "ice_club", "tempo_cost": 4},
				# Clobber (designer, 2026-11-08): "a 10 tempo cost if queued up
				# or an auto trigger against a frozen enemy" — queued here, and
				# it still auto-triggers when a blow brings the target to 9 Cold (_ice_troll_strike).
				{"name": "clobber",  "tempo_cost": 10},
				{"name": "move",     "tempo_cost": 3},
			]
		EnemyType.WHITE_MANTICORE:
			actions = [
				{"name": "manticore_bite", "tempo_cost": 3},
				{"name": "stinger",        "tempo_cost": 5},
				{"name": "move",           "tempo_cost": 2},
			]
		EnemyType.WYVERN:
			actions = [
				{"name": "wyvern_bite", "tempo_cost": 5},
				{"name": "talon_grab",  "tempo_cost": 8},
				{"name": "move",        "tempo_cost": 4},
			]
		# ----- second pass (the enemy sheet) -----
		EnemyType.WEREGOAT:
			actions = [
				{"name": "hoof_punch",  "tempo_cost": 4},
				{"name": "goat_charge", "tempo_cost": 8},
				{"name": "move",        "tempo_cost": 5},
			]
		EnemyType.ROC:
			actions = [
				{"name": "dive_bomb",   "tempo_cost": 5},
				{"name": "eye_scrape",  "tempo_cost": 3, "async": true},
				{"name": "roc_retreat", "tempo_cost": 1, "label": "Move away"},
			]
		EnemyType.SABERTOOTH:
			actions = [
				{"name": "track",          "tempo_cost": 10, "async": true},
				{"name": "bite_and_claw",  "tempo_cost": 5},
				{"name": "sunken_bite",    "tempo_cost": 15, "async": true},
				{"name": "move",           "tempo_cost": 2},
			]
		EnemyType.SNOW_WRAITH:
			actions = [
				{"name": "snowball",  "tempo_cost": 8},
				{"name": "ice_blast", "tempo_cost": 5},  # the sheet gives Ice Blast no tempo — first-pass 5
				{"name": "move",      "tempo_cost": 5},
			]
		EnemyType.GRANITE_COLOSSUS:
			actions = []  # moves TBD on the sheet

		# ===================== UNDERWORLD ACT =====================
		EnemyType.DEMON:
			actions = [
				{"name": "mimic",        "tempo_cost": 8, "async": true},
				{"name": "demon_cuff",   "tempo_cost": 8, "async": true, "label": "Cuff"},
				{"name": "demon_attack", "tempo_cost": 5, "label": "Attack"},
				{"name": "move",         "tempo_cost": 2},
			]
		EnemyType.ASH_HARPY:
			actions = [
				{"name": "peck",       "tempo_cost": 5},
				{"name": "card_steal", "tempo_cost": 8},
				{"name": "move",       "tempo_cost": 1},
			]
		EnemyType.MAGMA_SPIDER:
			actions = [
				{"name": "fire_web", "tempo_cost": 8},  # the sheet gives no tempo — first-pass 8
				# designer, 2026-11-04: Fire Bounce; no tempo given — first-pass 5
				{"name": "fire_bounce", "tempo_cost": 5},
			]
		EnemyType.MIND_EATER:
			actions = [
				{"name": "mind_slow", "tempo_cost": 10},
				{"name": "mind_cuff", "tempo_cost": 8, "label": "Manipulate Mind Space"},
			]
		EnemyType.SPECTER:
			actions = [
				{"name": "spirit_spit",    "tempo_cost": 5},
				{"name": "specter_vanish", "tempo_cost": 8, "async": true, "label": "Invisible"},
				{"name": "move",           "tempo_cost": 1},
			]
		EnemyType.SUCCUBUS:
			actions = [
				{"name": "mana_drain",    "tempo_cost": 10},
				{"name": "damaging_snap", "tempo_cost": 6},
				{"name": "move",          "tempo_cost": 2},
			]
		EnemyType.IFRIT:
			actions = [
				{"name": "ifrit_attack", "tempo_cost": 3},
				{"name": "fire_breath",  "tempo_cost": 8},
				# Designer, 2026-11-08: "he continues to breathe the fire for an
				# additional 6 tempo … in essence this is a channel". Never chosen:
				# a breath that lands goes straight into it (_try_fire_breath).
				{"name": "breathe_on",   "tempo_cost": IFRIT_BREATH_CHANNEL, "channel": IFRIT_BREATH_CHANNEL, "label": "Fire Breath (continued)"},
				{"name": "move",         "tempo_cost": 4},
			]
		EnemyType.INFLAMED_MINOTAUR:
			actions = [
				{"name": "minotaur_attack", "tempo_cost": 5},
				{"name": "bull_rush",       "tempo_cost": 5},
				{"name": "move",            "tempo_cost": 5},
			]

		# ===================== HEAVENS ACT =====================
		EnemyType.DJINN:
			actions = [
				{"name": "chain_lightning", "tempo_cost": 5},
				{"name": "move",            "tempo_cost": 3},
			]
		EnemyType.CHERUB:
			actions = [
				# The first arrow flies the moment the player enters its reach
				# (see _choose_cherub_action); every one after is on this clock.
				{"name": "loves_arrow", "tempo_cost": 10, "label": "Love's Arrow"},
				{"name": "move",        "tempo_cost": 3},
			]
	return actions

#endregion
#region ACTION KEYWORDS
# ============================================
# ACTION KEYWORDS — helpers shared by the AI, the overhead bar, the unit
# tracker, the inspect panel and the compendium.
# ============================================

static func is_async_action(action: Dictionary) -> bool:
	return bool(action.get("async", false))

static func is_trigger_action(action: Dictionary) -> bool:
	return str(action.get("trigger", "")) != ""

static func channel_of(action: Dictionary) -> int:
	return maxi(0, int(action.get("channel", 0)))

static func disrupt_threshold(action: Dictionary) -> int:
	return maxi(0, int(action.get("disrupt", 0)))

static func windup_of(action: Dictionary) -> int:
	## Tempo counted on the clock before the action resolves (or before its
	## channel begins). A stand-alone channel has no wind-up at all.
	return maxi(0, int(action.get("tempo_cost", 0)) - channel_of(action))

static func action_label(action: Dictionary) -> String:
	var lbl := str(action.get("label", ""))
	if lbl != "":
		return lbl
	return str(action.get("name", "")).capitalize()

static func action_keywords(action: Dictionary) -> Array[String]:
	## The NON-default keywords an action carries, in display order. Sync,
	## Immediate and Non-interruptible are the defaults and stay implicit.
	var out: Array[String] = []
	if is_trigger_action(action):
		out.append("Trigger: %s" % str(action["trigger"]).capitalize())
		return out
	if is_async_action(action):
		out.append("Async")
	if channel_of(action) > 0:
		out.append("Channel %d" % channel_of(action))
	if disrupt_threshold(action) > 0:
		out.append("Disruptable %d" % disrupt_threshold(action))
	return out

static func describe_action(action: Dictionary) -> String:
	## "Kick · 5 tempo · Async · Disruptable 10" — one line per action for
	## the inspect panel and compendium.
	var parts: Array[String] = [action_label(action)]
	if is_trigger_action(action):
		parts.append("Trigger: %s" % str(action["trigger"]).capitalize())
		return " · ".join(parts)
	parts.append("%d tempo" % int(action.get("tempo_cost", 0)))
	for kw in action_keywords(action):
		parts.append(kw)
	return " · ".join(parts)

func get_action_lines() -> Array[String]:
	## Every action this enemy has, described (inspect panel).
	var lines: Array[String] = []
	for a in actions:
		lines.append(describe_action(a))
	return lines

#endregion
#region COMPENDIUM DATA
# ============================================
# COMPENDIUM DATA
# ============================================

static func get_all_enemy_data() -> Array:
	## Returns compendium-friendly data for every enemy type.
	## Single source of truth — compendium reads from here.
	# Tier and base numbers come from EnemyDefs (the designer's sheet).
	var _actions := {
		EnemyType.MINION: [{"name": "Attack", "tempo": 3}, {"name": "Move", "tempo": 5}],
		EnemyType.ELITE: [{"name": "Attack", "tempo": 4}, {"name": "Move", "tempo": 6}],
		EnemyType.BOSS: [{"name": "Attack", "tempo": 5}, {"name": "Move", "tempo": 8}],
		EnemyType.WERERAT: [{"name": "Move", "tempo": 2}, {"name": "Bite", "tempo": 2}, {"name": "Scurry", "tempo": 4}],
		EnemyType.SKELETON: [{"name": "Move", "tempo": 5}, {"name": "Attack", "tempo": 4}],
		EnemyType.ARMORED_TROLL: [{"name": "Move", "tempo": 4}, {"name": "Kick", "tempo": 3}, {"name": "Smash", "tempo": 5}],
		EnemyType.ARCHER_RAT: [{"name": "Shoot", "tempo": 5}, {"name": "Scurry Away", "tempo": 2}, {"name": "Get Into Range", "tempo": 2}],
		EnemyType.HYDRA: [{"name": "Strike", "tempo": 8}, {"name": "Move", "tempo": 6}, {"name": "Heal", "tempo": 5}],
		EnemyType.FIRE_GOBLIN_SOLDIER: [{"name": "Attack", "tempo": 3}, {"name": "Move", "tempo": 2}],
		EnemyType.FIRE_GOBLIN_MAGE: [{"name": "Ember", "tempo": 4}, {"name": "Move", "tempo": 3}],
		EnemyType.FIRE_GOBLIN_SHAMAN: [{"name": "Fire Wall", "tempo": 8}, {"name": "Sear Wounds", "tempo": 6}, {"name": "Move", "tempo": 3}],
		EnemyType.GIANT_BEAVER: [{"name": "Chomp", "tempo": 4}, {"name": "Tail Whip", "tempo": 2}, {"name": "Move", "tempo": 6}],
		EnemyType.MINI_BEAR: [{"name": "Attack", "tempo": 3}, {"name": "Move", "tempo": 5}],
		EnemyType.LARGE_BEAR: [{"name": "Maul", "tempo": 4}, {"name": "Roar", "tempo": 3}, {"name": "Move", "tempo": 7}],
		EnemyType.WOLF: [{"name": "Bite", "tempo": 5}, {"name": "Move", "tempo": 3}],
		EnemyType.COYOTE: [{"name": "Nip", "tempo": 4}, {"name": "Move", "tempo": 3}],
		EnemyType.BUGBEAR: [{"name": "Strike", "tempo": 5}, {"name": "Move", "tempo": 4}],
		EnemyType.INFECTED_HUNTER: [{"name": "Hook", "tempo": 8}, {"name": "Cleave", "tempo": 3}, {"name": "Net Throw", "tempo": 2}, {"name": "Move", "tempo": 3}],
		EnemyType.GIANT_HAWK: [{"name": "Swoop", "tempo": 4}, {"name": "Move", "tempo": 3}],
		EnemyType.TREANT: [{"name": "Slam", "tempo": 10}, {"name": "Root", "tempo": 8}, {"name": "Heal", "tempo": 5}, {"name": "Move", "tempo": 10}],
		EnemyType.ICE_MAGE: [{"name": "Frost Bolt", "tempo": 3}, {"name": "Move", "tempo": 5}, {"name": "Raise Totem", "tempo": TOTEM_RAISE_TEMPO}],
		EnemyType.FIRE_MAGE: [{"name": "Fire Bolt", "tempo": 3}, {"name": "Move", "tempo": 3}, {"name": "Raise Totem", "tempo": TOTEM_RAISE_TEMPO}],
		EnemyType.SPARK_MAGE: [{"name": "Spark", "tempo": 2}, {"name": "Move", "tempo": 3}, {"name": "Raise Totem", "tempo": TOTEM_RAISE_TEMPO}],
		EnemyType.AIR_MAGE: [{"name": "Gust", "tempo": 5}, {"name": "Move", "tempo": 3}, {"name": "Raise Totem", "tempo": TOTEM_RAISE_TEMPO}],
		EnemyType.EARTH_MAGE: [{"name": "Boulder", "tempo": 6}, {"name": "Move", "tempo": 5}, {"name": "Raise Totem", "tempo": TOTEM_RAISE_TEMPO}],
		EnemyType.ZOMBIE: [{"name": "Attack", "tempo": 6}, {"name": "Move", "tempo": 8}],
		EnemyType.WEREWOLF: [{"name": "Claw", "tempo": 5}, {"name": "Move", "tempo": 3}],
		EnemyType.TREASURE_BUNNY: [{"name": "Flee", "tempo": 1}, {"name": "Vanish", "tempo": 1}],
		EnemyType.VAMPIRE: [{"name": "Bite", "tempo": 5}, {"name": "Absorb", "tempo": 3}, {"name": "Move", "tempo": 5}],
		EnemyType.NECROMANCER: [{"name": "Bolt", "tempo": 5}, {"name": "Summon", "tempo": 8}, {"name": "Move", "tempo": 6}],
		EnemyType.THANATOS: [{"name": "Reap", "tempo": 5}, {"name": "Death Bolt", "tempo": 6}, {"name": "Raise the Dead", "tempo": 10}, {"name": "Move", "tempo": 5}],
		EnemyType.BONE_DRAGON: [{"name": "Bite", "tempo": 5}, {"name": "Breath", "tempo": 6}, {"name": "Move", "tempo": 5}],
		EnemyType.SPIRIT_COLLECTOR: [{"name": "Strike", "tempo": 3}, {"name": "Collect Soul", "tempo": 8}, {"name": "Move", "tempo": 4}],
		EnemyType.GRAVE_TITAN: [{"name": "Smash", "tempo": 8}, {"name": "Boulder Roll", "tempo": 5}, {"name": "Move", "tempo": 8}],
		EnemyType.CRYPT_CRAWLER: [{"name": "Bite", "tempo": 3}, {"name": "Web", "tempo": 3}, {"name": "Move", "tempo": 4}],
		EnemyType.SCREECHER: [{"name": "Screech", "tempo": 5}, {"name": "Drift", "tempo": 2}],  # 5 tempo / 2 spaces while seen — see the description
		EnemyType.CONSUMED: [{"name": "Attack", "tempo": 5}, {"name": "Move", "tempo": 3}],
		EnemyType.SLUDGE: [{"name": "Melee", "tempo": 5}, {"name": "Spit", "tempo": 6}, {"name": "Move", "tempo": 5}],
		EnemyType.PIPE_CRAWLER: [{"name": "Claw", "tempo": 5}, {"name": "Move", "tempo": 2}],
		EnemyType.SEWER_CROC: [{"name": "Bite", "tempo": 6}, {"name": "Venom Spray", "tempo": 15}, {"name": "Move", "tempo": 5}],
		EnemyType.RAT_KING: [{"name": "Bite", "tempo": 3}, {"name": "Infest", "tempo": 5}, {"name": "Move", "tempo": 2}, {"name": "Flee to a nest", "tempo": 2}, {"name": "Feed on the nest", "tempo": 2}],
		EnemyType.SWARM: [{"name": "Attack", "tempo": 2}, {"name": "Move", "tempo": 3}],
		EnemyType.WEREGOAT: [{"name": "Hoof Punch", "tempo": 4}, {"name": "Charge", "tempo": 8}, {"name": "Move", "tempo": 5}],
		EnemyType.ROC: [{"name": "Dive Bomb", "tempo": 5}, {"name": "Eye Scrape", "tempo": 3}, {"name": "Move away", "tempo": 1}],
		EnemyType.WYVERN: [{"name": "Bite", "tempo": 5}, {"name": "Talon Grab", "tempo": 8}, {"name": "Move", "tempo": 4}],
		EnemyType.ICE_TROLL: [{"name": "Club", "tempo": 4}, {"name": "Clobber", "tempo": 10}, {"name": "Move", "tempo": 3}],
		EnemyType.SNOW_WRAITH: [{"name": "Snowball", "tempo": 8}, {"name": "Ice Blast", "tempo": 5}, {"name": "Move", "tempo": 5}],
		EnemyType.GRANITE_COLOSSUS: [],
		EnemyType.WHITE_MANTICORE: [{"name": "Bite", "tempo": 3}, {"name": "Stinger", "tempo": 5}, {"name": "Move", "tempo": 2}],
		EnemyType.SABERTOOTH: [{"name": "Track", "tempo": 10}, {"name": "Bite and Claw", "tempo": 5}, {"name": "Sunken Bite", "tempo": 15}, {"name": "Move", "tempo": 2}],
		EnemyType.CERBERUS: [{"name": "Bite", "tempo": 5}, {"name": "Swipe", "tempo": 8}, {"name": "Venom Tail", "tempo": 15}, {"name": "Roar", "tempo": 12}, {"name": "Move", "tempo": 3}],
		EnemyType.SUCCUBUS: [{"name": "Mana Drain", "tempo": 10}, {"name": "Damaging Snap", "tempo": 6}, {"name": "Move", "tempo": 2}],
		EnemyType.DEMON: [{"name": "Mimic", "tempo": 8}, {"name": "Cuff", "tempo": 8}, {"name": "Attack", "tempo": 5}, {"name": "Move", "tempo": 2}],
		EnemyType.IFRIT: [{"name": "Attack", "tempo": 3}, {"name": "Fire Breath", "tempo": 8}, {"name": "Fire Breath (continued)", "tempo": 6}, {"name": "Move", "tempo": 4}],
		EnemyType.MIND_EATER: [{"name": "Mind Slow", "tempo": 10}, {"name": "Manipulate Mind Space", "tempo": 8}],
		EnemyType.SPECTER: [{"name": "Spirit Spit", "tempo": 5}, {"name": "Invisible", "tempo": 8}, {"name": "Move", "tempo": 1}],
		EnemyType.MAGMA_SPIDER: [{"name": "Fire Web", "tempo": 8}, {"name": "Fire Bounce", "tempo": 5}],
		EnemyType.PIT_FIEND: [],
		EnemyType.ASH_HARPY: [{"name": "Peck", "tempo": 5}, {"name": "Card Steal", "tempo": 8}, {"name": "Move", "tempo": 1}],
		EnemyType.INFLAMED_MINOTAUR: [{"name": "Attack", "tempo": 5}, {"name": "Bull Rush", "tempo": 5}, {"name": "Move", "tempo": 5}],
		EnemyType.CHERUB: [{"name": "Love's Arrow", "tempo": 10}, {"name": "Move", "tempo": 3}],
		EnemyType.DJINN: [{"name": "Chain Lightning", "tempo": 5}, {"name": "Move", "tempo": 3}],
		EnemyType.CORRUPTED_ARCHANGEL: [],
		EnemyType.RING_WRAITH: [{"name": "Attack", "tempo": 2}, {"name": "Move", "tempo": 4}],
		EnemyType.DUMMY: [],
		EnemyType.RAT_NEST: [],
		EnemyType.GRAVESTONE: [],
		EnemyType.GRAVE_DIGGER: [{"name": "Walk", "tempo": 2}, {"name": "Repair", "tempo": 8}],
		EnemyType.HELL_DOOR: [],
		EnemyType.AIR_TOTEM: [],
		EnemyType.EARTH_TOTEM: [],
		EnemyType.LIGHTNING_TOTEM: [],
		EnemyType.FIRE_TOTEM: [],
		EnemyType.ICE_TOTEM: [],
	}
	var _specials := {
		EnemyType.MINION: "At range ≤1: Attacks.\nOtherwise: Moves toward player.",
		EnemyType.ELITE: "At range ≤1: Attacks.\nOtherwise: Moves toward player.",
		EnemyType.BOSS: "At range ≤1: Attacks.\nOtherwise: Moves toward player.",
		EnemyType.WERERAT: "At range ≤1: Bites.\nAt range ≥6: Scurries 5 tiles toward you.\nOtherwise: Moves toward player.",
		EnemyType.SKELETON: "At range ≤1: Attacks.\nOtherwise: Moves toward player.",
		EnemyType.ARMORED_TROLL: "Regenerates 3 HP every 6 global tempo. Resists 30% physical / 15% fire / 15% lightning.\nAt range ≤1: 60% Smash (5 tempo, 14 dmg + Lightly Dazed card) / 40% Kick (3 tempo, 6 dmg).\nMove (4 tempo): 2 spaces.",
		EnemyType.ARCHER_RAT: "Range 6.\nAt range ≤2: Scurries 5 tiles away.\nAt range 3-6: Shoots for 2 damage.\nAt range >6: Moves 2 tiles closer.",
		EnemyType.HYDRA: "Resists 25% physical / fire / lightning. Grows stronger with every hit she takes, whoever or whatever lands it: +2 strength per hit, and every hit costs her heads. On the 4th hit she also gains +40 max HP and unlocks Heal.\nStrike (8 tempo): 7 + strength damage.\nMove (6 tempo): 3 spaces.\nHeal (5 tempo): heals to full and regrows her heads (after the 4th hit).",
		EnemyType.FIRE_GOBLIN_SOLDIER: "Range 0.\nAttack (3 tempo): 2 damage.\nMove (2 tempo): 4 spaces.",
		EnemyType.FIRE_GOBLIN_MAGE: "Range 4.\nEmber (4 tempo): 7 damage + 1 burn.\nMove (3 tempo): 2 spaces.",
		EnemyType.FIRE_GOBLIN_SHAMAN: "Range 5.\nFire Wall (8 tempo): raises a wall; if the player walks into it they take 6 damage + 3 burn.\nSear Wounds (6 tempo): 2 damage to all allies (can kill), then heals survivors 6.\nMove (3 tempo): 2 spaces.",
		EnemyType.GIANT_BEAVER: "Resists 25% physical.\nChomp (4 tempo): 9 damage, stuns 3 tempo. Then Tail Whip (2 tempo later): 6 damage + 5 Vulnerable (5 stacks, 5 tempo each).\nMove (6 tempo): 3 spaces.",
		EnemyType.MINI_BEAR: "Travels in packs. When a packmate in sight is hurt, gains +2 attack damage.\nAttack (3 tempo): 4 damage.\nMove (5 tempo): 5 spaces.",
		EnemyType.LARGE_BEAR: "Below 50% HP: gains 30% physical resistance FOREVER, and rages — attacks deal 1.5x, apply double Bleed, and the bear heals from your bleed damage. With Mini Bears present, gains 1 Strengthen (+1 damage) every time it is hurt. Drops to all fours below 20% HP.\nMaul (4 tempo): 12 damage + 4 Bleed.\nRoar (3 tempo, every 15 tempo): Vulnerable to everything within 4 squares.\nMove (7 tempo): 6 spaces.",
		EnemyType.WOLF: "Within 4 tiles of another wolf: +2 HP regen/cycle and +2 attack damage.\nBite (5 tempo): 7 damage.\nMove (3 tempo): 4 spaces.",
		EnemyType.COYOTE: "Nip (4 tempo): 2 damage.\nMove (3 tempo): 4 spaces.",
		EnemyType.BUGBEAR: "First Strike: if it hits you before you have hit it, +8 damage.\nStrike (5 tempo): 6 damage.\nMove (4 tempo): 6 spaces.",
		EnemyType.INFECTED_HUNTER: "Hook (range 2-7, 8 tempo): reels you in beside it. The first hook is ready at once; after each one it takes 8 tempo to recharge.\nCleave (3 tempo): 8 damage to everything on the three squares in front of it.\nNet Throw (2 tempo, within 3 squares, 8-tempo cooldown): Weighted for every card in your hand — each card costs +2 tempo until that many have been played.\nMove (3 tempo): 2 spaces.",
		EnemyType.GIANT_HAWK: "Flying — ignores your high-ground bonus.\nSwoop (4 tempo, reach 2): 9 damage, 20% to Blind (1 stack, 5 tempo).\nMove (3 tempo): 8 spaces.",
		EnemyType.TREANT: "Heals 5 HP every 5 tempo, +2 per 10% HP below 60%. Every 10 tempo, strips all thorns from its enemies and heals for the total. Resists 25% physical / 55% lightning, but takes 10% EXTRA fire damage.\nSlam (10 tempo): 14 earth damage.\nRoot (8 tempo): pins you for 8 tempo (can attack, cannot move).\nHeal (5 tempo): when badly hurt and out of melee, it stops to mend.\nMove (10 tempo): 9 spaces.",
		EnemyType.ICE_MAGE: "Attacks Slow your movement.\nFrost Bolt (range 3, 3 tempo): 6 ice damage + Slow.\nMove (5 tempo): 3 spaces.\nRaise Totem (6 tempo): raises its Ice Totem beside it — one standing at a time, another 30 tempo after it is broken.",
		EnemyType.FIRE_MAGE: "Attacks apply 2 Burn.\nFire Bolt (range 2, 3 tempo): 7 fire damage + 2 Burn.\nMove (3 tempo): 2 spaces.\nRaise Totem (6 tempo): raises its Fire Totem beside it — one standing at a time, another 30 tempo after it is broken.",
		EnemyType.SPARK_MAGE: "Attacks apply 1 Shock.\nSpark (range 6, 2 tempo): 3 lightning damage + 1 Shock.\nMove (3 tempo): 2 spaces.\nRaise Totem (6 tempo): raises its Lightning Totem beside it — one standing at a time, another 30 tempo after it is broken.",
		EnemyType.AIR_MAGE: "Gust (range 8, 5 tempo): 5 wind damage.\nMove (3 tempo): 6 spaces.\nRaise Totem (6 tempo): raises its Air Totem beside it — one standing at a time, another 30 tempo after it is broken.",
		EnemyType.EARTH_MAGE: "Gains 4 armor every time it is hit.\nBoulder (melee, 6 tempo): 9 earth damage.\nMove (5 tempo): 5 spaces.\nRaise Totem (6 tempo): raises its Earth Totem beside it — one standing at a time, another 30 tempo after it is broken.",
		EnemyType.ZOMBIE: "At range ≤1: Attacks (5 dmg, 6 tempo).\nOtherwise: shambles toward player (3 spaces / 8 tempo).",
		EnemyType.WEREWOLF: "Resists 25% physical/fire/lightning.\nClaw (5 tempo): 10 damage, +3 vs armor; a debuffed target is raked a SECOND time for half. Each consecutive claw on the same target arms 1 tempo faster (5, 4, 3...); switching targets resets it.\nMove (3 tempo): 3 spaces.",
		EnemyType.TREASURE_BUNNY: "Loot monster — does not attack.\nFlees for 3 cycles, then Vanishes in a puff of smoke.\nMove (1 tempo): 2 spaces.",
		EnemyType.VAMPIRE: "Life steal. Resists 10% physical/fire/lightning.\nBite (5 tempo): 10 damage; heals 100% of damage dealt to HEALTH (not armor).\nBat Form (below 50% HP, 2 charges, never recharges): flits 6 squares away...\nAbsorb (3 tempo, always right after Bat Form): drains the healthiest ally on the map (you included) — 20 the first time, then 10.\nMove (5 tempo): 5 spaces.",
		EnemyType.NECROMANCER: "Range 10. Resists 15% fire/lightning.\nBolt (5 tempo): 4 damage + Hexes 2 cards in your hand (each +30 mana until played, for up to 25 tempo).\nSummon (8 tempo): raises undead (skeletons and zombies, first pass).\nRaise the Fallen (passive): every summon of his that dies rises again as a Skeleton — and costs him 10 health; any other ally that dies within 8 squares of him rises as a Skeleton too. A risen Skeleton rises no further and costs him nothing.\nMove (6 tempo): 8 spaces.",
		EnemyType.THANATOS: "Death himself, at the bottom of Thanatos Closet (first pass: his kit is still being made). Resists 25% physical/fire/lightning.\nReap (5 tempo): his scythe, 25 damage + 6 Bleed, beside him.\nDeath Bolt (6 tempo): 15 damage at up to 6 squares, and Hexes a card in your hand (+30 mana until played, for up to 25 tempo).\nRaise the Dead (10 tempo): a skeleton or zombie rises beside him, two at most; each of his servants that falls rises again as a Skeleton and costs him 10 health.\nMove (5 tempo): 5 spaces.",
		EnemyType.BONE_DRAGON: "Fought as a boss in the Boneyard, where every standing gravestone regenerates it 1 health a cycle (Gravebound — break the stones, and kill the diggers who repair them). Resists 45% physical / 45% fire.\nBite (5 tempo): 12 damage.\nBreath Swarm (6 tempo): 12 damage down a 6-tile line; a Swarm hatches beside everyone it hits.\nMove (5 tempo): 5 spaces.",
		EnemyType.SPIRIT_COLLECTOR: "Strengthen it gains adds to every Strike and Collect Soul and never fades.\nStrike (3 tempo): 8 damage.\nCollect Soul (8 tempo, range 4 while you hold fewer than 2 of his souls; otherwise beside you): 8 damage; adds a 'Release Soul' card to your hand. While it is in your hand you are Drained (10 mana a cycle) and it saps 1 damage per tempo (charged 5 at each cycle). Play it (15 mana, 2 tempo) to be rid of it — but releasing the soul gives every living Spirit Collector 5 Strengthen.",
		EnemyType.GRAVE_TITAN: "30 armor.\nSmash (8 tempo): 15 damage in front.\nBoulder Roll (range 3, 5 tempo): rolls the boulder for 15 damage.\nMove (8 tempo): 4 spaces.",
		EnemyType.CRYPT_CRAWLER: "After 3 consecutive attacks it webs you; it also throws its web from up to 4 squares away.\nBite (3 tempo): 6 damage.\nWeb (3 tempo, range 4): adds a 'Webbed' card to your hand — you cannot move until it is played (10 mana, 5 tempo; other actions are fine), then it is erased. The web is aimed at your square as it winds up: step off it and the web is strung on the floor there instead, catching whoever walks into it (up to 3 floor webs a crawler; they go when it dies).\nMove (4 tempo): 3 spaces.",
		EnemyType.SCREECHER: "Invisible until it strikes: you cannot attack it directly (poison, burn and area damage still land).\nScreech (5 tempo): 5 damage; it is seen for 3 tempo after.\nScuttle: 4 spaces / 2 tempo while unseen, 2 spaces / 5 tempo while seen.",
		EnemyType.CONSUMED: "Attack (5 tempo): 8 damage.\nMove (3 tempo): 5 spaces.\nOn death: explodes for 8 damage to everything nearby.",
		# --- Mountains ---
		EnemyType.WEREGOAT: "Hoof Punch (4 tempo): 6 damage.\nCharge (8 tempo): runs up to 8 squares along the line that crosses the most of your units — 8 damage to everything in its path, and everything within 1 square of where it lands is Stunned for 3 tempo.\nMove (5 tempo): 2 spaces.",
		EnemyType.WYVERN: "Flying: ignores your high-ground bonus. Resists 25% physical / 35% fire / 25% lightning.\nBite (5 tempo): 25 damage.\nTalon Grab (8 tempo, then 2-cycle cooldown): flies above its target (reach 3), 25 damage, and drags them to an unoccupied space 8 squares away.\nMove (4 tempo): 6 spaces.",
		EnemyType.ROC: "15 armor. Flying: ignores your high-ground bonus. It always moves AWAY from you: it dives, then keeps its distance until the dive is ready again.\nDive Bomb (5 tempo, from up to 6 squares): 8 damage; the Roc lands beside you.\nEye Scrape (3 tempo, Async): if you have stayed in melee reach for more than 3 tempo it claws your eyes — 2 Weakened.\nMove away (1 tempo): 1 space.",
		EnemyType.ICE_TROLL: "Every attack adds 3 frost (Cold) AND a stack of Brittle (5 tempo); the hit that brings you to 9 Cold fires Clobber at once. Resists 35% physical / 15% fire / 15% lightning.\nClub (4 tempo): 13 damage.\nClobber (10 tempo): 50 damage. It also triggers instantly whenever an Ice Troll attack brings its target to 9 Cold.\nMove (3 tempo): 3 spaces.",
		EnemyType.SNOW_WRAITH: "Range 5.\nSnowball (8 tempo): Slowed for 3 tempo + 5 Cold.\nIce Blast (5 tempo): 5 ice damage, +3 if you have armor; Slowed for 3 tempo.\nMove (5 tempo): 3 spaces.",
		EnemyType.GRANITE_COLOSSUS: "350 health under 250 armor; resists 65% physical / 50% fire / 50% lightning.\nMove (5 tempo): 3 spaces.\n[Its attacks are still TBD on the design sheet — it only stands.]",
		EnemyType.WHITE_MANTICORE: "Flying: ignores your high-ground bonus. Resists 10% physical / 35% fire / 10% lightning.\nBite (3 tempo): 15 damage.\nStinger (5 tempo, then 5-tempo cooldown): 25 damage + 3 Clumsy (3 stacks of 5 tempo = 3 cycles) + 8 Poison.\nMove (2 tempo): 3 spaces.",
		EnemyType.SABERTOOTH: "35% to crit: a crit deals 1.5x and inflicts 6 Bleed.\nTrack (10 tempo, Async): marks the nearest of your units — +15 Strengthen against it, and the tiger must hunt it.\nBite and Claw (5 tempo): bites for 6, then claws for 3 — two separate attacks (each rolls its own crit and spends its own Strengthen).\nSunken Bite (15 tempo, Async): 10 damage + 8 Bleed.\nMove (2 tempo): 2 spaces.",
		# --- Underworld ---
		EnemyType.CERBERUS: "Guards Hell's Door. Resists 30% physical / 40% fire / 15% lightning. You need not kill him — only break the door he guards — but it is far easier with him dead.\nBite (5 tempo, Async): 25 damage. Below 66% health the second head bites too (25 + 5 Bleed); below 33% the third head as well (25, and he feeds on the wound). A bite that comes up out of reach is spent.\nSwipe (8 tempo): 8 Bleed.\nVenom Tail (15 tempo, Async): you discard 3 random cards and are stunned for 15 tempo; the moment the stun is gone, 2 Vulnerable and Cuffed for 10 tempo.\nRoar (12 tempo): +25 armor and 25 thorns.\nMove (3 tempo): 6 spaces.\nGuardian of Death: Brace 30% for 5 hits the first time he drops below half, and again EVERY time any unit within 8 squares — foe or ally, the door included — drops below half.\nDeathyard Dog: a foe healing within 5 squares gives him 15 Strengthen.",
		EnemyType.SUCCUBUS: "5 armor, range 4.\nMana Drain (10 tempo): drains 10 mana from your pool.\nDamaging Snap (6 tempo): damage equal to your missing mana / 20, + 4.\nMove (2 tempo): 1 space.",
		EnemyType.DEMON: "Mimic (8 tempo, Async): conjures a duplicate of itself — it looks identical (health, buffs and debuffs all copied) but has 1 health, and hits as hard as the real one. At most 2 mimics per demon.\nCuff (8 tempo, Async): you cannot draw for 15 tempo.\nAttack (5 tempo): 8 damage.\nMove (2 tempo): 2 spaces.",
		EnemyType.IFRIT: "Resists 20% physical / 15% fire / 15% lightning.\nAttack (3 tempo): 45 damage.\nFire Breath (8 tempo, used from up to 4 tiles out): a 5x5 sheet of flame in front — 20 fire damage + 5 Burn. He then keeps breathing for 6 more tempo (Channel 6: he cannot move or act), and the 5x5 burns all that while — walking into it costs 20 + 5 Burn — and once the breath is over the tiles keep burning for 3 tempo. A stun or freeze cuts the breath short.\nBackflip (auto): a single blow over 40 damage sends it leaping 3 squares backwards.\nMove (4 tempo): 5 spaces.",
		EnemyType.MIND_EATER: "It never moves (range 6).\nMind Slow (10 tempo): every card in your hand costs 20 more mana.\nManipulate Mind Space (8 tempo): you cannot draw for 15 tempo.",
		EnemyType.SPECTER: "Spirit Spit (5 tempo, range 2): 2 damage.\nInvisible (8 tempo, Async): fades out for 3 tempo — it cannot be targeted.\nMove (1 tempo): 1 space.",
		EnemyType.MAGMA_SPIDER: "It never walks.\nFire Web (8 tempo, range 3): spins a web of fire on the ground around you — while you stand in it you are Slowed and take 1 fire damage every 3 tempo.\nFire Bounce (5 tempo): when you close in, it jumps 4 squares away, leaving a trail of fire from where it jumped to where it landed for 3 tempo.",
		EnemyType.PIT_FIEND: "[Design mock-up — stats & moves TBD.]",
		EnemyType.ASH_HARPY: "Flying: ignores your high-ground bonus.\nPeck (5 tempo): 3 damage. Range 4, but she flies into melee range to land it.\nCard Steal (8 tempo, once per harpy, range 5): her vortex sweeps a card from your hand back to her; kill the harpy and the card comes back.\nMove (1 tempo): 1 space.",
		EnemyType.INFLAMED_MINOTAUR: "Leaves fire in its wake (a trap on every tile it walks off — and along every charge: 10 damage + 2 Burn, lingers 15 tempo) and heals 10 whenever that fire burns a player. Resists 15% physical / 50% fire / 25% lightning. Slow is his weakness: every Slow stack shortens the leap (Sword of Theseus).\nAttack (5 tempo): 35 damage + 2 Burn.\nLabyrinth Leap (auto, once he has taken over 20 damage since his last leap — a running total, not one blow): springs away 14 spaces (minus 1 per Slow) to a random open tile.\nBull Rush (a random 5 to 15 tempo after landing): charges the player — damage equals the spaces covered by leap + rush, with a spaces x4% chance to stun (5 tempo) AND weaken; the target and everything trampled en route are left Vulnerable.\nMove (5 tempo): 6 spaces.\nThe room: every 25 tempo you are Lost in the Labyrinth for 15 — your hand is scrambled, must be played left to right, and you cannot draw.",
		# --- Heavens ---
		EnemyType.CHERUB: "5 armor, range 4.\nLove's Arrow: 2 damage, and for 5 tempo you cannot attack the Cherub directly (poison, burn and area damage still land). The first arrow flies the moment you enter its reach; after that it is a 10-tempo attack.\nMove (3 tempo): 2 spaces.",
		EnemyType.DJINN: "Every hit against the Djinn — attacks and spells alike — puts 3 WISHES in your hand — each sears you for 1/3 of that hit's damage every cycle it is held, and costs 60 mana (0 tempo) to be rid of. Resists 15% physical/fire/lightning.\nChain Lightning (5 tempo): 35 lightning to everyone it hits — cast reaches 5 squares, each bound arcs 4 from the last one struck.\nMove (3 tempo): 8 spaces.",
		EnemyType.CORRUPTED_ARCHANGEL: "[Design mock-up — stats & moves TBD.]",
		EnemyType.SLUDGE: "Melee (5 tempo): 3 damage.\nSpit (range 6, 6 tempo): 3 damage.\nMove (5 tempo): 3 spaces.",
		EnemyType.PIPE_CRAWLER: "Claw (5 tempo): 5 damage; 25% chance to disarm you (5 tempo).\nMove (2 tempo): 2 spaces.",
		EnemyType.SEWER_CROC: "20 armor.\nBite (6 tempo): 12 damage.\nVenom Spray (15 tempo, Async): a cone 5 squares long — one square wide in front of it, five at the far end. Everyone in it takes 8 Poison; anyone with armor also takes 10 damage. No armor, no damage.\nMove (5 tempo): 2 spaces.\nVenomous hide: a hit that costs it health poisons the attacker 3; while it still has armor it has 5 Thorns.\nExposed: when its armor breaks it is stunned for 3 tempo and every clock it was counting resets.",
		EnemyType.RAT_KING: "10 armor.\nBite (3 tempo): 6 damage.\nInfest (5 tempo): puts an Infest card in your hand for every rat within 10 squares of him, himself included. Held for 5 tempo, an Infest hatches into 2 Wererats beside you; play it (50 mana, 0 tempo) to erase it, or discard it, and nothing hatches.\nMove (2 tempo): 2 spaces.\nFlee to a nest (2 tempo): at 50%, 30% and 30% health he bolts for an untouched rat nest.\nFeed on the nest (2 tempo): heals 20% / 30% / 50% of his health (left / middle / right nest); a nest feeds him once.",
		EnemyType.SWARM: "Attack (2 tempo): 3 damage.\nMove (3 tempo): 8 spaces — very fast.",
		EnemyType.RING_WRAITH: "Hunts the ring-bearer. Shadow form does not hide you from these.\nAttack (2 tempo): 15 damage.\nMove (4 tempo): 5 spaces.\nResummons on death — grants no XP.",
		EnemyType.DUMMY: "Stands still, never strikes, and a killing blow only refills it — grants no XP, drops nothing.",
		EnemyType.HELL_DOOR: "Break it to get through — you need not kill the hound. At 75%, 50% and 33% health it seals itself against all damage for 10 tempo. It counts as Cerberus's ally (its drop below half feeds his Guardian of Death). Grants no XP, drops nothing.",
		EnemyType.GRAVESTONE: "Every one left standing regenerates the Bone Dragon 1 health a cycle, and that regen never fades — break the stones to starve him of it. Grants no XP, drops nothing.",
		EnemyType.GRAVE_DIGGER: "Walks out of the Boneyard's crypt to a broken gravestone and sets it back to full in 8 tempo, then is gone. Three come in all, one at a time. Cut him down before he finishes.\nWalk (2 tempo): 6 spaces.\nRepair (8 tempo): the stone stands again.",
		EnemyType.RAT_NEST: "Tread on it and its Archer Rat scrambles up to the high ground. The wounded king feeds on an untouched nest (left 20%, middle 30%, right 50% of his health) — tear the nests down and he has nowhere to run. Grants no XP, drops nothing.",
		EnemyType.AIR_TOTEM: "Raised by an Air Mage. Its vortex drags at you: every tile you move within 3 squares of it costs extra tempo — 3 beside it, 2 at two squares, 1 at three. A structure: it holds its square and never moves. Grants no XP, drops nothing; it crumbles when its mage falls.",
		EnemyType.EARTH_TOTEM: "Raised by an Earth Mage. Every 5 tempo it heals each of its allies within 3 squares 4 health. Thorns: every direct hit on it costs the attacker 5. A structure: it holds its square and never moves. Grants no XP, drops nothing; it crumbles when its mage falls.",
		EnemyType.LIGHTNING_TOTEM: "Raised by a Spark Mage. Every 5 tempo it Shocks everyone within 4 squares (1 Shock) and strikes the nearest of them for 4 lightning damage. A structure: it holds its square and never moves. Grants no XP, drops nothing; it crumbles when its mage falls.",
		EnemyType.FIRE_TOTEM: "Raised by a Fire Mage. Every 5 tempo it sears everyone within 3 squares: 3 Burn. A structure: it holds its square and never moves. Grants no XP, drops nothing; it crumbles when its mage falls.",
		EnemyType.ICE_TOTEM: "Raised by an Ice Mage. When it dies it explodes on everyone within 3 squares for 1 ice damage + 1 for every tempo it stood, up to 10 — and at 10 tempo it goes off by itself. A structure: it holds its square and never moves. Grants no XP, drops nothing; it crumbles when its mage falls.",
	}

	var result: Array = []
	for enemy_type in EnemyType.values():
		var def: Dictionary = EnemyDefs.DEFS.get(EnemyType.keys()[enemy_type], {})
		# Apply the same passive-rework scaling initialize() uses, so the
		# compendium shows the numbers the player actually fights.
		var pps := passive_power_scale(int(def.get("intended_level", 0)))
		var hp: int = int(def.get("health", 0))
		var armor: int = int(def.get("armor", 0))
		var dmg: int = int(def.get("damage", 0))
		var special_text: String = _specials[enemy_type]
		if hp > 0:
			hp = maxi(1, roundi(hp * pps["hp"]))
			armor = roundi(armor * pps["hp"])
			if dmg > 0:
				dmg = maxi(1, roundi(dmg * pps["dmg"]))
			# The prose above quotes base action numbers — flag the band scaling
			# instead of hand-editing every blurb.
			if not is_equal_approx(pps["hp"], 1.0) or not is_equal_approx(pps["dmg"], 1.0):
				special_text += "\n(Level-band rebalance: action numbers above are base — actual HP x%.2f, damage x%.2f.)" % [pps["hp"], pps["dmg"]]
		# Keywords come from the live action table; the display list above
		# only carries friendlier names in the same order.
		var shown: Array = []
		var real: Array = actions_for_type(enemy_type)
		var idx := 0
		for a in _actions[enemy_type]:
			var entry: Dictionary = a.duplicate()
			var kws: Array[String] = []
			if real.size() == _actions[enemy_type].size() and idx < real.size():
				kws = action_keywords(real[idx])
			entry["keywords"] = kws
			shown.append(entry)
			idx += 1
		result.append({
			"name": def["name"],
			"type": def["tier"],
			"health": hp,
			"armor": armor,
			"damage": dmg,
			"xp": def.get("xp", 0),
			"actions": shown,
			"special": special_text,
			"figure_kind": str(def.get("figure_kind", "")),
		})
	return result

#endregion
#region TEMPO BAR SETUP
# ============================================
# TEMPO BAR SETUP
# ============================================

func _setup_tempo_bar() -> void:
	# Background bar (dark)
	_tempo_bar_bg = MeshInstance3D.new()
	var bg_quad := QuadMesh.new()
	bg_quad.size = Vector2(_tempo_bar_width, 0.09)
	_tempo_bar_bg.mesh = bg_quad
	var bg_mat := StandardMaterial3D.new()
	bg_mat.albedo_color = Color(0.15, 0.15, 0.1, 0.7)
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.no_depth_test = true
	_tempo_bar_bg.material_override = bg_mat
	_tempo_bar_bg.position = HOVER_TEMPO  # above the head: north of the feet, lifted to sort in front
	_tempo_bar_bg.visible = false
	add_child(_tempo_bar_bg)

	# Foreground bar (yellow fill)
	_tempo_bar_fg = MeshInstance3D.new()
	var fg_quad := QuadMesh.new()
	fg_quad.size = Vector2(0.01, 0.09)
	_tempo_bar_fg.mesh = fg_quad
	var fg_mat := StandardMaterial3D.new()
	fg_mat.albedo_color = Color(1.0, 0.85, 0.0, 0.9)  # Yellow
	fg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fg_mat.no_depth_test = true
	_tempo_bar_fg.material_override = fg_mat
	_tempo_bar_fg.position = HOVER_TEMPO + Vector3(0, 0.01, 0)  # Slightly in front
	_tempo_bar_fg.visible = false
	add_child(_tempo_bar_fg)

	# Action label (above tempo bar) — sized and outlined to stay readable
	# from a zoomed-out camera, like the name label.
	_action_label = Label3D.new()
	_action_label.position = HOVER_ACTION
	_action_label.visible = false  # the action word only shows while hovered (the bar stays)
	_action_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_action_label.outline_size = 6
	_action_label.outline_modulate = Color(0, 0, 0, 1.0)
	_world_text(_action_label, 0.26)
	_action_label.no_depth_test = true
	_action_label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR  # no mip smear
	_action_label.render_priority = 20
	_action_label.modulate = Color(1.0, 0.85, 0.0)  # Yellow text
	_action_label.text = ""
	add_child(_action_label)

	# Name on top of the stack; the exact numbers sit on their bars. All of
	# it is sized in world units so it zooms with the sprite.
	if name_label:
		name_label.position = HOVER_NAME
		_world_text(name_label, 0.30)
	if health_label:
		health_label.position = HOVER_HEALTH + Vector3(0, 0.03, 0)
		_world_text(health_label, 0.22)

const _ARMOR_BAR_PIXEL_WIDTH: int = 200
const _ARMOR_BAR_PIXEL_HEIGHT: int = 24

func _world_text(l: Label3D, height_units: float) -> void:
	## Size a head-up label in world units (tiles) so it keeps its ratio to
	## the sprite at every zoom; WorldLabelOverlay mirrors it at that scale.
	l.fixed_size = false
	l.font_size = 20
	l.pixel_size = height_units / 20.0
	l.set_meta("world_scaled", true)

func _head_offset() -> float:
	## Screen distance (tiles) from the feet to just above the drawn head:
	## the sprite rig measures its frame; procedural figures use a default.
	var h := 1.2
	if _enemy_figure and _enemy_figure.has_method("portrait_extent"):
		h = maxf(0.5, float(_enemy_figure.portrait_extent().y))
	return h + 0.12

## Status badges: centre this far above the health bar's centre (the bar's
## half height + the badge radius + a hair), and the band they take, which
## lifts the hover text above them while any are up.
const STATUS_BADGE_RADIUS := 0.1
const STATUS_BADGE_SPACING := 0.215
const STATUS_ROW_LIFT := 0.045 + STATUS_BADGE_RADIUS + 0.02
const STATUS_ROW_BAND := 0.24
var _status_row_shown: bool = false

func _layout_head_up() -> void:
	## Stack the head-up elements upward from the top of the sprite: tempo
	## bar nearest the head, armor bar above it (armored kinds only), health
	## bar on top with the status badges sitting on it; then the hover-only
	## health number, action word (only while there is one) and name. Billboards sit at the sprite lift;
	## an offset north of the feet reads as "above" on screen. Gaps are in
	## tiles, so the whole stack zooms with the sprite.
	const Y := 0.5
	var z := -_head_offset()
	if _tempo_bar_bg:
		_tempo_bar_bg.position = Vector3(0, Y, z)
	if _tempo_bar_fg:
		_tempo_bar_fg.position = Vector3(_tempo_bar_fg.position.x, Y + 0.01, z)
	if max_armor > 0:
		z -= 0.13
		if _armor_bar_sprite:
			_armor_bar_sprite.position = Vector3(0, Y, z)
		if _armor_label:
			_armor_label.position = Vector3(0, Y + 0.03, z)
	z -= 0.13
	if _health_bar_bg:
		_health_bar_bg.position = Vector3(0, Y, z)
	if _health_bar_fg:
		_health_bar_fg.position = Vector3(_health_bar_fg.position.x, Y + 0.01, z)
	# The buff / debuff badges ride directly on top of the health bar
	# (designer, 2026-11-20), so each enemy's statuses read as part of its
	# bar; the hover text (health number, action, name) stacks above them.
	_status_z = z - STATUS_ROW_LIFT
	if _status_container:
		_status_container.position = Vector3(0, Y, _status_z)
	if _status_row_shown:
		z -= STATUS_ROW_BAND
	if health_label:
		health_label.position = Vector3(0, Y + 0.03, z)
	if _action_label and _action_label.text != "":
		z -= 0.22
		_action_label.position = Vector3(0, Y, z)
	z -= 0.24
	if name_label:
		name_label.position = Vector3(0, Y, z)

func _setup_health_bar() -> void:
	## Always-on health bar (dark red track, green fill); the exact numbers
	## only appear on hover, on top of it.
	_health_bar_bg = MeshInstance3D.new()
	var bg_quad := QuadMesh.new()
	bg_quad.size = Vector2(_health_bar_width, 0.09)
	_health_bar_bg.mesh = bg_quad
	var bg_mat := StandardMaterial3D.new()
	bg_mat.albedo_color = Color(0.16, 0.05, 0.05, 0.9)
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.no_depth_test = true
	_health_bar_bg.material_override = bg_mat
	_health_bar_bg.position = HOVER_HEALTH
	add_child(_health_bar_bg)

	_health_bar_fg = MeshInstance3D.new()
	var fg_quad := QuadMesh.new()
	fg_quad.size = Vector2(_health_bar_width, 0.09)
	_health_bar_fg.mesh = fg_quad
	var fg_mat := StandardMaterial3D.new()
	fg_mat.albedo_color = Color(0.88, 0.18, 0.16, 0.95)  # red
	fg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fg_mat.no_depth_test = true
	_health_bar_fg.material_override = fg_mat
	_health_bar_fg.position = HOVER_HEALTH + Vector3(0, 0.01, 0)
	add_child(_health_bar_fg)
	_update_health_bar()

func _update_health_bar() -> void:
	if not _health_bar_bg or not _health_bar_fg:
		return
	var ratio := clampf(float(current_health) / float(maxi(1, max_health)), 0.0, 1.0)
	var w := _health_bar_width * ratio
	var fg_mesh := _health_bar_fg.mesh as QuadMesh
	if fg_mesh:
		fg_mesh.size.x = maxf(0.001, w)
	_health_bar_fg.visible = w > 0.001
	_health_bar_fg.position.x = -(_health_bar_width - w) / 2.0  # fills from the left

func _setup_armor_bar() -> void:
	if max_armor <= 0:
		return

	# Single Sprite3D with everything (background + fill + dividers) baked into the texture.
	# This eliminates billboard alignment issues that plagued the multi-mesh approach.
	_armor_bar_sprite = Sprite3D.new()
	_armor_bar_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_armor_bar_sprite.shaded = false
	_armor_bar_sprite.no_depth_test = true
	_armor_bar_sprite.transparent = true
	_armor_bar_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	_armor_bar_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_armor_bar_sprite.pixel_size = _armor_bar_width / float(_ARMOR_BAR_PIXEL_WIDTH)
	_armor_bar_sprite.position = HOVER_ARMOR
	add_child(_armor_bar_sprite)

	# Armor value label rendered on top of the sprite
	_armor_label = Label3D.new()
	_armor_label.position = HOVER_ARMOR + Vector3(0, 0.03, 0)
	_armor_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_armor_label.outline_size = 4
	_armor_label.outline_modulate = Color(0, 0, 0, 1)
	_world_text(_armor_label, 0.22)
	_armor_label.modulate = Color(0.95, 0.95, 0.95)
	_armor_label.no_depth_test = true
	_armor_label.render_priority = 20
	_armor_label.visible = false  # exact number only while hovered (bar stays)
	add_child(_armor_label)

	_update_armor_bar()

func _update_armor_bar() -> void:
	if not _armor_bar_sprite:
		return

	if max_armor <= 0:
		_armor_bar_sprite.visible = false
		if _armor_label:
			_armor_label.text = ""
		return

	# Always show the bar (even when empty) so the player sees the segments.
	_armor_bar_sprite.visible = true
	_refresh_armor_bar_image()

	if _armor_label:
		_armor_label.text = str(current_armor)

func _refresh_armor_bar_image() -> void:
	## Draws a single gray bar that is full when the enemy has any armor, empty when they don't.
	var w := _ARMOR_BAR_PIXEL_WIDTH
	var h := _ARMOR_BAR_PIXEL_HEIGHT
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)

	var bg_color := Color(0.18, 0.18, 0.22, 0.95)
	var fill_color := Color(0.72, 0.72, 0.72, 1.0)
	var border_color := Color(0.0, 0.0, 0.0, 1.0)

	# Background (dark)
	img.fill(bg_color)

	# Full gray fill if the enemy currently has any armor
	if current_armor > 0:
		img.fill_rect(Rect2i(0, 0, w, h), fill_color)

	# Black border around the whole bar
	img.fill_rect(Rect2i(0, 0, w, 1), border_color)            # top
	img.fill_rect(Rect2i(0, h - 1, w, 1), border_color)        # bottom
	img.fill_rect(Rect2i(0, 0, 1, h), border_color)            # left
	img.fill_rect(Rect2i(w - 1, 0, 1, h), border_color)        # right

	_armor_bar_sprite.texture = ImageTexture.create_from_image(img)

#endregion
#region TEMPO-DRIVEN ACTION HANDLING
# ============================================
# TEMPO-DRIVEN ACTION HANDLING
# ============================================

## Called by EnemySpawner whenever global tempo advances.
func on_tempo_advanced(amount: int, player_node: Node3D) -> void:
	if is_dead:
		return
	_last_seen_target = player_node
	idle_tempo += amount

	_cycle_accumulator += amount

	# Burn and Poison tick on their own 2-tempo clock, counted from when the
	# first stack lands.
	if burn_stacks > 0 or poison_stacks > 0:
		_dot_clock += amount
		while _dot_clock >= Debuff.DOT_TICK_TEMPO and not is_dead:
			_dot_clock -= Debuff.DOT_TICK_TEMPO
			_tick_burn_poison()
			if burn_stacks <= 0 and poison_stacks <= 0:
				break
	if burn_stacks <= 0 and poison_stacks <= 0:
		_dot_clock = 0

	# Tree form (Cupids Bow): counted in raw tempo, not cycles. The tree keeps
	# every buff and debuff it had, cannot act, and regenerates 3 health on
	# each of its first 3 tempo.
	if tree_tempo > 0:
		for _t in range(amount):
			if tree_tempo <= 0:
				break
			tree_tempo -= 1
			if tree_regen_ticks > 0:
				tree_regen_ticks -= 1
				_regenerate(3)
		if tree_tempo <= 0:
			_exit_tree_form()

	# Armored Troll passive: regenerate 3 HP every 6 global tempo
	if enemy_type == EnemyType.ARMORED_TROLL:
		regen_accumulator += amount
		while regen_accumulator >= 6:
			regen_accumulator -= 6
			_regenerate(3)

	# Treant passive: heals 5 HP every 5 tempo, +2 per 10% HP below 60%.
	# And every 10 tempo it strips its enemies' thorns, healing for the total.
	if enemy_type == EnemyType.TREANT:
		regen_accumulator += amount
		while regen_accumulator >= 5:
			regen_accumulator -= 5
			_regenerate(_treant_heal_amount())
		_treant_thorn_accumulator += amount
		while _treant_thorn_accumulator >= 10:
			_treant_thorn_accumulator -= 10
			_treant_strip_thorns()

	# Treasure Bunny: the escape clock — flees 3 cycles (15 tempo), then vanishes.
	if enemy_type == EnemyType.TREASURE_BUNNY:
		_treasure_bunny_tempo += amount

	# Elite first-pass ability cooldowns run on raw tempo.
	if _roar_cooldown > 0:
		_roar_cooldown = maxi(0, _roar_cooldown - amount)
	if _net_cooldown > 0:
		_net_cooldown = maxi(0, _net_cooldown - amount)
	if _hook_recharge > 0:
		_hook_recharge = maxi(0, _hook_recharge - amount)
	if _stinger_cooldown > 0:
		_stinger_cooldown = maxi(0, _stinger_cooldown - amount)
	if _talon_cooldown > 0:
		_talon_cooldown = maxi(0, _talon_cooldown - amount)
	if _dive_cooldown > 0:
		_dive_cooldown = maxi(0, _dive_cooldown - amount)
	# Roc: how long a player unit has stood in melee reach (Eye Scrape wants > 3).
	if enemy_type == EnemyType.ROC:
		var roc_adjacent := false
		for ru in _player_units():
			if _cells_between(self, ru) <= 1:
				roc_adjacent = true
				break
		_roc_melee_tempo = (_roc_melee_tempo + amount) if roc_adjacent else 0

	# Hell's Gate: the door's seal runs down; Cerberus watches for drops below
	# half, listens for heals, and the venom runs its course.
	if enemy_type == EnemyType.HELL_DOOR and door_sealed_tempo > 0:
		door_sealed_tempo = maxi(0, door_sealed_tempo - amount)
		if door_sealed_tempo == 0:
			print("[%s] The seal fades" % enemy_name)
		_update_status_indicators()
	if enemy_type == EnemyType.CERBERUS:
		_hook_deathyard_dog()
		_guardian_scan()
		_tick_venom(amount)
	if enemy_type == EnemyType.CRYPT_CRAWLER:
		_check_floor_webs()

	# The mages' totems pulse their element every cycle; a mage counts down
	# to raising another once its totem is broken.
	if enemy_type == EnemyType.ICE_TOTEM:
		_totem_ice_tick(amount)
	if is_totem() and not is_dead:
		_totem_accumulator += amount
		while _totem_accumulator >= TOTEM_PULSE_TEMPO:
			_totem_accumulator -= TOTEM_PULSE_TEMPO
			_totem_pulse()
	if _totem_cooldown > 0:
		_totem_cooldown = maxi(0, _totem_cooldown - amount)

	# Bone Dragon in the Boneyard: 1 health a cycle for every gravestone
	# still standing — regen that never decays; only breaking stones lowers it.
	if enemy_type == EnemyType.BONE_DRAGON and gravestone_provider.is_valid():
		regen_accumulator += amount
		while regen_accumulator >= 5:
			regen_accumulator -= 5
			var standing: int = int(gravestone_provider.call())
			if standing > 0:
				_regenerate(standing)

	# Wolf pack: within 4 tiles of another wolf, regen 2 HP every 5 tempo.
	if enemy_type == EnemyType.WOLF and _wolf_aura_active():
		regen_accumulator += amount
		while regen_accumulator >= 5:
			regen_accumulator -= 5
			_regenerate(2)

	# Timed statuses (stun, frozen, disarm...) run on RAW tempo so durations
	# like "3 tempo" work; only the per-cycle DOT/stack ticks wait for the
	# 5-tempo accumulator below.
	_tick_timed_statuses(amount)

	# A demon's mimic keeps its borrowed numbers current.
	if is_mimic:
		_mirror_health()

	# Tick per-cycle DOTs/stacks once per tempo cycle (every 5 global tempo)
	while _cycle_accumulator >= 5:
		_cycle_accumulator -= 5
		_tick_status_durations()

	_advance_action_clocks(amount, player_node)
	# Cherub: the first Love's Arrow flies the moment anyone is within reach —
	# after the clocks, so the 10-tempo clock behind it starts from nothing.
	if enemy_type == EnemyType.CHERUB and _cherub_first_arrow:
		_cherub_watch()
	_update_tempo_bar()

## Timed statuses count in RAW TEMPO (any granularity), decremented by every
## tempo advance. All apply_* entry points take tempo, not cycles.
func _tick_timed_statuses(amount: int) -> void:
	if amount <= 0:
		return
	_clear_exposed_if_armored()
	# Every timer counted down below must be on this list, or a lone status
	# of that kind never runs out (one once lasted until something else
	# timed landed on the enemy).
	var any := taunt_tempo > 0 or fear_tempo > 0 or exposed_cooldown_tempo > 0 \
		or disarmed_tempo > 0 or marked_tempo > 0 or silenced_tempo > 0 \
		or frozen_tempo > 0 or stun_tempo > 0 \
		or rooted_tempo > 0 or narashimha_tempo > 0 or cursed_tempo > 0 \
		or not phys_defense_groups.is_empty() or hidden_tempo > 0 or _screecher_visible_tempo > 0 \
		or slow_stacks > 0 or vulnerable_stacks > 0 or weaken_stacks > 0
	if not any:
		return

	# Exposed's cooldown runs on raw tempo, flag or no flag: armor regained
	# ends Exposed but not the wait before the next one.
	if exposed_cooldown_tempo > 0:
		exposed_cooldown_tempo = maxi(0, exposed_cooldown_tempo - amount)
		if exposed_cooldown_tempo == 0:
			print("[%s] Can be Exposed again" % enemy_name)

	# Hidden (Specter, Cherub) and the Screecher's window of visibility.
	_tick_hidden(amount)

	# sheet: "a stack is 5 tempo" — Slow, Vulnerable and Weaken each run their
	# own raw-tempo clock and shed one stack per STACK_TEMPO. Nothing the enemy
	# or the player does burns them; only the clock.
	slow_clock = _tick_stack_clock("slow", "slow_stacks", slow_clock, amount)
	vulnerable_clock = _tick_stack_clock("vulnerable", "vulnerable_stacks", vulnerable_clock, amount)
	weaken_clock = _tick_stack_clock("weaken", "weaken_stacks", weaken_clock, amount)

	# Lowered physical defense: every group counts its own clock; a group with
	# no stacks left drops out, and the strongest survivor sets the reduction.
	if not phys_defense_groups.is_empty():
		var before: float = get_phys_defense_debuff_percent()
		for g in phys_defense_groups:
			g["clock"] = int(g["clock"]) + amount
			while int(g["clock"]) >= STACK_TEMPO and int(g["stacks"]) > 0:
				g["clock"] = int(g["clock"]) - STACK_TEMPO
				g["stacks"] = int(g["stacks"]) - 1
		phys_defense_groups = phys_defense_groups.filter(func(g): return int(g["stacks"]) > 0)
		var after: float = get_phys_defense_debuff_percent()
		if after != before:
			if after <= 0.0:
				print("[%s] Lowered physical defense expired" % enemy_name)
			else:
				print("[%s] Lowered physical defense eases to -%.0f%%" % [enemy_name, after])

	if taunt_tempo > 0:
		taunt_tempo -= amount
		if taunt_tempo <= 0:
			taunt_tempo = 0
			taunt_target = null
			print("[%s] Taunt expired" % enemy_name)

	if fear_tempo > 0:
		fear_tempo -= amount
		if fear_tempo <= 0:
			fear_tempo = 0
			fear_source = null
			print("[%s] Fear expired" % enemy_name)

	# Wear Down no longer runs on the clock: its charges are spent by the
	# enemy's own attacks (see _deal_damage_to_player).

	if disarmed_tempo > 0:
		disarmed_tempo -= amount
		if disarmed_tempo <= 0:
			disarmed_tempo = 0
			is_disarmed = false
			print("[%s] Disarm expired, can attack again" % enemy_name)
			debuff_expired.emit(self, "disarmed")

	if marked_tempo > 0:
		marked_tempo -= amount
		if marked_tempo <= 0:
			marked_tempo = 0
			is_marked = false
			print("[%s] Mark expired" % enemy_name)
			debuff_expired.emit(self, "marked")

	if silenced_tempo > 0:
		silenced_tempo -= amount
		if silenced_tempo <= 0:
			silenced_tempo = 0
			is_silenced = false
			print("[%s] Silence expired, can cast again" % enemy_name)
			debuff_expired.emit(self, "silenced")

	if frozen_tempo > 0:
		frozen_tempo -= amount
		if frozen_tempo <= 0:
			frozen_tempo = 0
			is_frozen = false
			print("[%s] Frozen expired, can act again" % enemy_name)
			debuff_expired.emit(self, "frozen")
			# Shatter (sphere node): the thaw itself hurts.
			var shatter := int(_player_sphere_amp("sphere_shatter_amp"))
			if shatter > 0 and not is_dead:
				take_damage(shatter, false)
				print("[%s] Shatter! Took %d damage coming out of Frozen" % [enemy_name, shatter])

	if stun_tempo > 0:
		stun_tempo -= amount
		if stun_tempo <= 0:
			stun_tempo = 0
			is_stunned = false
			print("[%s] Stun expired, can act again" % enemy_name)
			debuff_expired.emit(self, "stun")

	if cursed_tempo > 0:
		cursed_tempo -= amount
		if cursed_tempo <= 0:
			cursed_tempo = 0
			print("[%s] Curse lifted" % enemy_name)
			debuff_expired.emit(self, "cursed")

	if rooted_tempo > 0:
		rooted_tempo -= amount
		if rooted_tempo <= 0:
			rooted_tempo = 0
			print("[%s] Root released" % enemy_name)
			debuff_expired.emit(self, "root")

	if narashimha_tempo > 0:
		narashimha_tempo -= amount
		if narashimha_tempo <= 0:
			narashimha_tempo = 0
			narashimha_heal_cap = -1
			print("[%s] Narashimha wound closes" % enemy_name)
			debuff_expired.emit(self, "narashimha")

	_update_status_indicators()

## One stack-clocked status (Slow, Vulnerable, Weaken): `clock` gains `amount`
## raw tempo and the field named by `stack_field` loses a stack per STACK_TEMPO.
## Returns the clock to store back. The clock resets when the last stack goes
## so a fresh application starts a full 5 tempo later, not mid-count.
func _tick_stack_clock(key: String, stack_field: String, clock: int, amount: int) -> int:
	var stacks: int = int(get(stack_field))
	if stacks <= 0:
		return 0
	clock += amount
	while clock >= STACK_TEMPO and stacks > 0:
		clock -= STACK_TEMPO
		stacks -= 1
	set(stack_field, stacks)
	if stacks <= 0:
		print("[%s] %s worn off" % [enemy_name, key.capitalize()])
		debuff_expired.emit(self, key)
		return 0
	return clock

## One Burn / Poison tick (every Debuff.DOT_TICK_TEMPO tempo, off _dot_clock
## in process_tempo — not the 5-tempo cycle the other stacks tick on).
func _tick_burn_poison() -> void:
	# Burn: stacks + 3, and 2 more that lands on armor (on health when there
	# is none) — armor soaks a tick like any hit, so it is one hit of
	# Debuff.burn_tick_damage. Then 5 stacks are used up.
	if burn_stacks > 0:
		var burn_hit: int = Debuff.burn_tick_damage(burn_stacks)
		var burn_left: int = maxi(0, burn_stacks - Debuff.BURN_STACKS_PER_TICK)
		# A small flame flares over the head and the tick's number floats
		# above it, so a burn is seen working (not just a tiny yellow 1).
		if is_inside_tree() and get_parent():
			FireTileSprite.burst(get_parent(), position + Vector3(0, BURN_FLAME_Y, 0))
		_burn_number_pending = true
		_burn_tick_in_flight = true  # the tick is not raised by its own resistance drop
		_dot_hit("Burn", burn_hit, "%d Burn left" % burn_left if burn_left > 0 else "last tick")
		_burn_tick_in_flight = false
		_burn_number_pending = false
		print("[%s] Burn deals %d damage (%d Burn left)" % [enemy_name, burn_hit, burn_left])
		# Element Pollination: the flames jump — burn splashes nearby enemies
		# while the Elemental Weaver's maintain is up.
		if Card.element_pollination_active:
			for pol_e in _sibling_enemies():
				if pol_e != self and position.distance_to(pol_e.position) <= 2.5:
					pol_e._dot_hit("Burn splash", burn_hit)
					print("[%s] Element Pollination: burn splashes %d to %s" % [enemy_name, burn_hit, pol_e.enemy_name])
		# Burn Amp (sphere node): a flat extra hit lands after the normal tick.
		var burn_extra := int(_player_sphere_amp("sphere_burn_amp"))
		if burn_extra > 0 and not is_dead:
			_dot_hit("Burn Amp", burn_extra)
			print("[%s] Burn Amp adds %d damage" % [enemy_name, burn_extra])
		burn_stacks = burn_left
		if burn_stacks <= 0:
			print("[%s] Burn expired" % enemy_name)
			debuff_expired.emit(self, "burn")

	# Poison: deal current stacks damage, then lose 1 stack (20, 19, 18...).
	if poison_stacks > 0 and not is_dead:
		_dot_hit("Poison", poison_stacks, "%d next tick" % (poison_stacks - 1) if poison_stacks > 1 else "last tick")
		print("[%s] Poison deals %d damage" % [enemy_name, poison_stacks])
		# Poison Amp (sphere node): each tick has a stacks% chance of a bonus
		# damage instance — more stacks, more likely the venom spikes.
		var poison_bonus := int(_player_sphere_amp("sphere_poison_amp"))
		if poison_bonus > 0 and not is_dead and randf() * 100.0 < float(poison_stacks):
			_dot_hit("Poison Amp", poison_bonus)
			print("[%s] Poison Amp spikes for %d bonus damage (%d%% chance hit)" % [enemy_name, poison_bonus, poison_stacks])
		poison_stacks -= 1
		if poison_stacks <= 0:
			print("[%s] Poison expired" % enemy_name)
			debuff_expired.emit(self, "poison")

	_update_status_indicators()

## Burn on this enemy: every stack lowers each of its resistances by
## Debuff.BURN_RESIST_PER_STACK percent (below 0 is a vulnerability).
## The Burn tick itself is not raised by it: Burn deals what it says.
var _burn_tick_in_flight: bool = false
func get_burn_resist_drop() -> float:
	return 0.0 if _burn_tick_in_flight else burn_stacks * Debuff.BURN_RESIST_PER_STACK

func _tick_status_durations() -> void:
	# Choke: "deal 2 damage at the next cycle" — every stack (one per use)
	# lands this cycle, so a 2nd/3rd Sticky use isn't a cycle or two late.
	if choke_dot_stacks > 0:
		var choke_hits := choke_dot_stacks
		choke_dot_stacks = 0
		for i in choke_hits:
			_dot_hit("Choke", choke_dot_damage)
		print("[%s] Choke deals %d x%d damage" % [enemy_name, choke_dot_damage, choke_hits])
		debuff_expired.emit(self, "choke")

	# Polymorph: the pig wears off one cycle at a time
	if polymorph_tempo > 0:
		polymorph_tempo -= 1
		if polymorph_tempo <= 0:
			print("[%s] Polymorph wears off" % enemy_name)
			debuff_expired.emit(self, "polymorph")

	# Bleed no longer clots by time — stacks fall as the wound bleeds (1 damage
	# per tile moved, 1 stack per damage; see the tile-step in _physics_process).
	# Timed statuses (stun, frozen, root, curse...) tick per raw tempo in
	# _tick_timed_statuses, not here.

	# Cold no longer thaws by the cycle (designer, 2026-11-24): it is shed
	# only when the enemy performs an offensive ability (_cold_offense). The
	# cycle keeps Element Pollination's bite.
	if cold_stacks > 0:
		# Element Pollination: the frost bites — Cold ticks doubling damage
		# (1, 2, 4...) while the Elemental Weaver's maintain is up.
		if Card.element_pollination_active:
			_dot_hit("Cold bite", cold_damage_next)
			print("[%s] Element Pollination: cold bites for %d (doubles next cycle)" % [enemy_name, cold_damage_next])
			cold_damage_next *= 2

	# Shock: lose 1 stack a cycle. Its damage is dormant: with
	# shock_ticks_damage on (off since 2026-11-24) it first deals its stacks
	# to the carrier, and with shock_arcs on as well (off since 2026-11-22)
	# arcs the same to the nearest other living enemy within SHOCK_ARC_RANGE
	# squares — plain damage, it does not spread the Shock itself.
	if shock_stacks > 0:
		if shock_ticks_damage:
			var arc: int = shock_stacks
			# The designer's blue lightning: a crackle over the shocked body,
			# and (shock_arcs) an arc to the enemy the damage jumps to.
			if is_inside_tree() and get_parent():
				LightningFX.crackle(get_parent(), position)
			_dot_hit("Shock", arc)
			print("[%s] Shock deals %d damage" % [enemy_name, arc])
			var arc_target: Enemy = _nearest_other_enemy(SHOCK_ARC_RANGE) if shock_arcs else null
			if arc_target:
				if is_inside_tree() and get_parent():
					LightningFX.arc(get_parent(), position, arc_target.position)
				arc_target._dot_hit("Shock arc", arc, "from " + enemy_name)
				print("[%s] Shock arcs %d damage to %s" % [enemy_name, arc, arc_target.enemy_name])
		if not NewCardsA.holds_shock(self):  # Lodestone Field: no decay inside it
			shock_stacks -= 1
		if shock_stacks <= 0:
			print("[%s] Shock expired" % enemy_name)
			debuff_expired.emit(self, "shock")

	_update_status_indicators()

func _can_act_now(player_node: Node3D) -> bool:
	## Whether this enemy may fire actions right now (stun, freeze, tree
	## form, an unseen target). Clocks keep counting regardless — a stun
	## reset them when it landed, so the delay is already paid.
	if not player_node:
		return false
	if is_stunned or is_frozen or tree_tempo > 0:
		return false
	# Skip actions if player is invisible (ring wraiths see through everything)
	if not ignores_invisibility and player_node.has_method("get_buff_manager"):
		var p_buff_mgr = player_node.get_buff_manager()
		if p_buff_mgr and p_buff_mgr.is_invisible():
			return false
	# Skip actions if this enemy is blind to this player (Serial Killer)
	if player_node in invisible_to_players:
		return false
	return true

func _advance_action_clocks(amount: int, player_node: Node3D) -> void:
	## Tempo arrives in lumps; the keyword rules are defined per single tempo,
	## so each unit is processed on its own.
	for _t in range(maxi(0, amount)):
		if is_dead:
			return
		_tick_action_clocks(player_node)

func _async_actions() -> Array:
	var out: Array = []
	for a in actions:
		if is_async_action(a) and not is_trigger_action(a):
			out.append(a)
	return out

## A Sync action that may start whatever the Async clocks are doing: a move
## (designer, 2026-11-04). Two Async clocks of different lengths are rarely
## at 0 together — the Sabertooth's Track 10 and Sunken Bite 15 only every 30
## tempo — and the gate kept it from closing on its prey at all.
func _sync_can_start(action: Dictionary) -> bool:
	return MOVEMENT_ACTIONS.has(str(action.get("name", "")))

func _all_async_idle() -> bool:
	for a in _async_actions():
		if int(_async_counters.get(str(a["name"]), 0)) > 0:
			return false
	return true

func is_channeling() -> bool:
	return not _channel_action.is_empty()

## The apply_debuff key behind a get_active_effects() name ("" when the
## effect has no re-applicable key: Taunt, Fear, Exposed, Tree…).
static func debuff_key_for_effect(effect_name: String) -> String:
	const KEYS := {
		"Slow": "slow", "Cursed": "cursed", "Disarm": "disarmed", "Marked": "marked",
		"Silenced": "silenced", "Choke": "choke_dot", "Stun": "stun", "Polymorph": "polymorph",
		"Frozen": "cold", "Burn": "burn", "Cold": "cold", "Poison": "poison", "Shock": "shock",
		"Bleed": "bleed", "Vulnerable": "vulnerable", "Weaken": "weaken", "Rooted": "root",
		"Disarmed": "disarm_attacks", "Narashimha": "narashimha",
	}
	return str(KEYS.get(effect_name, ""))

func _reset_action_clocks() -> void:
	## Every clock back to zero: the sync action is dropped, Async counters
	## restart, a channel breaks. Used by stun/freeze, death, and setup.
	action_tempo_counter = 0
	chosen_action = {}
	_async_counters.clear()
	_action_damage.clear()
	# Ifrit: a stun, freeze or death cuts the breath short — the breath is
	# over, so the tiles' last 3 tempo begin.
	if enemy_type == EnemyType.IFRIT:
		_ifrit_breath_over()
	_channel_action = {}
	_channel_remaining = 0
	_channel_kind = ""
	# Async clocks always go first: a Sync clock waits for their first gap.
	_async_gap = _async_actions().is_empty()

func _tick_action_clocks(player_node: Node3D) -> void:
	## One tempo of the action clocks, keyword by keyword:
	##  Channel  — nothing else moves; the channel runs down and resolves.
	##  Async    — every Async clock counts, and fires on its own.
	##  Sync     — the chosen action counts only once it has started, and it
	##             may start only when no Async clock is mid-count.
	var can_act := _can_act_now(player_node)

	if is_channeling():
		if can_act:
			_channel_remaining -= 1
			if _channel_remaining <= 0:
				_resolve_channel(player_node)
		return

	var gap := _async_gap

	for a in _async_actions():
		var nm := str(a["name"])
		_async_counters[nm] = int(_async_counters.get(nm, 0)) + 1

	if chosen_action.is_empty() and can_act:
		_choose_action(player_node)
	if not chosen_action.is_empty() and (action_tempo_counter > 0 or gap or _sync_can_start(chosen_action)):
		action_tempo_counter += 1
	_update_draw(player_node)

	if can_act:
		_fire_ready_async(player_node)
		if not is_channeling():
			_fire_ready_sync(player_node)

	_async_gap = _all_async_idle()

## The Archer Rat's draw: with a Shoot armed and DRAW_TEMPO tempo (or
## fewer) left on it, the figure turns to its target and draws its string,
## holding at full draw until the shot fires (the Attack sheet then plays
## the release). A shot given up before it fires lets the draw go.
func _update_draw(player_node: Node3D) -> void:
	var shooting: bool = not chosen_action.is_empty() and str(chosen_action.get("name", "")) == "shoot"
	if shooting and action_tempo_counter > 0 and _effective_cost(chosen_action) - action_tempo_counter <= DRAW_TEMPO:
		if not _bow_drawn:
			_bow_drawn = true
			var target: Node3D = _move_target_for(player_node)
			if _enemy_figure and is_instance_valid(target):
				var to_target: Vector3 = target.global_position - global_position
				_enemy_figure.set_facing_from_velocity(Vector3(to_target.x, 0, to_target.z))
			_play_enemy_animation("draw")
	elif _bow_drawn and not shooting:
		_bow_drawn = false
		_play_enemy_animation("idle")


func _move_target_for(player_node: Node3D) -> Node3D:
	if taunt_target and is_instance_valid(taunt_target):
		return taunt_target
	# Sabertooth: Track's quarry overrides whoever the spawner points it at
	# (a Taunt still wins — it is the player's own forced-target tool).
	if enemy_type == EnemyType.SABERTOOTH:
		var quarry := _track_quarry()
		if quarry != null:
			return quarry
	return player_node

func _effective_cost(action: Dictionary) -> int:
	## Wind-up tempo for an action, plus the debuff taxes that delay it: Sword
	## Breaker on the next melee swing, Slowed on a movement action.
	var cost: int = windup_of(action) + next_action_tempo_tax
	if next_melee_tempo_tax > 0 and not NON_MELEE_ACTIONS.has(str(action["name"])):
		cost += next_melee_tempo_tax
	if slow_stacks > 0 and MOVEMENT_ACTIONS.has(str(action["name"])):
		cost += Debuff.SLOWED_TEMPO_PER_TILE + int(_player_sphere_amp("sphere_slow_amp")) - 1
	# Cold: +1 tempo on an offensive action per 10 stacks.
	if cold_stacks > 0 and is_offensive_action(str(action["name"])):
		cost += Debuff.cold_tempo_tax(cold_stacks)
	# Screecher (sheet): Drift is 4 spaces / 2 tempo unseen, 2 spaces / 5 tempo
	# while its Screech has given it away — the table holds the unseen cost.
	if enemy_type == EnemyType.SCREECHER and _screecher_visible_tempo > 0 and MOVEMENT_ACTIONS.has(str(action["name"])):
		cost += 3
	return cost

func _consume_fire_taxes(action: Dictionary) -> void:
	## The taxes above are paid when the action actually fires.
	if next_action_tempo_tax > 0:
		print("[%s] Haunted Rebuke: action delayed %d tempo" % [enemy_name, next_action_tempo_tax])
		next_action_tempo_tax = 0
	if next_melee_tempo_tax > 0 and not NON_MELEE_ACTIONS.has(str(action["name"])):
		print("[%s] Sword Breaker: swing delayed %d tempo" % [enemy_name, next_melee_tempo_tax])
		next_melee_tempo_tax = 0
	if slow_stacks > 0 and MOVEMENT_ACTIONS.has(str(action["name"])):
		# sheet: the move is taxed while any stack remains; the stacks fall on
		# Slow's own clock (_tick_stack_clock), not with the move.
		print("[%s] Slowed: move delayed %d extra tempo" % [enemy_name,
			Debuff.SLOWED_TEMPO_PER_TILE + int(_player_sphere_amp("sphere_slow_amp")) - 1])

func _fire_ready_sync(player_node: Node3D) -> void:
	if chosen_action.is_empty():
		return
	if action_tempo_counter < _effective_cost(chosen_action):
		return
	_consume_fire_taxes(chosen_action)
	var action: Dictionary = chosen_action
	if channel_of(action) > 0:
		_begin_channel(action, "sync")
		return
	_execute_now(action, player_node)
	action_tempo_counter = 0
	_action_damage.erase(str(action["name"]))
	chosen_action = {}
	# Immediately choose next action so the bar shows what's coming
	_choose_action(player_node)

func _fire_ready_async(player_node: Node3D) -> void:
	for a in _async_actions():
		var nm := str(a["name"])
		if int(_async_counters.get(nm, 0)) < _effective_cost(a):
			continue
		_consume_fire_taxes(a)
		# The clock restarts whether or not the swing lands: an Async action
		# that cannot reach its target when its tempo comes up is spent.
		_async_counters[nm] = 0
		_action_damage.erase(nm)
		if channel_of(a) > 0:
			_begin_channel(a, "async")
			return  # the channel freezes every other clock this tempo
		_execute_now(a, player_node)

func _execute_now(action: Dictionary, player_node: Node3D) -> bool:
	var nm := str(action["name"])
	last_action_label = Enemy.action_label(action)
	action_fired.emit(self, nm)
	# Methodical (designer, 2026-11-07): an attack whose wind-up has run is
	# carried out where it was aimed even if its target stepped away — it
	# does not turn into a chase (see _try_move / _whiff).
	var prev_commit := _committed_action
	_committed_action = "" if MOVEMENT_ACTIONS.has(nm) else nm
	var ok := _execute_action(nm, _move_target_for(player_node))
	if ok:
		idle_tempo = 0  # it acted: no longer sitting idle
		if is_offensive_action(nm):
			_cold_offense()
	_committed_action = prev_commit
	action_finished.emit(self)
	return ok

## Cold bites an enemy for performing an offensive ability: half its stacks
## (rounded down) in damage, then Debuff.COLD_SHED_PER_OFFENSE stacks are shed.
func _cold_offense() -> void:
	if cold_stacks <= 0 or is_dead:
		return
	var bite: int = NewCardsH.cold_bite(self, Debuff.cold_offense_damage(cold_stacks))  # Frostbitten: +30%
	var left: int = maxi(0, cold_stacks - Debuff.COLD_SHED_PER_OFFENSE)
	cold_stacks = left
	if left <= 0:
		cold_damage_next = 1
	_dot_hit("Cold", bite, "%d Cold left" % left if left > 0 else "the Cold is shed")
	print("[%s] Cold: %d damage for attacking, %d Cold left" % [enemy_name, bite, left])
	if left <= 0:
		debuff_expired.emit(self, "cold")
	_update_status_indicators()

func _begin_channel(action: Dictionary, kind: String) -> void:
	_channel_action = action
	_channel_kind = kind
	_channel_remaining = channel_of(action)
	if is_moving and not _wandering:
		# Planted: a channel roots the enemy where it stands.
		_move_path.clear()
	print("[%s] Channeling %s (%d tempo)" % [enemy_name, action_label(action), _channel_remaining])
	if windup_of(action) == 0:
		# A stand-alone channel starts counting on the tempo it is chosen.
		_channel_remaining -= 1
		if _channel_remaining <= 0:
			_resolve_channel(_last_seen_target)

func _resolve_channel(player_node: Node3D) -> void:
	var action: Dictionary = _channel_action
	var kind := _channel_kind
	_channel_action = {}
	_channel_remaining = 0
	_channel_kind = ""
	_action_damage.erase(str(action["name"]))
	_execute_now(action, player_node)
	if kind == "sync":
		action_tempo_counter = 0
		chosen_action = {}
		_choose_action(player_node)
	elif kind == "async":
		_async_counters[str(action["name"])] = 0

func _break_channel(reason: String) -> void:
	## Disrupted: the channel collapses and its clock restarts from 0.
	if not is_channeling():
		return
	var action: Dictionary = _channel_action
	var kind := _channel_kind
	_channel_action = {}
	_channel_remaining = 0
	_channel_kind = ""
	_action_damage.erase(str(action["name"]))
	if kind == "sync":
		action_tempo_counter = 0
	elif kind == "async":
		_async_counters[str(action["name"])] = 0
	print("[%s] %s disrupted (%s) — clock restarts" % [enemy_name, action_label(action), reason])
	channel_broken.emit(self, str(action["name"]))

func _on_damage_for_disrupt(hit: int) -> void:
	## Disruptable: damage taken while an action counts (or channels) piles up
	## against its threshold; reaching it restarts that action's clock.
	if hit <= 0:
		return
	if is_channeling():
		var ch := _channel_action
		if disrupt_threshold(ch) > 0:
			var nm := str(ch["name"])
			_action_damage[nm] = int(_action_damage.get(nm, 0)) + hit
			if int(_action_damage[nm]) >= disrupt_threshold(ch):
				_break_channel("%d damage" % int(_action_damage[nm]))
		return
	if not chosen_action.is_empty() and disrupt_threshold(chosen_action) > 0 and action_tempo_counter > 0:
		var snm := str(chosen_action["name"])
		_action_damage[snm] = int(_action_damage.get(snm, 0)) + hit
		if int(_action_damage[snm]) >= disrupt_threshold(chosen_action):
			print("[%s] %s disrupted (%d damage) — clock restarts" % [enemy_name, action_label(chosen_action), int(_action_damage[snm])])
			action_tempo_counter = 0
			_action_damage.erase(snm)
	for a in _async_actions():
		if disrupt_threshold(a) <= 0:
			continue
		var anm := str(a["name"])
		if int(_async_counters.get(anm, 0)) <= 0:
			continue
		_action_damage[anm] = int(_action_damage.get(anm, 0)) + hit
		if int(_action_damage[anm]) >= disrupt_threshold(a):
			print("[%s] %s disrupted (%d damage) — clock restarts" % [enemy_name, action_label(a), int(_action_damage[anm])])
			_async_counters[anm] = 0
			_action_damage.erase(anm)

func fire_trigger(event: String) -> void:
	## Trigger: every action keyed to `event` fires now, clock or no clock.
	## A channeling enemy is busy; a stunned/frozen one cannot react.
	if is_dead or actions.is_empty():
		return
	var target: Node3D = _last_seen_target
	if target == null or not is_instance_valid(target):
		return
	if not _can_act_now(target) or is_channeling():
		return
	for a in actions:
		if str(a.get("trigger", "")) != event:
			continue
		if channel_of(a) > 0:
			_begin_channel(a, "trigger")
			return
		_execute_now(a, target)

func get_display_action() -> Dictionary:
	## What the bar above the head (and the tracker) should show: the channel
	## if one is running, else whichever clock fires soonest. Keys: name,
	## label, counter, cost, kind ("channel" / "async" / "sync"), or {} if idle.
	if is_channeling():
		var total := channel_of(_channel_action)
		return {"name": _channel_action["name"], "label": action_label(_channel_action),
			"counter": total - _channel_remaining, "cost": total, "kind": "channel"}
	var best: Dictionary = {}
	var best_left := 1 << 30
	# A Sync action still waiting for the Async clocks to clear (not started,
	# not a move) is not counting down: it is not what fires soonest, and the
	# bar showed it while an Async action went off unannounced (2026-11-04).
	var sync_counting := action_tempo_counter > 0 or _async_gap or _sync_can_start(chosen_action)
	if not chosen_action.is_empty() and sync_counting:
		var cost := maxi(1, _effective_cost(chosen_action))
		best = {"name": chosen_action["name"], "label": action_label(chosen_action),
			"counter": action_tempo_counter, "cost": cost, "kind": "sync"}
		best_left = cost - action_tempo_counter
	for a in _async_actions():
		var acost := maxi(1, _effective_cost(a))
		var acount := int(_async_counters.get(str(a["name"]), 0))
		if acost - acount < best_left:
			best_left = acost - acount
			best = {"name": a["name"], "label": action_label(a), "counter": acount, "cost": acost, "kind": "async"}
	return best

#endregion
#region AI - ACTION SELECTION
# ============================================
# AI - ACTION SELECTION
# ============================================

func _choose_action(player_node: Node3D) -> void:
	if actions.is_empty() or not player_node:
		chosen_action = {}
		return

	var distance := _get_cell_distance(player_node)

	# Polymorph (Circe's Wand): a pig only walks and bites — no spells,
	# no abilities, whatever the species would normally reach for. The first
	# action not in NON_MELEE_ACTIONS is the type's basic melee attack.
	if polymorph_tempo > 0:
		chosen_action = {}
		if distance <= 1:
			for pig_a in actions:
				if not NON_MELEE_ACTIONS.has(str(pig_a["name"])):
					chosen_action = pig_a
					break
		# Otherwise it walks: its own move action ("move", or the type's
		# goblin_move / hydra_move / scurry...). _get_action("move") fell back
		# to actions[0] — a Fire Goblin Mage pig still cast Ember. With no
		# walk and no bite it simply stands.
		if chosen_action.is_empty():
			chosen_action = _get_action("move") if actions.any(func(a): return str(a["name"]) == "move") else {}
		if chosen_action.is_empty():
			for pig_m in actions:
				if MOVEMENT_ACTIONS.has(str(pig_m["name"])):
					chosen_action = pig_m
					break
		return

	match enemy_type:
		EnemyType.WERERAT:
			_choose_wererat_action(distance)
		EnemyType.SKELETON:
			_choose_skeleton_action(distance)
		EnemyType.ARMORED_TROLL:
			_choose_troll_action(distance)
		EnemyType.ARCHER_RAT:
			_choose_archer_rat_action(distance)
		EnemyType.HYDRA:
			_choose_hydra_action(distance)
		EnemyType.FIRE_GOBLIN_SOLDIER:
			_choose_soldier_action(distance)
		EnemyType.FIRE_GOBLIN_MAGE:
			_choose_mage_action(distance)
		EnemyType.FIRE_GOBLIN_SHAMAN:
			_choose_shaman_action(distance)
		EnemyType.GIANT_BEAVER:
			_choose_beaver_action(distance)
		EnemyType.MINI_BEAR:
			_choose_melee_action(distance, "mini_bear_attack")
		EnemyType.LARGE_BEAR:
			_choose_large_bear_action(distance)
		EnemyType.WOLF:
			_choose_melee_action(distance, "wolf_bite")
		EnemyType.COYOTE:
			_choose_melee_action(distance, "coyote_nip")
		EnemyType.BUGBEAR:
			_choose_melee_action(distance, "bugbear_strike")
		EnemyType.INFECTED_HUNTER:
			_choose_hunter_action(distance)
		EnemyType.GIANT_HAWK:
			_choose_ranged_action(distance, "swoop")
		EnemyType.TREANT:
			_choose_treant_action(distance)
		EnemyType.ICE_MAGE:
			if _can_raise_totem(distance):
				chosen_action = _get_action("raise_totem")
			else:
				_choose_ranged_action(distance, "frost_bolt")
		EnemyType.FIRE_MAGE:
			if _can_raise_totem(distance):
				chosen_action = _get_action("raise_totem")
			else:
				_choose_ranged_action(distance, "fire_bolt")
		EnemyType.SPARK_MAGE:
			if _can_raise_totem(distance):
				chosen_action = _get_action("raise_totem")
			else:
				_choose_ranged_action(distance, "spark_bolt")
		EnemyType.AIR_MAGE:
			if _can_raise_totem(distance):
				chosen_action = _get_action("raise_totem")
			else:
				_choose_ranged_action(distance, "gust")
		EnemyType.EARTH_MAGE:
			if _can_raise_totem(distance):
				chosen_action = _get_action("raise_totem")
			else:
				_choose_melee_action(distance, "boulder")
		# ----- Graveyard act -----
		EnemyType.ZOMBIE:
			_choose_melee_action(distance, "attack")
		EnemyType.WEREWOLF:
			_choose_werewolf_action(distance, _move_target_for(player_node))
		EnemyType.TREASURE_BUNNY:
			# Loot monster: flees for 3 cycles (15 tempo), then vanishes in a
			# puff of smoke — kill it before the clock runs out.
			if _treasure_bunny_tempo >= 15:
				chosen_action = _get_action("vanish")
			else:
				chosen_action = _get_action("flee")
		EnemyType.VAMPIRE:
			_choose_vampire_action(distance)
		EnemyType.NECROMANCER:
			_choose_necromancer_action(distance)
		EnemyType.THANATOS:
			_choose_thanatos_action(distance)
		EnemyType.BONE_DRAGON:
			_choose_bone_dragon_action(distance)
		EnemyType.SPIRIT_COLLECTOR:
			_choose_collector_action(distance, player_node)
		EnemyType.GRAVE_TITAN:
			_choose_titan_action(distance)
		EnemyType.CRYPT_CRAWLER:
			_choose_crawler_action(distance, player_node)
		EnemyType.SCREECHER:
			_choose_melee_action(distance, "screech")
		EnemyType.CONSUMED:
			_choose_melee_action(distance, "attack")
		# ----- Sewer act -----
		EnemyType.SLUDGE:
			_choose_sludge_action(distance)
		EnemyType.PIPE_CRAWLER:
			_choose_melee_action(distance, "pipe_attack")
		EnemyType.SEWER_CROC:
			_choose_melee_action(distance, "croc_bite")
		EnemyType.RAT_KING:
			_choose_rat_king_action(distance, player_node)
		EnemyType.GRAVE_DIGGER:
			_choose_grave_digger_action()
		EnemyType.CERBERUS:
			_choose_cerberus_action(distance)
		EnemyType.SWARM:
			_choose_melee_action(distance, "attack")
		# ----- Mountains act -----
		EnemyType.ICE_TROLL:
			_choose_ice_troll_action(distance)
		EnemyType.WHITE_MANTICORE:
			_choose_manticore_action(distance)
		EnemyType.WYVERN:
			_choose_wyvern_action(distance)
		EnemyType.WEREGOAT:
			_choose_weregoat_action(distance)
		EnemyType.ROC:
			_choose_roc_action(distance)
		EnemyType.SABERTOOTH:
			_choose_sabertooth_action(distance)
		EnemyType.SNOW_WRAITH:
			_choose_snow_wraith_action(distance)
		EnemyType.GRANITE_COLOSSUS:
			chosen_action = {}  # moves TBD on the sheet: it stands
		# ----- Underworld act -----
		EnemyType.IFRIT:
			_choose_ifrit_action(distance)
		EnemyType.INFLAMED_MINOTAUR:
			_choose_minotaur_action(distance)
		EnemyType.DEMON:
			_choose_demon_action(distance)
		EnemyType.ASH_HARPY:
			_choose_harpy_action(distance)
		EnemyType.MAGMA_SPIDER:
			_choose_magma_spider_action(distance)
		EnemyType.MIND_EATER:
			_choose_mind_eater_action(distance)
		EnemyType.SPECTER:
			_choose_specter_action(distance)
		EnemyType.SUCCUBUS:
			_choose_succubus_action(distance)
		# ----- Heavens act -----
		EnemyType.DJINN:
			_choose_ranged_action(distance, "chain_lightning")
		EnemyType.CHERUB:
			_choose_cherub_action(distance)
		_:
			_choose_legacy_action(distance)

	if not chosen_action.is_empty():
		print("[%s] Chose action: %s (cost: %d tempo)" % [enemy_name, chosen_action["name"], chosen_action["tempo_cost"]])
	_ensure_sync_choice(distance)
	# A thrown web is aimed when its wind-up begins (designer, 2026-11-07):
	# if its prey walks off, it lands on the floor where they stood.
	_aim_cell = NO_AIM
	if not chosen_action.is_empty() and AIMED_ACTIONS.has(str(chosen_action["name"])) and grid_manager:
		var aim_at: Node3D = _move_target_for(player_node)
		if is_instance_valid(aim_at):
			_aim_cell = grid_manager.world_to_grid(aim_at.position)

func _ensure_sync_choice(distance: int) -> void:
	## The per-species choosers pick by name; an action tagged Async or
	## Trigger runs off its own clock (or event), so the sync clock falls
	## back to the species' movement when out of reach, else its first Sync
	## action — or idles if there is none.
	if chosen_action.is_empty():
		return
	if not (is_async_action(chosen_action) or is_trigger_action(chosen_action)):
		return
	var fallback: Dictionary = {}
	for a in actions:
		if is_async_action(a) or is_trigger_action(a):
			continue
		var is_move := MOVEMENT_ACTIONS.has(str(a["name"]))
		if distance > attack_range and is_move:
			fallback = a
			break
		if distance <= attack_range and not is_move:
			fallback = a
			break
		if fallback.is_empty():
			fallback = a
	chosen_action = fallback

## How far off (grid squares) this enemy's ranged attack can land on `target`
## right now — 0 when it has none ready. Designer, 2026-11-07: an enemy with a
## ranged attack uses it once in range, rather than walking on to arm's
## length. The walk stops at this reach (move_towards_target): a move wound
## up while the target was out of reach, firing once it has come into reach,
## holds its ground (designer, 2026-11-07: methodical — it does not swap the
## move for an attack mid-wind-up, and never walks itself out of reach or up
## to arm's length). Every reach here must match its chooser above: at
## any distance from 2 to the reach the chooser picks a non-move action, or
## the enemy would stop short and choose to move again forever. Left out on
## purpose: the Weregoat (2-square walk, 8-square charge) and the Ash Harpy
## (1-square walk) can't overshoot, and their attacks also fall back to a
## walk when there is no route or nowhere to land.
## How far each enemy's ranged action reaches (grid steps). One number per
## action, read by its chooser, by its executor and by _ranged_reach, which
## used to repeat the literal in each place.
const HUNTER_HOOK_MIN := 2
const HUNTER_HOOK_RANGE := 7
const HUNTER_NET_RANGE := 3       # TODO(sheet): the sheet gives no range
const TREANT_ROOT_RANGE := 4
const BONE_DRAGON_BREATH_RANGE := 6
const WYVERN_TALON_RANGE := 3
const IFRIT_BREATH_RANGE := 4     # the 5x5 in front reaches 4 tiles out
const IFRIT_BREATH_CHANNEL := 6   # designer, 2026-11-08: the breath goes on 6 more tempo
const IFRIT_BREATH_LINGER := 3    # sheet: "once the breath is over, the fire remains … 3 tempo"
var _ifrit_breath_wall: Dictionary = {}   # main's fire-wall entry for the burning 5x5
const TITAN_BOULDER_RANGE := 3
const DJINN_CHAIN_RANGE := 5

func _ranged_reach(target: Node3D) -> int:
	if target == null or not is_instance_valid(target):
		return 0
	# Polymorphed it only walks and bites; disarmed or silenced its throws and
	# casts fall back to a move; taunted it measures to the taunter while its
	# chooser measures to its usual target — in each case walk in as before.
	if polymorph_tempo > 0 or is_disarmed or is_silenced:
		return 0
	if taunt_target and is_instance_valid(taunt_target):
		return 0
	match enemy_type:
		EnemyType.FIRE_GOBLIN_MAGE, EnemyType.FIRE_GOBLIN_SHAMAN, EnemyType.SLUDGE, \
		EnemyType.GIANT_HAWK, EnemyType.ICE_MAGE, EnemyType.FIRE_MAGE, EnemyType.SPARK_MAGE, \
		EnemyType.AIR_MAGE, EnemyType.NECROMANCER, EnemyType.SNOW_WRAITH, EnemyType.SPECTER, \
		EnemyType.SUCCUBUS, EnemyType.DJINN, EnemyType.CHERUB:
			return int(attack_range)
		EnemyType.THANATOS:
			return THANATOS_BOLT_RANGE
		EnemyType.BONE_DRAGON:
			return BONE_DRAGON_BREATH_RANGE
		EnemyType.IFRIT:
			return IFRIT_BREATH_RANGE
		EnemyType.GRAVE_TITAN:
			return TITAN_BOULDER_RANGE
		EnemyType.TREANT:
			return TREANT_ROOT_RANGE
		EnemyType.WYVERN:
			return WYVERN_TALON_RANGE if _talon_cooldown <= 0 else 0
		EnemyType.INFECTED_HUNTER:
			if _hook_recharge <= 0:
				return HUNTER_HOOK_RANGE
			return HUNTER_NET_RANGE if _net_cooldown <= 0 else 0
		EnemyType.CRYPT_CRAWLER:
			return CRAWLER_WEB_RANGE if _crawler_can_web(target) else 0
		EnemyType.SPIRIT_COLLECTOR:
			return COLLECT_SOUL_RANGE if _collector_can_collect(target) else 0
	return 0

func _get_cell_distance(target_node: Node3D) -> int:
	if grid_manager:
		return grid_manager.get_distance_in_cells(position, target_node.position)
	var diff := target_node.position - position
	return int(Vector3(diff.x, 0, diff.z).length())

func _choose_wererat_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("bite")
	elif distance >= 6:
		chosen_action = _get_action("scurry")
	else:
		chosen_action = _get_action("move")

func _choose_skeleton_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("attack")
	else:
		chosen_action = _get_action("move")

func _choose_troll_action(distance: int) -> void:
	if distance <= 1:
		# 60% smash (heavy), 40% kick (fast)
		if randf() < 0.6:
			chosen_action = _get_action("smash")
		else:
			chosen_action = _get_action("kick")
	else:
		chosen_action = _get_action("move")

func _choose_archer_rat_action(distance: int) -> void:
	# A nest's archer first scrambles up to its cliff top; once it has stood
	# there it plays by the tooltip like any Archer Rat (scurry at ≤2, shoot
	# at 3-6, close in past 6) — it used to hold the perch, shooting even at
	# point blank and never closing in.
	if perch_cell.x >= 0 and not _perch_reached:
		if _at_perch():
			_perch_reached = true
			_home_cell = perch_cell  # idle pacing stays on the cliff top
		else:
			chosen_action = _get_action("get_into_range")
			return
	if distance <= 2:
		# Too close! Scurry away to get distance
		chosen_action = _get_action("scurry_away")
	elif distance > int(attack_range):
		# Out of range - move closer
		chosen_action = _get_action("get_into_range")
	else:
		# In range (3 to attack_range tiles) - shoot!
		chosen_action = _get_action("shoot")

func _at_perch() -> bool:
	return grid_manager != null and perch_cell.x >= 0 \
			and grid_manager.world_to_grid(position) == perch_cell

## --- Rat King ---

func _choose_rat_king_action(distance: int, player_node: Node3D = null) -> void:
	## Wounded past a threshold, the king makes for a nest and feeds on it;
	## otherwise he bites, lays a brood, and repositions like any brute.
	if _nest_target != null and not _nest_available(_nest_target):
		# The nest he was running for is gone (destroyed, or drained): pick
		# another untouched one if any remain, else fight on.
		_nest_target = _pick_nest()
		_nest_stuck = 0
	if _nest_target != null:
		if _cell_adjacent_to(_nest_target):
			chosen_action = _get_action("nest_heal")
		else:
			chosen_action = _get_action("seek_nest")
		return
	# sheet: Infest (5 tempo) comes with no selection rule. Ours: he lays the
	# brood when the player is out of arm's reach and holds no Infest yet;
	# in reach he bites, and while a brood still squirms in the hand he
	# closes in like any brute.
	if distance > 1 and player_node != null and not _hand_has_card_id(player_node, "infest"):
		chosen_action = _get_action("infest")
		return
	_choose_melee_action(distance, "bite")

func _nest_available(nest: Enemy) -> bool:
	return nest != null and is_instance_valid(nest) and nest.is_alive() and not nest.nest_used

func _pick_nest() -> Enemy:
	## A random untouched, still-standing nest from main's list (null if none).
	if not nest_provider.is_valid():
		return null
	var pool: Array = []
	for n in nest_provider.call():
		if n is Enemy and _nest_available(n):
			pool.append(n)
	if pool.is_empty():
		return null
	return pool[randi() % pool.size()]

func _cell_adjacent_to(node: Node3D) -> bool:
	if grid_manager == null:
		return position.distance_to(node.position) <= 1.5
	var a := grid_manager.world_to_grid(position)
	var b := grid_manager.world_to_grid(node.position)
	return maxi(absi(a.x - b.x), absi(a.y - b.y)) <= 1

func _rat_king_consider_nest() -> void:
	## Called on every hit: at 50%, then 30%, then 30% again (he heals in
	## between) the king drops what he is doing and bolts for a nest. A
	## threshold is spent whether or not a nest is left to run to.
	if enemy_type != EnemyType.RAT_KING or is_dead or _nest_target != null:
		return
	if _nest_flights_done >= NEST_FLIGHT_THRESHOLDS.size():
		return
	var threshold: float = NEST_FLIGHT_THRESHOLDS[_nest_flights_done]
	if current_health > max_health * threshold:
		return
	_nest_flights_done += 1
	_nest_target = _pick_nest()
	_nest_stuck = 0
	if _nest_target == null:
		print("[%s] Wounded, but every nest is spent — he fights on!" % enemy_name)
		return
	chosen_action = {}
	action_tempo_counter = 0
	print("[%s] Bolts for the %s nest! (flight %d of %d)" % [enemy_name, _nest_target.nest_label, _nest_flights_done, NEST_FLIGHT_THRESHOLDS.size()])
	_dash_towards_target(_nest_target.position, 6)

func _try_seek_nest() -> bool:
	if _nest_target == null or not _nest_available(_nest_target):
		return false
	var before := position
	_dash_towards_target(_nest_target.position, 5)
	if not is_moving and before.distance_to(position) < 0.01:
		# Hemmed in: give the nest up after a few fruitless tries so the king
		# never idles at a wall while the player stands on the approach.
		_nest_stuck += 1
		if _nest_stuck >= 3:
			print("[%s] Cannot reach the %s nest — gives it up." % [enemy_name, _nest_target.nest_label])
			_nest_target = null
	return true

func _try_nest_heal() -> bool:
	## Feed on the nest: restore its share of max health and drain it for good.
	var nest := _nest_target
	_nest_target = null
	if nest == null or not _nest_available(nest):
		return false
	var amount := maxi(1, roundi(max_health * nest.nest_heal_pct))
	nest.drain_nest()
	_regenerate(amount)
	print("[%s] Feeds on the %s nest: +%d health" % [enemy_name, nest.nest_label, amount])
	return true

## --- Rat King: Infest ---

const INFEST_RADIUS := 10  # sheet: "each rat within a 10 square radius"

func _hand_count_card_id(node: Node3D, cid: String) -> int:
	if node == null or not node.has_method("get_deck_manager"):
		return 0
	var deck = node.get_deck_manager()
	if deck == null or not ("hand" in deck):
		return 0
	var n := 0
	for c in deck.hand:
		if c.card_id == cid:
			n += 1
	return n

func _hand_has_card_id(node: Node3D, cid: String) -> bool:
	if node == null or not node.has_method("get_deck_manager"):
		return false
	var deck = node.get_deck_manager()
	if deck == null or not ("hand" in deck):
		return false
	for c in deck.hand:
		if c.card_id == cid:
			return true
	return false

func _rats_within(radius: int) -> Array:
	## Living rats within `radius` squares of the king (Manhattan, as every
	## range here), the king himself included: Wererats and Archer Rats. The
	## Swarm is bugs and a nest is a structure — neither is a rat (sheet:
	## "each rat ... including himself").
	var out: Array = []
	for e in _sibling_enemies():
		if e.enemy_type in [EnemyType.WERERAT, EnemyType.ARCHER_RAT, EnemyType.RAT_KING] \
				and _cells_between(self, e) <= radius:
			out.append(e)
	return out

func _try_infest(target_node: Node3D) -> bool:
	## Infest (5 tempo): one Infest card into the hand per rat within 10
	## squares, himself included. Each hatches into 2 Wererats beside the
	## holder if it is still in the hand 5 tempo later (DeckManager counts
	## the fuse, hand only); playing it for 50 mana or discarding it ends
	## the brood.
	# The smoke rises about the victim's feet and liquefies into rats as he
	# points; the tick clock waits for it, as it waits for a swing.
	if _enemy_figure and _enemy_figure.has_method("spot_effect") and is_instance_valid(target_node):
		var secs: float = _enemy_figure.spot_effect(target_node.global_position, "infest")
		if secs > 0.0:
			swing_started.emit(self, secs)
	var deck = target_node.get_deck_manager() if target_node.has_method("get_deck_manager") else null
	if deck == null:
		turn_completed.emit()
		return true
	var rats := _rats_within(INFEST_RADIUS)
	var main := get_parent()
	var spawner = main.enemy_spawner if main and "enemy_spawner" in main else null
	for _r in rats:
		var card: Card = Card.create_by_id("infest")
		if spawner:
			# Bound to the spawner, not the king: a brood laid by a king
			# since slain still hatches. Leaving the room frees the spawner,
			# the handler goes invalid, and the card crumbles unhatched.
			card.hatch_handler = Callable(spawner, "spawn_hatchlings").bind(target_node, EnemyType.WERERAT, 2)
		deck.add_card_to_hand(card)
	print("[%s] INFEST — %d brood(s) squirm into the hand (%d rat(s) within %d)" % [enemy_name, rats.size(), rats.size(), INFEST_RADIUS])
	turn_completed.emit()
	return true

## --- Sewer Cobra ---

# sheet: Venom Spray — "range 5 (in a cone, only targeting the immediate
# square in front of it to 4 squares at range 5)". Read here as a forward
# cone down the dominant axis toward the target: at forward distance 1..5
# the half-width is 0, 1, 1, 1, 2 — widths 1, 3, 3, 3, 5 — so it opens from
# the one square in front to a 5-wide row at range 5. TODO(sheet): "4
# squares at range 5" may mean a 4-wide far row; the grid has no even,
# centred row, so the cone ends 5 wide.
const VENOM_CONE_HALF_WIDTH := [0, 1, 1, 1, 2]
const VENOM_POISON := 8        # sheet: 8 poison to all targets in the cone
const VENOM_ARMOR_DAMAGE := 10  # sheet: 10 damage, only to a target with armor
const COBRA_THORNS := 5        # sheet: 5 thorns while it has armor
const COBRA_HEALTH_POISON := 3  # sheet: 3 poison when hit directly to health
const COBRA_EXPOSED_STUN := 3   # sheet: stunned 3 tempo on exposure

func _venom_cone_cells(target_node: Node3D) -> Array:
	if not grid_manager:
		return []
	var my_cell: Vector2i = grid_manager.world_to_grid(position)
	var t_cell: Vector2i = grid_manager.world_to_grid(target_node.position)
	var diff: Vector2i = t_cell - my_cell
	var forward := Vector2i(signi(diff.x), 0) if absi(diff.x) >= absi(diff.y) else Vector2i(0, signi(diff.y))
	if forward == Vector2i.ZERO:
		forward = Vector2i(1, 0)
	var side := Vector2i(-forward.y, forward.x)
	var cells: Array = []
	for f in range(1, VENOM_CONE_HALF_WIDTH.size() + 1):
		var half: int = VENOM_CONE_HALF_WIDTH[f - 1]
		for l in range(-half, half + 1):
			cells.append(my_cell + forward * f + side * l)
	return cells

func _try_venom_spray(target_node: Node3D) -> bool:
	## Venom Spray (15 tempo, Async): 8 Poison to every player-side unit in
	## the cone; one that has armor also takes 10 (armor absorbs it first,
	## as any hit). No armor, no immediate damage — the poison is the bite.
	## The numbers are the sheet's, flat: the band rebalance scales the
	## bite, not the venom. A spray that finds nobody is spent all the same
	## (Async: the clock restarts whether or not it lands).
	var cells := _venom_cone_cells(target_node)
	var hit := 0
	if cells.is_empty():
		# No grid (bare tests): the spray reaches whoever it is aimed at.
		if _get_cell_distance(target_node) <= VENOM_CONE_HALF_WIDTH.size():
			_venom_hit(target_node)
			hit = 1
	else:
		for u in _player_units():
			if not is_instance_valid(u):
				continue
			if grid_manager.world_to_grid(u.position) in cells:
				_venom_hit(u)
				hit += 1
	print("[%s] VENOM SPRAY — %d unit(s) in the cone" % [enemy_name, hit])
	turn_completed.emit()
	return true

func _venom_hit(u: Node3D) -> void:
	_apply_player_debuff(u, Debuff.create(Debuff.DebuffType.POISON, VENOM_POISON, 15))
	if u.has_method("get_stats"):
		var st = u.get_stats()
		if st and st.get_total_armor() > 0:
			_deal_damage_to_player(u, VENOM_ARMOR_DAMAGE, "Venom Spray")

func _cobra_attacker() -> Node3D:
	## Who the cobra answers: the player, as Cerberus's Roar thorns read it
	## (TODO(sheet): co-op — a second player's hit is answered on P1).
	var main := get_parent()
	if main == null or not ("player" in main) or main.player == null or not is_instance_valid(main.player):
		return null
	return main.player

func _cobra_strike_back(dmg: int) -> void:
	## The standing thorns: the attacker's direct hit costs them `dmg`.
	var who := _cobra_attacker()
	if who == null:
		return
	var st = who.get_stats() if who.has_method("get_stats") else null
	if st == null:
		return
	st.take_damage(dmg)
	print("[%s] Thorns bite back for %d (armored)" % [enemy_name, dmg])

func _cobra_poison_attacker(stacks: int) -> void:
	## A hit that cost it health: the attacker is poisoned.
	var who := _cobra_attacker()
	if who == null:
		return
	_apply_player_debuff(who, Debuff.create(Debuff.DebuffType.POISON, stacks, 15))
	print("[%s] Venom in the wound — %d Poison on the attacker" % [enemy_name, stacks])

## --- Grave Digger ---

func _choose_grave_digger_action() -> void:
	## Nothing but the job: walk to the broken stone, then work on it.
	if repair_cell.x < 0:
		chosen_action = {}
		return
	if _cell_adjacent_to_cell(repair_cell):
		chosen_action = _get_action("repair")
	else:
		chosen_action = _get_action("dig_walk")

func _cell_adjacent_to_cell(cell: Vector2i) -> bool:
	if grid_manager == null:
		return false
	var a := grid_manager.world_to_grid(position)
	return maxi(absi(a.x - cell.x), absi(a.y - cell.y)) <= 1

func _try_dig_walk() -> bool:
	if repair_cell.x < 0 or grid_manager == null:
		return false
	if not _start_path(_build_greedy_path(position, repair_cell, maxi(1, int(move_distance)))):
		print("[%s] Cannot get closer to the stone this tempo" % enemy_name)
	return true

func _try_repair() -> bool:
	## The 8 tempo are up: the stone stands again, and the digger is done.
	if repair_cell.x < 0:
		return false
	print("[%s] Sets the gravestone at %s right" % [enemy_name, repair_cell])
	if repair_handler.is_valid():
		repair_handler.call(self)
	return true

## --- Cerberus ---

func _foes_in_play() -> Array:
	## The players Cerberus watches: the spawner's party in co-op, else the
	## scene's one player.
	var main := get_parent()
	if main == null:
		return []
	var out: Array = []
	if "enemy_spawner" in main and main.enemy_spawner and not main.enemy_spawner.players.is_empty():
		for p in main.enemy_spawner.players:
			if is_instance_valid(p) and p.has_method("get_stats") and p.get_stats():
				out.append(p)
	elif "player" in main and main.player and is_instance_valid(main.player) and main.player.has_method("get_stats"):
		out.append(main.player)
	return out

func _choose_cerberus_action(distance: int) -> void:
	## The Sync clock only ever carries Swipe, Roar and Move: Bite and Venom
	## Tail are Async (sheet) and fire on their own clocks whenever they come
	## up in reach. Close in; Roar when the thorns are spent, else Swipe.
	if distance > 1:
		if enemy_thorns <= 0 and randf() < 0.25:
			chosen_action = _get_action("cerberus_roar")
		else:
			chosen_action = _get_action("move")
		return
	if enemy_thorns <= 0 and randf() < 0.35:
		chosen_action = _get_action("cerberus_roar")
	else:
		chosen_action = _get_action("swipe")

func _try_cerberus_bite(target_node: Node3D) -> bool:
	## Bite: 25. Below 66% health the second head bites too (25 + 5 Bleed);
	## below 33% the third head bites as well (25, and the wound feeds him).
	if is_disarmed or not _in_attack_range(target_node):
		# Async: a bite whose tempo comes up out of reach is spent — the Sync
		# clock does the walking, so no _try_move here.
		print("[%s] Bite comes up out of reach — spent" % enemy_name)
		return false
	var dmg: int = attack_damage + strengthen_stacks
	_deal_damage_to_player(target_node, dmg, "Bite")
	if current_health * 3 < max_health * 2:
		_deal_damage_to_player(target_node, dmg, "Second Head")
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.BLEED, 5, 15))
	if current_health * 3 < max_health:
		# "He feeds on the wound": only the health the third head actually
		# took heals him — armor, a wall, ice or halving can leave no wound.
		var hp_before := _wound_health(target_node)
		_deal_damage_to_player(target_node, dmg, "Third Head")
		var wound := maxi(0, hp_before - _wound_health(target_node))
		if wound > 0:
			_regenerate(wound)
	turn_completed.emit()
	return true

func _try_swipe(target_node: Node3D) -> bool:
	## Swipe: no wound of its own, but 8 Bleed.
	return _try_elemental(target_node, 0, "Swipe", {"bleed": 8})

func _try_venom_tail(target_node: Node3D) -> bool:
	## Venom Tail: the victim discards 3 random cards and is stunned for 15
	## tempo; when the stun lifts they gain 2 Vulnerable and 10 tempo of Cuffed.
	if is_disarmed or not _in_attack_range(target_node):
		# Async: spent when it comes up out of reach (see Bite).
		print("[%s] Venom Tail comes up out of reach — spent" % enemy_name)
		return false
	if target_node.has_method("get_deck_manager"):
		var deck = target_node.get_deck_manager()
		if deck and "hand" in deck:
			var dropped := 0
			for _i in range(3):
				if deck.hand.is_empty():
					break
				var card = deck.hand[randi() % deck.hand.size()]
				if deck.discard_card_from_hand(card):
					dropped += 1
			print("[%s] Venom Tail: %d card(s) knocked from the hand" % [enemy_name, dropped])
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.STUN, 0, 15))
	_venom_countdown = 15
	_venom_victim = target_node
	turn_completed.emit()
	return true

func _tick_venom(amount: int) -> void:
	## The aftermath lands the moment the victim's Stun is actually gone
	## (sheet: "once the stun is over") — cleansed early counts; the 15-tempo
	## countdown stays as the upper bound should the stun never have landed.
	if _venom_countdown <= 0:
		return
	_venom_countdown = venom_step(_venom_victim, _venom_countdown, amount, enemy_name)
	if _venom_countdown <= 0:
		_venom_victim = null

## One step of a Venom Tail aftermath: returns the countdown left, 0 once the
## 2 Vulnerable and 10 tempo of Cuffed have landed. Static so the spawner can
## run it on after Cerberus is dead (EnemySpawner.adopt_venom).
static func venom_step(victim: Node3D, countdown: int, amount: int, who: String) -> int:
	countdown -= amount
	var stun_gone := false
	if victim != null and is_instance_valid(victim) and victim.has_method("get_debuff_manager"):
		var vdm = victim.get_debuff_manager()
		stun_gone = vdm != null and not vdm.has_debuff(Debuff.DebuffType.STUN)
	if countdown > 0 and not stun_gone:
		return countdown
	if victim != null and is_instance_valid(victim) and victim.has_method("get_debuff_manager"):
		var dm = victim.get_debuff_manager()
		if dm:
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.VULNERABLE, 2, 15))
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.CUFFED, 0, 10))
		print("[%s] The venom lingers: 2 Vulnerable, Cuffed for 10 tempo" % who)
	return 0

func _wound_health(u: Node3D) -> int:
	## Health of a player (stats) or a summon (`health`), for "the wound".
	if u == null or not is_instance_valid(u):
		return 0
	if u.has_method("get_stats"):
		var st = u.get_stats()
		return int(st.current_health) if st else 0
	if "health" in u:
		return int(u.health)
	return _unit_health(u)

func _try_cerberus_roar() -> bool:
	## Roar: 25 armor and 25 thorns.
	_gain_armor(25)
	enemy_thorns += 25
	update_health_display()
	_update_status_indicators()
	print("[%s] ROARS — +25 armor, +25 thorns (%d/%d)" % [enemy_name, current_armor, enemy_thorns])
	turn_completed.emit()
	return true

func _gain_guardian_brace(why: String) -> void:
	_brace_charges += 5
	print("[%s] Guardian of Death (%s): Brace 30%% for %d hits" % [enemy_name, why, _brace_charges])
	_update_status_indicators()

func _within_tiles(node: Node3D, radius: float) -> bool:
	var d := node.position - position
	return Vector3(d.x, 0, d.z).length() <= radius

func _guardian_scan() -> void:
	## Guardian of Death: every unit in play — his foes and his allies (the
	## door among them) — watched for the moment it drops below half health
	## within 8 squares. Each such drop is another 5 hits of Brace; a unit
	## that heals back above half and drops again counts again.
	var units: Array = []
	for p in _foes_in_play():
		var st = p.get_stats()
		units.append([p, st.current_health, st.max_health])
	for e in _sibling_enemies():
		if e != self:
			units.append([e, e.current_health, e.max_health])
	# "Any unit … foe or ally": the players' summons are foes too.
	var main := get_parent()
	if main and "enemy_spawner" in main and main.enemy_spawner:
		for s in main.enemy_spawner.summons:
			if is_instance_valid(s) and s.get("is_dead") != true and "health" in s and "max_health" in s:
				units.append([s, s.health, s.max_health])
	for u in units:
		var key: int = u[0].get_instance_id()
		var below: bool = int(u[1]) * 2 < int(u[2])
		if _guardian_watch.has(key):
			if below and not _guardian_watch[key] and _within_tiles(u[0], GUARDIAN_RADIUS):
				var who: String = u[0].enemy_name if u[0] is Enemy else str(u[0].get("display_name")) if "display_name" in u[0] else "a foe"
				_gain_guardian_brace("%s below half" % who)
		_guardian_watch[key] = below

func _hook_deathyard_dog() -> void:
	## Deathyard Dog: a foe healing within 5 squares gives him 15 Strengthen.
	if _deathyard_hooked:
		return
	var foes := _foes_in_play()
	if foes.is_empty():
		return
	_deathyard_hooked = true
	for p in foes:
		var st = p.get_stats()
		if st.has_signal("healed"):
			st.healed.connect(_on_foe_healed.bind(p))

func _on_foe_healed(amount: int, who: Node3D) -> void:
	if is_dead or amount <= 0 or who == null or not is_instance_valid(who):
		return
	if not _within_tiles(who, DEATHYARD_RADIUS):
		return
	strengthen_stacks += 15
	print("[%s] Deathyard Dog: a foe heals in reach — +15 Strengthen (%d)" % [enemy_name, strengthen_stacks])
	_update_status_indicators()

func _thorns_strike_back() -> void:
	## Roar's thorns: the player's direct hit costs them the thorn damage,
	## and one thorn is spent per hit.
	var main := get_parent()
	if main == null or not ("player" in main) or main.player == null or not is_instance_valid(main.player):
		return
	var st = main.player.get_stats() if main.player.has_method("get_stats") else null
	if st == null:
		return
	var dmg := enemy_thorns
	enemy_thorns -= 1
	st.take_damage(dmg)
	print("[%s] Thorns bite back for %d (%d thorns left)" % [enemy_name, dmg, enemy_thorns])
	_update_status_indicators()

## --- Hell's Door ---

func _door_check_thresholds() -> void:
	## At 75%, 50% and 33% the door seals itself against all damage for 10 tempo.
	for t in DOOR_SEAL_THRESHOLDS:
		if t in _door_thresholds_hit:
			continue
		if current_health > 0 and current_health <= max_health * t:
			_door_thresholds_hit.append(t)
			door_sealed_tempo = DOOR_SEAL_TEMPO
			print("[%s] Seals itself at %d%% — invulnerable for %d tempo" % [enemy_name, int(t * 100), DOOR_SEAL_TEMPO])
	_update_status_indicators()

func drain_nest() -> void:
	## A nest the king has fed on: spent, and it reads so (greyed straw).
	nest_used = true
	if _enemy_figure and "_sprite" in _enemy_figure and _enemy_figure._sprite:
		_enemy_figure._sprite.modulate = Color(0.45, 0.42, 0.4)
	if _enemy_figure and _enemy_figure.has_method("flash"):
		_enemy_figure.flash(Color(0.4, 0.9, 0.5))

func _choose_hydra_action(distance: int) -> void:
	# Once enraged (4th hit) she will heal to full when meaningfully hurt.
	if hydra_heal_unlocked and current_health <= max_health / 2:
		chosen_action = _get_action("hydra_heal")
	elif distance <= 1:
		chosen_action = _get_action("hydra_attack")
	else:
		chosen_action = _get_action("hydra_move")

func _choose_soldier_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("goblin_attack")
	else:
		chosen_action = _get_action("goblin_move")

func _choose_mage_action(distance: int) -> void:
	# attack_range is in world units (~cells); ember when the player is in range.
	if distance <= int(attack_range):
		chosen_action = _get_action("ember")
	else:
		chosen_action = _get_action("goblin_move")

func _choose_shaman_action(distance: int) -> void:
	if distance <= int(attack_range):
		# Heal wounded allies, otherwise lay down a wall of fire.
		if _allies_need_healing() and randf() < 0.5:
			chosen_action = _get_action("sear_wounds")
		else:
			chosen_action = _get_action("fire_wall")
	else:
		chosen_action = _get_action("goblin_move")

func _allies_need_healing() -> bool:
	for e in _sibling_enemies():
		if e.current_health < e.max_health:
			return true
	return false

func _sibling_enemies() -> Array:
	## Living enemies sharing this enemy's parent (the main scene), including self.
	var out: Array = []
	var parent := get_parent()
	if not parent:
		return out
	for child in parent.get_children():
		if child is Enemy and child.is_alive():
			out.append(child)
	return out

## The closest OTHER living enemy within `range_cells` squares (grid distance),
## or null. Ties go to whichever the scene lists first. Shock's arc (shock_arcs) and
## Static Sting use it.
func _nearest_other_enemy(range_cells: int) -> Enemy:
	var best: Enemy = null
	var best_dist: int = range_cells + 1
	for e in _sibling_enemies():
		if e == self:
			continue
		var d: int = _get_cell_distance(e)
		if d < best_dist:
			best_dist = d
			best = e
	return best

## --- Forest-act action selection ---

func _choose_sludge_action(distance: int) -> void:
	# Melee up close, spit at range, otherwise close in.
	if distance <= 1:
		chosen_action = _get_action("sludge_melee")
	elif distance <= int(attack_range):
		chosen_action = _get_action("sludge_spit")
	else:
		chosen_action = _get_action("move")


func _choose_ice_troll_action(distance: int) -> void:
	# In reach: Club or a queued Clobber. sheet: no selection rule is given —
	# an even split is assumed (docs/ENEMY_AUDIT.md, Ice Troll).
	if distance <= 1:
		chosen_action = _get_action("clobber") if randf() < 0.5 else _get_action("ice_club")
	else:
		chosen_action = _get_action("move")

func _choose_melee_action(distance: int, attack_name: String) -> void:
	if distance <= 1:
		chosen_action = _get_action(attack_name)
	else:
		chosen_action = _get_action("move")

func _choose_ranged_action(distance: int, attack_name: String) -> void:
	# Silenced casters cannot fire their spell/ranged attack; they reposition instead.
	if is_silenced:
		chosen_action = _get_action("move")
	elif distance <= int(attack_range):
		chosen_action = _get_action(attack_name)
	else:
		chosen_action = _get_action("move")

func _choose_beaver_action(distance: int) -> void:
	# Chomp queues an immediate Tail Whip follow-up (resolves 2 tempo later).
	if _beaver_followup:
		chosen_action = _get_action("tail_whip")
	elif distance <= 1:
		chosen_action = _get_action("chomp")
	else:
		chosen_action = _get_action("move")

func _choose_hunter_action(distance: int) -> void:
	# Hook reaches out to 7 tiles: ready at once the first time (sheet:
	# "starts charged"), then 8 tempo to recharge after each one. Net Throw
	# whenever it is off its 8-tempo cooldown and the target is close
	# (sheet: no range given — within 3 squares, TODO(sheet)); cleave is the
	# melee swipe.
	if _hook_recharge <= 0 and distance >= HUNTER_HOOK_MIN and distance <= HUNTER_HOOK_RANGE:
		chosen_action = _get_action("hook")
	elif _net_cooldown <= 0 and distance <= HUNTER_NET_RANGE:
		chosen_action = _get_action("net_throw")
	elif distance <= 1:
		chosen_action = _get_action("cleave")
	else:
		chosen_action = _get_action("move")

func _choose_treant_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("treant_slam") if randf() < 0.6 else _get_action("root")
	elif current_health * 2 < max_health:
		# Badly hurt and out of melee: draw deep and mend.
		chosen_action = _get_action("treant_heal")
	elif distance <= TREANT_ROOT_RANGE:
		chosen_action = _get_action("root")
	else:
		chosen_action = _get_action("move")

## --- Elite first-pass action selection ---

func _choose_large_bear_action(distance: int) -> void:
	# Roar softens everything nearby (4-tile radius) between mauls.
	if distance <= 4 and _roar_cooldown <= 0:
		chosen_action = _get_action("roar")
		_roar_cooldown = 15
	elif distance <= 1:
		chosen_action = _get_action("maul")
	else:
		chosen_action = _get_action("move")

func _choose_werewolf_action(distance: int, target: Node3D) -> void:
	# Ramping rhythm: each consecutive claw on the SAME target arms 1 tempo
	# faster (5, 4, 3...); switching targets resets the rhythm. The streak is
	# dropped HERE, when the claw is armed, so the first claw on a new target
	# takes the full 5 (sheet) rather than inheriting the old streak's pace
	# (_try_werewolf_claw restarts the count when it lands). Build a fresh
	# dict so the base action stays 5.
	if target != _ww_last_target:
		_ww_streak = 0
	if distance <= 1:
		var cost: int = maxi(1, 5 - _ww_streak)
		chosen_action = {"name": "werewolf_claw", "tempo_cost": cost}
	else:
		chosen_action = _get_action("move")

func _choose_vampire_action(distance: int) -> void:
	# Absorb is always cast right after a bat-form escape, at any range.
	if _vamp_absorb_pending:
		chosen_action = _get_action("absorb")
	elif distance <= 1:
		chosen_action = _get_action("vampire_bite")
	else:
		chosen_action = _get_action("move")

func _choose_necromancer_action(distance: int) -> void:
	if is_silenced:
		chosen_action = _get_action("move")
	elif distance <= int(attack_range):
		# Keep a small undead retinue up; bolt (and hex) between raises.
		if _necro_summons_alive < 3 and randf() < 0.5:
			chosen_action = _get_action("summon_skeleton")
		else:
			chosen_action = _get_action("dark_bolt")
	else:
		chosen_action = _get_action("move")

## --- Thanatos (first pass) ---
const THANATOS_REAP_BLEED := 6
const THANATOS_BOLT_RANGE := 6
const THANATOS_BOLT_DAMAGE := 15
const THANATOS_SERVANTS := 2

func _choose_thanatos_action(distance: int) -> void:
	## Beside you he reaps (now and then raising a servant); in bolt range he
	## hexes from afar or raises the dead; beyond it he closes in.
	var can_raise := not is_silenced and _necro_summons_alive < THANATOS_SERVANTS
	if distance <= 1:
		chosen_action = _get_action("summon_skeleton") if can_raise and randf() < 0.25 else _get_action("thanatos_reap")
	elif distance <= THANATOS_BOLT_RANGE and not is_silenced:
		chosen_action = _get_action("summon_skeleton") if can_raise and randf() < 0.35 else _get_action("death_bolt")
	else:
		chosen_action = _get_action("move")

func _try_death_bolt(target_node: Node3D) -> bool:
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if _get_cell_distance(target_node) > THANATOS_BOLT_RANGE:
		return _try_move(target_node)
	_deal_damage_to_player(target_node, THANATOS_BOLT_DAMAGE, "Death Bolt")
	if target_node.has_method("get_debuff_manager"):
		var dm = target_node.get_debuff_manager()
		if dm:
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.HEXED, 30, 25))
	turn_completed.emit()
	return true

func _choose_bone_dragon_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("dragon_bite") if randf() < 0.6 else _get_action("breath_swarm")
	elif distance <= BONE_DRAGON_BREATH_RANGE and not is_silenced:
		chosen_action = _get_action("breath_swarm")
	else:
		chosen_action = _get_action("move")

func _choose_manticore_action(distance: int) -> void:
	if distance <= 1:
		if _stinger_cooldown <= 0:
			chosen_action = _get_action("stinger")
		else:
			chosen_action = _get_action("manticore_bite")
	else:
		chosen_action = _get_action("move")

func _choose_wyvern_action(distance: int) -> void:
	# Talon Grab reaches out to 3 tiles (it flies above its target).
	if distance <= WYVERN_TALON_RANGE and _talon_cooldown <= 0:
		chosen_action = _get_action("talon_grab")
	elif distance <= 1:
		chosen_action = _get_action("wyvern_bite")
	else:
		chosen_action = _get_action("move")

func _choose_ifrit_action(distance: int) -> void:
	# Fire Breath covers a 5x5 in front, so it fires from up to 4 tiles out.
	if distance <= 1:
		chosen_action = _get_action("ifrit_attack") if randf() < 0.6 else _get_action("fire_breath")
	elif distance <= IFRIT_BREATH_RANGE and not is_silenced:
		chosen_action = _get_action("fire_breath")
	else:
		chosen_action = _get_action("move")

func _choose_minotaur_action(distance: int) -> void:
	# A queued Bull Rush (armed by Labyrinth Leap) takes priority.
	if _minotaur_rush_pending:
		chosen_action = _get_action("bull_rush")
	elif distance <= 1:
		chosen_action = _get_action("minotaur_attack")
	else:
		chosen_action = _get_action("move")

func _choose_legacy_action(distance: int) -> void:
	## Legacy behavior for MINION/ELITE/BOSS types.
	if distance <= 1:
		for action in actions:
			if action["name"] == "attack":
				chosen_action = action
				return
	chosen_action = _get_action("move")
	if chosen_action.is_empty() and actions.size() > 0:
		chosen_action = actions[0]

func _get_action(action_name: String) -> Dictionary:
	for action in actions:
		if action["name"] == action_name:
			return action
	return actions[0] if actions.size() > 0 else {}

#endregion
#region ACTION EXECUTION
# ============================================
# ACTION EXECUTION
# ============================================

func _execute_action(action_name: String, move_target: Node3D) -> bool:
	# Play animation for this action (the Archer Rat's shot ends its draw).
	# An Async action whose tempo comes up while it cannot land is spent
	# (docs/ENEMY_ACTION_KEYWORDS.md): it plays only when it lands, so the
	# Sabertooth doesn't mime its Sunken Bite at prey five tiles off
	# (designer, 2026-11-04).
	_bow_drawn = false
	var async := _is_async_name(action_name)
	if not async:
		_play_enemy_animation(action_name)
	var ok := _run_action(action_name, move_target)
	if async and ok:
		_play_enemy_animation(action_name)
	return ok

## Whether `action_name` is one of this enemy's Async actions.
func _is_async_name(action_name: String) -> bool:
	for a in actions:
		if str(a["name"]) == action_name:
			return is_async_action(a) and not is_trigger_action(a)
	return false

func _run_action(action_name: String, move_target: Node3D) -> bool:
	match action_name:
		"attack":
			return _try_attack(move_target)
		"move":
			return _try_move(move_target)
		"bite":
			return _try_bite(move_target)
		"scurry":
			return _try_scurry(move_target)
		"kick":
			return _try_kick(move_target)
		"smash":
			return _try_smash(move_target)
		"shoot":
			return _try_shoot(move_target)
		"scurry_away":
			return _try_scurry_away(move_target)
		"get_into_range":
			return _try_get_into_range(move_target)
		"seek_nest":
			return _try_seek_nest()
		"nest_heal":
			return _try_nest_heal()
		"infest":
			return _try_infest(move_target)
		"dig_walk":
			return _try_dig_walk()
		"repair":
			return _try_repair()
		"cerberus_bite":
			return _try_cerberus_bite(move_target)
		"swipe":
			return _try_swipe(move_target)
		"venom_tail":
			return _try_venom_tail(move_target)
		"cerberus_roar":
			return _try_cerberus_roar()
		"hydra_attack":
			return _try_hydra_attack(move_target)
		"hydra_move":
			return _try_move(move_target)
		"hydra_heal":
			return _try_hydra_heal()
		"goblin_attack":
			return _try_goblin_attack(move_target)
		"goblin_move":
			return _try_move(move_target)
		"ember":
			return _try_ember(move_target)
		"fire_wall":
			return _try_fire_wall(move_target)
		"sear_wounds":
			return _try_sear_wounds()
		# ----- Forest act -----
		"chomp":
			return _try_chomp(move_target)
		"tail_whip":
			return _try_tail_whip(move_target)
		"mini_bear_attack":
			return _try_mini_bear_attack(move_target)
		"maul":
			return _try_maul(move_target)
		"roar":
			return _try_roar(move_target)
		"wolf_bite":
			return _try_wolf_bite(move_target)
		"coyote_nip":
			return _try_elemental(move_target, attack_damage, "Nip")
		"bugbear_strike":
			return _try_bugbear_strike(move_target)
		"cleave":
			return _try_cleave(move_target)
		"net_throw":
			return _try_net_throw(move_target)
		"swoop":
			return _try_swoop(move_target)
		"hook":
			return _try_hook(move_target)
		"treant_slam":
			return _try_elemental(move_target, attack_damage, "Slam")
		"root":
			return _try_root(move_target)
		"treant_heal":
			_regenerate(_treant_heal_amount()); turn_completed.emit(); return true
		"frost_bolt":
			return _try_elemental(move_target, attack_damage, "Frost Bolt", {"slow": 1})
		"fire_bolt":
			return _try_elemental(move_target, attack_damage, "Fire Bolt", {"burn": attack_burn})
		"spark_bolt":
			return _try_elemental(move_target, attack_damage, "Spark", {"shock": attack_shock})
		"gust":
			return _try_elemental(move_target, attack_damage, "Gust")
		"boulder":
			return _try_elemental(move_target, attack_damage, "Boulder")
		# ----- Graveyard act -----
		"werewolf_claw":
			return _try_werewolf_claw(move_target)
		"vampire_bite":
			return _try_vampire_bite(move_target)
		"absorb":
			return _try_vampire_absorb()
		"flee":
			return _try_flee(move_target)
		"vanish":
			return _try_vanish()
		"dark_bolt":
			return _try_necro_bolt(move_target)
		"thanatos_reap":
			return _try_elemental(move_target, attack_damage, "Reap", {"bleed": THANATOS_REAP_BLEED})
		"death_bolt":
			return _try_death_bolt(move_target)
		"summon_skeleton":
			return _try_necro_summon(move_target)
		"raise_totem":
			return _try_raise_totem()
		"dragon_bite":
			return _try_elemental(move_target, attack_damage, "Bite")
		"breath_swarm":
			return _try_breath_swarm(move_target)
		"collector_swing":
			return _try_elemental(move_target, attack_damage + strengthen_stacks, "Strike")
		"collect_soul":
			return _try_collect_soul(move_target)
		"titan_smash":
			return _try_elemental(move_target, attack_damage, "Smash")
		"boulder_roll":
			return _try_boulder_roll(move_target)
		"crawler_bite":
			return _try_crawler_bite(move_target)
		"web":
			return _try_crawler_web(move_target)
		"screech":
			return _try_screech(move_target)
		# ----- Sewer act -----
		"sludge_melee":
			return _try_elemental(move_target, attack_damage, "Sludge")
		"sludge_spit":
			return _try_sludge_spit(move_target)
		"pipe_attack":
			return _try_pipe_claw(move_target)
		"croc_bite":
			return _try_elemental(move_target, attack_damage, "Bite")
		"venom_spray":
			return _try_venom_spray(move_target)
		# ----- Mountains act -----
		"ice_club":
			return _try_ice_club(move_target)
		"clobber":
			return _try_clobber(move_target)
		"manticore_bite":
			return _try_elemental(move_target, attack_damage, "Bite")
		"stinger":
			return _try_stinger(move_target)
		"wyvern_bite":
			return _try_elemental(move_target, attack_damage, "Bite")
		"talon_grab":
			return _try_talon_grab(move_target)
		# ----- Underworld act -----
		"ifrit_attack":
			return _try_elemental(move_target, attack_damage, "Attack")
		"fire_breath":
			return _try_fire_breath(move_target)
		"breathe_on":
			# The channel has run its 6 tempo: the breath is over and the
			# tiles burn 3 tempo more.
			print("[%s] The breath gutters out" % enemy_name)
			_ifrit_breath_over()
			turn_completed.emit()
			return true
		"minotaur_attack":
			return _try_elemental(move_target, attack_damage + strengthen_stacks, "Attack", {"burn": attack_burn})
		"bull_rush":
			return _try_bull_rush(move_target)
		# ----- Heavens act -----
		"chain_lightning":
			return _try_chain_lightning(move_target)
		# ----- Mountains act, second pass (the enemy sheet) -----
		"hoof_punch":
			return _try_elemental(move_target, attack_damage, "Hoof Punch")
		"goat_charge":
			return _try_goat_charge(move_target)
		"dive_bomb":
			return _try_dive_bomb(move_target)
		"eye_scrape":
			return _try_eye_scrape(move_target)
		"roc_retreat":
			return _try_roc_retreat(move_target)
		"track":
			return _try_track(move_target)
		"bite_and_claw":
			return _try_bite_and_claw(move_target)
		"sunken_bite":
			return _try_sunken_bite(move_target)
		"snowball":
			return _try_snowball(move_target)
		"ice_blast":
			return _try_ice_blast(move_target)
		# ----- Underworld act, second pass -----
		"mimic":
			return _try_mimic(move_target)
		"demon_cuff":
			return _try_demon_cuff(move_target)
		"demon_attack":
			return _try_elemental(move_target, attack_damage, "Attack")
		"peck":
			return _try_harpy_peck(move_target)   # only the Ash Harpy pecks
		"card_steal":
			return _try_card_steal(move_target)
		"fire_web":
			return _try_fire_web(move_target)
		"fire_bounce":
			return _try_fire_bounce(move_target)
		"mind_slow":
			return _try_mind_slow(move_target)
		"mind_cuff":
			return _try_mind_cuff(move_target)
		"spirit_spit":
			return _try_spirit_spit(move_target)
		"specter_vanish":
			return _try_specter_vanish()
		"mana_drain":
			return _try_mana_drain(move_target)
		"damaging_snap":
			return _try_damaging_snap(move_target)
		# ----- Heavens act, second pass -----
		"loves_arrow":
			return _try_loves_arrow(move_target)
		_:
			push_warning("[%s] Unknown action: %s" % [enemy_name, action_name])
			return false

func _try_hydra_attack(target_node: Node3D) -> bool:
	if is_disarmed:
		return _try_move(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage + strength, "Strike")
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_hydra_heal() -> bool:
	## Heals to full (only used once the 4th hit has enraged her).
	_regenerate(max_health)
	print("[%s] Regrows her heads — healed to full!" % enemy_name)
	hydra_hits_since_heal = 0
	_hydra_wear_heads()   # every head back
	# The heal itself — rising onto her hind legs as the new heads sprout —
	# lives with her full heads' sheets, so it plays once she wears them
	# (the action's own call came while she still had three).
	if _enemy_figure:
		_enemy_figure.play_action("hydra_heal")
	turn_completed.emit()
	return true

func _try_goblin_attack(target_node: Node3D) -> bool:
	if is_disarmed:
		return _try_move(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Strike")
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_ember(target_node: Node3D) -> bool:
	## Fire Goblin Mage: ranged ember — damage plus 1 burn.
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Ember")
		_apply_burn_to_player(target_node, 1)
		_throw_at(target_node, "ember")   # the ember flies from its hand to the target
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_fire_wall(target_node: Node3D) -> bool:
	## Fire Goblin Shaman: raises a wall of fire in the player's path. Damage and
	## burn are only dealt if the player walks into it (handled by Main).
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if not _in_attack_range(target_node):
		return _try_move(target_node)
	if not grid_manager:
		turn_completed.emit()
		return true
	var player_cell := grid_manager.world_to_grid(target_node.position)
	var my_cell := grid_manager.world_to_grid(position)
	# A 3-tile wall one step in front of the player (toward the shaman).
	var dir := my_cell - player_cell
	var step = Vector2i(signi(dir.x), signi(dir.y))
	if step == Vector2i.ZERO:
		step = Vector2i(1, 0)
	var center = player_cell + step
	var perp = Vector2i(step.y, step.x)  # perpendicular
	if perp == Vector2i.ZERO:
		perp = Vector2i(0, 1)
	var tiles: Array = [center, center + perp, center - perp]
	var main := get_parent()
	if main and main.has_method("register_fire_wall"):
		main.register_fire_wall(tiles, attack_damage, 3, 6, -1, null, 0, "wall")   # his own wall art
	print("[%s] Raises a wall of fire!" % enemy_name)
	turn_completed.emit()
	return true

func _try_sear_wounds() -> bool:
	## Fire Goblin Shaman: 2 damage to ALL allies (can kill), then heals the
	## survivors for 6.
	# Sear Wounds is a cast; silence mutes it and the shaman forfeits the action.
	if is_silenced:
		print("[%s] Silenced — cannot Sear Wounds." % enemy_name)
		turn_completed.emit()
		return true
	var allies := _sibling_enemies()
	for a in allies:
		if is_instance_valid(a):
			a.take_damage(2, false)  # from_player = false (a Hydra still counts the hit)
	for a in allies:
		if is_instance_valid(a) and a.is_alive():
			a._regenerate(6)
	print("[%s] Sears wounds — 2 to all, then heals 6." % enemy_name)
	turn_completed.emit()
	return true

func _apply_burn_to_player(player_node: Node3D, stacks: int) -> void:
	if not player_node.has_method("get_debuff_manager"):
		return
	var dm = player_node.get_debuff_manager()
	if not dm:
		return
	for i in range(stacks):
		dm.apply_debuff(Debuff.new(Debuff.DebuffType.BURN, 1))

#endregion
#region FOREST ACT
# ============================================
# FOREST ACT — ACTIONS & HELPERS
# ============================================

## Reach is measured in grid steps (no diagonals), the same distance the
## choosers use to pick an attack, so a swing lined up at arm's length
## cannot land on a target that stepped diagonally away — and a melee
## reach of 1.5 means the four neighbouring tiles, never the corners.
func _in_attack_range(target_node: Node3D) -> bool:
	return _get_cell_distance(target_node) <= int(attack_range)

func _apply_player_debuff(player_node: Node3D, debuff) -> void:
	if player_node and player_node.has_method("get_debuff_manager"):
		var dm = player_node.get_debuff_manager()
		if dm:
			# Elixir converts only the caster's OWN poison: an enemy's poison
			# that lands mid-play (the Sewer Cobra's poison-back) still poisons.
			var ex_was: bool = Card.elixir_poison_heals
			Card.elixir_poison_heals = false
			dm.apply_debuff(debuff)
			Card.elixir_poison_heals = ex_was

func _blind_player(player_node: Node3D, stacks: int = 1) -> void:
	## Blind: the DebuffManager is the source of truth (Card.execute reads it);
	## the debuff is stack-clocked — `stacks` stacks, 5 tempo each on its own
	## clock. The old PlayerStats.is_blinded / blind_tempo flags are not set.
	_apply_player_debuff(player_node, Debuff.create(Debuff.DebuffType.BLIND, stacks))
	print("[%s] Blinds the target!" % enemy_name)

## Generic elemental strike: moves into range if needed, otherwise hits for `dmg`
## (using this enemy's damage_type) and applies any debuffs in `opts`.
## The Sludge's Spit (range 6): it hurls the ball of slime it holds at its
## prey (designer's throw board, 2026-11-04) — the ball flies there and the
## tick clock waits for it. Out of range or disarmed, it moves instead.
func _try_sludge_spit(target_node: Node3D) -> bool:
	var thrown := not is_disarmed and is_instance_valid(target_node) and _in_attack_range(target_node)
	var ok := _try_elemental(target_node, attack_damage, "Spit")
	if thrown:
		_throw_at(target_node, "sludge_spit")
	return ok

func _try_elemental(target_node: Node3D, dmg: int, label: String, opts := {}) -> bool:
	if is_disarmed:
		return _try_move(target_node)
	if not _in_attack_range(target_node):
		return _try_move(target_node)
	_deal_damage_to_player(target_node, dmg, label)
	if int(opts.get("burn", 0)) > 0:
		_apply_burn_to_player(target_node, int(opts["burn"]))
	if int(opts.get("shock", 0)) > 0:
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.SHOCKED, int(opts["shock"]), 15))
	if int(opts.get("slow", 0)) > 0:
		_apply_player_debuff(target_node, Debuff.create_slowed(int(opts["slow"]), enemy_name))
	if int(opts.get("bleed", 0)) > 0:
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.BLEED, int(opts["bleed"]), 15))
	turn_completed.emit()
	return true

func _try_chomp(target_node: Node3D) -> bool:
	if not is_disarmed and _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Chomp")
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.STUN, 0, 3))
		_beaver_followup = true  # queue the Tail Whip follow-up
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_tail_whip(target_node: Node3D) -> bool:
	_beaver_followup = false
	if not is_disarmed and _in_attack_range(target_node):
		_deal_damage_to_player(target_node, maxi(1, roundi(6 * _pps_dmg)), "Tail Whip")
		# Vulnerable: target takes extra damage (5 stacks, 5 tempo each).
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.VULNERABLE, 5, 15))
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_mini_bear_attack(target_node: Node3D) -> bool:
	return _try_elemental(target_node, attack_damage + pack_attack_bonus, "Swipe")

func _try_maul(target_node: Node3D) -> bool:
	# Rage of the bear: below half health, attacks deal 1.5x and apply double
	# bleed (and the bear feeds on bleed damage — see main.on_player_bled).
	var dmg: int = attack_damage + strengthen_stacks
	var bleed: int = bleed_on_attack
	if current_health * 2 < max_health:
		dmg = roundi(dmg * 1.5)
		bleed *= 2
	return _try_elemental(target_node, dmg, "Maul", {"bleed": bleed})

func _try_wolf_bite(target_node: Node3D) -> bool:
	var dmg := attack_damage + (2 if _wolf_aura_active() else 0)
	return _try_elemental(target_node, dmg, "Bite")

func _try_bugbear_strike(target_node: Node3D) -> bool:
	# First Strike: if the player has not hit this bugbear yet, +8 damage.
	var dmg := attack_damage + (BUGBEAR_FIRST_STRIKE if hits_taken == 0 else 0)
	return _try_elemental(target_node, dmg, "Strike")

func _try_swoop(target_node: Node3D) -> bool:
	if not is_disarmed and _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Swoop")
		if randf() < attack_blind_chance:
			_blind_player(target_node, 1)  # sheet: "Blind for 5 tempo" = one 5-tempo stack
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_hook(target_node: Node3D) -> bool:
	## Reach out (range 2-7) and reel the player in to just in front of the hunter.
	var dist := _get_cell_distance(target_node)
	if dist < HUNTER_HOOK_MIN or dist > HUNTER_HOOK_RANGE:
		return _try_move(target_node)
	if grid_manager:
		var my_cell := grid_manager.world_to_grid(position)
		var pl_cell := grid_manager.world_to_grid(target_node.position)
		var dir := pl_cell - my_cell
		var dest := Vector2i(my_cell.x + signi(dir.x), my_cell.y + signi(dir.y))
		var world := grid_manager.grid_to_world(dest)
		if dungeon_manager:
			world.y = dungeon_manager.get_elevation_world_y(dest)
		# The chain runs out from his hand (the designer's hook board,
		# 2026-11-06) and reels them in when the hook bites; without it they
		# are pulled in at once.
		var reel := 0.0
		if _enemy_figure and _enemy_figure.has_method("throw_chain"):
			reel = _enemy_figure.throw_chain(target_node, world, "hook")
		if reel > 0.0:
			swing_started.emit(self, reel)
		else:
			target_node.target_position = world
			if "is_moving" in target_node:
				target_node.is_moving = true
	print("[%s] Hooks the target and reels them in!" % enemy_name)
	_hook_recharge = 8  # sheet: Hook's 8 tempo — the next one needs winding again
	turn_completed.emit()
	return true

func _try_cleave(target_node: Node3D) -> bool:
	## Cleave (sheet): 8 damage to the three squares in front of the hunter —
	## the adjacent cell toward the target and the two beside it, the same row
	## the Shaman's fire wall uses. Every player-side unit standing there is
	## hit, summons included. A diagonal target takes the dominant axis as
	## "front" (ties go to x), which still covers the diagonal cell itself.
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	if not grid_manager:
		_deal_damage_to_player(target_node, attack_damage, "Cleave")
		turn_completed.emit()
		return true
	var my_cell: Vector2i = grid_manager.world_to_grid(position)
	var dir: Vector2i = grid_manager.world_to_grid(target_node.position) - my_cell
	var step := Vector2i(signi(dir.x), 0) if absi(dir.x) >= absi(dir.y) else Vector2i(0, signi(dir.y))
	if step == Vector2i.ZERO:
		step = Vector2i(1, 0)
	var perp := Vector2i(step.y, step.x)
	var center := my_cell + step
	var front: Array = [center, center + perp, center - perp]
	var hit := 0
	for u in _player_units():
		if not is_instance_valid(u):
			continue
		if grid_manager.world_to_grid(u.position) in front:
			_deal_damage_to_player(u, attack_damage, "Cleave")
			hit += 1
	if hit == 0:
		# The target stands in reach but off the three squares (a diagonal
		# nobody else fills): the swing still lands on them.
		_deal_damage_to_player(target_node, attack_damage, "Cleave")
	print("[%s] Cleaves the ground in front — %d caught" % [enemy_name, maxi(1, hit)])
	turn_completed.emit()
	return true

func _try_net_throw(target_node: Node3D) -> bool:
	## Net Throw (sheet): "apply weighted to the target's entire hand" — one
	## Weighted stack per card held, so every card costs +2 tempo until that
	## many have been played (the closest the stack-driven debuff comes to a
	## whole hand). 2 tempo, then 8 tempo of cooldown. The sheet gives no
	## range: within 3 squares (TODO(sheet)).
	if is_disarmed or _get_cell_distance(target_node) > HUNTER_NET_RANGE:
		return _try_move(target_node)
	var hand_size := 0
	if target_node.has_method("get_deck_manager"):
		var deck = target_node.get_deck_manager()
		if deck and "hand" in deck:
			hand_size = deck.hand.size()
	_net_cooldown = 8
	if hand_size <= 0:
		print("[%s] Net Throw finds an empty hand — nothing to weigh down" % enemy_name)
		turn_completed.emit()
		return true
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.WEIGHTED, hand_size))
	print("[%s] Net Throw — the whole hand is Weighted (%d)" % [enemy_name, hand_size])
	turn_completed.emit()
	return true

func _try_root(target_node: Node3D) -> bool:
	if _get_cell_distance(target_node) > TREANT_ROOT_RANGE:
		return _try_move(target_node)
	# Rooted: pinned in place (can still attack) for ~8 tempo.
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.ROOTED, 0, 8))
	print("[%s] Roots erupt — the target is pinned!" % enemy_name)
	turn_completed.emit()
	return true

func _wolf_aura_active() -> bool:
	for e in _sibling_enemies():
		if e != self and e.enemy_type == EnemyType.WOLF and position.distance_to(e.position) <= 4.0:
			return true
	return false

func _treant_heal_amount() -> int:
	var amt = 5
	var pct := float(current_health) / float(max_health) * 100.0
	if pct < 60.0:
		amt += 2 * int((60.0 - pct) / 10.0)
	return amt

func _try_pipe_claw(target_node: Node3D) -> bool:
	## Pipe Crawler: claw with a 25% chance to disarm the player (5 tempo).
	if is_disarmed:
		return _try_move(target_node)
	if not _in_attack_range(target_node):
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Claw")
	if randf() < 0.25:
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.DISARM, 0, 5))
		print("[%s] Claw knocks the weapon loose — disarmed!" % enemy_name)
	turn_completed.emit()
	return true

#endregion
#region ELITE FIRST PASS
# ============================================
# ELITE FIRST PASS — ACTIONS & HELPERS
# ============================================

## Every player-side unit on the field: the player(s), plus their living
## summons (co-op aware, mirrors EnemySpawner._target_for's candidate list).
func _player_units() -> Array:
	var out: Array = []
	var main := get_parent()
	if not main:
		return out
	if "enemy_spawner" in main and main.enemy_spawner:
		var sp = main.enemy_spawner
		var ps: Array = sp._living_players()
		if ps.is_empty() and sp.player and is_instance_valid(sp.player) and sp.player.get("untargetable") != true:
			ps = [sp.player]
		out = ps + sp._living_summons()
	elif "player" in main and main.player and is_instance_valid(main.player):
		out = [main.player]
	return out

func _unit_health(u: Node3D) -> int:
	if u.has_method("get_stats"):
		var st = u.get_stats()
		if st:
			return int(st.current_health)
	if "current_health" in u:
		return int(u.current_health)
	if "health" in u:
		return int(u.health)  # summons keep theirs in `health`
	return 0

func _cells_between(a: Node3D, b: Node3D) -> int:
	if grid_manager:
		return grid_manager.get_distance_in_cells(a.position, b.position)
	var diff := b.position - a.position
	return int(Vector3(diff.x, 0, diff.z).length())

func _cell_is_free(cell: Vector2i) -> bool:
	return not (cell in blocked_tiles) and not (cell in occupied_tiles) and not (cell in _unit_cells())

func _unit_cells() -> Array:
	## Live tiles held by the player side (see unit_cells_provider).
	if unit_cells_provider.is_valid():
		return unit_cells_provider.call()
	return []

func _trim_path_tail() -> void:
	## Drop trailing waypoints that now sit on a unit's tile, so the move ends
	## one tile short instead of on top of a player, summon, or other enemy.
	if _move_path.is_empty() or not grid_manager:
		return
	var taken: Array = _unit_cells()
	for c in occupied_tiles:
		taken.append(c)
	while not _move_path.is_empty():
		var last_cell := grid_manager.world_to_grid(_move_path[_move_path.size() - 1])
		if last_cell in taken:
			_move_path.pop_back()
		else:
			break

## A free world position on/near the given spot (for summon placement).
func _free_cell_near(world_pos: Vector3, radius: int) -> Vector3:
	if not grid_manager:
		return world_pos + Vector3(1, 0, 0)
	var base := grid_manager.world_to_grid(world_pos)
	for r in range(1, radius + 1):
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var cand: Vector2i = base + d * r
			if _cell_is_free(cand):
				var w := grid_manager.grid_to_world(cand)
				if dungeon_manager:
					w.y = dungeon_manager.get_elevation_world_y(cand)
				return w
	return grid_manager.grid_to_world(base)

## A random unoccupied cell roughly `dist` squares from `from_cell` (shrinking
## the throw until something is free).
func _random_free_cell_at_distance(from_cell: Vector2i, dist: int) -> Vector2i:
	for try_dist in range(dist, 0, -1):
		for _attempt in range(8):
			var ang := randf() * TAU
			var cand := from_cell + Vector2i(roundi(cos(ang) * try_dist), roundi(sin(ang) * try_dist))
			# An "unoccupied space" (Talon Grab, Labyrinth Leap) is floor on
			# the map: _cell_is_free alone let a grab drag its prey off the
			# grid or into the rock past the walls. _can_stand_on is that
			# check plus the floor / map test.
			if _can_stand_on(cand):
				return cand
	return from_cell

func _dash_away_from(pos: Vector3, tiles: int) -> void:
	if grid_manager:
		var threat_cell := grid_manager.world_to_grid(pos)
		_start_path(_build_greedy_path(position, threat_cell, tiles, true))
	else:
		var diff := position - pos
		var direction = Vector3(diff.x, 0, diff.z).normalized()
		if direction.length() < 0.1:
			direction = Vector3(1, 0, 0)
		target_position = position + direction * float(tiles)
		is_moving = true

## --- Treasure Bunny ---

func _try_flee(target_node: Node3D) -> bool:
	## Loot monster: always runs AWAY from its pursuer.
	if is_instance_valid(target_node):
		_dash_away_from(target_node.position, maxi(1, int(move_distance)))
	return true

## The designer's vanish smoke (Smoke.png, 2026-11-04): a puff of smoke rises
## where the bunny stood and billows into a cloud with a sad frown; the
## bunny is gone once the cloud covers it (VANISH_COVER_FRAMES in).
const VANISH_COVER_FRAMES := 2.5

var _vanishing := false

func _try_vanish() -> bool:
	## The escape: gone in a puff of smoke — no loot, no XP, no death.
	if _vanishing:
		return true
	_vanishing = true
	print("[%s] Vanishes in a puff of smoke!" % enemy_name)
	var cover := 0.0
	if _enemy_figure and _enemy_figure.has_method("spot_effect"):
		var secs: float = _enemy_figure.spot_effect(global_position, "vanish", 0.0)
		if secs > 0.0:
			swing_started.emit(self, secs)
			var fx = _enemy_figure.last_spot
			cover = VANISH_COVER_FRAMES / (fx._fps if fx else 12.0)
	# The puff covers it before it goes — only while swings are held (with
	# swing hold off, as in the sim, it goes as the action resolves).
	if cover > 0.0 and is_inside_tree() and TempoManager.swing_hold_enabled():
		get_tree().create_timer(cover).timeout.connect(_vanish_now)
	else:
		_vanish_now()
	return true

func _vanish_now() -> void:
	if not is_instance_valid(self) or is_queued_for_deletion():
		return
	var main := get_parent()
	if main and "enemy_spawner" in main and main.enemy_spawner:
		main.enemy_spawner.despawn_enemy(self)
	else:
		queue_free()

## --- Crypt Crawler ---

## Web is thrown (the corpse on its back hurls a ball of web), so it reaches
## past the bite. Designer, 2026-11-07: an enemy with a ranged attack uses it
## when in range — the crawler webs from up to this far, then closes to bite.
## TODO(sheet): the sheet gives no reach (the old in-code reach was 2).
const CRAWLER_WEB_RANGE := 4

## Actions thrown at a square chosen when their wind-up begins (_aim_cell):
## the spiders' webs.
const AIMED_ACTIONS := {"web": true, "fire_web": true}
const NO_AIM := Vector2i(-99999, -99999)
var _aim_cell: Vector2i = NO_AIM

func _choose_crawler_action(distance: int, target: Node3D = null) -> void:
	# In its jaws: after 3 consecutive bites it webs its prey (sheet). Out of
	# reach: it throws the web at prey not already webbed, else closes in.
	if distance <= 1:
		chosen_action = _get_action("web") if _crawler_attack_streak >= 3 else _get_action("crawler_bite")
	elif distance <= CRAWLER_WEB_RANGE and _crawler_can_web(target):
		chosen_action = _get_action("web")
	else:
		chosen_action = _get_action("move")

## Whether a thrown web would do anything: the prey keeps a hand and holds no
## Webbed card yet (a second card would only stack the same lock).
func _crawler_can_web(target: Node3D) -> bool:
	return target != null and is_instance_valid(target) and target.has_method("get_deck_manager") \
			and not _hand_has_card_id(target, "paralysis")

func _try_crawler_bite(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		_crawler_attack_streak = 0  # the chain breaks when it can't keep biting
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Bite")
	_crawler_attack_streak += 1
	turn_completed.emit()
	return true

func _try_crawler_web(target_node: Node3D) -> bool:
	## Webs the target: a Webbed card lands in their hand — they cannot
	## move until it is played (other actions are fine), then it is erased.
	## Aimed when the wind-up began (designer, 2026-11-07): thrown at that
	## square even if the prey has walked off, and then it is strung on the
	## floor there (_lay_floor_web) — the crawler throws again all the same.
	_crawler_attack_streak = 0
	var aim := _aim_cell
	_aim_cell = NO_AIM
	if is_disarmed:
		return _try_move(target_node)
	if aim == NO_AIM or grid_manager == null:
		# Not aimed by the clocks (a direct call): the old reach check.
		if not is_instance_valid(target_node) or _get_cell_distance(target_node) > CRAWLER_WEB_RANGE:
			return _try_move(target_node)
		_web_unit(target_node)
		turn_completed.emit()
		return true
	var victim: Node3D = null
	for u in _player_units():
		if is_instance_valid(u) and grid_manager.world_to_grid(u.position) == aim:
			if victim == null or u == target_node:
				victim = u
	if victim != null:
		_web_unit(victim)
	else:
		_lay_floor_web(aim)
	turn_completed.emit()
	return true

## A Webbed card into the unit's hand, and the web strung about its feet.
func _web_unit(unit: Node3D) -> void:
	if unit.has_method("get_deck_manager"):
		var deck = unit.get_deck_manager()
		if deck:
			deck.add_card_to_hand(Card.create_by_id("paralysis"))
			print("[%s] Webs its prey — Webbed added to the hand!" % enemy_name)
	_web_art_at(unit)

## Webs a crawler has strung on the floor (its prey had walked off). Whoever
## of its foes stands in one is caught by it — Webbed, as a hit would —
## and that web is spent; the webs go when the crawler dies. At most
## CRAWLER_FLOOR_WEBS a crawler: a new one takes the oldest's place.
## TODO(sheet): the designer gave no rule for what a floor web does or how
## long it stays (2026-11-07: "having a web on the ground does not prohibit
## them from shooting again").
const CRAWLER_FLOOR_WEBS := 3
var _floor_webs: Array = []   # [{"cell": Vector2i}], oldest first

func floor_web_cells() -> Array:
	var out: Array = []
	for w in _floor_webs:
		out.append(w["cell"])
	return out

func _lay_floor_web(cell: Vector2i) -> void:
	var web := {"cell": cell}
	_floor_webs.append(web)
	while _floor_webs.size() > CRAWLER_FLOOR_WEBS:
		_floor_webs.pop_front()
	print("[%s] Its prey is gone — the web strings itself across the floor" % enemy_name)
	if _enemy_figure == null or not _enemy_figure.has_method("throw_projectile") or grid_manager == null:
		return
	var at := grid_manager.grid_to_world(cell)
	if dungeon_manager:
		at.y = dungeon_manager.get_elevation_world_y(cell)
	var lands: float = _enemy_figure.throw_projectile(at, "web")
	var done := lands
	_enemy_figure.last_spot = null
	var spread: float = _enemy_figure.spot_effect(at, "web", lands, true)
	var fx = _enemy_figure.last_spot
	if spread > 0.0 and fx is SpotEffect:
		fx.hold_while = func() -> bool:
			return web in _floor_webs   # sprung, replaced, or the crawler gone: it fades
		done = maxf(done, spread)
	if done > 0.0:
		swing_started.emit(self, done)

## Each tempo: a foe standing in one of the crawler's floor webs is caught.
func _check_floor_webs() -> void:
	if _floor_webs.is_empty() or is_dead or grid_manager == null:
		return
	for u in _player_units():
		if not is_instance_valid(u):
			continue
		var c := grid_manager.world_to_grid(u.position)
		for w in _floor_webs:
			if w["cell"] == c:
				_floor_webs.erase(w)
				print("[%s] Its prey blunders into a web on the floor" % enemy_name)
				_web_unit(u)
				break

## The corpse on its back rises and throws a ball of web (the designer's
## board, 2026-11-06); where it lands the web is strung about its victim's
## feet, and stays while they hold the Webbed card. The tick clock waits
## for the ball to land.
func _web_art_at(target_node: Node3D) -> void:
	if _enemy_figure == null or not _enemy_figure.has_method("throw_projectile") or not is_instance_valid(target_node):
		return
	var lands: float = _enemy_figure.throw_projectile(target_node.global_position, "web")
	var done := lands
	_enemy_figure.last_spot = null
	var spread: float = _enemy_figure.spot_effect(target_node.global_position, "web", lands, true)
	var fx = _enemy_figure.last_spot
	if spread > 0.0 and fx is SpotEffect:
		var victim: Node3D = target_node
		fx.hold_while = func() -> bool:
			return is_instance_valid(victim) and _hand_has_card_id(victim, "paralysis")   # (the crawler gone: the web goes too)
		done = maxf(done, spread)
	if done > 0.0:
		swing_started.emit(self, done)

## --- Spirit Collector ---

## Collect Soul draws the soul out across the floor into his lantern (the
## designer's board), so it reaches past his shovel. Designer, 2026-11-07: an
## enemy with a ranged attack uses it when in range.
## TODO(sheet): the sheet gives no reach.
const COLLECT_SOUL_RANGE := 4

func _choose_collector_action(distance: int, target: Node3D = null) -> void:
	if distance <= 1:
		# Mostly swings; now and then it cages a piece of your soul.
		chosen_action = _get_action("collect_soul") if randf() < 0.35 else _get_action("collector_swing")
	elif distance <= COLLECT_SOUL_RANGE and _collector_can_collect(target):
		# From afar he cages a soul while fewer than two of his are held;
		# with two in the hand he walks in to swing.
		chosen_action = _get_action("collect_soul")
	else:
		chosen_action = _get_action("move")

## From range he cages souls until his prey holds this many Release Souls
## (designer, 2026-11-07: two, was one).
const COLLECTOR_SOULS_HELD := 2

func _collector_can_collect(target: Node3D) -> bool:
	return target != null and is_instance_valid(target) and target.has_method("get_deck_manager") \
			and _hand_count_card_id(target, "release_soul") < COLLECTOR_SOULS_HELD

func _try_collect_soul(target_node: Node3D) -> bool:
	## 8 (+ Strengthen) damage, and a 'Release Soul' card lands in the hand —
	## it saps and Drains the holder until played (which strengthens every
	## living collector, see Card._execute_release_soul), then is erased.
	if is_disarmed or _get_cell_distance(target_node) > COLLECT_SOUL_RANGE:
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage + strengthen_stacks, "Collect Soul")
	# He raises the lantern: a soul is drawn out of the victim into it, then
	# one is sent back out to them (the designer's board, 2026-11-06).
	_throw_at(target_node, "collect_soul")
	_throw_at(target_node, "collect_soul_out")
	if target_node.has_method("get_deck_manager"):
		var deck = target_node.get_deck_manager()
		if deck:
			deck.add_card_to_hand(Card.create_by_id("release_soul"))
			print("[%s] Cages a piece of their soul!" % enemy_name)
	turn_completed.emit()
	return true

## --- Grave Titan ---

func _choose_titan_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("titan_smash")
	elif distance <= TITAN_BOULDER_RANGE:
		chosen_action = _get_action("boulder_roll")
	else:
		chosen_action = _get_action("move")

## A thrown attack's projectile (the Titan's boulder, the Wraith's
## snowball): the figure sends it from the hands to the target, and the tick
## clock waits for it to get there as it waits for a swing.
func _throw_at(target_node: Node3D, action: String) -> void:
	if _enemy_figure and _enemy_figure.has_method("throw_projectile") and is_instance_valid(target_node):
		var secs: float = _enemy_figure.throw_projectile(target_node.global_position, action)
		if secs > 0.0:
			swing_started.emit(self, secs)

func _try_boulder_roll(target_node: Node3D) -> bool:
	## Rolls the boulder at anything within 3 squares.
	if is_disarmed or _get_cell_distance(target_node) > TITAN_BOULDER_RANGE:
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Boulder Roll")
	_throw_at(target_node, "boulder_roll")   # the boulder rolls from his hands to the target
	turn_completed.emit()
	return true

## --- Large Bear ---

func _mini_bears_present() -> bool:
	for e in _sibling_enemies():
		if e != self and e.enemy_type == EnemyType.MINI_BEAR:
			return true
	return false

func _try_roar(target_node: Node3D) -> bool:
	## Roar: every enemy of the bear within a 4-square radius is left Vulnerable.
	var roared := false
	for u in _player_units():
		if _cells_between(self, u) <= 4 and u.has_method("get_debuff_manager"):
			var dm = u.get_debuff_manager()
			if dm:
				dm.apply_debuff(Debuff.create(Debuff.DebuffType.VULNERABLE, 1, 15))
				roared = true
	if roared:
		print("[%s] ROARS — everything nearby is Vulnerable!" % enemy_name)
	elif is_instance_valid(target_node):
		return _try_move(target_node)
	turn_completed.emit()
	return true

## --- Werewolf ---

func _try_werewolf_claw(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	# Ramping rhythm: consecutive claws on the SAME target arm 1 tempo faster
	# each time (5, 4, 3...); a new target resets it (read in _choose_werewolf_action).
	_ww_streak = _ww_streak + 1 if target_node == _ww_last_target else 1
	_ww_last_target = target_node
	# +3 vs armor: armour-piercing claws.
	var dmg: int = attack_damage
	var p_stats = target_node.get_stats() if target_node.has_method("get_stats") else null
	if p_stats and p_stats.get_total_armor() > 0:
		dmg += 3
	# A debuffed target gets raked a second time for half damage — and the
	# figure plays the double claw: the slash board's rake with the other
	# arm after the first (SpriteEnemyFigure Attack2), in place of the one
	# swing _execute_action started.
	var dm = target_node.get_debuff_manager() if target_node.has_method("get_debuff_manager") else null
	var rake: bool = dm != null and dm.debuffs.size() > 0
	if rake:
		_play_enemy_animation("werewolf_claw_double")
	_deal_damage_to_player(target_node, dmg, "Claw")
	if rake:
		_deal_damage_to_player(target_node, maxi(1, dmg / 2), "Claw (rake)")
	turn_completed.emit()
	return true

## --- Vampire ---

func _try_vampire_bite(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	# Life steal heals 100% of HEALTH damage dealt — armor chip heals nothing.
	var p_stats = target_node.get_stats() if target_node.has_method("get_stats") else null
	var before: int = p_stats.current_health if p_stats else _unit_health(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Bite")
	var after: int = p_stats.current_health if p_stats else _unit_health(target_node)
	var health_dmg: int = maxi(0, before - after)
	if health_dmg > 0:
		_regenerate(health_dmg)
	turn_completed.emit()
	return true

func _try_vampire_absorb() -> bool:
	## Cast only (and always) right after a bat-form escape: drains the
	## healthiest player-side unit on the map — 20 after the first escape,
	## 10 after the second (10 x charges spent, dwindling).
	var base: int = int(_vamp_absorbs_owed.pop_front()) if not _vamp_absorbs_owed.is_empty() else 10 * (_bat_form_charges + 1)
	_vamp_absorb_pending = not _vamp_absorbs_owed.is_empty()
	var amount: int = maxi(1, roundi(base * _pps_dmg))
	var best: Node3D = null
	var best_hp: int = -1
	for u in _player_units():
		var hp := _unit_health(u)
		if hp > best_hp:
			best_hp = hp
			best = u
	if best != null:
		if best.has_method("get_stats"):
			var st = best.get_stats()
			var before: int = st.current_health if st else 0
			_deal_damage_to_player(best, amount, "Absorb")
			var stolen: int = maxi(0, before - (st.current_health if st else 0))
			_regenerate(stolen)
		elif best.has_method("take_damage"):
			best.take_damage(amount)
			_regenerate(amount)
		print("[%s] Absorbs life from the healthiest target!" % enemy_name)
	turn_completed.emit()
	return true

## --- Necromancer ---

func _try_necro_bolt(target_node: Node3D) -> bool:
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if _get_cell_distance(target_node) > int(attack_range):
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Bolt")
	# Hex: TWO random cards in the hand each cost +30 mana until played
	# (each hex is its own instance claiming its own card).
	if target_node.has_method("get_debuff_manager"):
		var dm = target_node.get_debuff_manager()
		if dm:
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.HEXED, 30, 25))
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.HEXED, 30, 25))
	turn_completed.emit()
	return true

func _try_necro_summon(_target_node: Node3D) -> bool:
	## Raises undead beside the necromancer. FIRST-PASS PLACEHOLDER roster
	## (no summon structure has been specced yet): one skeleton or zombie
	## per cast. What happens when they die is _necro_rise_on_death.
	if is_silenced:
		print("[%s] Silenced — the dead stay dead." % enemy_name)
		turn_completed.emit()
		return true
	var t: EnemyType = EnemyType.SKELETON if randf() < 0.5 else EnemyType.ZOMBIE
	if _necro_spawn(t):
		print("[%s] Raises the dead!" % enemy_name)
	turn_completed.emit()
	return true

func _necro_spawn(t: EnemyType) -> Enemy:
	var main := get_parent()
	if not main or not ("enemy_spawner" in main) or not main.enemy_spawner:
		return null
	var e: Enemy = main.enemy_spawner.spawn_enemy(t, _free_cell_near(position, 2))
	if e:
		_necro_summons_alive += 1
		e.raised_by = self
		e.died.connect(_on_necro_summon_died)
	return e

func _on_necro_summon_died(_e: Enemy) -> void:
	_necro_summons_alive = maxi(0, _necro_summons_alive - 1)

## --- The mages' totems (designer, 2026-11-06: "the 5 wizard types ... all
## will create their own totems"; what each does, the same day: "at least
## for right now"). A mage raises its totem on a free square beside it, one
## standing at a time, and may raise another TOTEM_REBUILD_TEMPO after it is
## broken. A totem is a structure (it holds its square, never acts, no XP, no
## loot, the wave does not wait on it) and crumbles when its mage falls.
##  Air: its vortex drags at the mage's foes — each tile moved within it
##    costs 4 - N extra tempo, N their distance from it (Main.vortex_drag).
##  Earth: heals the mage's allies; the totem itself has thorns.
##  Fire: 3 Burn to every foe within 3 squares every 5 tempo.
##  Ice: explodes when it dies, for 1 damage + 1 a tempo it stood, up to 10;
##    at 10 tempo it goes off by itself.
##  Shock: every 5 tempo hits the nearest foe and Shocks every foe within 4.

const TOTEM_RAISE_TEMPO := 6      # the mage's Raise Totem
const TOTEM_PULSE_TEMPO := 5      # a totem pulses once a cycle
const TOTEM_REBUILD_TEMPO := 30   # a broken totem: this long before the next
const TOTEM_ENGAGE := 8           # a mage raises one once its prey is this close
const TOTEM_VORTEX := 4           # air: a tile costs TOTEM_VORTEX - N extra (N < 4)
const TOTEM_FIRE_RANGE := 3
const TOTEM_BURN := 3
const TOTEM_EARTH_RANGE := 3      # FIRST PASS (unspecced): the earth totem's reach...
const TOTEM_EARTH_HEAL := 4       # ...and its heal a pulse, per ally
const TOTEM_EARTH_THORNS := 5     # FIRST PASS (unspecced): back at every direct hit on it
const TOTEM_ICE_FUSE := 10        # ice: tempo until it goes off by itself
const TOTEM_ICE_MAX := 10         # ice: 1 + 1 a tempo stood, at most this
const TOTEM_ICE_RANGE := 3        # FIRST PASS (unspecced): the blast's reach
const TOTEM_SHOCK_RANGE := 4
const TOTEM_SHOCK_DAMAGE := 4     # FIRST PASS (unspecced): the hit on the nearest foe
const MAGE_TOTEMS := {
	EnemyType.AIR_MAGE: EnemyType.AIR_TOTEM,
	EnemyType.EARTH_MAGE: EnemyType.EARTH_TOTEM,
	EnemyType.SPARK_MAGE: EnemyType.LIGHTNING_TOTEM,
	EnemyType.FIRE_MAGE: EnemyType.FIRE_TOTEM,
	EnemyType.ICE_MAGE: EnemyType.ICE_TOTEM,
}

var totem_owner: Enemy = null   # on a totem: the mage that raised it
var _totem: Enemy = null        # on a mage: its standing totem
var _totem_cooldown: int = 0    # on a mage: tempo until it may raise another
var _totem_accumulator: int = 0 # on a totem: tempo toward its next pulse
var totem_age: int = 0           # on an ice totem: tempo it has stood (its blast grows with it)

func is_totem() -> bool:
	return enemy_type in MAGE_TOTEMS.values()

## The areas this enemy's own standing effects cover, for the inspect box to
## lay on the floor (designer, 2026-11-07: clicking the fire totem should show
## its reach). Each: {"reach": squares (grid steps, as the effects measure),
## "color", "label"}. Empty for an enemy with no such area.
func aura_zones() -> Array:
	match enemy_type:
		EnemyType.FIRE_TOTEM:
			return [{"reach": TOTEM_FIRE_RANGE, "color": Color(1.0, 0.42, 0.1), "label": "Burn"}]
		EnemyType.LIGHTNING_TOTEM:
			return [{"reach": TOTEM_SHOCK_RANGE, "color": Color(1.0, 0.92, 0.25), "label": "Shock"}]
		EnemyType.EARTH_TOTEM:
			return [{"reach": TOTEM_EARTH_RANGE, "color": Color(0.35, 0.9, 0.35), "label": "Heals allies"}]
		EnemyType.ICE_TOTEM:
			return [{"reach": TOTEM_ICE_RANGE, "color": Color(0.45, 0.85, 1.0), "label": "Blast"}]
		EnemyType.AIR_TOTEM:
			return [{"reach": TOTEM_VORTEX - 1, "color": Color(0.85, 0.95, 1.0), "label": "Vortex drag"}]
		EnemyType.NECROMANCER:
			return [{"reach": NECRO_RISE_RANGE, "color": Color(0.7, 0.4, 1.0), "label": "Raise the Fallen"}]
	return []

## The compendium's description of an enemy type (Enemy.get_all_enemy_data's
## "special" text) — what it does, for the inspect box.
static func description_for(type: int) -> String:
	var all := get_all_enemy_data()
	if type >= 0 and type < all.size():
		return str(all[type].get("special", ""))
	return ""

func has_totem() -> bool:
	return _totem != null and is_instance_valid(_totem) and _totem.is_alive()

func _can_raise_totem(distance: int) -> bool:
	if not MAGE_TOTEMS.has(enemy_type) or is_silenced or _totem_cooldown > 0 or has_totem():
		return false
	return distance <= TOTEM_ENGAGE

func _try_raise_totem() -> bool:
	if not is_silenced and not has_totem():
		var main := get_parent()
		if main and "enemy_spawner" in main and main.enemy_spawner:
			var t: Enemy = main.enemy_spawner.spawn_enemy(MAGE_TOTEMS[enemy_type], _free_cell_near(position, 2))
			if t:
				t.totem_owner = self
				_totem = t
				t.died.connect(_on_totem_died)
				if not died.is_connected(_on_totem_mage_died):
					died.connect(_on_totem_mage_died)
				print("[%s] Raises the %s!" % [enemy_name, t.enemy_name])
	turn_completed.emit()
	return true

func _on_totem_died(_e: Enemy) -> void:
	_totem = null
	_totem_cooldown = TOTEM_REBUILD_TEMPO

## The mage falls: its totem crumbles with it.
func _on_totem_mage_died(_e: Enemy) -> void:
	if has_totem():
		_totem.die()

func _totem_pulse() -> void:
	if is_dead:
		return
	match enemy_type:
		EnemyType.FIRE_TOTEM:
			for u in _player_units():
				if is_instance_valid(u) and _cells_between(self, u) <= TOTEM_FIRE_RANGE:
					_apply_burn_to_player(u, TOTEM_BURN)
		EnemyType.LIGHTNING_TOTEM:
			var best: Node3D = null
			var best_d := TOTEM_SHOCK_RANGE + 1
			for u in _player_units():
				if not is_instance_valid(u):
					continue
				var d := _cells_between(self, u)
				if d <= TOTEM_SHOCK_RANGE:
					_apply_player_debuff(u, Debuff.create(Debuff.DebuffType.SHOCKED, 1, 15))
					if d < best_d:
						best = u
						best_d = d
			if best != null:
				_totem_hit(best, TOTEM_SHOCK_DAMAGE, "Shock Totem", DamageTypes.Type.LIGHTNING)
		EnemyType.EARTH_TOTEM:
			var main := get_parent()
			if main and "enemy_spawner" in main and main.enemy_spawner:
				for e in main.enemy_spawner.get_living_enemies():
					if e != self and not e.is_structure and _cells_between(self, e) <= TOTEM_EARTH_RANGE:
						e._regenerate(TOTEM_EARTH_HEAL)

## A totem's blow on one of the mage's foes: a hero's stats, else whatever
## takes damage (a summon).
func _totem_hit(u: Node3D, base: int, label: String, dmg_type: int) -> void:
	var dmg := maxi(1, roundi(base * _pps_dmg))
	if u.has_method("get_stats"):
		_deal_damage_to_player(u, dmg, label, dmg_type)
	elif u.has_method("take_damage"):
		u.take_damage(dmg)

## The ice totem's age counts in raw tempo (on_tempo_advanced); at its fuse
## it goes off by itself.
func _totem_ice_tick(amount: int) -> void:
	totem_age = mini(TOTEM_ICE_FUSE, totem_age + amount)
	if totem_age >= TOTEM_ICE_FUSE and not is_dead:
		print("[%s] Its frost has gathered — it bursts!" % enemy_name)
		die()

## The ice totem dies (broken, gone off, or its mage fallen): it bursts on
## every foe within TOTEM_ICE_RANGE for 1 + the tempo it stood, at most 10.
func _ice_totem_explode() -> void:
	var dmg: int = mini(TOTEM_ICE_MAX, 1 + totem_age)
	print("[%s] Explodes in shards of ice for %d!" % [enemy_name, dmg])
	for u in _player_units():
		if is_instance_valid(u) and _cells_between(self, u) <= TOTEM_ICE_RANGE:
			_totem_hit(u, dmg, "Ice Totem", DamageTypes.Type.ICE)


const NECRO_RISE_RANGE := 8            # an ally that falls within this many squares of him rises
const NECRO_SUMMON_DEATH_DAMAGE := 10  # what every death among his own summons costs him

## The Necromancer's rule (designer, 2026-10-11; replaces the old "five
## deaths raise a Bone Dragon"): a corpse near a living Necromancer rises
## as a Skeleton — his own summons wherever they fall, any other ally within
## 8 squares of him — and every summon of his that dies costs him 10 health.
## A risen skeleton is neither a summon nor an ally for this rule: it rises
## no further and its death costs nothing. Called from die() by the corpse.
func _necro_rise_on_death() -> void:
	if necro_risen or is_structure or is_training_dummy or is_mimic or enemy_type == EnemyType.RING_WRAITH:
		return
	var necro: Enemy = null
	var echo := false
	if raised_by != null and is_instance_valid(raised_by) and raised_by.is_alive():
		necro = raised_by
		echo = true
	else:
		for e in _sibling_enemies():
			if e != self and e.enemy_type == EnemyType.NECROMANCER and _cells_between(self, e) <= NECRO_RISE_RANGE:
				necro = e
				break
	if necro == null:
		return
	var main := get_parent()
	if main and ("enemy_spawner" in main) and main.enemy_spawner:
		var sk: Enemy = main.enemy_spawner.spawn_enemy(EnemyType.SKELETON, _free_cell_near(position, 1))
		if sk:
			sk.necro_risen = true
			print("[%s] %s raises the fallen %s as a Skeleton" % [enemy_name, necro.enemy_name, enemy_name])
	if echo:
		# The rise comes first: the summon's death and the echo are one moment.
		print("[%s] A servant falls — %s takes %d" % [enemy_name, necro.enemy_name, NECRO_SUMMON_DEATH_DAMAGE])
		# Thanatos's compendium: each fallen servant "costs him 10 health".
		# Through his 40 armor and 25% resist it cost a few points of armor
		# and no health at all, so his echo goes straight to health. (The
		# Necromancer's sheet says only "takes 10 damage": unchanged.)
		var to_health: bool = necro.enemy_type == EnemyType.THANATOS
		necro.take_damage(NECRO_SUMMON_DEATH_DAMAGE, false, DamageTypes.Type.PHYSICAL, to_health)

## --- Bone Dragon ---

func _try_breath_swarm(target_node: Node3D) -> bool:
	## 12 damage down a 6-tile line; a Swarm hatches beside everyone it hits.
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if not grid_manager:
		return _try_elemental(target_node, attack_damage, "Breath")
	var my_cell := grid_manager.world_to_grid(position)
	var t_cell := grid_manager.world_to_grid(target_node.position)
	var dir = Vector2i(signi(t_cell.x - my_cell.x), signi(t_cell.y - my_cell.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i(1, 0)
	var line: Array = []
	for i in range(1, BONE_DRAGON_BREATH_RANGE + 1):
		line.append(my_cell + dir * i)
	var main := get_parent()
	var hits := 0
	for u in _player_units():
		if not is_instance_valid(u):
			continue
		if grid_manager.world_to_grid(u.position) in line:
			hits += 1
			if u.has_method("get_stats"):
				_deal_damage_to_player(u, attack_damage, "Breath Swarm")
			elif u.has_method("take_damage"):
				u.take_damage(attack_damage)
			if main and "enemy_spawner" in main and main.enemy_spawner:
				main.enemy_spawner.spawn_enemy(EnemyType.SWARM, _free_cell_near(u.position, 1))
	print("[%s] Breath Swarm rakes the line — %d unit(s) hit!" % [enemy_name, hits])
	turn_completed.emit()
	return true

## --- Treant ---

func _treant_strip_thorns() -> void:
	## Every 10 tempo: rips all thorns off its enemies and heals for the total.
	var total := 0
	for u in _player_units():
		if not u.has_method("get_buff_manager"):
			continue
		var bm = u.get_buff_manager()
		if not bm:
			continue
		var thorns = bm.get_buff(Buff.BuffType.THORNS)
		if thorns and thorns.value > 0:
			total += int(thorns.value)
			bm.remove_buff(Buff.BuffType.THORNS)
	if total > 0:
		_regenerate(total)
		print("[%s] Tears the thorns away and drinks them in — heals %d!" % [enemy_name, total])

## --- Ice Troll ---

func _try_ice_club(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	_ice_troll_strike(target_node, attack_damage, "Club")
	turn_completed.emit()
	return true

func _try_clobber(target_node: Node3D) -> bool:
	## The queued Clobber (10 tempo): the same 50, band-scaled, as the auto one.
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	_ice_troll_strike(target_node, maxi(1, roundi(50 * _pps_dmg)), "Clobber")
	turn_completed.emit()
	return true

## Ice Troll (designer, 2026-11-25): every hit adds ICE_TROLL_COLD Cold, and
## the hit that brings its target to ICE_TROLL_CLOBBER_COLD Cold fires Clobber
## at once. (It used to fire on the freeze, while Cold froze at 5.)
const ICE_TROLL_COLD := 3
const ICE_TROLL_CLOBBER_COLD := 9

func _ice_troll_strike(target_node: Node3D, dmg: int, label: String) -> void:
	## Every Ice Troll attack adds 3 frost (Cold) and a stack of Brittle. If
	## the blow carries the target's Cold from under 9 to 9 or more, Clobber
	## (50) auto-triggers. Clobber's own Cold never sets off another.
	_deal_damage_to_player(target_node, dmg, label)
	var dm = target_node.get_debuff_manager() if target_node.has_method("get_debuff_manager") else null
	if not dm:
		return
	var cold_before = dm.get_debuff(Debuff.DebuffType.COLD)
	var had: int = cold_before.value if cold_before else 0
	# Brittle is a 5-tempo stack on its own clock; Cold has no timer.
	dm.apply_debuff(Debuff.create(Debuff.DebuffType.COLD, ICE_TROLL_COLD))
	dm.apply_debuff(Debuff.create(Debuff.DebuffType.BRITTLE, 1))
	var cold_after = dm.get_debuff(Debuff.DebuffType.COLD)
	var has: int = cold_after.value if cold_after else 0
	if label != "Clobber" and had < ICE_TROLL_CLOBBER_COLD and has >= ICE_TROLL_CLOBBER_COLD:
		print("[%s] %d Cold leaves them wide open — CLOBBER!" % [enemy_name, has])
		_ice_troll_strike(target_node, maxi(1, roundi(50 * _pps_dmg)), "Clobber")

## --- White Manticore ---

func _try_stinger(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	_deal_damage_to_player(target_node, maxi(1, roundi(25 * _pps_dmg)), "Stinger")
	var dm = target_node.get_debuff_manager() if target_node.has_method("get_debuff_manager") else null
	if dm:
		# sheet: Clumsy "for 3 cycles" = 3 stacks of 5 tempo each on Clumsy's
		# own clock (no card burns it). Poison: 8 stacks.
		dm.apply_debuff(Debuff.create(Debuff.DebuffType.CLUMSY, 3))
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.POISON, 8, 15))
	_stinger_cooldown = 5
	turn_completed.emit()
	return true

## --- Wyvern ---

func _try_talon_grab(target_node: Node3D) -> bool:
	## Flies above its target (reaches 3 tiles), grabs, deals 25 and drags them
	## to an unoccupied space 8 squares away.
	if is_disarmed:
		return _try_move(target_node)
	if _get_cell_distance(target_node) > WYVERN_TALON_RANGE:
		return _try_move(target_node)
	_deal_damage_to_player(target_node, maxi(1, roundi(25 * _pps_dmg)), "Talon Grab")
	if grid_manager and is_instance_valid(target_node):
		var dest := _random_free_cell_at_distance(grid_manager.world_to_grid(target_node.position), 8)
		var world := grid_manager.grid_to_world(dest)
		if dungeon_manager:
			world.y = dungeon_manager.get_elevation_world_y(dest)
		target_node.target_position = world
		if "is_moving" in target_node:
			target_node.is_moving = true
		print("[%s] Talons close — drags its prey %d squares away!" % [enemy_name, 8])
	_talon_cooldown = 10  # 8-tempo action + 2-cycle cooldown
	turn_completed.emit()
	return true

## --- Ifrit ---

func _try_fire_breath(target_node: Node3D) -> bool:
	## A 5x5 sheet of flame in front of the ifrit: 20 damage + 5 burn to
	## anything inside, and the tiles keep burning for 3 tempo.
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if not grid_manager:
		return _try_elemental(target_node, maxi(1, roundi(20 * _pps_dmg)), "Fire Breath", {"burn": 5})
	var my_cell: Vector2i = grid_manager.world_to_grid(position)
	var t_cell: Vector2i = grid_manager.world_to_grid(target_node.position)
	var diff: Vector2i = t_cell - my_cell
	# Breathe down the dominant axis so the 5x5 stays a clean square.
	var forward := Vector2i(signi(diff.x), 0) if absi(diff.x) >= absi(diff.y) else Vector2i(0, signi(diff.y))
	if forward == Vector2i.ZERO:
		forward = Vector2i(1, 0)
	var side := Vector2i(-forward.y, forward.x)
	var tiles: Array = []
	for f in range(1, 6):
		for l in range(-2, 3):
			tiles.append(my_cell + forward * f + side * l)
	var breath_dmg: int = maxi(1, roundi(20 * _pps_dmg))
	for u in _player_units():
		if not is_instance_valid(u):
			continue
		if grid_manager.world_to_grid(u.position) in tiles:
			if u.has_method("get_stats"):
				_deal_damage_to_player(u, breath_dmg, "Fire Breath", DamageTypes.Type.FIRE)
				_apply_burn_to_player(u, 5)
			elif u.has_method("take_damage"):
				u.take_damage(breath_dmg)
	var main := get_parent()
	if main and main.has_method("register_fire_wall"):
		# The 5x5 burns while he keeps breathing (this tempo + the 6 of the
		# channel) and 3 tempo after; _ifrit_breath_over() trims the fuse to
		# those last 3 the moment the breath ends, early or not.
		_ifrit_breath_wall = main.register_fire_wall(tiles, breath_dmg, 5, 99,
				IFRIT_BREATH_CHANNEL + 1 + IFRIT_BREATH_LINGER)
	# …and he keeps breathing: a 6-tempo Channel, counted from the next tempo
	# (planted, every other clock paused; a stun or freeze breaks it).
	_begin_channel(_get_action("breathe_on"), "sync")
	_channel_remaining = IFRIT_BREATH_CHANNEL
	print("[%s] FIRE BREATH — a 5x5 sheet of flame!" % enemy_name)
	turn_completed.emit()
	return true

func _ifrit_breath_over() -> void:
	## The breath has stopped (its channel ran out, or a stun, freeze or
	## death broke it): the 5x5 keeps burning for its last 3 tempo.
	if _ifrit_breath_wall.is_empty():
		return
	_ifrit_breath_wall["tempo_left"] = mini(int(_ifrit_breath_wall.get("tempo_left", 0)), IFRIT_BREATH_LINGER)
	_ifrit_breath_wall = {}

## --- Inflamed Minotaur ---

func _minotaur_labyrinth_leap() -> void:
	## Labyrinth Leap: springs away 14 spaces to a random unoccupied tile —
	## minus 1 space per Slow stack. MINOTAUR-SPECIFIC: slow is his weakness
	## (Sword of Theseus ramps it); this is not a universal slow rule.
	## Bull Rush follows a random 5 to 15 tempo after landing — the player
	## never knows quite when he is coming back.
	var spaces: int = maxi(0, 14 - slow_stacks)
	_minotaur_leap_spaces = spaces
	_minotaur_rush_pending = true
	_minotaur_damage_taken = 0  # the count toward the next leap starts over
	if spaces > 0 and grid_manager:
		var dest := _random_free_cell_at_distance(grid_manager.world_to_grid(position), spaces)
		var world := grid_manager.grid_to_world(dest)
		if dungeon_manager:
			world.y = dungeon_manager.get_elevation_world_y(dest)
		position = world
		target_position = world
		is_moving = false
		_move_path.clear()
		# A leap is not a walk: the wake picks up again from where he lands.
		_wake_prev_cell = dest
	var delay: int = randi_range(5, 15)
	chosen_action = {"name": "bull_rush", "tempo_cost": delay}
	action_tempo_counter = 0
	print("[%s] LABYRINTH LEAP — springs %d spaces away! (slowed by %d) Bull Rush in %d tempo" % [enemy_name, spaces, slow_stacks, delay])

func _try_bull_rush(target_node: Node3D) -> bool:
	## Charges the player: damage scales with the spaces covered by the leap
	## and the rush combined; stun + weaken chance = spaces x 4% (both are
	## reserved for the final target). Every player-side unit brushed en
	## route is left Vulnerable.
	_minotaur_rush_pending = false
	var victim: Node3D = target_node
	# The minotaur always prioritizes a PLAYER over summons.
	var main := get_parent()
	if main and "enemy_spawner" in main and main.enemy_spawner:
		var ps: Array = main.enemy_spawner._living_players()
		if ps.is_empty() and main.enemy_spawner.player and is_instance_valid(main.enemy_spawner.player):
			ps = [main.enemy_spawner.player]
		var best_d := INF
		for p in ps:
			var d: float = position.distance_to(p.position)
			if d < best_d:
				best_d = d
				victim = p
	if not is_instance_valid(victim):
		turn_completed.emit()
		return true
	var rush_spaces := 0
	if grid_manager:
		# The real way through the maze (greedy steps dead-end at its walls).
		var path := _build_route_path(position, grid_manager.world_to_grid(victim.position), 24)
		if path.is_empty():
			path = _build_greedy_path(position, grid_manager.world_to_grid(victim.position), 24)
		rush_spaces = path.size()
		# Units brushed along the charge are trampled Vulnerable.
		for u in _player_units():
			if u == victim or not is_instance_valid(u) or not u.has_method("get_debuff_manager"):
				continue
			for wp in path:
				if Vector3(u.position.x - wp.x, 0, u.position.z - wp.z).length() <= 1.2:
					var udm = u.get_debuff_manager()
					if udm:
						udm.apply_debuff(Debuff.create(Debuff.DebuffType.VULNERABLE, 1, 15))
					break
		if not path.is_empty():
			var land: Vector3 = path[path.size() - 1]
			# The charge burns its whole lane: fire in the wake of every tile
			# crossed (the one he stands on at the end excepted), same trap as
			# his walking trail.
			var lane: Array = [grid_manager.world_to_grid(position)]
			for wp in path:
				var wc := grid_manager.world_to_grid(wp)
				if wc != lane[lane.size() - 1]:
					lane.append(wc)
			var land_cell := grid_manager.world_to_grid(land)
			lane.erase(land_cell)
			if not lane.is_empty() and main and main.has_method("register_fire_wall"):
				main.register_fire_wall(lane, 10, 2, 99, 15, self, 10)
			position = land
			target_position = land
			is_moving = false
			_move_path.clear()
			_wake_prev_cell = land_cell
	var total: int = _minotaur_leap_spaces + rush_spaces
	_minotaur_leap_spaces = 0
	var dmg: int = maxi(1, roundi(total * _pps_dmg))
	_deal_damage_to_player(victim, dmg, "Bull Rush")
	var dm = victim.get_debuff_manager() if victim.has_method("get_debuff_manager") else null
	if dm:
		dm.apply_debuff(Debuff.create(Debuff.DebuffType.VULNERABLE, 1, 15))
		var chance: int = clampi(total * 4, 0, 100)
		if randi() % 100 < chance:
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.STUN, 0, 5))
			dm.apply_debuff(Debuff.create(Debuff.DebuffType.WEAKENED, 1, -1))
			print("[%s] Bull Rush connects square — STUNNED and WEAKENED!" % enemy_name)
	print("[%s] BULL RUSH — %d spaces of momentum, %d damage!" % [enemy_name, total, dmg])
	turn_completed.emit()
	return true

## --- Djinn ---

func _try_chain_lightning(target_node: Node3D) -> bool:
	## 35 lightning to each unit hit: initial cast reaches 5 squares, every
	## bound arcs up to 4 squares from the last unit struck.
	if is_disarmed or is_silenced:
		return _try_move(target_node)
	if _get_cell_distance(target_node) > DJINN_CHAIN_RANGE:
		return _try_move(target_node)
	var hit: Array = [target_node]
	_djinn_zap(target_node)
	var current: Node3D = target_node
	while true:
		var next: Node3D = null
		var best := INF
		for u in _player_units():
			if u in hit or not is_instance_valid(u):
				continue
			var d: float = float(_cells_between(current, u))
			if d <= 4.0 and d < best:
				best = d
				next = u
		if next == null:
			break
		hit.append(next)
		_djinn_zap(next)
		current = next
	print("[%s] Chain lightning arcs through %d unit(s)!" % [enemy_name, hit.size()])
	# The bolts: from his hands to the first struck, then link to link. The
	# tick clock waits for the last to flash out, as it waits for a swing.
	if _enemy_figure and _enemy_figure.has_method("chain_arcs"):
		var pts: Array = [global_position]
		for u in hit:
			if is_instance_valid(u):
				pts.append(u.global_position)
		var secs: float = _enemy_figure.chain_arcs(pts, "chain_lightning")
		if secs > 0.0:
			swing_started.emit(self, secs)
	turn_completed.emit()
	return true

func _djinn_zap(u: Node3D) -> void:
	if u.has_method("get_stats"):
		_deal_damage_to_player(u, attack_damage, "Chain Lightning", DamageTypes.Type.LIGHTNING)
	elif u.has_method("take_damage"):
		u.take_damage(attack_damage)

#endregion
#region MOUNTAINS SECOND PASS (the enemy sheet: Weregoat, Roc, Sabertooth, Snow Wraith)
# ============================================
# MOUNTAINS SECOND PASS — docs/ENEMY_SHEET.tsv
# ============================================

## Hits a player-side unit (player or summon) the same way _djinn_zap does.
func _hit_unit(u: Node3D, dmg: int, label: String, dmg_type: int = -1) -> void:
	if not is_instance_valid(u):
		return
	if u.has_method("get_stats"):
		_deal_damage_to_player(u, dmg, label, dmg_type)
	elif u.has_method("take_damage"):
		u.take_damage(dmg)

## Put the enemy down on a square at once (a leap or a dive, not a walk). Any
## glide still queued from an earlier move is dropped, or the physics step
## would slide it back along the old path from the new spot.
func _land_at(world_pos: Vector3) -> void:
	if grid_manager:
		var cell := grid_manager.world_to_grid(world_pos)
		world_pos = grid_manager.grid_to_world(cell)
		if dungeon_manager:
			world_pos.y = dungeon_manager.get_elevation_world_y(cell)
	position = world_pos
	target_position = world_pos
	is_moving = false
	_move_path.clear()

## Walking distances from this enemy's square to every square it could walk
## to — floor, no walls, structures or pillars in the way (other units are
## ignored: they move). {cell: steps}. Used to pick a target it can reach
## (EnemySpawner._target_for): no going for someone behind a wall.
const WALK_MAP_LIMIT := 4000
func walk_map() -> Dictionary:
	var dist := {}
	if grid_manager == null:
		return dist
	var start := grid_manager.world_to_grid(position)
	dist[start] = 0
	var queue: Array = [start]
	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var walls := {}
	for c in blocked_tiles:
		walls[c] = true
	for c in pillar_tiles:
		walls[c] = true
	while head < queue.size() and dist.size() < WALK_MAP_LIMIT:
		var cur: Vector2i = queue[head]
		head += 1
		for d in dirs:
			var nxt: Vector2i = cur + d
			if dist.has(nxt) or walls.has(nxt) or not _walkable_square(nxt, false):
				continue
			dist[nxt] = int(dist[cur]) + 1
			queue.append(nxt)
	return dist

## The terrain's step rule between two neighbouring squares
## (DungeonManager.can_step: up or down one elevation level, no walking a
## cliff face). Fliers (immune_to_high_ground) cross cliffs. walk_map()
## leaves it out: a target up a cliff is still the one to go for (a wraith
## on a ledge throws at whoever is below; a weregoat goes round by the steps).
func _can_step(from: Vector2i, to: Vector2i) -> bool:
	if immune_to_high_ground or dungeon_manager == null:
		return true
	return dungeon_manager.can_step(from, to)

## A square this enemy could ever walk on (units aside).
func _walkable_square(cell: Vector2i, check_walls := true) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= grid_manager.grid_width or cell.y >= grid_manager.grid_height:
		return false
	if check_walls and (cell in blocked_tiles or cell in pillar_tiles):
		return false
	if dungeon_manager != null and not dungeon_manager.is_floor(cell):
		return false
	return true

## Steps from this enemy to reach `cell` (stand beside it, or on it), on a
## walk_map(); -1 when it can't get there.
static func steps_to(walk: Dictionary, cell: Vector2i) -> int:
	var best := -1
	if walk.has(cell):
		best = int(walk[cell])
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = cell + d
		if walk.has(n):
			var s := int(walk[n]) + 1
			if best < 0 or s < best:
				best = s
	return best

## Whether a square can be stood on at all: the floor of the dungeon (or the
## grid, outdoors), with nothing built, parked or raised on it.
func _can_stand_on(cell: Vector2i) -> bool:
	if not _cell_is_free(cell) or cell in pillar_tiles:
		return false
	if dungeon_manager != null:
		return dungeon_manager.is_floor(cell)
	return cell.x >= 0 and cell.y >= 0 and cell.x < grid_manager.grid_width and cell.y < grid_manager.grid_height

## The player-side units standing within `radius` squares of `cell`.
func _units_within(units: Array, cell: Vector2i, radius: int) -> Array:
	var out: Array = []
	for u in units:
		if is_instance_valid(u) and _manhattan_dist(grid_manager.world_to_grid(u.position), cell) <= radius:
			out.append(u)
	return out

# --- Weregoat ---

const GOAT_CHARGE_SQUARES := 8    # sheet: "Charge up to 8 squares"
const GOAT_CHARGE_DAMAGE := 8     # sheet: 8 damage to all targets in his path
# TODO(sheet): the sheet gives no length for the landing stun — 3 tempo, the
# same stun the Giant Beaver's Chomp deals.
const GOAT_CHARGE_STUN_TEMPO := 3

func _choose_weregoat_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("hoof_punch")
	elif distance <= GOAT_CHARGE_SQUARES:
		chosen_action = _get_action("goat_charge")
	else:
		chosen_action = _get_action("move")

## Charge (sheet): run up to 8 squares along the straight line that crosses
## the most of the player's units (any of the 8 directions); 8 damage to
## everything in the path. The goat pulls up on the first free square past
## the last unit it ran through, so the landing stun (everything within 1
## square) catches them. With nobody on any line it charges the route to its
## target instead and lands beside it — stun only, nothing was in the path.
func _try_goat_charge(target_node: Node3D) -> bool:
	if is_disarmed or rooted_tempo > 0:
		_goat_charge_called_off()
		return _try_move(target_node)
	if not grid_manager:
		return _try_elemental(target_node, GOAT_CHARGE_DAMAGE, "Charge")
	var my_cell := grid_manager.world_to_grid(position)
	var units: Array = []
	var unit_at := {}   # cell -> the player-side unit standing on it
	for u in _player_units():
		if is_instance_valid(u):
			units.append(u)
			unit_at[grid_manager.world_to_grid(u.position)] = u
	var best := {}
	var best_score := -1
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var lane := _goat_charge_lane(my_cell, d, unit_at)
		if lane.is_empty():
			continue
		# Most units in the path first; among equal lanes the landing that
		# stuns the most, then the one that catches the goat's own target.
		var lane_hits: Array = lane["hits"]
		var score: int = lane_hits.size() * 100 + _units_within(units, lane["land"], 1).size() * 10
		if target_node in lane_hits:
			score += 1
		if score > best_score:
			best_score = score
			best = lane
	var hits: Array = best.get("hits", [])
	var land_cell: Vector2i = best.get("land", my_cell)
	if hits.is_empty() and best_score <= 0:
		# No line reaches anyone: charge the route to the target and pull up
		# beside it (or just walk if even that is out of reach).
		var path := _build_route_path(position, grid_manager.world_to_grid(target_node.position), GOAT_CHARGE_SQUARES)
		if path.is_empty():
			_goat_charge_called_off()
			return _try_move(target_node)
		land_cell = grid_manager.world_to_grid(path[path.size() - 1])
	# The blows land from where the run starts: the lane is clear of walls by
	# construction, so nothing is hit through one.
	for u in hits:
		_hit_unit(u, GOAT_CHARGE_DAMAGE, "Charge")
	var take_off := global_position
	var land_world := grid_manager.grid_to_world(land_cell)
	if _enemy_figure:
		# It stamps and crouches facing its lane (the board's run goes
		# forward), then runs.
		var way: Vector3 = land_world - position
		_enemy_figure.set_facing_from_velocity(Vector3(way.x, 0, way.z))
		_enemy_figure.play_action("goat_charge")   # restart, facing the lane
	_land_at(land_world)
	# On the board it lands at once; the figure is carried down the lane
	# through the board's run frames.
	if _enemy_figure and _enemy_figure.has_method("leap_from"):
		_enemy_figure.leap_from(take_off, "goat_charge")
	var stunned := 0
	for u in _units_within(units, land_cell, 1):
		_apply_player_debuff(u, Debuff.create(Debuff.DebuffType.STUN, 0, GOAT_CHARGE_STUN_TEMPO))
		stunned += 1
	print("[%s] CHARGE — %d unit(s) trampled, %d stunned where it lands" % [enemy_name, hits.size(), stunned])
	turn_completed.emit()
	return true

## The charge will not happen after all (rooted, disarmed, nowhere to run):
## its stamping, already begun, gives way to the walk.
func _goat_charge_called_off() -> void:
	if _enemy_figure and _enemy_figure.has_method("cancel_swing"):
		_enemy_figure.cancel_swing()

## One straight charge lane from `from` along `dir`, up to 8 squares. It stops
## short of walls, other enemies, pillars and the edge of the floor (and never
## cuts a wall corner on a diagonal); player-side units are run through, not
## around. Returns {"hits": [units in the path], "land": the square the goat
## pulls up on}, or {} when it could not take a single step that way. A unit
## with a wall right behind it is still hit — the goat slams into it and pulls
## up on the square before.
func _goat_charge_lane(from: Vector2i, dir: Vector2i, unit_at: Dictionary) -> Dictionary:
	var hits: Array = []
	var land := from
	var landed := false
	var pulled_up := false   # the landing past the latest victim is already set
	for i in range(1, GOAT_CHARGE_SQUARES + 1):
		var c: Vector2i = from + dir * i
		if unit_at.has(c):
			hits.append(unit_at[c])
			pulled_up = false
			continue
		if not _can_stand_on(c):
			break
		if dungeon_manager != null and not dungeon_manager.has_line_of_sight(from, c):
			break
		if hits.is_empty() or not pulled_up:
			land = c
			landed = true
			pulled_up = true
	if not landed:
		return {}
	return {"hits": hits, "land": land}

# --- Roc ---

const ROC_DIVE_SQUARES := 6       # sheet: "attack from up to 6 paces away"
# TODO(sheet): "move away until dive bomb is once again active" — the sheet
# gives no length for that wait; one cycle (5 tempo), the dive's own tempo.
const ROC_DIVE_COOLDOWN := 5
const ROC_SCRAPE_AFTER := 3       # sheet: "in melee range for more than 3 tempo"

var _dive_cooldown: int = 0        # Roc: raw tempo until Dive Bomb is ready again
var _roc_melee_tempo: int = 0      # Roc: consecutive tempo a player unit has stood in melee reach

## Dive when it is ready and the target is in reach; every other tempo the
## Roc backs off (it has no "move": the retreat IS its movement, so the Sync
## clock is never left without a choice).
func _choose_roc_action(distance: int) -> void:
	if distance <= ROC_DIVE_SQUARES and _dive_cooldown <= 0 and not is_disarmed:
		chosen_action = _get_action("dive_bomb")
	else:
		chosen_action = _get_action("roc_retreat")

## Dive Bomb (sheet): attack from up to 6 squares; the Roc ends beside the
## player. Disarmed, out of reach, or with no free square beside the target it
## backs off instead; Rooted it cannot fly at all.
## TODO(sheet): the sheet gives no damage — first-pass attack_damage (8).
func _try_dive_bomb(target_node: Node3D) -> bool:
	if is_disarmed or not is_instance_valid(target_node) or _cells_between(self, target_node) > ROC_DIVE_SQUARES:
		_dive_called_off()
		return _try_roc_retreat(target_node)
	if _cells_between(self, target_node) > 1:
		if rooted_tempo > 0:
			_dive_called_off()
			return false
		var perch := _free_cell_near(target_node.position, 1)
		if grid_manager and grid_manager.world_to_grid(perch) == grid_manager.world_to_grid(target_node.position):
			_dive_called_off()
			return _try_roc_retreat(target_node)  # nowhere to land beside them
		var take_off := global_position
		if _enemy_figure:
			# It spreads its wings facing its prey (the board's dive goes
			# forward), then lifts off.
			var way: Vector3 = perch - position
			_enemy_figure.set_facing_from_velocity(Vector3(way.x, 0, way.z))
			_enemy_figure.play_action("dive_bomb")   # restart, facing the dive
		_land_at(perch)
		# On the board it lands at once; the figure is carried there through
		# the board's airborne frames.
		if _enemy_figure and _enemy_figure.has_method("leap_from"):
			_enemy_figure.leap_from(take_off, "dive_bomb")
	_deal_damage_to_player(target_node, attack_damage, "Dive Bomb")
	_dive_cooldown = ROC_DIVE_COOLDOWN
	turn_completed.emit()
	return true

## The dive will not happen after all: the wings it began to spread (the
## Dive sheet, played as the action starts) are folded again.
func _dive_called_off() -> void:
	if _enemy_figure and _enemy_figure.has_method("cancel_swing"):
		_enemy_figure.cancel_swing()

## Eye Scrape (sheet, Async 3): only lands if a player unit has been in melee
## reach for more than 3 tempo — 2 Weakened on whoever is crowding it (the
## target if it is the one in reach, else any unit beside it). _roc_melee_tempo
## is ticked in on_tempo_advanced.
func _try_eye_scrape(target_node: Node3D) -> bool:
	if is_disarmed or _roc_melee_tempo <= ROC_SCRAPE_AFTER:
		return false
	var victim: Node3D = null
	if is_instance_valid(target_node) and _in_attack_range(target_node):
		victim = target_node
	else:
		for u in _player_units():
			if is_instance_valid(u) and _cells_between(self, u) <= 1:
				victim = u
				break
	if victim == null:
		return false
	_apply_player_debuff(victim, Debuff.create(Debuff.DebuffType.WEAKENED, 2, -1))
	print("[%s] Eye Scrape! 2 Weakened" % enemy_name)
	turn_completed.emit()
	return true

## The Roc always moves AWAY from the player. Only a Root pins it; cornered
## (no square is further off — every step changes the distance by one, so
## there is no sidestep that keeps it) it holds where it is, and a player who
## crowds it there meets Eye Scrape. Returns false when it could not move,
## which the Sync clock treats as a spent 1-tempo action: it tries again next
## tempo rather than idling on a stale choice.
func _try_roc_retreat(target_node: Node3D) -> bool:
	if rooted_tempo > 0 or not is_instance_valid(target_node):
		return false
	var tiles := maxi(1, int(move_distance))
	if not grid_manager:
		_dash_away_from(target_node.position, tiles)
		return true
	var threat := grid_manager.world_to_grid(target_node.position)
	return _start_path(_build_greedy_path(position, threat, tiles, true))

# --- Sabertooth Tiger ---

var _track_target: Node3D = null   # Sabertooth: the unit Track marked (it must hunt this one)
const SABERTOOTH_CRIT_CHANCE := 0.35

func _choose_sabertooth_action(distance: int) -> void:
	# Hunting its Track quarry: measure to it, not to the spawner's target
	# (unless a Taunt is pulling it elsewhere — see _move_target_for).
	var quarry := _track_quarry()
	if quarry != null and not (taunt_target and is_instance_valid(taunt_target)):
		distance = _get_cell_distance(quarry)
	if distance <= 1:
		chosen_action = _get_action("bite_and_claw")
	else:
		chosen_action = _get_action("move")

## The unit Track marked, while it still stands. The lock clears the moment
## that unit dies, is freed or becomes untargetable, and the tiger goes back
## to whoever the spawner points it at.
func _track_quarry() -> Node3D:
	if _track_target == null:
		return null
	if not is_instance_valid(_track_target) or _track_target.get("is_dead") == true \
			or _track_target.get("untargetable") == true or _unit_health(_track_target) <= 0:
		_track_target = null
		return null
	return _track_target

## Track (sheet, Async 10): +15 Strengthen against the nearest unit, which the
## tiger must then attack — _track_quarry() steers its moves and strikes from
## here on (see _move_target_for).
func _try_track(target_node: Node3D) -> bool:
	var nearest: Node3D = null
	var best := 999
	for u in _player_units():
		var d := _cells_between(self, u)
		if d < best:
			best = d
			nearest = u
	if nearest == null and is_instance_valid(target_node):
		nearest = target_node  # nothing else in sight: the one it was given
	if nearest == null:
		return false
	_track_target = nearest
	strengthen_stacks += 15
	print("[%s] Track: +15 Strengthen against %s" % [enemy_name, nearest.name])
	_update_status_indicators()
	return true

## A sabertooth strike: 35% crit for 1.5x and 6 Bleed; spends the Track
## Strengthen on the first blow that lands.
func _sabertooth_strike(target_node: Node3D, dmg: int, label: String) -> void:
	var total := dmg + strengthen_stacks
	strengthen_stacks = 0
	if randf() < SABERTOOTH_CRIT_CHANCE:
		total = ceili(total * 1.5)
		print("[%s] %s CRITS!" % [enemy_name, label])
		_deal_damage_to_player(target_node, total, label)
		_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.BLEED, 6, 15))
	else:
		_deal_damage_to_player(target_node, total, label)
	_update_status_indicators()

## Bite and Claw (sheet, 5): bite 6 then claw 3 — two separate attacks, each
## with its own crit roll and its own Strengthen.
func _try_bite_and_claw(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	_sabertooth_strike(target_node, 6, "Bite")
	if is_instance_valid(target_node):
		_sabertooth_strike(target_node, 3, "Claw")
	turn_completed.emit()
	return true

## Sunken Bite (sheet, Async 15): 10 damage + 8 Bleed.
func _try_sunken_bite(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return false
	_sabertooth_strike(target_node, 10, "Sunken Bite")
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.BLEED, 8, 15))
	turn_completed.emit()
	return true

# --- Snow Wraith ---

func _choose_snow_wraith_action(distance: int) -> void:
	if is_silenced or distance > int(attack_range):
		chosen_action = _get_action("move")
		return
	# Snowball first (it is the slow + frost opener); Ice Blast once they are slowed.
	var slowed := false
	if _last_seen_target and _last_seen_target.has_method("get_debuff_manager"):
		var dm = _last_seen_target.get_debuff_manager()
		slowed = dm != null and dm.is_slowed()
	chosen_action = _get_action("ice_blast") if slowed else _get_action("snowball")

## Snowball (sheet, 8): no damage; Slowed for 3 tempo + 5 Cold (the sheet's 2,
## raised by the designer 2026-11-25 with Cold's threshold at 10).
const SNOWBALL_COLD := 5
func _try_snowball(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return _try_move(target_node)
	_apply_player_debuff(target_node, Debuff.create_timed(Debuff.DebuffType.SLOWED, 3, enemy_name))
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.COLD, SNOWBALL_COLD))
	print("[%s] Snowball: Slowed 3 tempo + %d Cold" % [enemy_name, SNOWBALL_COLD])
	_throw_at(target_node, "snowball")   # the snowball flies from her hand to the target
	turn_completed.emit()
	return true

## Ice Blast (sheet): 5 ice damage, +3 if the target has armor; Slowed 3 tempo.
func _try_ice_blast(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return _try_move(target_node)
	var dmg := attack_damage
	if target_node.has_method("get_stats"):
		var st = target_node.get_stats()
		if st and st.has_method("get_total_armor") and st.get_total_armor() > 0:
			dmg += 3
	_deal_damage_to_player(target_node, dmg, "Ice Blast", DamageTypes.Type.ICE)
	_apply_player_debuff(target_node, Debuff.create_timed(Debuff.DebuffType.SLOWED, 3, enemy_name))
	_throw_at(target_node, "ice_blast")   # the ice spear flies from her hand to the target
	turn_completed.emit()
	return true

#endregion
#region UNDERWORLD & HEAVENS SECOND PASS (Demon, Ash Harpy, Magma Spider, Mind Eater, Specter, Succubus, Cherub)
# ============================================
# UNDERWORLD & HEAVENS SECOND PASS — docs/ENEMY_SHEET.tsv
# ============================================

# --- Hidden: an enemy the player cannot point at ---
# The Specter's Invisible, the Cherub after Love's Arrow and the Screecher
# before it strikes all share this. While hidden the player's own aimed blows
# (a clicked card, the auto attack, a gauntlet skill, a summon's pick) find
# nothing; poison, burn and the rest of the clock damage still tick, and an
# area effect that sweeps the enemy's square still lands — the sheet is
# explicit about the Cherub ("can still take poison AOE damage etc").

var hidden_tempo: int = 0           # raw tempo left unseen; -1 = until something reveals it
var _area_pass_frame: int = -1      # the frame an area sweep last caught this enemy (see note_area_hit)
var _screecher_visible_tempo: int = 0   # Screecher: how long its Screech keeps it in view

func is_hidden() -> bool:
	return not is_dead and hidden_tempo != 0

## tempo > 0: unseen for that many raw tempo; -1: until revealed; 0: seen now.
func set_hidden(tempo: int) -> void:
	var was := is_hidden()
	hidden_tempo = tempo
	if is_hidden() and not was:
		print("[%s] Fades from sight%s" % [enemy_name, (" (%d tempo)" % tempo) if tempo > 0 else ""])
	elif was and not is_hidden():
		print("[%s] Visible again" % enemy_name)
	_refresh_hidden_visual()
	_update_status_indicators()

## Area sweeps (radius / line / cone queries) call this on every hidden enemy
## they return, so the damage that follows in the same frame is let through as
## area damage rather than refused as a direct blow.
func note_area_hit() -> void:
	_area_pass_frame = Engine.get_process_frames()

func _area_hit_this_frame() -> bool:
	return _area_pass_frame == Engine.get_process_frames()

## The figure goes translucent while unseen (the Rat King's nest greys its
## sprite the same way): the sprite's alpha for battler sprites, the
## geometry's transparency for the procedural figures and the coloured box.
func _refresh_hidden_visual() -> void:
	var alpha := 0.35 if is_hidden() else 1.0
	if _enemy_figure and _enemy_figure.has_method("set_ghost_alpha"):
		_enemy_figure.set_ghost_alpha(alpha)
	elif _enemy_figure:
		_set_geometry_transparency(_enemy_figure, 1.0 - alpha)
	elif mesh:
		mesh.transparency = 1.0 - alpha

func _set_geometry_transparency(node: Node, t: float) -> void:
	for child in node.get_children():
		if child is GeometryInstance3D:
			child.transparency = t
		_set_geometry_transparency(child, t)

func _tick_hidden(amount: int) -> void:
	if hidden_tempo > 0:
		hidden_tempo -= amount
		if hidden_tempo <= 0:
			hidden_tempo = 0
			print("[%s] Visible again" % enemy_name)
			_refresh_hidden_visual()
	if _screecher_visible_tempo > 0:
		_screecher_visible_tempo -= amount
		if _screecher_visible_tempo <= 0:
			_screecher_visible_tempo = 0
			_screecher_fade()

# --- Screecher (graveyard, but it needs the same system) ---
# sheet: "Invisible until it strikes"; Screech "becomes visible for 3 tempo";
# "Drift: 4 sp / 2 tempo invisible, 2 sp / 5 tempo visible".

const SCREECHER_SEEN_TEMPO: int = 3
const SCREECHER_DRIFT_UNSEEN: float = 4.0   # spaces, on the table's 2-tempo move
const SCREECHER_DRIFT_SEEN: float = 2.0     # spaces, and the move costs 5 (see _effective_cost)

func _try_screech(target_node: Node3D) -> bool:
	if is_disarmed or not _in_attack_range(target_node):
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Screech")
	_screecher_show()
	turn_completed.emit()
	return true

## The strike gives it away: seen for 3 tempo, drifting 2 spaces at a time.
func _screecher_show() -> void:
	_screecher_visible_tempo = SCREECHER_SEEN_TEMPO
	move_distance = SCREECHER_DRIFT_SEEN
	set_hidden(0)

## ...then it is gone again, back to the fast unseen drift.
func _screecher_fade() -> void:
	move_distance = SCREECHER_DRIFT_UNSEEN
	set_hidden(-1)

# --- Demon ---

var is_mimic: bool = false          # a Demon's Mimic: looks like its original, dies to any damage
var mimic_of: Enemy = null          # the demon this mimic copies
var _mimics: Array = []             # the living mimics this demon has conjured (sheet: at most 2)

const MIMIC_CAP: int = 2
# Everything the sheet means by "all health, debuffs, buffs etc carry over":
# the status counters a mimic copies from its original the moment it appears.
const MIMIC_COPIED_FIELDS: Array[String] = [
	"poison_stacks", "burn_stacks", "cold_stacks", "cold_damage_next",
	"shock_stacks", "bleed_stacks", "vulnerable_stacks", "weaken_stacks", "slow_stacks",
	"choke_dot_stacks", "choke_dot_damage", "stun_tempo", "is_stunned", "frozen_tempo", "is_frozen",
	"disarmed_tempo", "is_disarmed", "disarmed_attacks", "marked_tempo", "is_marked",
	"silenced_tempo", "is_silenced", "cursed_tempo", "rooted_tempo",
	"polymorph_tempo", "taunt_tempo", "taunt_target", "fear_tempo", "fear_source",
	"wear_down_attacks", "attack_reduction", "narashimha_tempo", "phys_defense_groups",
	"slow_clock", "vulnerable_clock", "weaken_clock",
	"strengthen_stacks", "enemy_thorns", "zone_weakened",
	"cupid_golden", "cupid_lead", "is_exposed", "exposed_cooldown_tempo", "has_been_damaged",
]

func _choose_demon_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("demon_attack")
	else:
		chosen_action = _get_action("move")

## Mimic (sheet, Async 8): a duplicate that looks identical (health shown,
## buffs and debuffs copied) and hits as hard; 1 real health; at most 2 per
## demon. A mimic never mimics itself, and grants no XP or loot.
func _try_mimic(_target_node: Node3D) -> bool:
	if is_mimic or is_silenced:
		return false
	_prune_mimics()
	if _mimics.size() >= MIMIC_CAP:
		return false  # both copies still stand — the clock is spent
	var main := get_parent()
	if not main or not ("enemy_spawner" in main) or not main.enemy_spawner:
		return false
	# It tears in two side by side (the designer's board, 2026-11-06): the
	# copy steps out onto the square beside it, east or west, when one is
	# free; else anywhere near, as before, with no split to show.
	var side = _mimic_side_cell()
	var spot: Vector3 = _free_cell_near(position, 2)
	if side != null:
		spot = grid_manager.grid_to_world(side)
		if dungeon_manager:
			spot.y = dungeon_manager.get_elevation_world_y(side)
	var m: Enemy = main.enemy_spawner.spawn_enemy(EnemyType.DEMON, spot)
	if m == null:
		return false
	m.become_mimic_of(self)
	_mimics.append(m)
	var here := position
	# Which of the two is the real one is a coin toss (designer): half the
	# time the demon itself is the one that stepped out.
	if randf() < 0.5:
		_land_at(m.position)
		m._land_at(here)
	if side != null:
		_play_mimic_split(m, here, spot)
	print("[%s] Mimic: a second demon steps out of the first (%d of %d)" % [enemy_name, _mimics.size(), MIMIC_CAP])
	turn_completed.emit()
	return true

## The free square beside the demon on screen (east or west, the board's
## split runs sideways), either side first at random; null when neither is.
func _mimic_side_cell() -> Variant:
	if grid_manager == null:
		return null
	var base := grid_manager.world_to_grid(position)
	var sides := [Vector2i(1, 0), Vector2i(-1, 0)]
	if randf() < 0.5:
		sides.reverse()
	for d in sides:
		if _cell_is_free(base + d):
			return base + d
	return null

## The split itself: both figures hidden while the board plays midway
## between the two squares (the one demon raising its trident, the red power,
## the tearing in two), then the two demons stand where it left them (and
## turn to their prey as ever). The tick clock waits for it, as for a swing.
func _play_mimic_split(m: Enemy, a: Vector3, b: Vector3) -> void:
	if _enemy_figure == null or not _enemy_figure.has_method("spot_effect"):
		return
	var mid := (a + b) * 0.5
	if get_parent() is Node3D:
		mid = (get_parent() as Node3D).to_global(mid)
	var secs: float = _enemy_figure.spot_effect(mid, "mimic", -1.0, true)
	if secs <= 0.0:
		return
	var fx: Node = _enemy_figure.last_spot
	var figs: Array = [_enemy_figure]
	if m._enemy_figure:
		figs.append(m._enemy_figure)
	for f in figs:
		f.visible = false
	swing_started.emit(self, secs)
	get_tree().create_timer(secs).timeout.connect(func():
		for f in figs:
			if is_instance_valid(f):
				f.visible = true
		if is_instance_valid(fx):
			fx.queue_free())

func _prune_mimics() -> void:
	_mimics = _mimics.filter(func(m): return m != null and is_instance_valid(m) and m.is_alive())

## Turn this freshly spawned demon into a copy of `src`: same numbers on the
## bar, same badges, same damage — and nothing behind them.
func become_mimic_of(src: Enemy) -> void:
	is_mimic = true
	mimic_of = src
	xp_reward = 0                 # no farming the copies (loot is refused in the spawner too)
	attack_damage = src.attack_damage
	for f in MIMIC_COPIED_FIELDS:
		var v = src.get(f)
		# The physical-defense groups are dictionaries in an array: the mimic
		# needs its own clocks, not a view of the original's.
		set(f, v.duplicate(true) if v is Array else v)
	_mirror_health()
	_update_status_indicators()

## The bar and the hover numbers read the original's health; the mimic's own
## pool is irrelevant because any damage at all kills it (take_damage).
func _mirror_health() -> void:
	if mimic_of == null or not is_instance_valid(mimic_of):
		return
	max_health = mimic_of.max_health
	current_health = mimic_of.current_health
	max_armor = mimic_of.max_armor
	current_armor = mimic_of.current_armor
	# The original re-armoring is the mimic re-armoring.
	_clear_exposed_if_armored()
	update_health_display()
	_update_armor_bar()

## Cuff (sheet, Async 8): the target cannot draw for 15 tempo.
func _try_demon_cuff(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return false
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.CUFFED, 0, 15))
	print("[%s] Cuff: no draws for 15 tempo" % enemy_name)
	turn_completed.emit()
	return true

# --- Ash Harpy ---

var _harpy_steal_used: bool = false   # Ash Harpy: Card Steal fires once per harpy
var _stolen_card: Card = null         # the card it carries until it dies
var _stolen_from: Node3D = null       # whose hand it came from

## Designer, 2026-11-04: Card Steal is cast from range 5 (her vortex sweeps
## the card back to her); Peck spots its prey from 4 squares, but the harpy
## must fly into melee range to land it.
const HARPY_STEAL_RANGE := 5
const HARPY_PECK_RANGE := 4

func _choose_harpy_action(distance: int) -> void:
	if not _harpy_steal_used and distance <= HARPY_STEAL_RANGE:
		chosen_action = _get_action("card_steal")
	elif distance <= HARPY_PECK_RANGE:
		chosen_action = _get_action("peck")
	else:
		chosen_action = _get_action("move")

## Peck (sheet, 5): 3 damage. Range 4, but she has to fly into melee range
## to do it: from up to 4 squares off she lands beside her prey (as the Roc
## dives) and pecks; further off, or with nowhere to land, she moves instead.
func _try_harpy_peck(target_node: Node3D) -> bool:
	if not is_instance_valid(target_node) or _cells_between(self, target_node) > HARPY_PECK_RANGE:
		return _try_move(target_node)
	if is_disarmed:
		return false
	if _cells_between(self, target_node) > 1:
		if rooted_tempo > 0:
			return false
		var perch := _free_cell_near(target_node.position, 1)
		if grid_manager and grid_manager.world_to_grid(perch) == grid_manager.world_to_grid(target_node.position):
			return _try_move(target_node)   # nowhere to land beside them
		_land_at(perch)
	return _try_elemental(target_node, attack_damage, "Peck")

## Card Steal (sheet, 8): cast from range 5 — her vortex sweeps one random
## card from the hand back to her; the card returns when the harpy dies.
## The card is lifted, not discarded: no discard count, no discard triggers.
## sheet: with nothing in the hand to take the harpy pecks instead and keeps
## its one steal for later.
func _try_card_steal(target_node: Node3D) -> bool:
	if _harpy_steal_used:
		return false
	if _cells_between(self, target_node) > HARPY_STEAL_RANGE:
		return _try_move(target_node)
	var dm = target_node.get_deck_manager() if target_node.has_method("get_deck_manager") else null
	if dm == null or dm.hand.is_empty():
		return _try_harpy_peck(target_node)
	var idx: int = randi() % dm.hand.size()
	var card: Card = dm.hand[idx]
	dm.hand.remove_at(idx)
	# Hexes and locks riding the stolen card end with it (the hand-change
	# sweep, DeckManager.assign_hexed_locked_cards); the rest stay on theirs.
	dm.hand_updated.emit()
	_stolen_card = card
	_stolen_from = target_node
	_harpy_steal_used = true
	print("[%s] Card Steal: snatches %s from the hand" % [enemy_name, card.card_name])
	# She turns to her victim, and the vortex sweeps the card from them back
	# to her through her three flaps; the tick clock waits for it.
	if _enemy_figure:
		var to_target: Vector3 = target_node.global_position - global_position
		_enemy_figure.set_facing_from_velocity(Vector3(to_target.x, 0, to_target.z))
		if _enemy_figure.has_method("sweep_vortex"):
			var secs: float = _enemy_figure.sweep_vortex(global_position, target_node.global_position, "card_steal")
			if secs > 0.0:
				swing_started.emit(self, secs)
	turn_completed.emit()
	return true

## Death, or being swept away without dying (a level change, a despawn):
## the card comes home either way, past the hand cap if it must — like a
## queued card returning when its target dies.
func _harpy_return_card() -> void:
	if _stolen_card == null:
		return
	var card: Card = _stolen_card
	_stolen_card = null
	var who := _stolen_from
	_stolen_from = null
	if who == null or not is_instance_valid(who) or not who.has_method("get_deck_manager"):
		return
	var dm = who.get_deck_manager()
	if dm == null or not is_instance_valid(dm):
		return
	dm.add_card_to_hand(card, true)
	print("[%s] The stolen %s returns to the hand" % [enemy_name, card.card_name])

func _exit_tree() -> void:
	_harpy_return_card()

# --- Magma Spider ---

## Designer, 2026-11-04: Fire Web has range 3, and Fire Bounce jumps the
## spider 4 squares away from its enemy, leaving fire along the way for 3
## tempo. It never walks: with its prey beside it, it bounces away; within
## 3 squares, it webs them; further off, it waits.
const FIRE_WEB_RANGE := 3
const FIRE_BOUNCE_SQUARES := 4
const FIRE_BOUNCE_TEMPO := 3     # the trail burns this long
const FIRE_BOUNCE_BURN := 1      # TODO(sheet): no damage given — 1 (its bite) + 1 Burn to who steps in

func _choose_magma_spider_action(distance: int) -> void:
	if distance <= 1:
		chosen_action = _get_action("fire_bounce")
	elif distance <= FIRE_WEB_RANGE:
		chosen_action = _get_action("fire_web")
	else:
		chosen_action = {}

## Fire Bounce: the spider jumps up to 4 squares away from its enemy (a route
## that keeps to the floor and round walls and units, as the Roc's retreat
## does) and lands at its end; every square from where it jumped to where it
## landed burns for 3 tempo — a fire wall on the clock, as the Ifrit's breath
## lingers. Rooted, it cannot jump; boxed in, it stays put and nothing burns.
func _try_fire_bounce(target_node: Node3D) -> bool:
	if rooted_tempo > 0 or not is_instance_valid(target_node) or grid_manager == null:
		return false
	var from := grid_manager.world_to_grid(position)
	var threat := grid_manager.world_to_grid(target_node.position)
	var route := _build_greedy_path(position, threat, FIRE_BOUNCE_SQUARES, true)
	if route.is_empty():
		return false
	var tiles: Array = [from]
	for p in route:
		var c := grid_manager.world_to_grid(p)
		if not c in tiles:
			tiles.append(c)
	var take_off := global_position
	if _enemy_figure:
		# It springs the way it is going (the board's leap runs forward).
		var way: Vector3 = route.back() - position
		_enemy_figure.set_facing_from_velocity(Vector3(way.x, 0, way.z))
		_enemy_figure.play_action("fire_bounce")   # restart, facing the leap
	_land_at(route.back())
	# On the board it lands at once; the figure is carried there through
	# its airborne frames.
	if _enemy_figure and _enemy_figure.has_method("leap_from"):
		_enemy_figure.leap_from(take_off, "fire_bounce")
	var main := get_parent()
	if main and main.has_method("register_fire_wall"):
		# heal_source self with heal 0: no "wall of fire" log line, no healing.
		main.register_fire_wall(tiles, attack_damage, FIRE_BOUNCE_BURN, 99, FIRE_BOUNCE_TEMPO, self, 0)
	print("[%s] Fire Bounce: leaps %d square(s), fire in its wake" % [enemy_name, tiles.size() - 1])
	turn_completed.emit()
	return true

## Fire Web (sheet; range 3, designer 2026-11-04): a web of fire on the
## ground around its prey — inside it the player is Slowed and takes 1 fire
## damage every 3 tempo. The zone itself lives in main (register_fire_web,
## beside the Territorial Mark zones). sheet: no size or duration given — the
## 3x3 around the target, lasting until the spider dies; one web per spider,
## a recast lays it afresh.
func _try_fire_web(target_node: Node3D) -> bool:
	# Aimed when the wind-up began (designer, 2026-11-07): it lands where its
	# prey stood then, even if they have walked out of range since.
	var aim := _aim_cell
	_aim_cell = NO_AIM
	if is_silenced or grid_manager == null or not is_instance_valid(target_node):
		return false
	if aim == NO_AIM and _get_cell_distance(target_node) > FIRE_WEB_RANGE:
		return false
	var main := get_parent()
	if main == null or not main.has_method("register_fire_web"):
		return false
	var centre: Vector2i = aim if aim != NO_AIM else grid_manager.world_to_grid(target_node.position)
	var cells: Array = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			cells.append(centre + Vector2i(dx, dz))
	# It spits a glob of fire-web at its prey; the web's flames show as the
	# glob lands (the web itself is laid now: the tick clock waits for the
	# glob, so no tempo passes before it lands).
	var reveal := 0.0
	var web_art: Array = []
	if _enemy_figure and _enemy_figure.has_method("throw_projectile"):
		var centre_at := grid_manager.grid_to_world(centre)
		centre_at.y = target_node.global_position.y
		reveal = _enemy_figure.throw_projectile(centre_at, "fire_web")
		var done := reveal
		# Where it lands: the impact and the web spreading out, its last
		# frame held on the ground as the web for as long as the web lasts.
		_enemy_figure.last_spot = null
		var spread: float = _enemy_figure.spot_effect(grid_manager.grid_to_world(centre), "fire_web", reveal, true)
		if spread > 0.0 and _enemy_figure.last_spot:
			web_art.append(_enemy_figure.last_spot)
			done = maxf(done, spread)
		if done > 0.0:
			swing_started.emit(self, done)
	main.register_fire_web(self, cells, reveal, web_art)
	print("[%s] Fire Web: the ground around it catches" % enemy_name)
	turn_completed.emit()
	return true

# --- Mind Eater ---

const MIND_SLOW_SURCHARGE: int = 20

func _choose_mind_eater_action(distance: int) -> void:
	if is_silenced or distance > int(attack_range):
		chosen_action = {}
		return
	chosen_action = _get_action("mind_slow") if randf() < 0.6 else _get_action("mind_cuff")

## Mind Slow (sheet, 10): every card in the hand costs 20 more mana. One Hexed
## per card (hexes never merge, each claims a card of its own) with no clock —
## the surcharge lifts only when that card is played.
func _try_mind_slow(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return false
	var dm = target_node.get_deck_manager() if target_node.has_method("get_deck_manager") else null
	var pdm = target_node.get_debuff_manager() if target_node.has_method("get_debuff_manager") else null
	if dm == null or pdm == null:
		return false
	var n: int = dm.hand.size()
	for i in range(n):
		var hex: Debuff = Debuff.create(Debuff.DebuffType.HEXED, MIND_SLOW_SURCHARGE, -1)
		hex.source_name = enemy_name
		pdm.apply_debuff(hex)
	# Each hex claims a card no hex holds yet, so n hexes cover the n cards.
	dm.assign_hexed_locked_cards(pdm)
	pdm.debuffs_changed.emit()
	print("[%s] Mind Slow: %d cards in hand cost +%d mana until played" % [enemy_name, n, MIND_SLOW_SURCHARGE])
	turn_completed.emit()
	return true

## Manipulate Mind Space (sheet, 8): Cuffed for 15 tempo.
func _try_mind_cuff(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return false
	_apply_player_debuff(target_node, Debuff.create(Debuff.DebuffType.CUFFED, 0, 15))
	print("[%s] Manipulate Mind Space: no draws for 15 tempo" % enemy_name)
	turn_completed.emit()
	return true

# --- Specter ---

const SPECTER_VANISH_TEMPO: int = 3

func _choose_specter_action(distance: int) -> void:
	_choose_ranged_action(distance, "spirit_spit")

## Spirit Spit (sheet, 5): 2 damage at range 2.
func _try_spirit_spit(target_node: Node3D) -> bool:
	if is_silenced:
		return _try_move(target_node)
	return _try_elemental(target_node, attack_damage, "Spirit Spit")

## Invisible (sheet, Async 8): fades out for 3 tempo — cannot be targeted.
func _try_specter_vanish() -> bool:
	if is_hidden():
		return false  # already unseen; the clock is spent
	set_hidden(SPECTER_VANISH_TEMPO)
	return true

# --- Succubus ---

func _choose_succubus_action(distance: int) -> void:
	if is_silenced or distance > int(attack_range):
		chosen_action = _get_action("move")
		return
	chosen_action = _get_action("mana_drain") if randf() < 0.5 else _get_action("damaging_snap")

## Mana Drain (sheet, 10): drains 10 mana from the target's pool.
func _try_mana_drain(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return _try_move(target_node)
	if target_node.has_method("get_stats"):
		var st = target_node.get_stats()
		if st:
			st.current_mana = maxf(0.0, st.current_mana - 10.0)
			st.mana_changed.emit(st.current_mana, st.max_mana)
			if st.current_mana <= 0.0 and st.maintained_mana > 0 and st.has_method("_break_maintained_cards"):
				st._break_maintained_cards()
			print("[%s] Mana Drain: -10 mana" % enemy_name)
	_throw_at(target_node, "mana_drain")   # the ball of mana drawn from her victim to her hand
	turn_completed.emit()
	return true

## Damaging Snap (sheet, 6): damage = missing mana / 20, + 4.
func _try_damaging_snap(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return _try_move(target_node)
	var dmg := 4
	if target_node.has_method("get_stats"):
		var st = target_node.get_stats()
		if st:
			dmg += int(floor(maxf(0.0, st.max_mana - st.current_mana) / 20.0))
	_deal_damage_to_player(target_node, dmg, "Damaging Snap")
	_throw_at(target_node, "damaging_snap")   # her snap sends a spinning scythe at her victim
	turn_completed.emit()
	return true

# --- Cherub ---

const CHERUB_HIDDEN_TEMPO: int = 5

var _cherub_first_arrow: bool = true   # Cherub: the first arrow flies the moment the player enters its reach

func _choose_cherub_action(distance: int) -> void:
	_choose_ranged_action(distance, "loves_arrow")

## sheet: "First time player enters Cherubs 4 range, from there it is a 10
## tempo attack". Checked on every tempo advance (entering its reach costs
## the player tempo, so the moment they arrive is a tempo tick): the first
## arrow flies at once and the 10-tempo clock starts fresh behind it.
func _cherub_watch() -> void:
	if not _cherub_first_arrow or is_stunned or is_frozen or tree_tempo > 0 or is_silenced:
		return
	for u in _player_units():
		if is_instance_valid(u) and _cells_between(self, u) <= int(attack_range):
			print("[%s] Love's Arrow flies the moment you come within reach" % enemy_name)
			_try_loves_arrow(u)
			action_tempo_counter = 0
			chosen_action = {}
			return

## Love's Arrow (sheet): 2 damage; for 5 tempo the Cherub cannot be attacked
## directly (poison, burn and area damage still land).
func _try_loves_arrow(target_node: Node3D) -> bool:
	if is_silenced or not _in_attack_range(target_node):
		return _try_move(target_node)
	_deal_damage_to_player(target_node, attack_damage, "Love's Arrow")
	_throw_at(target_node, "loves_arrow")   # its arrow flies to its victim
	_cherub_first_arrow = false
	set_hidden(CHERUB_HIDDEN_TEMPO)
	turn_completed.emit()
	return true

#endregion
#region BASIC ACTIONS

func _try_attack(target_node: Node3D) -> bool:
	if is_disarmed:
		print("[%s] Disarmed - cannot attack!" % enemy_name)
		return _try_move(target_node)
	# (Switch Kick's attack-skip counter is gone: "disarm_attacks" now lays
	# 5 tempo of ordinary Disarm per stack, caught by is_disarmed above.)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Attack")
		turn_completed.emit()
		return true
	return _try_move(target_node)

## The non-movement action being carried out right now by the action clocks
## ("" otherwise). While it is set, an attack's out-of-reach fallback to a
## move is a whiff instead (_whiff).
var _committed_action: String = ""

## A wound-up attack whose target is out of reach (or that the enemy can no
## longer make — disarmed, silenced): it is carried out at the empty spot and
## the enemy stays where it is. Sync attacks have already played their swing;
## an Async one stays spent and unmimed (docs/ENEMY_ACTION_KEYWORDS.md).
func _whiff(target_node: Node3D) -> bool:
	if _enemy_figure and is_instance_valid(target_node):
		var to: Vector3 = target_node.global_position - global_position
		_enemy_figure.set_facing_from_velocity(Vector3(to.x, 0, to.z))
	print("[%s] %s comes up empty — its target is out of reach" % [enemy_name, _committed_action])
	turn_completed.emit()
	return not _is_async_name(_committed_action)

func _try_move(target_node: Node3D) -> bool:
	if _committed_action != "":
		return _whiff(target_node)
	var diff := target_node.position - position
	var flat_dist := Vector3(diff.x, 0, diff.z).length()
	if flat_dist <= aggro_range:
		move_towards_target(target_node.position, _ranged_reach(target_node))
		return true
	return false  # Out of aggro range - idle

func _try_bite(target_node: Node3D) -> bool:
	if is_disarmed:
		return _try_move(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Bite")
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_scurry(target_node: Node3D) -> bool:
	## Wererat dashes 5 tiles toward the target. (Slowed now taxes the move's
	## tempo in _check_and_fire_actions instead of trimming tiles.)
	var tiles := 5
	_dash_towards_target(target_node.position, tiles)
	print("[%s] Scurries %d tiles toward target!" % [enemy_name, tiles])
	return true

func _try_kick(target_node: Node3D) -> bool:
	if is_disarmed:
		return _try_move(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, maxi(1, roundi(6 * _pps_dmg)), "Kick")
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_smash(target_node: Node3D) -> bool:
	if is_disarmed:
		return _try_move(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, maxi(1, roundi(14 * _pps_dmg)), "Smash")
		# Inject Lightly Dazed card into player's hand
		if target_node.has_method("get_deck_manager"):
			var dm = target_node.get_deck_manager()
			if dm:
				dm.add_card_to_hand(Card.create_by_id("lightly_dazed"))
				print("[%s] Smash added Lightly Dazed to player's hand!" % enemy_name)
		turn_completed.emit()
		return true
	return _try_move(target_node)

func _try_shoot(target_node: Node3D) -> bool:
	## Archer Rat: ranged attack out to its attack_range (6).
	if _committed_action != "" and (is_disarmed or not _in_attack_range(target_node)):
		return _whiff(target_node)   # the arrow is loosed at where they stood
	if is_disarmed:
		print("[%s] Disarmed - cannot shoot!" % enemy_name)
		return _try_get_into_range(target_node)
	if _in_attack_range(target_node):
		_deal_damage_to_player(target_node, attack_damage, "Arrow Shot")
		turn_completed.emit()
		return true
	# Out of range, try to get closer
	return _try_get_into_range(target_node)

func _try_scurry_away(target_node: Node3D) -> bool:
	## Archer Rat: Run 5 paces away from threat.
	var tiles := 5

	if grid_manager:
		var threat_cell := grid_manager.world_to_grid(target_node.position)
		_start_path(_build_greedy_path(position, threat_cell, tiles, true))
	else:
		var diff := position - target_node.position
		var direction = Vector3(diff.x, 0, diff.z).normalized()
		if direction.length() < 0.1:
			direction = Vector3(1, 0, 0)
		target_position = position + direction * (tiles * 1.0)
		is_moving = true

	print("[%s] Scurries %d tiles away from threat!" % [enemy_name, tiles])
	return true

func _try_get_into_range(target_node: Node3D) -> bool:
	## Archer Rat: Move 2 tiles toward target to get into shooting range.
	# A nest's archer walks up to its cliff top instead (3 tiles a step):
	# round the side of the cliff first, then onto the top.
	if perch_cell.x >= 0 and not _perch_reached and not _at_perch() and grid_manager:
		var here := grid_manager.world_to_grid(position)
		if perch_approach.x >= 0 and here == perch_approach:
			_perch_approach_done = true
		var leg := perch_cell if (_perch_approach_done or perch_approach.x < 0) else perch_approach
		if not _start_path(_build_greedy_path(position, leg, 3, false, true)):
			print("[%s] Cannot climb to its perch this tempo" % enemy_name)
		else:
			print("[%s] Climbs toward the high ground at %s (via %s)" % [enemy_name, perch_cell, leg])
		return true
	if _in_attack_range(target_node):
		# Already in range, shoot instead
		return _try_shoot(target_node)

	var tiles := 2

	if grid_manager:
		var player_cell := grid_manager.world_to_grid(target_node.position)
		_start_path(_build_greedy_path(position, player_cell, tiles))
	else:
		var diff := target_node.position - position
		var direction := Vector3(diff.x, 0, diff.z).normalized()
		target_position = position + direction * (tiles * 1.0)
		is_moving = true

	print("[%s] Moves %d tiles to get into range!" % [enemy_name, tiles])
	return true

## Deal damage to the player with attack flash.
func _deal_damage_to_player(player_node: Node3D, base_damage: int, attack_name: String, dmg_type: int = -1) -> void:
	# Encased in ice (Cryonics): untargetable — no blow, aimed or area, lands.
	if is_instance_valid(player_node) and player_node.get("untargetable") == true:
		print("[%s] %s finds only ice — the target is untargetable" % [enemy_name, attack_name])
		return
	# Can't hit the player through a wall — a structure between us blocks the blow.
	if dungeon_manager and grid_manager and is_instance_valid(player_node):
		var from_cell := grid_manager.world_to_grid(position)
		var to_cell := grid_manager.world_to_grid(player_node.position)
		if not dungeon_manager.has_line_of_sight(from_cell, to_cell):
			print("[%s] %s blocked by a wall!" % [enemy_name, attack_name])
			return
	# Default to this enemy's configured element when the caller doesn't override.
	if dmg_type < 0:
		dmg_type = damage_type
	# Face the target as we strike so attacks don't play backwards.
	if _enemy_figure and is_instance_valid(player_node):
		var face_diff := player_node.position - position
		_enemy_figure.set_facing_from_velocity(Vector3(face_diff.x, 0, face_diff.z))

	var effective_damage = max(0, base_damage - attack_reduction)
	# Wear Down (sheet: "lasts 2 enemy attacks"): every swing this enemy makes
	# spends one charge; at zero the reduction clears. The charge is spent on
	# the swing that still benefits from the reduction above.
	if wear_down_attacks > 0:
		wear_down_attacks -= 1
		if wear_down_attacks <= 0:
			attack_reduction = 0
			print("[%s] Wear Down worn off, attack restored" % enemy_name)
		else:
			print("[%s] Wear Down: %d attack(s) left" % [enemy_name, wear_down_attacks])
		_update_status_indicators()
	# Weaken (Fan Save): -30% damage dealt (plus the player's Weaken Amp sphere
	# nodes) on every attack while a stack remains; the stacks fall on Weaken's
	# own clock, never with the attack.
	var weaken_percent: float = 30.0 + _player_sphere_amp("sphere_weaken_amp")
	if weaken_stacks > 0:
		effective_damage = floori(effective_damage * maxf(0.0, 1.0 - weaken_percent / 100.0))
		print("[%s] Weakened! -%d%% damage (%d stacks)" % [enemy_name, int(weaken_percent), weaken_stacks])
	elif zone_weakened:
		# Territorial Mark: the same reduction, but persistent while inside the
		# zone — no stack to consume, it lifts the moment the enemy leaves.
		effective_damage = floori(effective_damage * maxf(0.0, 1.0 - weaken_percent / 100.0))
		print("[%s] Weakened by the Territorial Mark! -%d%% damage" % [enemy_name, int(weaken_percent)])
	# Cursed (player-applied): deals (20 + Curse Amp)% less damage, and takes
	# (20 + Curse Pain)% of the damage it deals back as self-damage.
	if cursed_tempo > 0:
		var curse_reduce: float = 20.0 + _player_sphere_amp("sphere_curse_amp")
		effective_damage = floori(effective_damage * maxf(0.0, 1.0 - curse_reduce / 100.0))
		print("[%s] Cursed! -%d%% damage dealt" % [enemy_name, int(curse_reduce)])
		var curse_pain: float = 20.0 + _player_sphere_amp("sphere_curse_pain_amp")
		var self_dmg: int = floori(effective_damage * curse_pain / 100.0)
		if self_dmg > 0 and not is_dead:
			take_damage(self_dmg, false)
			print("[%s] Cursed! Takes %d self-damage (%d%% of the blow)" % [enemy_name, self_dmg, int(curse_pain)])
	print("[%s] %s for %d damage! (base %d, reduction %d)" % [enemy_name, attack_name, effective_damage, base_damage, attack_reduction])

	# Summon targets (Frankensteins Monster, surfaced Bull Worms) have no player
	# stat pipeline — the hit goes straight through their own take_damage.
	if not player_node.has_method("get_stats") and player_node.has_method("take_damage"):
		if "last_attacker" in player_node:
			player_node.last_attacker = self  # a destroyed Specter answers its killer
		if effective_damage > 0:
			var sum_hp_before = player_node.get("current_health")
			player_node.take_damage(effective_damage)
			var sum_hp_after = player_node.get("current_health") if is_instance_valid(player_node) else null
			var sum_lost: int = effective_damage
			if sum_hp_before is int and sum_hp_after is int:
				sum_lost = maxi(0, sum_hp_before - sum_hp_after)
			hit_landed.emit(self, player_node, attack_name, effective_damage, sum_lost)
		return

	if player_node.has_method("get_stats"):
		var player_stats_ref = player_node.get_stats()
		# Remember who is striking so counters (Return Cut) know their target.
		if player_stats_ref and "last_attacker" in player_stats_ref:
			player_stats_ref.last_attacker = self
		if player_stats_ref and effective_damage > 0:
			# Stoked Pride: a lion takes the blow in the marked ally's place.
			if NewCardsE.stoked_pride_intercept(get_parent(), self, player_node, effective_damage):
				return
			# The blow is coming: reactions that shield against it (Magic
			# Barrier) raise their armor now, before the damage math.
			attacking_player.emit(self, player_node)
			var debuff_mgr = null
			var buff_mgr = null
			if player_node.has_method("get_debuff_manager"):
				debuff_mgr = player_node.get_debuff_manager()
			if player_node.has_method("get_buff_manager"):
				buff_mgr = player_node.get_buff_manager()

			# Repelled Block: "the enemy's NEXT MELEE attack": ranged hits pass
			# under it; a melee hit spends it whether or not armor held, and a
			# fully blocked one is negated and pushes both apart.
			var rb_melee: bool = Vector2(player_node.position.x - position.x, player_node.position.z - position.z).length() <= 1.6
			if buff_mgr and buff_mgr.has_buff(Buff.BuffType.REPELLED_BLOCK) and rb_melee \
					and player_stats_ref.get_total_armor() < effective_damage:
				var rb_spent = buff_mgr.get_buff(Buff.BuffType.REPELLED_BLOCK)
				rb_spent.use_charge()
				if rb_spent.is_expired():
					buff_mgr.remove_buff(Buff.BuffType.REPELLED_BLOCK)
				print("[%s] Repelled Block: the blow got through — the stance is spent" % enemy_name)
			if buff_mgr and buff_mgr.has_buff(Buff.BuffType.REPELLED_BLOCK) and rb_melee:
				if player_stats_ref.get_total_armor() >= effective_damage:
					# Fully blocked - consume the buff, negate damage, push enemy back 4 and player back 2
					var rb = buff_mgr.get_buff(Buff.BuffType.REPELLED_BLOCK)
					rb.use_charge()
					if rb.is_expired():
						buff_mgr.remove_buff(Buff.BuffType.REPELLED_BLOCK)
					# Push enemy away from player
					knockback(player_node.position, 4)
					# Push player away from enemy
					if player_node.has_method("blink_to") and grid_manager:
						var player_diff := player_node.position - position
						var player_dir := Vector3(player_diff.x, 0, player_diff.z).normalized()
						var player_new_pos = player_node.position + player_dir * 2.0
						player_new_pos = grid_manager.snap_to_grid(player_new_pos)
						player_node.position = player_new_pos
						player_node.target_position = player_new_pos
					print("[%s] Repelled Block triggered! Enemy pushed back 4, player pushed back 2" % enemy_name)
					return  # Skip damage entirely

			# Defensive Sacrifice (Abjurers Cane): main may intercept the blow
			# to offer the discard choice. When it does, it owns this hit —
			# it applies the (possibly halved) damage and calls
			# _finish_player_hit itself once the player has chosen.
			var ds_main := get_parent()  # Main (never current_scene: null under headless boots)
			if ds_main and ds_main.has_method("offer_defensive_sacrifice") \
					and ds_main.offer_defensive_sacrifice(self, player_node, effective_damage, debuff_mgr, buff_mgr, dmg_type):
				return

			var hp_before: int = player_stats_ref.current_health
			player_stats_ref.take_damage(effective_damage, debuff_mgr, buff_mgr, dmg_type)
			hit_landed.emit(self, player_node, attack_name, effective_damage, maxi(0, hp_before - player_stats_ref.current_health))
			_finish_player_hit(player_node)

	# Attack flash on figure, sprite, or mesh
	if _enemy_figure:
		_enemy_figure.flash(Color(1.0, 0.7, 0.3))
	elif _enemy_sprite and _enemy_animator and _enemy_animator.sprite_sheet_loaded:
		var tween = create_tween()
		tween.tween_property(_enemy_sprite, "modulate", Color(1.0, 0.7, 0.3), 0.1)
		tween.tween_property(_enemy_sprite, "modulate", Color.WHITE, 0.1)
	elif mesh:
		var tween = create_tween()
		var mat := mesh.get_surface_override_material(0) as StandardMaterial3D
		if mat:
			var orig_color := mat.albedo_color
			tween.tween_property(mat, "albedo_color", Color.ORANGE, 0.1)
			tween.tween_property(mat, "albedo_color", orig_color, 0.1)

## The riders that follow a landed hit on the player — split out so the
## Defensive Sacrifice mediation in main can finish a deferred hit the
## same way the direct path does.
func _finish_player_hit(player_node: Node3D) -> void:
	if player_node.has_method("get_inventory"):
		var p_inventory = player_node.get_inventory()
		if p_inventory:
			p_inventory.on_damage_taken()
	# Trigger on_attacked passives (thorns, In the Trenches, etc.)
	if player_node.has_method("on_attacked_by"):
		player_node.on_attacked_by(self)
	attacked_player.emit(self, player_node)

## A barricade wall in the way: when no step toward the target is possible,
## swing at an adjacent blocked tile that lies toward it. Main decides whether
## that tile is a breakable barricade (two hits fell one) or true terrain.
func _try_smash_barricade(goal_cell: Vector2i) -> void:
	if not grid_manager or is_dead:
		return
	var cur := grid_manager.world_to_grid(position)
	var cur_dist := _manhattan_dist(cur, goal_cell)
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var candidate: Vector2i = cur + d
		if candidate in blocked_tiles and _manhattan_dist(candidate, goal_cell) < cur_dist:
			barricade_attacked.emit(self, candidate)
			return

## Dash multiple tiles toward a position in one action.
## Stops at any barricade tile encountered along the path.
func _dash_towards_target(pos: Vector3, tiles: int) -> void:
	if is_channeling():
		print("[%s] Channeling - cannot dash!" % enemy_name)
		return
	# Rooted (Gravity Gauntlets): held in place — attacks/casts fine, no movement.
	if rooted_tempo > 0:
		print("[%s] Rooted - cannot dash!" % enemy_name)
		return
	# Enemies trapped on a rise pillar cannot dash
	if grid_manager:
		var current_cell := grid_manager.world_to_grid(position)
		if current_cell in pillar_tiles:
			print("[%s] Trapped on pillar - cannot dash!" % enemy_name)
			return

	if grid_manager:
		var player_cell := grid_manager.world_to_grid(pos)
		if not _start_path(_build_greedy_path(position, player_cell, tiles)):
			_try_smash_barricade(player_cell)
			return  # Can't move at all
	else:
		var diff := pos - position
		var direction := Vector3(diff.x, 0, diff.z).normalized()
		target_position = position + direction * (tiles * 1.0)
		is_moving = true

## Armored Troll passive: heal HP with green flash.
func _regenerate(amount: int) -> void:
	if is_dead:
		return
	# Narashimha (Mane of Narashimha): the wound from Neither Man nor Beast will
	# not close — healing works normally but can never restore health above the
	# cap recorded when the hit landed, so THAT damage stays lost until expiry.
	var heal_ceiling = max_health
	if narashimha_tempo > 0 and narashimha_heal_cap >= 0:
		heal_ceiling = min(heal_ceiling, narashimha_heal_cap)
	# Poison: every heal on a poisoned enemy is cut by a quarter.
	if poison_stacks > 0:
		amount = floori(amount * (1.0 - Debuff.POISON_HEAL_CUT))
	var healed = min(amount, heal_ceiling - current_health)
	if healed <= 0:
		return
	current_health += healed
	update_health_display()
	print("[%s] Regenerates %d health! (%d/%d)" % [enemy_name, healed, current_health, max_health])
	# Heal flash on figure, sprite, or mesh
	if _enemy_figure:
		_enemy_figure.flash(Color(0.5, 1.0, 0.5))
	elif _enemy_sprite and _enemy_animator and _enemy_animator.sprite_sheet_loaded:
		var tween = create_tween()
		tween.tween_property(_enemy_sprite, "modulate", Color(0.5, 1.0, 0.5), 0.15)
		tween.tween_property(_enemy_sprite, "modulate", Color.WHITE, 0.15)
	elif mesh:
		var tween = create_tween()
		var mat := mesh.get_surface_override_material(0) as StandardMaterial3D
		if mat:
			var orig_color := mat.albedo_color
			tween.tween_property(mat, "albedo_color", Color.GREEN, 0.15)
			tween.tween_property(mat, "albedo_color", orig_color, 0.15)

#endregion
#region TEMPO BAR VISUAL UPDATE
# ============================================
# TEMPO BAR VISUAL UPDATE
# ============================================

func get_action_progress() -> float:
	## 0..1 fill toward this enemy's next action (-1 when nothing is ticking).
	## Mirrors the overhead tempo bar; the unit tracker draws the same value.
	var shown := get_display_action()
	if shown.is_empty():
		return -1.0
	return clampf(float(shown["counter"]) / float(maxi(1, int(shown["cost"]))), 0.0, 1.0)

## Overhead label / bar colours per clock kind: yellow for the shared Sync
## clock, sky blue for an Async clock, orange while channeling.
const ACTION_COLOR_SYNC := Color(1.0, 0.85, 0.0)
const ACTION_COLOR_ASYNC := Color(0.55, 0.8, 1.0)
const ACTION_COLOR_CHANNEL := Color(1.0, 0.55, 0.2)

static func action_kind_color(kind: String) -> Color:
	match kind:
		"async":
			return ACTION_COLOR_ASYNC
		"channel":
			return ACTION_COLOR_CHANNEL
	return ACTION_COLOR_SYNC

func _update_tempo_bar() -> void:
	if not _tempo_bar_bg or not _tempo_bar_fg:
		return

	var shown := get_display_action()
	if shown.is_empty():
		_tempo_bar_bg.visible = false
		_tempo_bar_fg.visible = false
		if _action_label:
			_action_label.text = ""
		return

	_tempo_bar_bg.visible = true
	_tempo_bar_fg.visible = true

	var cost: int = maxi(1, int(shown["cost"]))
	var progress := clampf(float(shown["counter"]) / float(cost), 0.0, 1.0)
	var current_width := _tempo_bar_width * progress
	var kind_color := action_kind_color(str(shown["kind"]))
	var fg_mat := _tempo_bar_fg.material_override as StandardMaterial3D
	if fg_mat:
		fg_mat.albedo_color = Color(kind_color, 0.9)

	var fg_mesh := _tempo_bar_fg.mesh as QuadMesh
	if fg_mesh:
		fg_mesh.size.x = max(0.01, current_width)

	# Offset foreground so the bar fills from left to right
	_tempo_bar_fg.position.x = -(_tempo_bar_width - current_width) / 2.0

	if _action_label:
		if str(shown["kind"]) == "channel":
			_action_label.text = "Channeling %s" % str(shown["label"])
		else:
			_action_label.text = str(shown["label"])
		_action_label.modulate = kind_color
	# The action word appears/disappears: restack so the name hugs the bars.
	_layout_head_up()

#endregion
#region PHYSICS
# ============================================
# PHYSICS
# ============================================

func _physics_process(delta: float) -> void:
	if is_dead:
		return

	# Glide Y toward the terrain height (elevation steps, pillars) so climbs
	# look like climbing instead of teleporting upward
	if ground_y_provider.is_valid():
		var ground_y: float = ground_y_provider.call(position)
		if absf(position.y - ground_y) > 0.002:
			position.y = move_toward(position.y, ground_y, 3.5 * delta)
		target_position.y = position.y

	if is_moving:
		var diff := target_position - position
		var flat_diff := Vector3(diff.x, 0, diff.z)
		var distance := flat_diff.length()

		if distance < 0.1:
			# Snap XZ only — Y keeps gliding toward the terrain height
			position.x = target_position.x
			position.z = target_position.z
			# Bleed: every tile reached tears the wound open — 1 damage per
			# tile, and each point of damage removes a stack.
			if bleed_stacks > 0 and not is_dead:
				# Bleed Amp (sphere node): each tile tears 1 + amp damage; one
				# stack still closes per tile. Blood Hunter ("Bleed deals +2
				# per tick") adds its +2 to every tile.
				var bleed_tile_dmg := 1 + int(_player_sphere_amp("sphere_bleed_amp"))
				if _player_has_sphere_effect("blood_hunter"):
					bleed_tile_dmg += BLOOD_HUNTER_BLEED_BONUS
				_dot_hit("Bleed", bleed_tile_dmg, "%d stack(s) left" % (bleed_stacks - 1))
				bleed_stacks -= 1
				print("[%s] Bleed deals %d damage (moved a tile, %d stack(s) left)" % [enemy_name, bleed_tile_dmg, bleed_stacks])
				if bleed_stacks <= 0:
					debuff_expired.emit(self, "bleed")
				_update_status_indicators()
			# Inflamed Minotaur: leaves fire in its wake — a trap on every tile
			# it walks off of (wake-things are Traps by convention; see STORY.md).
			# Burning a player heals the minotaur 10 (handled by main).
			if enemy_type == EnemyType.INFLAMED_MINOTAUR and grid_manager:
				var wake_cur := grid_manager.world_to_grid(position)
				if _wake_prev_cell.x > -9000 and _wake_prev_cell != wake_cur:
					var wake_main := get_parent()
					if wake_main and wake_main.has_method("register_fire_wall"):
						wake_main.register_fire_wall([_wake_prev_cell], 10, 2, 99, 15, self, 10)
				_wake_prev_cell = wake_cur
			# Advance to the next waypoint if the route has more tiles, so we
			# follow the path around corners instead of stopping short. A unit
			# that has since stepped onto the route's end cuts the route short.
			_trim_path_tail()
			if not _move_path.is_empty():
				target_position = _move_path.pop_front()
			elif _wandering:
				# Idle shuffle done: settle without the action bookkeeping a
				# real move carries (no turn_completed — no tempo was spent).
				# movement_completed still fires so terrain traps can bite.
				_wandering = false
				is_moving = false
				velocity = Vector3.ZERO
				_play_enemy_animation("idle")
				movement_completed.emit(self)
			else:
				is_moving = false
				velocity = Vector3.ZERO
				_play_enemy_animation("idle")
				movement_completed.emit(self)
				turn_completed.emit()
		else:
			velocity = flat_diff.normalized() * move_speed
			# Play walking animation / drop to all-fours while moving
			if _enemy_figure:
				_enemy_figure.set_facing_from_velocity(velocity)
				_enemy_figure.set_walking(true)
			elif _enemy_animator and _enemy_animator.sprite_sheet_loaded:
				if not _enemy_animator.is_animation_playing("walking"):
					_play_enemy_animation("walk")
	else:
		velocity = Vector3.ZERO
		_idle_ambient(delta)

	move_and_slide()

## Standing still: face whoever we're sizing up if they're in aggro range,
## otherwise pace a tile now and then.
func _idle_ambient(delta: float) -> void:
	if is_training_dummy or is_structure:
		return  # dummies and nests hold their tile
	if _wander_timer > 0.0:
		_wander_timer -= delta
	var tgt := _ambient_target()
	if tgt != null:
		var to_target := Vector3(tgt.position.x - position.x, 0.0, tgt.position.z - position.z)
		if to_target.length() <= aggro_range:
			# Someone's close: no pacing, just square up to them.
			if _enemy_figure and _enemy_figure.has_method("set_facing_from_velocity"):
				_enemy_figure.set_facing_from_velocity(to_target)
			_wander_timer = maxf(_wander_timer, 1.0)
			return
	if _wander_timer > 0.0:
		return
	_wander_timer = randf_range(3.0, 8.0)
	_try_wander()

## Whoever this enemy should be watching: the spawner's last pick, else an
## explicit target, else the scene's player (before the first tempo tick the
## spawner hasn't pointed us at anyone yet, and a freshly spawned pack must
## not pace around a player standing right beside it).
func _ambient_target() -> Node3D:
	if _last_seen_target != null and is_instance_valid(_last_seen_target):
		return _last_seen_target
	if target != null and is_instance_valid(target):
		return target
	var main := get_parent()
	if main and "player" in main and main.player and is_instance_valid(main.player):
		return main.player
	return null

func _try_wander() -> void:
	## One idle step to a free neighbouring tile inside the home leash.
	if is_structure:
		return
	if is_stunned or is_frozen or rooted_tempo > 0 or tree_tempo > 0 or is_moving or is_channeling():
		return
	if grid_manager == null:
		return
	var cur := grid_manager.world_to_grid(position)
	if cur in pillar_tiles:
		return
	if _home_cell.x < -9000:
		_home_cell = cur
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	dirs.shuffle()
	for d in dirs:
		var c: Vector2i = cur + d
		if absi(c.x - _home_cell.x) > WANDER_LEASH or absi(c.y - _home_cell.y) > WANDER_LEASH:
			continue
		if c in blocked_tiles or c in occupied_tiles or c in pillar_tiles:
			continue
		if dungeon_manager != null:
			if not dungeon_manager.is_floor(c):
				continue
		elif c.x < 0 or c.y < 0 or c.x >= grid_manager.grid_width or c.y >= grid_manager.grid_height:
			continue
		# Never shuffle onto a unit's tile.
		var unit := _ambient_target()
		if unit != null and grid_manager.world_to_grid(unit.position) == c:
			continue
		if c in _unit_cells():
			continue
		var wp := grid_manager.grid_to_world(c)
		if dungeon_manager != null:
			wp.y = dungeon_manager.get_elevation_world_y(c)
		_wandering = true
		_start_path([wp])
		return

#endregion
#region MOVEMENT & COMBAT
# ============================================
# MOVEMENT & COMBAT
# ============================================

func _build_greedy_path(start_pos: Vector3, goal_cell: Vector2i, tiles: int, away: bool = false,
		onto_goal: bool = false) -> Array[Vector3]:
	## Greedy tile-by-tile route toward (or away from) goal_cell, honoring walls
	## and other enemies. Returns the ordered list of tile-center world positions
	## so movement follows the actual path instead of gliding straight through
	## corners/walls. Empty if no step is possible. `onto_goal` lets the route
	## end ON the goal cell (a perch to stand on, not a target to stop beside).
	var path: Array[Vector3] = []
	if not grid_manager:
		return path
	var last_cell := grid_manager.world_to_grid(start_pos)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var unit_cells: Array = _unit_cells()
	for _step in range(tiles):
		var best_cell := last_cell
		var best_dist := _manhattan_dist(last_cell, goal_cell)
		for d in dirs:
			var candidate: Vector2i = last_cell + d
			if candidate == goal_cell and not away and not onto_goal:
				continue  # Don't step onto the target's tile
			if candidate in blocked_tiles:
				continue  # Walls / structures
			if candidate in occupied_tiles:
				continue  # Other enemies
			if candidate in unit_cells:
				continue  # Players (current + destination tiles) and summons
			if not _can_step(last_cell, candidate):
				continue  # A cliff face
			var dist := _manhattan_dist(candidate, goal_cell)
			var better := dist > best_dist if away else dist < best_dist
			if better:
				best_dist = dist
				best_cell = candidate
		if best_cell == last_cell:
			break  # No improving step available
		last_cell = best_cell
		var wp := grid_manager.grid_to_world(best_cell)
		if dungeon_manager:
			wp.y = dungeon_manager.get_elevation_world_y(best_cell)
		path.append(wp)
	return path

func _build_route_path(start_pos: Vector3, goal_cell: Vector2i, tiles: int) -> Array[Vector3]:
	## Shortest route toward goal_cell through the walkable grid (breadth-first
	## over walls, other enemies and player-side units), cut to the first
	## `tiles` steps and stopping beside the goal, never on it. The greedy route
	## above walks into dead ends; the Inflamed Minotaur's maze needs the real
	## way round. Empty if the goal cannot be reached (or we already stand
	## beside it).
	var path: Array[Vector3] = []
	if not grid_manager or tiles < 1:
		return path
	var start := grid_manager.world_to_grid(start_pos)
	if _manhattan_dist(start, goal_cell) <= 1:
		return path
	# Every blocker in one lookup: on a big open map (the Mountain Pass,
	# where every walker takes this route) array scans per tile were slow.
	var stop := {}
	for c in blocked_tiles:
		stop[c] = true
	for c in occupied_tiles:
		stop[c] = true
	for c in _unit_cells():
		stop[c] = true
	var came_from := {start: start}
	var queue: Array = [start]
	var head := 0
	var found := Vector2i(-9999, -9999)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if _manhattan_dist(cur, goal_cell) <= 1:
			found = cur
			break
		for d in dirs:
			var nxt: Vector2i = cur + d
			if came_from.has(nxt) or nxt == goal_cell:
				continue
			if stop.has(nxt):
				continue
			if nxt.x < 0 or nxt.y < 0 or nxt.x >= grid_manager.grid_width or nxt.y >= grid_manager.grid_height:
				continue
			if not _can_step(cur, nxt):
				continue  # A cliff face
			came_from[nxt] = cur
			queue.append(nxt)
	if found.x < -9000:
		return path
	var cells: Array = []
	var walk: Vector2i = found
	while walk != start:
		cells.push_front(walk)
		walk = came_from[walk]
	for i in range(mini(tiles, cells.size())):
		var wp := grid_manager.grid_to_world(cells[i])
		if dungeon_manager:
			wp.y = dungeon_manager.get_elevation_world_y(cells[i])
		path.append(wp)
	return path

func _start_path(path: Array[Vector3]) -> bool:
	## Begin gliding along the given waypoint list. Returns false if empty.
	if path.is_empty():
		return false
	_move_path = path
	_trim_path_tail()
	if _move_path.is_empty():
		return false
	target_position = _move_path.pop_front()
	is_moving = true
	return true

func intended_cell() -> Vector2i:
	## The tile this enemy will end on: its final queued waypoint if moving,
	## otherwise its current tile. Used to reserve destinations so two enemies
	## acting in the same tempo tick don't pick the same cell.
	if not grid_manager:
		return Vector2i.ZERO
	if is_moving:
		if not _move_path.is_empty():
			return grid_manager.world_to_grid(_move_path[_move_path.size() - 1])
		return grid_manager.world_to_grid(target_position)
	return grid_manager.world_to_grid(position)

## `stop_within` > 0: the walk ends on the first square within that many grid
## squares of `pos` (where a ranged attack can land — see _ranged_reach), and
## does not start at all when this enemy already stands within it.
func move_towards_target(pos: Vector3, stop_within: int = 0) -> void:
	# Channeling: planted until the channel resolves or breaks.
	if is_channeling():
		print("[%s] Channeling - cannot move!" % enemy_name)
		return
	# Rooted (Gravity Gauntlets): held in place — attacks/casts fine, no movement.
	if rooted_tempo > 0:
		print("[%s] Rooted - cannot move!" % enemy_name)
		return
	# Enemies trapped on a rise pillar cannot move until it expires
	if grid_manager:
		var current_cell := grid_manager.world_to_grid(position)
		if current_cell in pillar_tiles:
			print("[%s] Trapped on pillar - cannot move!" % enemy_name)
			return

	var tiles = int(move_distance)
	if tiles < 1:
		tiles = 1
	# Slowed no longer trims tiles — it taxes the move action's tempo instead
	# (see _check_and_fire_actions), matching the player's Slowed.

	if grid_manager:
		# Feared (Cupids lead arrow): run AWAY from the fear source instead.
		if fear_tempo > 0 and fear_source and is_instance_valid(fear_source):
			var flee_cell := grid_manager.world_to_grid(fear_source.position)
			_start_path(_build_greedy_path(position, flee_cell, tiles, true))
			return
		var player_cell := grid_manager.world_to_grid(pos)
		if stop_within > 0 and _manhattan_dist(grid_manager.world_to_grid(position), player_cell) <= stop_within:
			print("[%s] Already in range - holds its ground" % enemy_name)
			return
		# Follow a tile-by-tile route so we never glide through walls or corners.
		# The Inflamed Minotaur knows his Labyrinth: he takes the real way
		# round its walls where a greedy step would dead-end.
		# So does anyone walking terrain with cliffs (the Mountains): the
		# greedy step would stall at a cliff's foot; the route finds the steps.
		var cliffs: bool = dungeon_manager != null and dungeon_manager.get("has_cliffs") == true \
				and not immune_to_high_ground
		if enemy_type == EnemyType.INFLAMED_MINOTAUR or cliffs:
			var route := _build_route_path(position, player_cell, tiles)
			if not route.is_empty():
				_start_path(_cut_at_reach(route, player_cell, stop_within))
				return
		_start_path(_cut_at_reach(_build_greedy_path(position, player_cell, tiles), player_cell, stop_within))
	else:
		var diff := pos - position
		var direction := Vector3(diff.x, 0, diff.z).normalized()
		var new_target = position + direction * (tiles * 1.0)
		target_position = new_target
		is_moving = true

## `path` cut after its first waypoint within `reach` squares of `goal_cell`
## (unchanged when reach is 0 or no waypoint gets that close).
func _cut_at_reach(path: Array[Vector3], goal_cell: Vector2i, reach: int) -> Array[Vector3]:
	if reach <= 0 or grid_manager == null:
		return path
	for i in range(path.size()):
		if _manhattan_dist(grid_manager.world_to_grid(path[i]), goal_cell) <= reach:
			return path.slice(0, i + 1)
	return path

func _manhattan_dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

#endregion
#region TAKING DAMAGE
# ============================================
# TAKING DAMAGE
# ============================================

## Deal damage to this enemy. Armor absorbs first, remainder hits health.
## Set from_player = true when the damage originates from the player's card/attack.
## Returns true if the enemy was just Exposed (armor broken to 0).
## The player's sphere-grid debuff amps (Vuln Amp / Weaken Amp nodes) apply to
## every Vulnerable/Weaken this enemy carries. Enemies sit under main, which
## holds the player — returns 0 outside that tree (tests, summons).
const BLOOD_HUNTER_BLEED_BONUS := 2  # Blood Hunter: "Bleed deals +2 per tick" (per tile)

## Whether the player carries the sphere passive `effect` (a constellation).
func _player_has_sphere_effect(effect: String) -> bool:
	var main := get_parent()
	if main and "player" in main and main.player and main.player.has_method("get_stats"):
		var stats = main.player.get_stats()
		if stats and stats.has_method("has_sphere_passive_effect"):
			return stats.has_sphere_passive_effect(effect)
	return false

func _player_sphere_amp(field: String) -> float:
	var main := get_parent()
	if main and "player" in main and main.player and main.player.has_method("get_stats"):
		var stats = main.player.get_stats()
		if stats and field in stats:
			return float(stats.get(field))
	return 0.0

## What one of the player's direct hits of `amount` would do to this enemy
## right now: {"armor": what its armor takes, "health": what gets through}.
## Follows take_damage step for step but changes nothing (no Brace charge
## spent, no premeditated bonus consumed, no logs), so the hover preview over
## an enemy's head shows the real number: resistances, lowered defense, the
## skill-tree hit modifiers, Brace, Premeditated, Marked, the Narashimha
## aura, Vulnerable, Jordan 1s, Armor Break and armor itself.
## `armor_break`: the hit is an Armor Break (double to armor, none to health).
func preview_player_hit(amount: int, damage_type: int = DamageTypes.Type.PHYSICAL,
		armor_break: bool = false, ignore_armor: bool = false) -> Dictionary:
	var none := {"armor": 0, "health": 0}
	if is_dead or amount <= 0:
		return none
	if enemy_type == EnemyType.HELL_DOOR and door_sealed_tempo > 0:
		return none
	if is_hidden() and not _area_hit_this_frame():
		return none
	if is_mimic:
		return {"armor": 0, "health": current_health}
	if PlayerStats.adaptive_damage_type and not ignore_armor:
		damage_type = get_lowest_resistance_type()
	if not ignore_armor:
		var type_resist: float = float(damage_resistances.get(damage_type, 0.0))
		if damage_type == DamageTypes.Type.PHYSICAL and not phys_defense_groups.is_empty():
			type_resist -= get_phys_defense_debuff_percent()
		type_resist -= get_burn_resist_drop()
		if type_resist != 0.0:
			amount = floori(amount * (100.0 - minf(type_resist, 90.0)) / 100.0)
	if player_hit_modifier.is_valid():
		amount = int(player_hit_modifier.call(self, amount, true))
	if _brace_charges > 0 and amount > 0:
		amount = floori(amount * 0.7)
	if bonus_damage_next_hit > 0:
		amount += bonus_damage_next_hit
	if is_marked:
		amount += ceili(amount * MARKED_BONUS_PERCENT / 100.0)
	if void_resistance_percent > 0.0:
		amount = floori(amount * (1.0 + void_resistance_percent / 100.0))
	if vulnerable_stacks > 0:
		var vuln_percent: float = 30.0 + _player_sphere_amp("sphere_vulnerable_amp")
		amount = floori(amount * (1.0 + vuln_percent / 100.0))
	if missing_life_damage_rate > 0.0 and max_health > 0:
		var health_pct: float = float(current_health) / float(max_health) * 100.0
		if health_pct < missing_life_threshold:  # Jordan 1s: "below 50%" — 50 itself gets nothing
			amount += floori(missing_life_damage_rate * (100.0 - health_pct))
	if ignore_armor:
		return {"armor": 0, "health": maxi(0, amount)}
	if armor_break:
		return {"armor": mini(current_armor, amount * 2), "health": 0}
	var armor_share := mini(maxi(current_armor, 0), amount)
	return {"armor": maxi(0, armor_share), "health": maxi(0, amount - armor_share)}

func take_damage(amount: int, from_player: bool = false, damage_type: int = DamageTypes.Type.PHYSICAL, ignore_armor: bool = false) -> bool:
	# ignore_armor: skip the armor-absorption chain entirely so the full amount
	# hits health (Neither Man nor Beast "ignoring all resistances and armor").
	if is_dead:
		return false
	# Hell's Door, sealed: nothing gets through until the seal fades.
	if enemy_type == EnemyType.HELL_DOOR and door_sealed_tempo > 0:
		print("[%s] Sealed — the blow glances off (%d tempo left)" % [enemy_name, door_sealed_tempo])
		if _enemy_figure and _enemy_figure.has_method("flash"):
			_enemy_figure.flash(Color(0.9, 0.3, 0.3))
		return false
	# Unseen (Specter's Invisible, the Cherub after Love's Arrow, the Screecher
	# before it strikes): the player's own aimed blow finds nothing. Clock
	# damage (from_player false) and an area sweep that caught this square this
	# frame (note_area_hit) still land — the sheet keeps poison and AoE honest.
	if is_hidden() and from_player and PlayerStats.hit_source_direct and not _area_hit_this_frame():
		print("[%s] Unseen — the blow finds nothing" % enemy_name)
		return false
	last_hit_from_player = from_player
	last_hit_direct = from_player and PlayerStats.hit_source_direct
	# A Demon's Mimic: 1 real health behind its borrowed numbers (sheet) — any
	# damage at all, from any source, unmasks and kills it.
	if is_mimic and amount > 0:
		has_been_damaged = true
		current_health = 0
		print("[%s] The mimic collapses — it was never real" % enemy_name)
		update_health_display()
		kill_credit_player = from_player or _dot_tick_in_flight
		killed_by_player = from_player
		die()
		return false
	# Blue Robe: each enemy a slotted card strikes takes the type IT resists least.
	if from_player and PlayerStats.adaptive_damage_type and not ignore_armor:
		damage_type = get_lowest_resistance_type()

	# Per-type resistance: percent reduction from damage_resistances (empty for
	# most enemies today — Blue Robe reads this table for its adaptive type).
	# ignore_armor hits bypass resistances too (Neither Man nor Beast).
	if not ignore_armor:
		var type_resist: float = float(damage_resistances.get(damage_type, 0.0))
		if damage_type == DamageTypes.Type.PHYSICAL and not phys_defense_groups.is_empty():
			type_resist -= get_phys_defense_debuff_percent()  # lowered defense: below 0 is a vulnerability
		type_resist -= get_burn_resist_drop()  # Burn: -0.5% to every resistance per stack
		if type_resist != 0.0:
			# Negative resist = vulnerability: the hit lands harder (Treant vs fire).
			# Percent math before the divide keeps 100 * 115% at exactly 115.
			amount = floori(amount * (100.0 - minf(type_resist, 90.0)) / 100.0)

	# Skill-tree hit modifiers (Cory's Eat, Brad's Solemn Independence): a
	# percentage on the player's direct hits — cards, gauntlet skills, the
	# auto attack — never on DoT ticks, which pass from_player = false.
	if from_player and player_hit_modifier.is_valid():
		amount = int(player_hit_modifier.call(self, amount))
	# Cerberus — Guardian of Death: Brace takes 30% off each of the next hits.
	if _brace_charges > 0 and amount > 0:
		amount = floori(amount * 0.7)
		_brace_charges -= 1
		print("[%s] Braced! -30%% (%d hits of Brace left)" % [enemy_name, _brace_charges])
		_update_status_indicators()
	if amount > 0:
		has_been_damaged = true

	# Raw post-resist size of this hit, for the elite threshold reactions
	# (Ifrit backflip, Minotaur leap, Djinn wishes, bear strengthen).
	var incoming_hit: int = amount
	var _health_before_hit: int = current_health
	var _armor_before_hit: int = current_armor  # Sewer Cobra: thorns are judged on the armor it had

	# Remember the raw incoming damage of this hit (before armor math) so
	# on-expose passives like Easy Target can repeat "your damage".
	if from_player:
		last_player_hit_damage = amount

	# Hydra: grows stronger with every hit she takes — sheet: "every time she
	# is hit", so any damage source counts (allies, DoT ticks, self-damage).
	if enemy_type == EnemyType.HYDRA and amount > 0:
		hits_taken += 1
		strength += 2
		print("[%s] Enraged by hit %d — strength now %d" % [enemy_name, hits_taken, strength])
		hydra_hits_since_heal += 1
		_hydra_wear_heads()   # the hit costs her heads
		if hits_taken == 4:
			max_health += 40
			current_health += 40
			hydra_heal_unlocked = true
			print("[%s] Grows hardier (+40 max HP) and prepares to heal!" % enemy_name)
			update_health_display()

	# Forest traits that react to being hit by the player.
	if from_player and enemy_type != EnemyType.HYDRA:
		hits_taken += 1  # Bugbear First Strike: lost once the player lands a hit.
	if from_player and enemy_type == EnemyType.MINI_BEAR:
		_alert_mini_bear_pack()

	# Wear Down stacks only off the player's hits — DoT ticks (poison, burn,
	# shock) route through take_damage too and must not count as "hits". Each
	# hit also refreshes the charges to WEAR_DOWN_ATTACKS (keeping the larger).
	if from_player and wear_down_attacks > 0:
		attack_reduction += 1
		wear_down_attacks = maxi(wear_down_attacks, WEAR_DOWN_ATTACKS)
		print("[%s] Wear Down stacks! Attack reduced by %d for its next %d attack(s)" % [enemy_name, attack_reduction, wear_down_attacks])
		_update_status_indicators()

	# Apply premeditated bonus damage (only from player attacks)
	if from_player and bonus_damage_next_hit > 0:
		print("[%s] Premeditated bonus: +%d damage!" % [enemy_name, bonus_damage_next_hit])
		amount += bonus_damage_next_hit
		bonus_damage_next_hit = 0

	# Marked (Mark card): the player's attacks deal bonus damage to this target.
	if from_player and is_marked:
		var mark_bonus: int = ceili(amount * MARKED_BONUS_PERCENT / 100.0)
		amount += mark_bonus
		print("[%s] Marked: +%d damage!" % [enemy_name, mark_bonus])

	# Void resistance (Mane of Narashimha aura): resistances lowered, so the
	# player's hits land for extra damage while the enemy is inside the aura.
	if from_player and void_resistance_percent > 0.0:
		amount = floori(amount * (1.0 + void_resistance_percent / 100.0))

	# Vulnerable: every player hit lands 30% harder (plus the player's Vuln Amp
	# sphere nodes) while a stack remains; the stacks fall on Vulnerable's own
	# clock, never with the hit.
	if from_player and vulnerable_stacks > 0:
		var vuln_percent: float = 30.0 + _player_sphere_amp("sphere_vulnerable_amp")
		amount = floori(amount * (1.0 + vuln_percent / 100.0))
		print("[%s] Vulnerable! +%d%% damage (%d stacks)" % [enemy_name, int(vuln_percent), vulnerable_stacks])

	# Jordan 1s: below the threshold health %, add rate × missing-health% damage.
	if from_player and missing_life_damage_rate > 0.0 and max_health > 0:
		var health_pct: float = float(current_health) / float(max_health) * 100.0
		if health_pct < missing_life_threshold:  # Jordan 1s: "below 50%" — 50 itself gets nothing
			amount += floori(missing_life_damage_rate * (100.0 - health_pct))

	# Armor Break: double damage to armor, no health damage. Zero effect on unarmored.
	var just_exposed = false
	var armor_hit := 0  # what the armor took, for the floating number
	if ignore_armor:
		pass  # bypass armor entirely — the full amount falls through to health below
	elif armor_break_incoming and current_armor <= 0:
		amount = 0
		print("[%s] Armor Break: no armor to break, no damage dealt" % enemy_name)
	elif armor_break_incoming and current_armor > 0:
		var doubled := amount * 2
		var armor_absorbed = min(current_armor, doubled)
		current_armor -= armor_absorbed
		armor_hit = armor_absorbed
		print("[%s] Armor Break! %d doubled damage to armor! Armor: %d/%d" % [enemy_name, armor_absorbed, current_armor, max_armor])
		_update_armor_bar()
		if current_armor <= 0:
			just_exposed = _try_expose()
		amount = 0  # No spillover to health
	elif current_armor > 0:
		# Normal armor absorbs damage first
		var was_armored := current_armor > 0
		var armor_absorbed = min(current_armor, amount)
		current_armor -= armor_absorbed
		amount -= armor_absorbed
		armor_hit = armor_absorbed
		print("[%s] Armor absorbed %d damage! Armor: %d/%d" % [enemy_name, armor_absorbed, current_armor, max_armor])
		_update_armor_bar()
		if was_armored and current_armor <= 0:
			just_exposed = _try_expose()

	# Remaining damage hits health (skipped if armor break consumed all damage)
	if amount > 0:
		current_health -= amount
		current_health = max(0, current_health)

	last_hit_total = amount + armor_hit   # health and armor alike (Life Steal reads it)
	damaged.emit(amount)
	update_health_display()

	# Floating damage number (armor damage shows too, in grey)
	_spawn_damage_number(amount, just_exposed, armor_hit)

	# Damage flash on figure, sprite, or mesh
	if _enemy_figure:
		_enemy_figure.play_action("hit")
		_enemy_figure.flash(Color(1.0, 0.3, 0.3))
	elif _enemy_sprite and _enemy_animator and _enemy_animator.sprite_sheet_loaded:
		_play_enemy_animation("hit")
		var tween = create_tween()
		tween.tween_property(_enemy_sprite, "modulate", Color(1.0, 0.3, 0.3), 0.1)
		tween.tween_property(_enemy_sprite, "modulate", Color.WHITE, 0.15)
	elif mesh:
		var tween = create_tween()
		var mat := mesh.get_surface_override_material(0) as StandardMaterial3D
		if mat:
			var orig_color := mat.albedo_color
			tween.tween_property(mat, "albedo_color", Color.RED, 0.1)
			tween.tween_property(mat, "albedo_color", orig_color, 0.1)

	print("[%s] Took damage! Health: %d/%d, Armor: %d/%d" % [enemy_name, current_health, max_health, current_armor, max_armor])

	# Earth Mage: gain armor every time it is hit (for the NEXT blow, applied after
	# this hit has resolved so it doesn't soak the triggering damage).
	if from_player and armor_per_hit > 0 and current_health > 0:
		_gain_armor(armor_per_hit)
		max_armor = max(max_armor, current_armor)
		_update_armor_bar()
		print("[%s] Hardens — +%d armor (now %d)" % [enemy_name, armor_per_hit, current_armor])

	# Large Bear: drops to all fours below 20% HP (posture change).
	if enemy_type == EnemyType.LARGE_BEAR and not _drops_to_all_fours \
			and current_health > 0 and current_health <= max_health * 0.20:
		_drops_to_all_fours = true
		if _enemy_figure and _enemy_figure.has_method("set_quadruped"):
			_enemy_figure.set_quadruped(true)
		print("[%s] Wounded — drops to all fours!" % enemy_name)

	# --- Elite first-pass on-hit reactions ---
	if not is_dead and current_health > 0:
		match enemy_type:
			EnemyType.LARGE_BEAR:
				# Mini Bears watching: +1 strengthen per hit taken, ANY source.
				if incoming_hit > 0 and _mini_bears_present():
					strengthen_stacks += 1
					print("[%s] The little ones watch — strengthen %d!" % [enemy_name, strengthen_stacks])
				# Toughened hide below 50% HP: 30% physical resistance that
				# never goes away, even if the bear heals back above half.
				if not _bear_hide_toughened and current_health * 2 < max_health:
					_bear_hide_toughened = true
					damage_resistances[DamageTypes.Type.PHYSICAL] = maxf(30.0,
						float(damage_resistances.get(DamageTypes.Type.PHYSICAL, 0.0)))
					print("[%s] Hide toughens — 30%% physical resistance, for good!" % enemy_name)
			EnemyType.RAT_KING:
				_rat_king_consider_nest()
			EnemyType.CERBERUS:
				# Guardian of Death on himself: the first time below half.
				if not _guardian_self_used and current_health * 2 < max_health:
					_guardian_self_used = true
					_gain_guardian_brace("Cerberus below half")
				if from_player and last_hit_direct and enemy_thorns > 0 and incoming_hit > 0:
					_thorns_strike_back()
			EnemyType.HELL_DOOR:
				_door_check_thresholds()
			EnemyType.VAMPIRE:
				# Bat form: below 50% HP, flies 6 squares away (2 charges, no
				# way to recharge), then Absorb is always the next cast.
				if _bat_form_charges > 0 and current_health * 2 < max_health:
					_bat_form_charges -= 1
					_vamp_absorbs_owed.append(10 * (_bat_form_charges + 1))  # 20, then 10
					_vamp_absorb_pending = true
					chosen_action = {}
					action_tempo_counter = 0
					var vamp_main := get_parent()
					if vamp_main and "player" in vamp_main and vamp_main.player and is_instance_valid(vamp_main.player):
						_dash_away_from(vamp_main.player.position, 6)
					print("[%s] BAT FORM — flits away! (%d charge(s) left)" % [enemy_name, _bat_form_charges])
			EnemyType.IFRIT:
				# Backflip: a single blow over 40 sends it 3 squares backwards.
				if from_player and incoming_hit > 40:
					var ifrit_main := get_parent()
					if ifrit_main and "player" in ifrit_main and ifrit_main.player and is_instance_valid(ifrit_main.player):
						knockback(ifrit_main.player.position, 3)
						print("[%s] Backflips away from the blow!" % enemy_name)
			EnemyType.INFLAMED_MINOTAUR:
				# Labyrinth Leap: once the damage he has taken from the player
				# since his last leap passes 20 — a running total, not a single
				# blow — he springs away (tempo does not trigger this; the
				# damage threshold does). A Bull Rush still owed goes first;
				# the total keeps counting underneath it.
				if from_player and incoming_hit > 0:
					_minotaur_damage_taken += incoming_hit
					if _minotaur_damage_taken > 20 and not _minotaur_rush_pending:
						_minotaur_labyrinth_leap()
			EnemyType.DJINN:
				# Every hit on the Djinn — "per hit, so spells will be included"
				# (designer, 2026-11-08) — grants 3 Wishes, each searing the
				# holder for 1/3 of that hit's damage per cycle until bought
				# off (60 mana, 0 tempo).
				if from_player and incoming_hit > 0:
					var djinn_main := get_parent()
					if djinn_main and "player" in djinn_main and djinn_main.player \
							and djinn_main.player.has_method("get_deck_manager"):
						var djinn_deck = djinn_main.player.get_deck_manager()
						if djinn_deck:
							var per_wish: int = maxi(1, floori(incoming_hit / 3.0))
							for _w in range(3):
								djinn_deck.add_card_to_hand(Card.create_djinn_wish(per_wish))
							print("[%s] Grants 3 Wishes... each seething for %d per cycle held" % [enemy_name, per_wish])

	if just_exposed:
		exposed.emit(self)
		announce_debuff("exposed", 1, true)

	# --- Earth Totem: its thorns answer every direct hit, the last one too ---
	if enemy_type == EnemyType.EARTH_TOTEM and from_player and last_hit_direct and incoming_hit > 0:
		_cobra_strike_back(TOTEM_EARTH_THORNS)

	# --- Sewer Cobra (sheet passives) ---
	if enemy_type == EnemyType.SEWER_CROC and not is_dead:
		if from_player and last_hit_direct and incoming_hit > 0:
			# "While the sewer cobra has armor, they have 5 thorns": a flat 5
			# back at the attacker for every direct hit landed while it was
			# still armoured — judged before the hit, so the blow that breaks
			# the armor pays too. Not Roar's decaying enemy_thorns.
			if _armor_before_hit > 0:
				_cobra_strike_back(COBRA_THORNS)
			# "When receiving damage directly to health, the sewer cobra
			# inflicts 3 poison to the attacker": health lost, not just armor.
			if current_health < _health_before_hit:
				_cobra_poison_attacker(COBRA_HEALTH_POISON)
		if just_exposed and current_health > 0:
			# "Upon being exposed, the sewer cobra is stunned for 3 tempo and
			# its tempo counter is completely reset": apply_debuff("stun")
			# resets every clock, Bite's and Venom Spray's alike.
			apply_debuff("stun", COBRA_EXPOSED_STUN)

	# Action keywords: Disruptable clocks count this hit; Trigger actions
	# keyed to being hit, losing armor, or dropping under half health fire.
	if incoming_hit > 0 and not is_dead:
		_on_damage_for_disrupt(incoming_hit)
		fire_trigger("damaged")
		if just_exposed:
			fire_trigger("exposed")
		if _health_before_hit * 2 > max_health and current_health * 2 <= max_health and current_health > 0:
			fire_trigger("half_health")

	if current_health <= 0:
		if is_training_dummy:
			# A dojo dummy shrugs a killing blow off: back to full, no death,
			# no loot, no XP — the numbers were the point.
			current_health = max_health
			update_health_display()
			print("[%s] Refilled to %d" % [enemy_name, max_health])
		else:
			kill_credit_player = from_player or _dot_tick_in_flight
			killed_by_player = from_player  # whose blow felled it (Axe's Axe banks only your kills)
			die()

	return just_exposed

func _alert_mini_bear_pack() -> void:
	## When this mini bear is hurt, packmates within sight gain +2 attack damage.
	for e in _sibling_enemies():
		if e != self and e.enemy_type == EnemyType.MINI_BEAR and e.is_alive():
			if position.distance_to(e.position) <= e.aggro_range:
				e.pack_attack_bonus += 2
				print("[%s] Packmate hurt — attack now +%d" % [e.enemy_name, e.pack_attack_bonus])

#endregion
#region FLOATING DAMAGE NUMBERS
# ============================================
# FLOATING DAMAGE NUMBERS
# ============================================

const ARMOR_NUMBER_COLOR := Color(0.72, 0.74, 0.78)  # grey: damage the armor took
const BURN_NUMBER_COLOR := Color(1.0, 0.5, 0.12)    # fire orange: a burn tick

## Battle-log colour per damage-over-time source.
const DOT_LOG_COLORS := {
	"Burn": Color(1.0, 0.55, 0.2), "Poison": Color(0.5, 0.9, 0.3), "Bleed": Color(0.95, 0.3, 0.3),
	"Shock": Color(1.0, 0.9, 0.3), "Choke": Color(0.6, 0.8, 0.4), "Cold": Color(0.6, 0.85, 1.0),
}

## A damage-over-time tick (Burn, Poison, Bleed, Shock, Choke...): deal it
## like any clock damage and write it to the battle log, so a number that
## appears with nobody swinging is explained ("Burn: Rat takes 4 (8 next
## cycle)"). Armor soaks a tick like any hit; the line says how much.
func _dot_hit(kind: String, amount: int, note: String = "") -> void:
	if is_dead or amount <= 0:
		return
	var hp_before := current_health
	var armor_before := current_armor
	_dot_tick_in_flight = true
	take_damage(amount, false)
	_dot_tick_in_flight = false
	var to_hp := maxi(0, hp_before - current_health)
	var to_armor := maxi(0, armor_before - current_armor)
	var bits: Array[String] = []
	if to_armor > 0:
		bits.append("%d to armor" % to_armor)
	if note != "":
		bits.append(note)
	var line := "%s: %s takes %d%s" % [kind, enemy_name, to_hp + to_armor,
		(" (" + ", ".join(bits) + ")") if not bits.is_empty() else ""]
	if is_dead:
		line += " — and dies"
	var color: Color = Color(0.85, 0.75, 0.6)
	for k in DOT_LOG_COLORS:
		if kind.begins_with(k):
			color = DOT_LOG_COLORS[k]
	var m = get_parent()
	if m and m.has_method("add_battle_log"):
		m.add_battle_log(line, color)
const BURN_FLAME_Y := 1.55                          # the burn flame, just over the head
const BURN_NUMBER_Y := 2.35                         # its number, above the flame
var _burn_number_pending: bool = false             # the hit being numbered is a burn tick

func _spawn_damage_number(amount: int, was_exposed: bool = false, armor_amount: int = 0) -> void:
	## `amount` is what reached health, `armor_amount` what the armor took.
	## Armor-only hits show their number in grey; a hit that split between
	## the two shows "armor/health" (grey/red), a little smaller.
	var x_offset := randf_range(-0.3, 0.3)  # avoid stacking
	if amount <= 0 and armor_amount <= 0:
		return
	if _burn_number_pending:
		# Burn tick: the number sits above the flame burst, in fire orange,
		# whatever part of it the armor took.
		WorldText.float_number(get_parent(), position + Vector3(0, BURN_NUMBER_Y, 0),
			str(amount + armor_amount), BURN_NUMBER_COLOR, 24, 6, 0.9, 0.8, 0.6, true)
		return
	if armor_amount > 0 and amount > 0:
		var pair_size := 24 if (amount >= 10 or armor_amount >= 10) else 19
		var hp_color := Color(1.0, 0.2, 0.2) if amount >= 15 else (Color(1.0, 0.5, 0.3) if amount >= 8 else Color(1.0, 0.85, 0.5))
		if was_exposed:
			hp_color = Color(1.0, 0.5, 0.0)
		WorldText.float_number_pair(get_parent(), position + Vector3(x_offset, 1.5, 0),
			"%d/" % armor_amount, ARMOR_NUMBER_COLOR, str(amount) + ("!" if was_exposed else ""), hp_color,
			pair_size, 0, 1.5, 0.8, 0.6, true)
		return
	if amount <= 0:
		# Only the armor took the hit.
		var armor_text := str(armor_amount) + ("!" if was_exposed else "")
		WorldText.float_number(get_parent(), position + Vector3(x_offset, 1.5, 0),
			armor_text, Color(1.0, 0.5, 0.0) if was_exposed else ARMOR_NUMBER_COLOR,
			28 if armor_amount >= 10 else 22, 0, 1.5, 0.8, 0.6, true)
		return
	var text := str(amount)
	var font_size := 28 if amount >= 10 else 22
	var color: Color
	# Color based on damage significance
	if was_exposed:
		color = Color(1.0, 0.5, 0.0)  # Orange for armor break
		font_size = 32
		text = str(amount) + "!"
	elif amount >= 15:
		color = Color(1.0, 0.2, 0.2)  # Bright red for big hits
		font_size = 32
	elif amount >= 8:
		color = Color(1.0, 0.5, 0.3)  # Orange-red for medium hits
	else:
		color = Color(1.0, 0.85, 0.5)  # Yellow for small hits
	WorldText.float_number(get_parent(), position + Vector3(x_offset, 1.5, 0),
		text, color, font_size, 0, 1.5, 0.8, 0.6, true)

#endregion
#region DAMAGE PREVIEW
# ============================================
# DAMAGE PREVIEW
# ============================================

var _armor_preview_label: Label3D = null  # the grey "armor/" half of a split preview

func _make_preview_label() -> Label3D:
	var lbl := Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.render_priority = 60
	lbl.outline_size = 10
	lbl.outline_modulate = Color(0, 0, 0, 0.8)
	lbl.position = Vector3(0, 2.0, 0)
	add_child(lbl)
	return lbl

## The marks beside the preview number (designer's art, 2026-12-09): the
## skull when the hit will kill, the d20 when it will crit.
const PREVIEW_SKULL := preload("res://assets/textures/ui/preview/lethal_skull.png")
const PREVIEW_D20 := preload("res://assets/textures/ui/preview/crit_d20.png")
var _preview_lethal := false
var _preview_crit := false

func show_damage_preview(amount: int, armor_amount: int = 0, lethal: bool = false, crit: bool = false) -> void:
	## Preview above the enemy's head of what the selected card would do:
	## red for the health damage, grey for what the armor would take, and
	## "armor/health" (grey/red, a little smaller) when the hit would split —
	## the same reading as the floating numbers after the hit. A killing hit
	## sets the skull beside the number and blinks the enemy slowly red; a
	## crit sets the d20 and blinks it yellow (red wins when both).
	if amount <= 0 and armor_amount <= 0:
		hide_damage_preview()
		return
	_preview_lethal = lethal
	_preview_crit = crit
	_show_preview_number(amount, armor_amount)
	_place_preview_icons()
	if _enemy_figure and _enemy_figure.has_method("set_warn_blink"):
		var warn := Color(0, 0, 0, 0)
		if lethal:
			warn = SpriteEnemyFigure.WARN_LETHAL
		elif crit:
			warn = SpriteEnemyFigure.WARN_CRIT
		_enemy_figure.set_warn_blink(warn)

## What the preview currently shows: {"visible", "text", "lethal", "crit"}.
func get_damage_preview_state() -> Dictionary:
	var shown: bool = _damage_preview_label != null and is_instance_valid(_damage_preview_label) and _damage_preview_label.visible
	return {"visible": shown, "text": _damage_preview_label.text if shown else "",
		"lethal": shown and _preview_lethal, "crit": shown and _preview_crit}

## The skull / d20 ride the number's Label3D: the crisp-text overlay
## (WorldLabelOverlay.OVERLAY_ICONS) draws them right after the text.
func _place_preview_icons() -> void:
	var want: Array = []
	if _preview_lethal:
		want.append(PREVIEW_SKULL)
	if _preview_crit:
		want.append(PREVIEW_D20)
	_damage_preview_label.set_meta(WorldLabelOverlay.OVERLAY_ICONS, want)

## The pictures beside the preview number (skull, d20), in order.
func get_damage_preview_icons() -> Array:
	if _damage_preview_label == null or not _damage_preview_label.visible:
		return []
	return _damage_preview_label.get_meta(WorldLabelOverlay.OVERLAY_ICONS, [])

func _show_preview_number(amount: int, armor_amount: int) -> void:
	if not _damage_preview_label:
		_damage_preview_label = _make_preview_label()
	if not _armor_preview_label:
		_armor_preview_label = _make_preview_label()
	var font: Font = ThemeDB.fallback_font
	if amount > 0 and armor_amount > 0:
		var size := 26 if (amount >= 15 or armor_amount >= 15) else 20
		var left := "%d/" % armor_amount
		var right := str(amount)
		_armor_preview_label.text = left
		_armor_preview_label.font_size = size
		_armor_preview_label.modulate = Color(ARMOR_NUMBER_COLOR, 0.9)
		_armor_preview_label.offset = Vector2(-font.get_string_size(left, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * 0.5, 0)
		_damage_preview_label.text = right
		_damage_preview_label.font_size = size
		_damage_preview_label.modulate = Color(1.0, 0.2, 0.2, 0.9)
		_damage_preview_label.offset = Vector2(font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * 0.5, 0)
		_armor_preview_label.visible = true
		_damage_preview_label.visible = true
		return
	_armor_preview_label.visible = false
	var shown := amount if amount > 0 else armor_amount
	_damage_preview_label.text = str(shown)
	_damage_preview_label.font_size = 30 if shown >= 15 else 24
	_damage_preview_label.modulate = Color(1.0, 0.2, 0.2, 0.9) if amount > 0 else Color(ARMOR_NUMBER_COLOR, 0.9)
	_damage_preview_label.offset = Vector2.ZERO
	_damage_preview_label.visible = true

func hide_damage_preview() -> void:
	if _damage_preview_label and is_instance_valid(_damage_preview_label):
		_damage_preview_label.visible = false
	if _armor_preview_label and is_instance_valid(_armor_preview_label):
		_armor_preview_label.visible = false
	if _damage_preview_label and is_instance_valid(_damage_preview_label):
		_damage_preview_label.set_meta(WorldLabelOverlay.OVERLAY_ICONS, [])
	_preview_lethal = false
	_preview_crit = false
	if _enemy_figure and _enemy_figure.has_method("set_warn_blink"):
		_enemy_figure.set_warn_blink(Color(0, 0, 0, 0))

#endregion
#region STATUS EFFECTS
# ============================================
# STATUS EFFECTS
# ============================================

## Lower physical defense by `percent` for `stacks` stacks (5 tempo each on
## the group's own clock). Groups keep their own percent: the reduction in
## force is the strongest group still holding a stack (sheet: 4 at 10% + 2 at
## 50% → 50% until those two run out, then 10% for what the first has left).
func apply_phys_defense_debuff(percent: float, stacks: int = 1) -> void:
	if percent <= 0.0 or stacks <= 0:
		return
	var was_new: bool = get_phys_defense_debuff_stacks() <= 0
	phys_defense_groups.append({"percent": percent, "stacks": stacks, "clock": 0})
	print("[%s] Physical defense -%.0f%% for %d stack(s); in force: -%.0f%%" % [enemy_name, percent, stacks, get_phys_defense_debuff_percent()])
	_update_status_indicators()
	announce_debuff("lowered_defense", stacks, was_new)

## The lowered-physical-defense percent in force: the highest among the groups
## that still hold a stack, 0 when none do.
func get_phys_defense_debuff_percent() -> float:
	var best: float = 0.0
	for g in phys_defense_groups:
		if int(g["stacks"]) > 0:
			best = maxf(best, float(g["percent"]))
	return best

## Total stacks across every lowered-physical-defense group (the badge count).
func get_phys_defense_debuff_stacks() -> int:
	var total: int = 0
	for g in phys_defense_groups:
		total += maxi(0, int(g["stacks"]))
	return total

func apply_taunt(taunter: Node3D, tempo: int) -> void:
	var was_new: bool = taunt_tempo <= 0
	taunt_target = taunter
	taunt_tempo = tempo
	print("[%s] Taunted for %d tempo" % [enemy_name, tempo])
	_update_status_indicators()
	announce_debuff("taunt", tempo, was_new)

func apply_fear(source: Node3D, tempo: int) -> void:
	## Feared (Cupids lead arrow): movement runs AWAY from the source.
	var was_new: bool = fear_tempo <= 0
	fear_source = source
	fear_tempo = tempo
	print("[%s] Feared for %d tempo" % [enemy_name, tempo])
	_update_status_indicators()
	announce_debuff("fear", tempo, was_new)

## Cupids Bow: mark the enemy with one arrow; once both marks land, the enemy
## becomes a tree. Returns true when this mark completed the pair.
func apply_cupid_mark(golden: bool) -> bool:
	if golden:
		cupid_golden = true
	else:
		cupid_lead = true
	print("[%s] Cupid mark: %s" % [enemy_name, "golden" if golden else "lead"])
	if cupid_golden and cupid_lead and tree_tempo <= 0:
		cupid_golden = false
		cupid_lead = false
		_enter_tree_form()
		return true
	_update_status_indicators()
	return false

var _tree_node: Node3D = null

func _enter_tree_form() -> void:
	## 4 tempo as a tree: keeps every buff/debuff, cannot act, and heals 3 on
	## each of its first 3 tempo. The body is hidden behind a little tree.
	tree_tempo = 4
	tree_regen_ticks = 3
	print("[%s] Turned into a tree!" % enemy_name)
	if _enemy_figure:
		_enemy_figure.visible = false
	if _tree_node == null:
		# The field pack's small tree, about the size of the body it hides.
		_tree_node = Node3D.new()
		_tree_node.name = "TreeForm"
		_tree_node.add_child(CraftpixProps.make_sprite("field_tree_small", 0.8))
		add_child(_tree_node)
	_tree_node.visible = true
	_update_status_indicators()
	announce_debuff("tree", tree_tempo, true)

func _exit_tree_form() -> void:
	tree_tempo = 0
	tree_regen_ticks = 0
	if _tree_node:
		_tree_node.visible = false
	if _enemy_figure:
		_enemy_figure.visible = true
	print("[%s] No longer a tree" % enemy_name)
	_update_status_indicators()

func set_armor_break_incoming(value: bool) -> void:
	armor_break_incoming = value

## Arms Wear Down for the player's incoming hit: the reduction that hit adds
## holds for WEAR_DOWN_ATTACKS of this enemy's attacks (keeping the larger).
## `_tempo` is the old duration argument — card.gd still passes 15; the sheet
## counts enemy attacks now, so it is ignored.
func apply_wear_down(_tempo: int = 0) -> void:
	var was_new: bool = wear_down_attacks <= 0
	wear_down_attacks = maxi(wear_down_attacks, WEAR_DOWN_ATTACKS)
	print("[%s] Wear Down applied for its next %d attack(s)" % [enemy_name, wear_down_attacks])
	_update_status_indicators()
	announce_debuff("wear_down", 1, was_new)

## True when a debuff of this apply_debuff key is already active on this enemy.
## Keys mirror the match arms in apply_debuff.
func has_debuff_type(debuff_name: String) -> bool:
	match debuff_name:
		"stun": return is_stunned and stun_tempo > 0
		"slow": return slow_stacks > 0
		"disarmed": return is_disarmed and disarmed_tempo > 0
		"marked": return is_marked and marked_tempo > 0
		"silenced": return is_silenced and silenced_tempo > 0
		"choke_dot": return choke_dot_stacks > 0
		"burn": return burn_stacks > 0
		"cold": return cold_stacks > 0 or (is_frozen and frozen_tempo > 0)
		"poison": return poison_stacks > 0
		"shock": return shock_stacks > 0
		"bleed": return bleed_stacks > 0
		"vulnerable": return vulnerable_stacks > 0
		"weaken": return weaken_stacks > 0
		"root": return rooted_tempo > 0
		"cursed": return cursed_tempo > 0
		"disarm_attacks": return is_disarmed and disarmed_tempo > 0  # it IS the timed disarm now
		"narashimha": return narashimha_tempo > 0
		"polymorph": return polymorph_tempo > 0
		# Statuses applied outside apply_debuff (announce_debuff):
		"taunt": return taunt_tempo > 0
		"fear": return fear_tempo > 0
		"tree": return tree_tempo > 0
		"exposed": return is_exposed
		"wear_down": return wear_down_attacks > 0
		"lowered_defense": return get_phys_defense_debuff_stacks() > 0
		"frostbitten": return int(get_meta(NewCardsH.BITTEN, 0)) > 0
		"zone_weaken": return zone_weakened
	return false

## The statuses that are applied outside apply_debuff — they need a taunter,
## a fear source, a percent, a card's own clock — announce themselves here, so
## every debuff_applied listener (Wither, Prey on the Weak, the Polymorph
## check, Pop Rocks…) sees them like any other debuff. `was_new` is whether
## the enemy lacked this status before it landed.
func announce_debuff(debuff_name: String, value: int, was_new: bool) -> void:
	last_debuff_was_new = was_new
	debuff_applied.emit(self, debuff_name, value)

## Territorial Mark's blue smoke: main refreshes this every tick; stepping
## into the smoke is a debuff landing, staying in it is not.
func set_zone_weakened(inside: bool) -> void:
	if inside == zone_weakened:
		return
	var was_new: bool = weaken_stacks <= 0
	zone_weakened = inside
	if inside:
		announce_debuff("zone_weaken", 1, was_new)

# Whether the most recent apply_debuff added a debuff type the enemy did not
# already have (read by Prey on the Weak, which triggers on unique debuffs only).
var last_debuff_was_new: bool = false

func apply_debuff(debuff_name: String, value: int) -> void:
	# Feral Evocation: while a converted card's play resolves, any of the four
	# slot elements it lands is swapped to the converted color's element.
	if Card.active_element_remap != "" and debuff_name in ["burn", "cold", "shock", "poison"] \
			and debuff_name != Card.active_element_remap:
		print("[%s] Feral Evocation: %s becomes %s" % [enemy_name, debuff_name, Card.active_element_remap])
		debuff_name = Card.active_element_remap
	# Elixir: poison a card played under Elixir would land here is never
	# applied; it heals the caster and their allies instead (not this enemy).
	if debuff_name == "poison" and Card.elixir_convert_poison(value):
		print("[%s] Elixir: %d poison became healing for the caster's side" % [enemy_name, value])
		return
	last_debuff_was_new = not has_debuff_type(debuff_name)
	match debuff_name:
		"stun":
			is_stunned = true
			stun_tempo = max(stun_tempo, value + int(_player_sphere_amp("sphere_stun_amp")))
			# Reset every action clock so stun delays their next action
			_reset_action_clocks()
			print("[%s] Stunned for %d tempo!" % [enemy_name, stun_tempo])
		"slow":
			# sheet: a stack is 5 tempo. More stacks add on; the running clock
			# keeps counting, so the batch sheds one stack per 5 tempo.
			slow_stacks += value
			print("[%s] Slowed! %d stack(s), every movement delayed while any remain" % [enemy_name, slow_stacks])
		"disarmed":
			# sheet: timers add — a second Disarm lengthens the first.
			is_disarmed = true
			disarmed_tempo += value + int(_player_sphere_amp("sphere_disarm_amp"))
			print("[%s] Disarmed for %d tempo" % [enemy_name, disarmed_tempo])
		"marked":
			# The longer Mark wins: a short re-apply (Wither, Territorial
			# Death's "+1") must never cut a running Mark down to its value.
			is_marked = true
			marked_tempo = max(marked_tempo, value)
			print("[%s] Marked for %d tempo" % [enemy_name, marked_tempo])
		"silenced":
			is_silenced = true
			silenced_tempo = max(silenced_tempo, value + int(_player_sphere_amp("sphere_silence_amp")))
			# Drop any queued spell so the enemy re-decides now that it's muted
			chosen_action = {}
			print("[%s] Silenced for %d tempo!" % [enemy_name, silenced_tempo])
		"choke_dot":
			choke_dot_stacks += value
			print("[%s] Choke DoT applied! Stacks: %d" % [enemy_name, choke_dot_stacks])
		"burn":
			burn_stacks += value
			print("[%s] Burning! Stacks: %d" % [enemy_name, burn_stacks])
		"cold":
			cold_stacks += value
			# No freeze at 5 any more (designer, 2026-11-24): see Debuff's Cold notes.
			print("[%s] Cold applied! Stacks: %d" % [enemy_name, cold_stacks])
		"poison":
			poison_stacks += value
			print("[%s] Poisoned! Stacks: %d" % [enemy_name, poison_stacks])
		"shock":
			shock_stacks += value + int(_player_sphere_amp("sphere_shock_amp"))
			print("[%s] Shocked! Stacks: %d" % [enemy_name, shock_stacks])
			# Element Pollination: Shock stuns at 5 stacks like Cold freezes,
			# while the Elemental Weaver's maintain is up.
			if Card.element_pollination_active and shock_stacks >= 5:
				shock_stacks = 0
				is_stunned = true
				stun_tempo = max(stun_tempo, 5)  # "freezes like Cold": a 5-tempo stun
				_reset_action_clocks()
				print("[%s] STUNNED! Shock reached 5 stacks (Element Pollination)!" % enemy_name)
		"bleed":
			bleed_stacks += value
			print("[%s] Bleeding! Stacks: %d (damage per tile moved)" % [enemy_name, bleed_stacks])
		"vulnerable":
			vulnerable_stacks += value
			print("[%s] Vulnerable! Stacks: %d (+30%% per hit taken)" % [enemy_name, vulnerable_stacks])
		"weaken":
			weaken_stacks += value
			print("[%s] Weakened! Stacks: %d (-30%% damage dealt)" % [enemy_name, weaken_stacks])
		"root":
			# value is the hold in raw tempo; can attack and cast, cannot move.
			# sheet: timers add — a second Root lengthens the first.
			rooted_tempo += value + int(_player_sphere_amp("sphere_root_amp"))
			print("[%s] Rooted for %d tempo!" % [enemy_name, rooted_tempo])
		"cursed":
			# Matches the player's Cursed: deals less damage AND hurts itself on
			# every attack (base 20%/20%, boosted by Curse Amp / Curse Pain).
			# sheet: timers add — a second Curse lengthens the first.
			cursed_tempo += value
			print("[%s] Cursed for %d tempo!" % [enemy_name, cursed_tempo])
		"disarm_attacks":
			# sheet: "skips its next attack for 5 tempo per stack" — each stack
			# is DISARM_TEMPO_PER_STACK tempo of ordinary Disarm (Disarm Amp
			# applies once per application, as for "disarmed").
			is_disarmed = true
			disarmed_tempo += value * DISARM_TEMPO_PER_STACK + int(_player_sphere_amp("sphere_disarm_amp"))
			print("[%s] Disarmed for %d tempo (%d stack(s))!" % [enemy_name, disarmed_tempo, value])
		"narashimha":
			# value is the window in raw tempo. Applied right after the Neither
			# Man nor Beast hit, so current health IS the ceiling: healing can
			# never bring health back above this point, which is exactly
			# "cannot heal the damage dealt by this card".
			narashimha_tempo = max(narashimha_tempo, value)
			narashimha_heal_cap = current_health if narashimha_heal_cap < 0 else min(narashimha_heal_cap, current_health)
			print("[%s] Narashimha: cannot heal above %d for %d cycles" % [enemy_name, narashimha_heal_cap, narashimha_tempo])
		"polymorph":
			# Circe's Wand: value is the window in raw tempo (5 tempo = 1 cycle).
			# A pig re-decides what it was about to do — with far fewer options.
			polymorph_tempo = max(polymorph_tempo, maxi(1, ceili(value / 5.0)))
			chosen_action = {}
			print("[%s] POLYMORPH! A pig for %d cycle(s) — walk and bite only" % [enemy_name, polymorph_tempo])
		# The announce_debuff statuses: through here they only take "+value
		# charges" (Wither) onto one already running — a fresh one needs its
		# own entry point (apply_taunt, apply_fear, …). Timers gain value
		# tempo, Wear Down value more attacks, Lowered Defense value stacks on
		# its strongest group; zone Weaken becomes value real Weaken stacks
		# (as Territorial Death does). Exposed has nothing to add: it lasts
		# until the enemy gains armor.
		"taunt":
			if taunt_tempo > 0:
				taunt_tempo += value
		"fear":
			if fear_tempo > 0:
				fear_tempo += value
		"tree":
			if tree_tempo > 0:
				tree_tempo += value
		"wear_down":
			if wear_down_attacks > 0:
				wear_down_attacks += value
		"lowered_defense":
			var ld_best: Dictionary = {}
			for g in phys_defense_groups:
				if int(g["stacks"]) > 0 and (ld_best.is_empty() or float(g["percent"]) > float(ld_best["percent"])):
					ld_best = g
			if not ld_best.is_empty():
				ld_best["stacks"] = int(ld_best["stacks"]) + value
		"frostbitten":
			var fb_left: int = int(get_meta(NewCardsH.BITTEN, 0))
			if fb_left > 0:
				set_meta(NewCardsH.BITTEN, fb_left + value)
		"zone_weaken":
			weaken_stacks += value
		"exposed":
			pass
		_:
			print("[%s] Unknown debuff: %s" % [enemy_name, debuff_name])
	debuff_applied.emit(self, debuff_name, value)
	_update_status_indicators()

func apply_stun(tempo: int = 5) -> void:
	apply_debuff("stun", tempo)

func knockback(away_from: Vector3, spaces: int = 1) -> void:
	if is_dead:
		return
	if not grid_manager:
		return
	var diff := position - away_from
	# Determine grid direction: allow diagonal by using sign of each axis
	var dir_x = 0
	var dir_z = 0
	if abs(diff.x) > 0.1:
		dir_x = 1 if diff.x > 0 else -1
	if abs(diff.z) > 0.1:
		dir_z = 1 if diff.z > 0 else -1
	if dir_x == 0 and dir_z == 0:
		return
	knock_dir(Vector2i(dir_x, dir_z), spaces)

## Shove `spaces` tiles along `dir` (a unit grid step, diagonals allowed),
## stopping short of blocked or occupied tiles.
func knock_dir(dir: Vector2i, spaces: int) -> void:
	if is_dead or not grid_manager or spaces <= 0 or dir == Vector2i.ZERO:
		return
	var dir_x: int = dir.x
	var dir_z: int = dir.y
	# Step tile-by-tile, stopping at blocked or occupied tiles
	var current_cell := grid_manager.world_to_grid(position)
	var last_valid_cell = current_cell
	var taken: Array = _unit_cells()
	for i in range(spaces):
		var next_cell := Vector2i(current_cell.x + dir_x * (i + 1), current_cell.y + dir_z * (i + 1))
		if next_cell in blocked_tiles or next_cell in occupied_tiles or next_cell in taken:
			break
		last_valid_cell = next_cell
	var new_pos := grid_manager.grid_to_world(last_valid_cell)
	position = new_pos
	target_position = new_pos
	print("[%s] Knocked back %d space(s)" % [enemy_name, spaces])
	if last_valid_cell != current_cell:
		# A shove is a move too: melee-range edges (Territorial Death, In the
		# Trenches, Close is Favored) and terrain traps see the new tile.
		movement_completed.emit(self)

#endregion
#region HEALTH & DISPLAY
# ============================================
# HEALTH & DISPLAY
# ============================================

func update_health_display() -> void:
	if health_label:
		health_label.text = "%d / %d" % [current_health, max_health]
	_update_health_bar()
	# A demon's mimics show whatever the original shows.
	for m in _mimics:
		if m != null and is_instance_valid(m) and m.is_alive():
			m._mirror_health()

## Every way an enemy gains armor goes through here, so Exposed ("until it
## gains armor again") ends the moment any armor is back on.
func _gain_armor(amount: int) -> void:
	if amount <= 0:
		return
	current_armor += amount
	_clear_exposed_if_armored()

## A hit just broke this enemy's armor to 0. It is Exposed only when the
## cooldown is clear; the return is the hit's just_exposed, which gates
## everything an Exposed sets off (the signal and its listeners, the "exposed"
## trigger actions, the Cobra's stun, the orange damage number, Premeditated).
func _try_expose() -> bool:
	if exposed_cooldown_tempo > 0:
		print("[%s] Armor broken — Exposed on cooldown (%d tempo)" % [enemy_name, exposed_cooldown_tempo])
		return false
	is_exposed = true
	exposed_cooldown_tempo = EXPOSED_COOLDOWN
	print("[%s] EXPOSED! Armor broken!" % enemy_name)
	return true

## Exposed is the state of having had armor broken and none since: armor back
## on means it is over. Called by _gain_armor and, as a backstop for any path
## that sets current_armor directly, by the per-tempo tick.
func _clear_exposed_if_armored() -> void:
	if is_exposed and current_armor > 0:
		is_exposed = false
		print("[%s] Armor back on — no longer Exposed" % enemy_name)
		_update_status_indicators()

func update_outline() -> void:
	if not outline:
		return
	var mat := outline.get_surface_override_material(0) as StandardMaterial3D
	match enemy_type:
		EnemyType.ELITE:
			outline.visible = true
			if mat:
				mat.albedo_color = Color(1.0, 0.85, 0.0, 0.8)
		EnemyType.BOSS:
			outline.visible = true
			if mat:
				mat.albedo_color = Color(0.8, 0.0, 0.8, 0.8)
		EnemyType.ARMORED_TROLL:
			outline.visible = true
			if mat:
				mat.albedo_color = Color(0.0, 0.8, 0.2, 0.8)  # Green glow
		_:
			outline.visible = false

func set_hover_highlight(enabled: bool) -> void:
	## Toggle the mouse-hover highlight. Enemies that have a procedural figure
	## glow the model directly so the placeholder box outline never appears
	## around them; box-mesh enemies fall back to the bright outline box.
	_set_hover_text_visible(enabled)
	if _enemy_figure:
		_enemy_figure.set_highlight(enabled)
		if outline:
			outline.visible = false
		return
	if not outline:
		return
	if enabled:
		var mat := outline.get_surface_override_material(0) as StandardMaterial3D
		outline.visible = true
		if mat:
			mat.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	else:
		update_outline()

var _target_mark_state := 0

## Marked while a card or attack is aimed: 1 = it will hit / succeed (a
## green outline), 2 = it won't (red: out of range, or the chance roll
## fails); 0 clears it. A box-mesh enemy colours its outline box the same.
func set_target_mark(state: int) -> void:
	if state == _target_mark_state:
		return
	_target_mark_state = state
	if _enemy_figure and _enemy_figure.has_method("set_target_mark"):
		_enemy_figure.set_target_mark(state)
		return
	if not outline:
		return
	if state == 0:
		update_outline()
		return
	outline.visible = true
	var mat := outline.get_surface_override_material(0) as StandardMaterial3D
	if mat:
		mat.albedo_color = Color(0.35, 1.0, 0.4, 0.9) if state == 1 else Color(1.0, 0.22, 0.18, 0.9)

func get_target_mark() -> int:
	return _target_mark_state

func _set_hover_text_visible(shown: bool) -> void:
	## The name and the exact health / armor numbers only appear while the
	## enemy is hovered (battlefield or unit tracker); the bars themselves
	## stay up all the time.
	if name_label:
		name_label.visible = shown
	if health_label:
		health_label.visible = shown
	if _armor_label:
		_armor_label.visible = shown
	if _action_label:
		_action_label.visible = shown

func update_name_display() -> void:
	if name_label:
		name_label.text = enemy_name
		match enemy_type:
			EnemyType.ELITE:
				name_label.modulate = Color(1.0, 0.85, 0.0)
			EnemyType.BOSS:
				name_label.modulate = Color(0.8, 0.0, 0.8)
			EnemyType.ARMORED_TROLL:
				name_label.modulate = Color(0.4, 1.0, 0.3)  # Green
			_:
				name_label.modulate = Color(1.0, 1.0, 1.0)

const CONSUMED_EXPLOSION_DAMAGE: int = 8
const CONSUMED_EXPLOSION_RANGE: float = 1.9   # adjacent tiles (incl. diagonals)

func die() -> void:
	is_dead = true
	_reset_action_clocks()
	print("[%s] Defeated!" % enemy_name)
	if enemy_type == EnemyType.CONSUMED:
		_consumed_explode()
	if enemy_type == EnemyType.ICE_TOTEM:
		_ice_totem_explode()
	# Ash Harpy: the stolen card comes home.
	_harpy_return_card()
	# Demon: the copies have nothing left to copy. sheet: silent on this — a
	# mimic is "just a copy", so finding the real one ends the game of guess.
	_prune_mimics()
	for m in _mimics:
		m.die()
	_mimics.clear()
	# Cerberus: a Venom Tail still running when he falls lands all the same
	# ("the moment the stun is gone") — the spawner carries it on.
	if enemy_type == EnemyType.CERBERUS and _venom_countdown > 0:
		var sp_main := get_parent()
		if sp_main and "enemy_spawner" in sp_main and sp_main.enemy_spawner:
			sp_main.enemy_spawner.adopt_venom(_venom_victim, _venom_countdown, enemy_name)
		_venom_countdown = 0
		_venom_victim = null
	died.emit(self)
	# Necromancer: a corpse near him rises as a Skeleton (and his own summons
	# cost him on the way down).
	_necro_rise_on_death()

	# Hide tempo bar on death
	if _tempo_bar_bg:
		_tempo_bar_bg.visible = false
	_die_visuals()

func _consumed_explode() -> void:
	## The Consumed: on death, explodes for damage to EVERYTHING nearby —
	## the player and fellow enemies alike.
	print("[%s] Bursts apart in a wave of hatred!" % enemy_name)
	# The compendium says "everything nearby": every player-side unit in the
	# blast — the player(s) and their summons — not only the main player.
	for u in _player_units():
		if not is_instance_valid(u):
			continue
		var diff = u.position - position
		if Vector3(diff.x, 0, diff.z).length() <= CONSUMED_EXPLOSION_RANGE:
			_deal_damage_to_player(u, maxi(1, roundi(CONSUMED_EXPLOSION_DAMAGE * _pps_dmg)), "Death Burst")
	for e in _sibling_enemies():
		if e != self and is_instance_valid(e) and e.is_alive():
			if position.distance_to(e.position) <= CONSUMED_EXPLOSION_RANGE:
				e.take_damage(CONSUMED_EXPLOSION_DAMAGE, false)

func _die_visuals() -> void:
	if _tempo_bar_fg:
		_tempo_bar_fg.visible = false
	if _health_bar_bg:
		_health_bar_bg.visible = false
	if _health_bar_fg:
		_health_bar_fg.visible = false
	if _action_label:
		_action_label.text = ""
	# Hide armor bar on death
	if _armor_bar_sprite:
		_armor_bar_sprite.visible = false
	if _armor_label:
		_armor_label.text = ""

	# Stop animations on death
	if _enemy_animator:
		_enemy_animator.stop()

	# Shrinking a PHYSICS body to zero scale makes its basis singular — the
	# physics server then spams `invert: Condition "det == 0"` every frame.
	# Drop the collider first and stop the shrink just shy of zero; the node
	# frees right after, so the difference is invisible.
	var death_col := get_node_or_null("CollisionShape3D")
	if death_col is CollisionShape3D:
		death_col.set_deferred("disabled", true)
	# Killed mid-swing (a counter, thorns or a reaction after its blow
	# landed): the swing plays out to the end before the body falls, so the
	# attack is never cut short (designer, 2026-11-03).
	var swing_left := 0.0
	if _enemy_figure and _enemy_figure.has_method("attack_time_left"):
		swing_left = _enemy_figure.attack_time_left()
	if swing_left > 0.0:
		var wait := create_tween()
		wait.tween_interval(swing_left)
		wait.tween_callback(_die_body_visuals)
	else:
		_die_body_visuals()

## The fall itself: the death frames (if any), then the shrink-away.
func _die_body_visuals() -> void:
	# Figures with real death frames (Craftpix packs) play them out first;
	# the shrink-away then removes the corpse.
	var hold := 0.0
	if _enemy_figure and _enemy_figure.has_method("play_death"):
		hold = _enemy_figure.play_death()
	var tween := create_tween()
	if hold > 0.0:
		tween.tween_interval(hold + 0.25)
	tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.5)
	tween.tween_callback(queue_free)

func is_alive() -> bool:
	return not is_dead

#endregion
#region STATUS EFFECT DATA & VISUAL INDICATORS
# ============================================
# STATUS EFFECT DATA & VISUAL INDICATORS
# ============================================

## Status indicator container (circles above enemy head)
var _status_container: Node3D = null
var _status_nodes: Array = []  # [{node: Node3D, ...}]
const MAX_VISIBLE_STATUS: int = 5

## Returns a list of active status effects as dictionaries.
## Each: { "name": String, "color": Color, "stacks": int }
func get_active_effects() -> Array[Dictionary]:
	var effects: Array[Dictionary] = []

	if taunt_tempo > 0:
		effects.append({"name": "Taunt", "color": Color(1.0, 0.6, 0.0), "stacks": taunt_tempo})
	if fear_tempo > 0:
		effects.append({"name": "Fear", "color": Color(0.75, 0.55, 0.95), "stacks": fear_tempo})
	if tree_tempo > 0:
		effects.append({"name": "Tree", "color": Color(0.3, 0.7, 0.3), "stacks": tree_tempo})
	elif cupid_golden or cupid_lead:
		effects.append({"name": "Cupid", "color": Color(1.0, 0.75, 0.8), "stacks": (1 if cupid_golden else 0) + (1 if cupid_lead else 0)})
	if zone_weakened and weaken_stacks <= 0:
		effects.append({"name": "Weaken", "color": Color(0.8, 0.5, 0.9), "stacks": 1})
	if wear_down_attacks > 0:
		var wd_stacks := attack_reduction if attack_reduction > 0 else wear_down_attacks
		effects.append({"name": "Wear Down", "color": Color(0.9, 0.6, 0.3), "stacks": wd_stacks})
	if get_phys_defense_debuff_stacks() > 0:
		effects.append({"name": "Exposed Defense", "color": Color(0.9, 0.75, 0.3), "stacks": get_phys_defense_debuff_stacks()})
	if slow_stacks > 0:
		effects.append({"name": "Slow", "color": Color(0.4, 0.6, 1.0), "stacks": slow_stacks})
	if cursed_tempo > 0:
		effects.append({"name": "Cursed", "color": Color(0.3, 0.0, 0.3), "stacks": cursed_tempo})
	if is_disarmed and disarmed_tempo > 0:
		effects.append({"name": "Disarm", "color": Color(0.8, 0.3, 0.3), "stacks": disarmed_tempo})
	if is_marked and marked_tempo > 0:
		effects.append({"name": "Marked", "color": Color(1.0, 0.2, 0.2), "stacks": marked_tempo})
	if is_silenced and silenced_tempo > 0:
		effects.append({"name": "Silenced", "color": Color(0.7, 0.3, 0.9), "stacks": silenced_tempo})
	if choke_dot_stacks > 0:
		effects.append({"name": "Choke", "color": Color(0.5, 0.7, 0.4), "stacks": choke_dot_stacks})
	if is_exposed:
		effects.append({"name": "Exposed", "color": Color(1.0, 1.0, 0.3), "stacks": 1})
	if is_stunned and stun_tempo > 0:
		effects.append({"name": "Stun", "color": Color(1.0, 1.0, 0.0), "stacks": stun_tempo})
	if polymorph_tempo > 0:
		effects.append({"name": "Polymorph", "color": Color(1.0, 0.6, 0.8), "stacks": polymorph_tempo})
	if is_frozen and frozen_tempo > 0:
		effects.append({"name": "Frozen", "color": Color(0.5, 0.8, 1.0), "stacks": frozen_tempo})
	if burn_stacks > 0:
		effects.append({"name": "Burn", "color": Color(1.0, 0.5, 0.0), "stacks": burn_stacks})
	if cold_stacks > 0:
		effects.append({"name": "Cold", "color": Color(0.4, 0.7, 1.0), "stacks": cold_stacks})
	NewCardsH.status_effects(self, effects)  # Frostbitten
	if poison_stacks > 0:
		effects.append({"name": "Poison", "color": Color(0.2, 0.8, 0.2), "stacks": poison_stacks})
	if shock_stacks > 0:
		effects.append({"name": "Shock", "color": Color(1.0, 1.0, 0.3), "stacks": shock_stacks})
	if bleed_stacks > 0:
		effects.append({"name": "Bleed", "color": Color(0.85, 0.15, 0.2), "stacks": bleed_stacks})
	if narashimha_tempo > 0:
		effects.append({"name": "Narashimha", "color": Color(0.35, 0.0, 0.4), "stacks": narashimha_tempo})
	if vulnerable_stacks > 0:
		effects.append({"name": "Vulnerable", "color": Color(1.0, 0.6, 0.2), "stacks": vulnerable_stacks})
	if weaken_stacks > 0:
		effects.append({"name": "Weaken", "color": Color(0.5, 0.5, 0.8), "stacks": weaken_stacks})
	if rooted_tempo > 0:
		effects.append({"name": "Rooted", "color": Color(0.4, 0.3, 0.15), "stacks": rooted_tempo})
	# (The old "Disarmed" attack-skip badge folded into "Disarm" above.)
	if gravestone_provider.is_valid():
		var standing: int = int(gravestone_provider.call())
		if standing > 0:
			effects.append({"name": "Gravebound", "color": Color(0.55, 0.85, 0.6), "stacks": standing})
	if door_sealed_tempo > 0:
		effects.append({"name": "Sealed", "color": Color(0.9, 0.35, 0.3), "stacks": door_sealed_tempo})
	if is_hidden():
		effects.append({"name": "Invisible", "color": Color(0.7, 0.75, 0.9), "stacks": hidden_tempo if hidden_tempo > 0 else 1})
	if _brace_charges > 0:
		effects.append({"name": "Brace", "color": Color(0.5, 0.5, 0.8), "stacks": _brace_charges})
	if enemy_thorns > 0:
		effects.append({"name": "Thorns", "color": Color(0.8, 0.4, 0.8), "stacks": enemy_thorns})
	elif enemy_type == EnemyType.SEWER_CROC and current_armor > 0:
		# sheet: "While the sewer cobra has armor, they have 5 thorns" — a
		# standing 5, gone the moment it is exposed.
		effects.append({"name": "Thorns", "color": Color(0.8, 0.4, 0.8), "stacks": COBRA_THORNS})
	if strengthen_stacks > 0 and enemy_type in [EnemyType.CERBERUS, EnemyType.SPIRIT_COLLECTOR]:
		effects.append({"name": "Strengthen", "color": Color(1.0, 0.5, 0.3), "stacks": strengthen_stacks})

	return effects

func _update_status_indicators() -> void:
	## Renders colored circles above the enemy's head for active buffs/debuffs.
	## Each circle has a small number showing stacks, positioned at the bottom-right.
	## Caps at MAX_VISIBLE_STATUS on the battlefield; shows "+" if more exist.
	if not is_instance_valid(self):
		return

	# Create the container on first use
	if not _status_container:
		_status_container = Node3D.new()
		_status_container.position = Vector3(0, 0.5, _status_z)
		add_child(_status_container)

	# Remove old nodes
	for entry in _status_nodes:
		if is_instance_valid(entry["node"]):
			entry["node"].queue_free()
	_status_nodes.clear()

	var effects := get_active_effects()
	# The hover text moves up over the badge row while there is one.
	if _status_row_shown != (not effects.is_empty()):
		_status_row_shown = not effects.is_empty()
		_layout_head_up()
	if effects.is_empty():
		return

	var show_count = min(effects.size(), MAX_VISIBLE_STATUS)
	var has_overflow := effects.size() > MAX_VISIBLE_STATUS
	var total_slots = show_count + (1 if has_overflow else 0)

	var circle_size: float = STATUS_BADGE_RADIUS
	var spacing: float = STATUS_BADGE_SPACING
	var start_x: float = -(total_slots - 1) * spacing / 2.0

	for i in range(show_count):
		var eff := effects[i]
		var node := _create_status_circle(eff["name"], eff["color"], eff["stacks"], circle_size)
		node.position = Vector3(start_x + i * spacing, 0, 0)
		_status_container.add_child(node)
		_status_nodes.append({"node": node, "name": eff["name"]})

	# Overflow indicator "+"
	if has_overflow:
		var plus_label := Label3D.new()
		plus_label.text = "+"
		plus_label.font_size = 20
		plus_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		plus_label.modulate = Color(1, 1, 1)
		plus_label.position = Vector3(start_x + show_count * spacing, -0.5, 0)  # ground height: see the stack counts
		_status_container.add_child(plus_label)
		_status_nodes.append({"node": plus_label})

## The status circles as hover targets: world position + effect name.
func get_status_hover_targets() -> Array:
	var out: Array = []
	for entry in _status_nodes:
		var n = entry.get("node")
		if entry.get("name", "") != "" and n and is_instance_valid(n):
			out.append({"pos": n.global_position, "name": entry["name"]})
	return out

## Hover text for one status circle: what it does and what is left, read
## live off the enemy's own counters.
func get_effect_tooltip(eff_name: String) -> Dictionary:
	var desc := ""
	var remaining := ""
	var color := Color.WHITE
	for eff in get_active_effects():
		if eff["name"] == eff_name:
			color = eff["color"]
			break
	match eff_name:
		"Sealed":
			desc = "Hell's Door has sealed itself: no damage gets through until the seal fades. It seals at 75%, 50% and 33% health."
			remaining = "Remaining: %d tempo" % door_sealed_tempo
		"Invisible":
			desc = "Unseen: you cannot attack it directly. Poison, burn and area damage still land."
			remaining = ("Remaining: %d tempo" % hidden_tempo) if hidden_tempo > 0 else "Until it strikes"
		"Brace":
			desc = "Guardian of Death: the next hits deal 30% less. Gained whenever he, a foe or an ally within 8 squares first drops below half health."
			remaining = "Hits left: %d" % _brace_charges
		"Thorns":
			desc = "Roar's thorns: every direct hit on him costs the attacker this much; one thorn is spent per hit."
			remaining = "Thorns: %d" % enemy_thorns
		"Strengthen":
			if enemy_type == EnemyType.SPIRIT_COLLECTOR:
				desc = "Released souls: +5 damage to every Strike and Collect Soul each time a 'Release Soul' is played. It does not fade."
			else:
				desc = "Deathyard Dog: +15 damage every time a foe heals within 5 squares of him. It does not fade."
			remaining = "Bonus damage: %d" % strengthen_stacks
		"Gravebound":
			desc = "Regenerates 1 health every cycle for each gravestone still standing. It never fades — only breaking the stones lowers it."
			remaining = "Standing gravestones: %d" % int(gravestone_provider.call()) if gravestone_provider.is_valid() else ""
		"Taunt":
			desc = "Must attack whoever taunted it."
			remaining = "Remaining: %d tempo" % taunt_tempo
		"Fear":
			desc = "Flees away from the source of its fear."
			remaining = "Remaining: %d tempo" % fear_tempo
		"Tree":
			desc = "Turned into a tree: cannot act; regrows 3 health on each of its first 3 tempo."
			remaining = "Remaining: %d tempo" % tree_tempo
		"Cupid":
			desc = "Struck by a Cupid arrow. Carrying both the Golden and Lead marks turns it into a tree."
			remaining = "Marks: %d of 2" % ((1 if cupid_golden else 0) + (1 if cupid_lead else 0))
		"Weaken":
			desc = "Deals 30% less damage while any stack remains; a stack lasts 5 tempo."
			remaining = ("Stacks: %d" % weaken_stacks) if weaken_stacks > 0 else "While inside the zone"
		"Wear Down":
			desc = "Its attacks deal %d less damage; each of its attacks spends a charge." % attack_reduction
			remaining = "Attacks left: %d" % wear_down_attacks
		"Exposed Defense":
			desc = "Its physical defense is lowered %.0f%% — your physical hits land that much harder. Each stack lasts 5 tempo; the strongest group still standing sets the number." % get_phys_defense_debuff_percent()
			remaining = "Stacks: %d" % get_phys_defense_debuff_stacks()
		"Slow":
			desc = "Each movement action costs 2 extra tempo while any stack remains; a stack lasts 5 tempo."
			remaining = "Stacks: %d" % slow_stacks
		"Cursed":
			desc = "Deals 20% less damage and takes 20% of its own damage. More Curse adds to the timer."
			remaining = "Remaining: %d tempo" % cursed_tempo
		"Disarm":
			desc = "Cannot attack. More Disarm adds to the timer (5 tempo per stack)."
			remaining = "Remaining: %d tempo" % disarmed_tempo
		"Marked":
			desc = "Takes extra damage from your attacks."
			remaining = "Remaining: %d tempo" % marked_tempo
		"Silenced":
			desc = "Cannot cast spells."
			remaining = "Remaining: %d tempo" % silenced_tempo
		"Choke":
			desc = "Takes %d damage per stack at the next cycle." % choke_dot_damage
			remaining = "Stacks: %d" % choke_dot_stacks
		"Exposed":
			desc = "Its armor was broken through — a hit got past it. Once Exposed, it can't be Exposed again for %d tempo." % EXPOSED_COOLDOWN
			remaining = "Until it gains armor again"
			if exposed_cooldown_tempo > 0:
				remaining += " · Exposed again in %d tempo" % exposed_cooldown_tempo
		"Stun":
			desc = "Cannot take any actions."
			remaining = "Remaining: %d tempo" % stun_tempo
		"Polymorph":
			desc = "A pig: it can only walk and make basic melee attacks."
			remaining = "Remaining: %d cycle(s)" % polymorph_tempo
		"Frozen":
			desc = "Cannot act at all."
			remaining = "Remaining: %d tempo" % frozen_tempo
		"Burn":
			desc = "Every 2 tempo: takes %d damage (Burn + 3, and 2 to armor), then 5 Burn is used up. Its resistances are lowered %s%%." % [Debuff.burn_tick_damage(burn_stacks), str(get_burn_resist_drop())]
			remaining = "Stacks: %d" % burn_stacks
		"Cold":
			desc = "Its offensive abilities cost +%d tempo (1 per 10 Cold). Each one it performs deals it %d damage (half its Cold) and sheds %d Cold." % [Debuff.cold_tempo_tax(cold_stacks), Debuff.cold_offense_damage(cold_stacks), Debuff.COLD_SHED_PER_OFFENSE]
			remaining = "Stacks: %d" % cold_stacks
		"Poison":
			desc = "Every 2 tempo: takes %d damage, then loses 1 Poison. Its healing is reduced 25%%." % poison_stacks
			remaining = "Stacks: %d" % poison_stacks
		"Shock":
			desc = "Amplifies your Shock cards: they can be cheaper, faster and more devastating against it. Loses 1 per cycle."
			if shock_ticks_damage:
				desc += " Takes %d damage each cycle%s." % [shock_stacks, " and arcs the same to the nearest enemy within 2 squares" if shock_arcs else ""]
			remaining = "Stacks: %d" % shock_stacks
		"Bleed":
			desc = "Takes damage per tile moved; each damage removes a stack."
			remaining = "Stacks: %d" % bleed_stacks
		"Narashimha":
			desc = "Its healing is capped by the Mane of Narashimha."
			remaining = "Remaining: %d tempo" % narashimha_tempo
		"Vulnerable":
			desc = "Takes 30% more damage from your hits while any stack remains; a stack lasts 5 tempo."
			remaining = "Stacks: %d" % vulnerable_stacks
		"Rooted":
			desc = "Cannot move. More Root adds to the timer."
			remaining = "Remaining: %d tempo" % rooted_tempo
		_:
			desc = ""
			remaining = ""
	return {"desc": desc, "remaining": remaining, "color": color}

func _create_status_circle(eff_name: String, color: Color, stacks: int, radius: float) -> Node3D:
	## One status badge on the health bar: the effect's icon (the packs'
	## square skill icons, or a procedural glyph on a coloured dot) with its
	## stack count tagged on the bottom-right corner. The dot is a small full
	## sphere, so it reads as round from any camera angle.
	var root := Node3D.new()

	# Small round dot (unshaded so it reads as a flat coloured circle).
	var dot := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	dot.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color.darkened(0.25)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.render_priority = 20
	dot.material_override = mat
	root.add_child(dot)

	# The icon over it, centred and as wide as the dot: a pack icon (opaque)
	# covers the dot and is the badge; a procedural glyph sits on its colour.
	var tex := StatusIcons.get_icon(eff_name)
	if tex:
		var sp := Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.no_depth_test = true
		sp.render_priority = 21
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.pixel_size = (radius * 2.0) / float(maxi(tex.get_width(), 1))
		sp.position = Vector3.ZERO
		root.add_child(sp)

	# Stack count (small, bottom-right)
	if stacks > 1:
		var label := Label3D.new()
		label.text = str(stacks)
		# Sized in tiles off the badge, so the count stays a corner tag on
		# its badge at every zoom instead of covering it.
		_world_text(label, radius * 2.1)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.render_priority = 22
		label.modulate = Color(1, 1, 1)
		label.outline_modulate = Color(0, 0, 0)
		label.outline_size = 8
		# Bottom-right of the badge. The crisp-text overlay lifts a label by
		# its world height (WorldLabelOverlay), which floated the counts off
		# their badges; at ground height (the row sits at y 0.5) it stays put.
		label.position = Vector3(radius * 0.85, -0.5, radius * 0.55)
		root.add_child(label)

	return root
#endregion
