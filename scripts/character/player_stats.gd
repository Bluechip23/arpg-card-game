class_name PlayerStats
extends Node

## Manages player's runtime stats

signal health_changed(current: int, max_val: int)
signal mana_changed(current: float, max_val: int)
signal armor_changed(current: int)
signal armor_gained(amount: int)  # Emitted only when armor increases (any source) — drives the overhead armor icon
signal died
signal dexterity_proc
signal stats_updated
signal xp_changed(current_xp: int, xp_to_next: int)
signal leveled_up(new_level: int)
signal damage_taken(amount: int)
signal health_damage_taken(amount: int)  # Emitted with the HP-only portion of damage (after armor absorbs)
signal mana_spent(amount: int)  # a successful spend_mana (Magic Barrier fires on a big one)
signal mana_gained(amount: int, is_regen: bool)  # Emitted when mana is gained (for Energy Barrier tracking)
signal maintained_cards_broken  # Emitted when mana hits 0, all maintained cards should be discarded
signal healed(amount: int)
signal shepherds_mark_triggered  # Whispers of the Flock: mark prevented lethal damage
signal flash_points_changed(current: int, max_points: int)
signal brain_points_changed(current: int, max_points: int)
# ACTION POINTS umbrella: flash (AGI/body) and brain (WIS/mind) are independent
# pools under one parent category — like attack/spell under Offensive. Both
# spend paths emit this with their pool tag so future items, sphere nodes,
# cards, and enemies can react to "spending action points", "spending brain
# points", or "spending flash points" specifically.
signal action_points_spent(pool: String, amount: int)

var character_data: CharacterData

## Board-level damage mitigation (Cover): main installs a callable
## (victim: PlayerStats, amount: int) -> int that returns how much of an
## incoming hit a nearby defender's reaction soaks. Shared by every
## character; invalid (no battle scene) means nothing is soaked.
static var incoming_mitigation_hook: Callable = Callable()

## What's left of `amount` after Cover — for PlayerStats and for summons
## (their take_damage passes the summon node itself as the victim).
## Poisoned Blood: while a heal card resolves under it, every heal that card
## performs lands as damage instead (on you, allies and summons alike).
## Card.execute sets it for the play; main clears it when the play resolves.
static var heal_to_damage: bool = false
## Harnessed Power (Jeremy): while one of his cards resolves with the bonus,
## every point of damage, armor and healing it produces is scaled by this.
static var harnessed_mult: float = 1.0
## The hit being applied comes from an OFFENSIVE card or the auto attack
## (main sets it around a card's resolution and the auto attack's hit);
## Solemn Independence's bonus reads it.
static var hit_source_offensive: bool = false
## True while a hit comes from the player's own ACTION — a card resolving,
## a gauntlet skill, the auto attack. Summon swings and zone ticks (vines,
## fire spots) land outside it. Cory's Eat reads this: "a card, a gauntlet
## skill, or auto attack... keeping things like DoT out of it".
static var hit_source_direct: bool = false
## The caster whose card is healing an ALLY right now (deck_manager sets it
## around an ally-targeted play): Blood Libation boosts the heals Jeremy
## performs on others with HIS stacks, not the receiver's.
static var ally_heal_caster: PlayerStats = null
## Megingjörð: the resolving slotted card's hits are multiplied at the end of
## the pipeline (Enemy.take_damage, via the hit modifier) — a true double.
static var hit_multiplier: float = 1.0
## Fallen's Wrath overdrive rides the same multiplier ("1.5x damage, and you
## take half the bonus yourself"): the share of the bonus that rebounds, and
## the bonus the multiplier has added so far this play (paid when it closes).
static var hit_multiplier_rebound: float = 0.0
static var hit_multiplier_extra: int = 0
## Blue Robe: the resolving slotted card's hits each take the type the enemy
## they strike resists least — re-rolled per enemy inside Enemy.take_damage.
static var adaptive_damage_type: bool = false

static func apply_cover(victim, amount: int) -> int:
	if amount <= 0 or not incoming_mitigation_hook.is_valid():
		return amount
	return maxi(0, amount - int(incoming_mitigation_hook.call(victim, amount)))

# Friendship link: when set, this character shares heals with and splits incoming
# damage 50/50 with the partner. Amounts are passed pre-modifier so each side
# applies its own amplification/penalty. _friendship_echo guards against echo
# loops while the linked call is in flight.
var friendship_partner: PlayerStats = null
var friendship_partner_debuff = null
var friendship_partner_buff = null
# This player's own BuffManager (set by BuffManager.initialize): hits that
# arrive without one (DoT ticks, item and world damage) still see buffs that
# key off "all damage done to you" (Shield of Growth).
var own_buff_manager = null
var _friendship_echo: bool = false

# Skill-tree passives needing runtime state:
# Blood Libation (Jeremy): Sanguine stacks add +1/heal; at 5 the next heal doubles,
# stacks clear, and Jeremy takes 10 non-lethal.
var sanguine_stacks: int = 0
# Solemn Independence: set true by the cycle trigger while 3+ enemies are within 2
# tiles — grants combat bonuses but blocks ally healing.
var solemn_active: bool = false
var last_heal_from_ally: bool = false  # set as `healed` fires: was this heal performed by an ally?
var _ally_cast: bool = false           # an ally's card is resolving on these stats (deck_manager)

#region BASE CORE STATS (before determination modifier)
# ============================================
# BASE CORE STATS (before determination modifier)
# ============================================
var base_strength: int = 10
var base_dexterity: int = 10
var base_intelligence: int = 10
var base_wisdom: int = 10
var base_agility: int = 10
var determination: int = 10  # Determination doesn't modify itself

#endregion
#region RESOURCE STATS
# ============================================
# RESOURCE STATS
# ============================================
var max_health: int = 10
var current_health: int = 10

var max_mana: int = 50
var current_mana: float = 50.0
var base_mana_regen: float = 10.0
var maintained_mana: int = 0  # Mana reserved by maintained cards

#endregion
#region DERIVED STATS
# ============================================
# DERIVED STATS
# ============================================
const base_carry_capacity: int = 50
var current_carry_load: int = 0

const base_attack_speed_counter: int = 45
var current_attack_counter: int = 0

var base_draw_timer: float = 5.0
# hand_size is DERIVED: base + WIS bonus + the two modifiers below. Never
# add to hand_size directly — recalculate_derived_stats() rebuilds it.
var hand_size: int = 4
var equipment_hand_bonus: int = 0  # sum of equipped items' hand_size_bonus
var temp_hand_modifier: int = 0    # card effects (Try This, etc.)

## Mana regen fires every this many global tempo (default 5 = every tempo cycle)
const mana_regen_tempo_interval: float = 5.0
## Accumulator for tempo-based mana regen
var _tempo_until_mana_regen: float = 0.0
## Tempo that must not move the regen countdown (gear swaps): main adds the
## swap's cost here just before advancing the clock, and process_tempo
## skips that much of the next advance.
var regen_frozen_tempo: int = 0

var current_armor: int = 0
const armor_decay_per_cycle: int = 2

# ---- Unerring armor ----------------------------------------------------------
# Armor that regenerates on a clock (periodic-armor items, the sphere grid's
# Arm/Cyc nodes) is a separate, capped pool: it can never stack past its cap,
# so waiting a thousand tempo never makes anyone invincible. Damage and decay
# eat it FIRST — it is the shell that grows back, so it is the shell that
# takes the hits. The cap starts at BASE_UNERRING_CAP and grows through
# sphere nodes ("Unerring +1"), item stats (unerring_cap_bonus) and whatever
# else raises equipment_unerring_cap / sphere_bonus_unerring_cap.
signal unerring_changed(current: int, cap: int)
signal carry_changed(load: int, capacity: int)  # carried weight or carry capacity moved
const BASE_UNERRING_CAP: int = 6
var unerring_armor: int = 0
var sphere_bonus_unerring_cap: int = 0
var equipment_unerring_cap: int = 0
var maintained_unerring_cap: int = 0   # Forever Armor while maintained
var maintained_thorns: int = 0         # Barbed Exterior while maintained: never wear down, never removed

func get_unerring_cap() -> int:
	return maxi(0, BASE_UNERRING_CAP + sphere_bonus_unerring_cap + equipment_unerring_cap + maintained_unerring_cap)

## Forever Armor's share of the cap: set while the card is maintained,
## cleared when it leaves. Dropping the cap sheds any shell above it.
func set_maintained_unerring_cap(amount: int) -> void:
	if maintained_unerring_cap == amount:
		return
	maintained_unerring_cap = amount
	if unerring_armor > get_unerring_cap():
		unerring_armor = get_unerring_cap()
	unerring_changed.emit(unerring_armor, get_unerring_cap())

## Everything standing between a hit and your health: regular armor plus the
## unerring shell. HUD, enemies and cards that ask "how much armor" read this.
func get_total_armor() -> int:
	return current_armor + unerring_armor

## Grant unerring armor, clamped to the cap. Returns what was actually gained.
## Raw: no block-card bonuses ride along. Living Bulwark converts it like any
## other armor gain.
func add_unerring_armor(amount: int) -> int:
	var gained: int = clampi(amount, 0, get_unerring_cap() - unerring_armor)
	if gained <= 0:
		return 0
	if keystone_armor_temp_hp:
		add_temp_health(gained, CONVERSION_TEMP_HP_TEMPO)
		print("[STATS] Living Bulwark: %d unerring armor became temp HP" % gained)
		return gained
	unerring_armor += gained
	unerring_changed.emit(unerring_armor, get_unerring_cap())
	armor_changed.emit(current_armor)
	armor_gained.emit(gained)
	print("[STATS] Gained %d unerring armor (%d/%d)" % [gained, unerring_armor, get_unerring_cap()])
	if inventory:
		inventory.on_armor_gained(gained)
	return gained

## Take up to `amount` out of the unerring pool. Returns what it absorbed.
func _spend_unerring(amount: int) -> int:
	var used: int = clampi(amount, 0, unerring_armor)
	if used > 0:
		unerring_armor -= used
		unerring_changed.emit(unerring_armor, get_unerring_cap())
	return used

var current_temp_health: int = 0
var temp_health_tempo_remaining: int = 0

#endregion
#region BUFF TRACKING
# ============================================
# BUFF TRACKING
# ============================================
var empowered_cards_remaining: int = 0
var empower_damage_bonus: int = 3
var empower_block_reduction: int = 3
var chance_boost: float = 0.0
var next_odds_boost: float = 0.0  # Loaded Die / House Money: rides every chance card until one is played

## Total % chance boost for card rolls: equipment/buff sources (chance_boost)
## plus Jeremy's Tricks of Death, read live from its rank (+5%..12%).
## The standing crit chance (percent) the character panel shows: innate base,
## sphere grid, gear, quest boons, the smoke-bomb aura and Tactician's Eye —
## everything BuffManager.crit_chance adds that is not a one-shot or a buff.
## Summed the same way (the fractional sources together, then truncated).
func get_standing_crit_chance() -> int:
	var flat := sphere_bonus_crit + equipment_crit_bonus + quest_crit_bonus + aura_crit_bonus
	return base_crit_chance + int(flat) + get_hand_size_crit_bonus()

func get_chance_boost() -> float:
	var total := chance_boost
	if has_skill_tree_passive("tricks_of_death"):
		total += float(PassiveScaling.value("tricks_of_death", "chance", get_passive_level("tricks_of_death")))
	return total
var elixir_tempo: int = 0   # Elixir card: while > 0, the poison your cards would apply heals you and your allies instead
const ELIXIR_TEMPO := 25    # the Elixir card's window (the span its old 5 ticks covered)
# Legacy Blind flags. Blind is a stack-clocked debuff on the DebuffManager now
# (Debuff.DebuffType.BLIND, 80% miss while any stack remains) and nothing sets
# these; Card keeps them only as a fallback when no debuff manager is in reach.
var is_blinded: bool = false
var blind_tempo: int = 0
const blind_miss_chance: float = 0.8
var healing_boost_percent: float = 0.0  # Raged Circulation: +30% healing
var healing_boost_tempo: int = 0
var ranged_damage_bonus: int = 0  # Flat bonus to all ranged attacks (from quivers, etc.)
var healing_bonus: int = 0  # Flat bonus to all healing effects (from belts, etc.)

# Enchantment bonuses (applied while enchantment cards are in hand)
var enchantment_damage_bonus: int = 0  # Flat bonus to all damage from enchantments
var enchantment_block_bonus: int = 0  # Flat bonus to all block from enchantments
var enchantment_mana_regen_bonus: float = 0.0  # Bonus mana regen from enchantments
var enchantment_movement_bonus: int = 0  # Bonus free moves from enchantments
var inventory = null  # Inventory - untyped to avoid circular dependency

#endregion
#region SPHERE GRID BONUSES (tracked separately from equipment)
# ============================================
# SPHERE GRID BONUSES (tracked separately from equipment)
# ============================================
var sphere_grid_passives: Array[Dictionary] = []  # Active passives from sphere grid

## Whether a sphere / constellation passive with this effect is active.
func has_sphere_passive_effect(effect: String) -> bool:
	for p in sphere_grid_passives:
		if str(p.get("effect", "")) == effect:
			return true
	return false
# Each entry: { "node_id": int, "trigger": String, "effect": String, "value": int/float, "chance": float }
# Triggers: "on_kill", "on_card_play", "on_move", "on_cycle", "on_attack", "on_dodge",
#           "on_heal", "on_block", "on_crit", "on_spell_cast", "on_discard", "on_draw",
#           "on_tempo_cycle"
var sphere_bonus_strength: int = 0
var sphere_bonus_dexterity: int = 0
var sphere_bonus_intelligence: int = 0
var sphere_bonus_wisdom: int = 0
var sphere_bonus_agility: int = 0
var sphere_bonus_determination: int = 0
var sphere_bonus_health: int = 0
var sphere_bonus_mana: int = 0

# Base combat stats
const base_crit_chance: int = 5         # Base 5% crit chance for all characters
# Per-damage-type resistance, keyed by DamageTypes.Type → percent reduction (0..100).
# Empty by default; nothing populates it yet, but the take_damage pipeline reads it.
var damage_resistances: Dictionary = {}

# Combat bonuses from sphere grid (neutral bonuses)
var sphere_bonus_block: int = 0       # Extra block from block cards
var sphere_bonus_range: int = 0       # Bonus range for ranged attacks
var sphere_bonus_thorns: int = 0      # Damage dealt to attackers when hit
var sphere_bonus_damage: int = 0      # Flat bonus to all attacks
var sphere_bonus_heal_power: int = 0  # Extra HP from heal cards
var sphere_bonus_crit: float = 0.0    # Extra crit chance (percentage points)
var sphere_bonus_armor: int = 0       # Sphere "Armor +X": armor granted once, on unlock (it wears down like any armor)
var sphere_bonus_regen: int = 0       # Health regenerated per tempo cycle
var sphere_bonus_armor_per_cycle: int = 0  # Armor gained per tempo cycle
var sphere_bonus_life_steal: float = 0.0   # Percentage of damage healed (e.g. 2.0 = 2%)
var sphere_bonus_resistance: float = 0.0   # Flat damage reduction percentage (e.g. 3.0 = 3%)
# Burn's and Poison's standing riders, kept current by this character's
# DebuffManager (_sync_owner_riders) — never saved.
var burn_resist_drop: float = 0.0          # Burn on you: -0.5% to every resistance per stack (below 0 = you take more)
var poison_heal_cut: float = 0.0           # Poison on you: this share of every heal is lost (0.25)
var sphere_vulnerable_amp: float = 0.0     # Extra percentage points on YOUR Vulnerable's damage amp (25.0 → enemies take +55% instead of +30%)
var sphere_weaken_amp: float = 0.0         # Extra percentage points on YOUR Weaken's damage reduction (25.0 → enemies deal -55% instead of -30%)
# Buff amps: sphere-grid bonuses to the buffs YOU gain (playstyle amplification).
var sphere_haste_amp: int = 0              # +charges (movements) on Haste applications
var sphere_keen_amp: float = 0.0           # +percentage points on Keen's crit chance (the old Enlight Amp)
var sphere_brace_amp: int = 0              # +percentage points on Brace's damage reduction
var sphere_blessed_draw_amp: int = 0       # +cards per cycle on Blessed
var sphere_blessed_amp: int = 0            # +charges (cycles) on Blessed applications
var sphere_strengthen_amp: int = 0         # +damage on Strengthen applications
var sphere_bolster_amp: int = 0            # +armor on Bolster applications
var sphere_cleanse_amp: int = 0            # +debuffs removed per Cleanse
var sphere_resilient_amp: int = 0          # +percentage points on Resilient's reduction
# Debuff amps: sphere-grid bonuses to the debuffs YOU apply to enemies
# (read by enemy.gd via _player_sphere_amp).
var sphere_bleed_amp: int = 0              # +damage per tile on your Bleed
var sphere_stun_amp: int = 0               # +tempo on your Stuns
var sphere_disarm_amp: int = 0             # +tempo on your Disarms
var sphere_silence_amp: int = 0            # +tempo on your Silences
var sphere_burn_amp: int = 0               # +flat damage after each of your Burn ticks
var sphere_poison_amp: int = 0             # your Poison ticks: stacks% chance of this much bonus damage
var sphere_curse_amp: int = 0              # +percentage points on Cursed's damage-dealt reduction (20% base)
var sphere_curse_pain_amp: int = 0         # +percentage points on Cursed's self-damage (20% base)
var sphere_shatter_amp: int = 0            # enemies take this much damage when your Frozen thaws
var sphere_shock_amp: int = 0              # +stacks on your Shock applications
var sphere_slow_amp: int = 0               # +tempo per tile on your Slows (3 base)
var sphere_root_amp: int = 0               # +tempo on your Roots
# Equipment-granted equivalents (added/removed by Inventory on equip/unequip,
# mirroring the base_* stat pattern). Kept separate from the sphere bonuses so
# unequip subtracts exactly what the item added.
var equipment_crit_bonus: float = 0.0        # +% crit chance from gear (Monocle, Duelist's Visor)
var equipment_lifesteal_bonus: float = 0.0   # +% attack damage healed from gear (Hannibals Mask)
var equipment_resistance_bonus: float = 0.0  # +% all-damage resistance from gear (Thick Steel Helm)
var equipment_defense_card_block: int = 0    # +armor added when a DEFENSE card grants armor (Burgonet, Thick Steel)
var defense_card_bonus_pending: bool = false  # armed by Card.execute for ANY card; spent by its first armor gain, cleared when the card finishes
var bastion_flight_tempo: int = 0   # Steve Rodgers: tempo left before the thrown shield returns (0 = on the arm)
var bastion_armor_out: int = 0      # the armor that left with it, returned when it does
var equipment_armorless_defense_block: int = 0  # armor granted by DEFENSE cards that grant none themselves (Burgonet)
var temp_on_self_crit_bonus: float = 0.0     # one-shot +% crit for the card currently resolving (Monocle on-self)
var temp_crit_damage_bonus: float = 0.0      # one-shot +crit-damage multiplier for the resolving card (Feathered Hat 0.10)
var flash_crit_accum: int = 0                # Feathered Hat: flash points spent toward the next armed crit
var flash_crit_armed: bool = false           # Feathered Hat: next ranged offensive card is a guaranteed crit
# Wizard Hat: every Nth attack arms +spell power on the next spell card played.
var equipment_spell_power_every_n: int = 0   # trigger every N attacks (Wizard Hat 3)
var equipment_spell_power_amount: int = 0    # spell-power granted when it triggers (Wizard Hat 5)
var _wizard_attack_counter: int = 0
var pending_spell_power_bonus: int = 0       # applied to the next spell card's damage, then cleared on play
var active_spell_power_bonus: int = 0        # Wizard Hat: the armed bonus riding on the spell card now resolving (the play only)
# Boots pass-2 equipment riders
var equipment_sidestep_bonus_armor: int = 0  # +armor on a flash sidestep (Titanium Toe Tuckers)
var equipment_movement_flash_discount: int = 0  # movement flash costs this much less (Rollerblades)
var equipment_highground_damage_percent: float = 0.0  # +% damage from high ground (Mountain Boots)
var on_high_ground: bool = false             # updated by main each cycle; gates the high-ground bonus
var equipment_melee_crit_bonus: int = 0      # flat extra damage on a melee crit (Knife Toed Boots)
var resolving_melee_offensive: bool = false  # transient: set while a melee offensive CARD resolves (gates the above)
var resolving_attack_target = null           # transient: the victim of the card currently resolving (crit riders read it)
var equipment_trap_damage_percent: float = 0.0  # +% trap damage against enemies (Hermes Boots)
var movement_flash_accum: int = 0            # flash spent on movement toward the Boots of Speed threshold
var movement_flash_tempo_threshold: int = 0  # Boots of Speed: at this accum, fire the -1-tempo bonus
signal movement_flash_threshold_reached      # main removes 1 tempo from a hand card
var consecutive_attacks: int = 0             # Cyde Livingstons Sneakers streak counter
var consecutive_attacks_draw_at: int = 0     # streak length that triggers a draw (Cyde 5)
signal consecutive_attacks_reached           # main draws a card
var aura_physical_resist: float = 0.0        # Guardian Greaves aura: % physical resist, refreshed each cycle
# Gauntlets pass
var equipment_crit_damage_bonus: float = 0.0 # +crit damage multiplier from gear (Sleeved Katar 0.25)
var equipment_attack_card_damage: int = 0    # +X damage on attack cards (generic channel)
var equipment_melee_card_damage: int = 0     # +X damage on melee offensive cards only (Brass Knuckles)
var pending_melee_damage_bonus: int = 0      # next melee offensive card +X (Katar's Defense One with Offense)
var equipment_armor_loss_regen_threshold: int = 0  # Hallowed Trunk: armor lost per regen stack (0 = off)
var equipment_regen_include_health: bool = false   # Hallowed Trunk Lv3: health lost counts too
var aura_crit_bonus: float = 0.0             # smoke bomb zone: +% crit while inside (refreshed per tick)
var equipment_heal_maxhp_percent: float = 0.0  # healing cards add this % of max health (Alchemist belt)
var last_attacker = null                     # enemy that is currently striking us (Return Cut)
signal attack_fully_blocked                  # armor absorbed an entire hit (Return Cut trigger)
var _armor_loss_accum: int = 0
var _health_loss_accum: int = 0
# Iron Bastion constellation: chance to reduce an incoming hit by a percentage.
var damage_proc_reduction_chance: float = 0.0
var damage_proc_reduction_percent: float = 50.0
# Chests pass
var equipment_block_physical_resist: float = 0.0  # +% physical resist while armor is up (Smithed Excellence)
var equipment_resist_per_missing10: float = 0.0   # +% all-resist per missing-health step (Divine Resistance)
var equipment_resist_missing_step: int = 10       # % of missing health per resist grant (Divine Resistance 8, Lv3 7)
signal armor_broken                               # a hit just broke through your armor and Exposed you (off cooldown): chests, on_exposed reactions
signal armor_broken_through                       # ANY hit broke through your armor, Exposed or not (Reverberate Regrowth); last_exposed_armor holds what it ate
signal curse_of_the_living_shared(amount: int)    # Coffin Lid: heal every ally by this much
var equipment_gold_gain_heal: int = 0             # heal X whenever gold is gained (Suit and Tie)
var equipment_hp_diff_divisor: int = 0            # health-gap bonus damage divisor, 0 = off (Tigers Sunday Red)
var equipment_ranged_range_bonus: int = 0         # +range on ranged offensive cards (Tigers Sunday Red)
var movement_tempo_surcharge: int = 0             # each tile moved on tempo costs this much extra (Adimantium)
## Donate Cleats: AGI / DEX lent for 5 tempo on top of the base stats. The
## save writes the base without them, so saving mid-loan keeps nothing.
var lent_agility: int = 0
var lent_dexterity: int = 0
var temp_strength_bonus: int = 0                  # summed MIGHT buffs (Ragnarok); damage only, never carry
# Timed Determination (Hold the Line): [{"amount", "tempo"}] — summed into the
# DET the modifier reads, and shed on raw tempo.
var _temp_det_buffs: Array = []

func add_temp_determination(amount: int, tempo: int) -> void:
	if amount == 0 or tempo <= 0:
		return
	_temp_det_buffs.append({"amount": amount, "tempo": tempo})
	stats_updated.emit()

func get_temp_determination_bonus() -> int:
	var total := 0
	for b in _temp_det_buffs:
		total += int(b["amount"])
	return total

func _tick_temp_determination(amount: int) -> void:
	if _temp_det_buffs.is_empty():
		return
	for i in range(_temp_det_buffs.size() - 1, -1, -1):
		_temp_det_buffs[i]["tempo"] -= amount
		if _temp_det_buffs[i]["tempo"] <= 0:
			_temp_det_buffs.remove_at(i)
	stats_updated.emit()
var death_stack_crit_damage: float = 0.0          # Hide of Garmr Lv3: +crit-damage multiplier from death stacks
var free_move_tiles: int = 0                      # Shadow Cowl shift: tiles that cost no tempo and no flash
# Weapons pass
var equipment_armor_shred: int = 0                # attacks strip this much extra enemy armor (Armor Chopper)
var equipment_shield_melee_damage: int = 0        # +melee damage while a shield is up (Spartan Spear)
var equipment_melee_reach: int = 0                # +melee reach while a shield is up (Spartan Spear)
var equipment_attack_speed_penalty: int = 0       # attack-speed proc threshold penalty (Bessy)
var pending_wrath_percent: int = 0                # Purge Wrath: next attack's % bonus, then cleared
var pending_wrath_flat: int = 0  # Purge Wrath: the flat Wrath bonus banked for the next attack
# Shields pass: the off hand that fights back.
var equipment_flat_damage_reduction: int = 0      # every incoming hit is cut by this, flat (Buckler / Vanguard 3)
var equipment_low_health_lifesteal: float = 0.0   # +% lifesteal while below half health (Coffin Lid 8)
var equipment_flash_bonus: int = 0                # +max flash points from gear (Slotted Rope Half Sleeve 4)
var current_temp_mana: int = 0                    # Bouncing Shield: mana that sits ABOVE the maximum
var temp_mana_tempo_remaining: int = 0            # tempo left on the temp-mana pool
var pending_mana_ward: bool = false               # Mind over Matter: next hit is halved and paid out of mana
var last_exposed_armor: int = 0                   # armor the most recent armor-breaking hit ate
var exposed_cooldown_tempo: int = 0               # raw tempo before a break can Expose this player again (each co-op player has their own)
var pending_armor_returns: Array = []             # Reverberate Regrowth: one {"armor", "tempo"} per break, each owed back on its own 5-tempo timer
# Ranged pass
var improvised_ammo_crit_bonus: float = 0.0       # Wrist Rocket: +% crit on Improvised Ammo's next play, banked by discards (stacks); the play spends it
var bow_instance_count: int = 0                   # Bow of Budding Blasts: living bow summons (main keeps this current)
# Ring pass
var invulnerable_tempo: int = 0                   # Marvolo Gaunt: raw tempo of full damage immunity (ticks in process_tempo)
var shadow_form_tempo: int = 0                    # The Precious: raw tempo remaining in shadow form (0 = not in it)
var shadow_form_entered_at: int = 0               # global tempo when the form began (must spend >= 1 tempo inside)
var _shadow_mana_stash: int = 0                   # max mana withheld while in shadow form, restored on exit
var draupnir_clone_alive: bool = false            # Draupnir: a duplicate walks (main keeps this current); the ring waits while true
var _passive_heal: bool = false                   # transient: this heal is regen/lifesteal — ring heal counters ignore it (actual heals only)
signal marvolo_triggered                          # Marvolo Gaunt's lethal save just fired (main applies the Misunderstanding)
signal shadow_form_ended                          # shadow form just ended (expiry or toggle) — main hides the wraiths
var last_attack_target = null                     # Sabre Tooth: previous attack's target
var hit_streak: int = 0                           # Axe's Axe: hits taken toward the Death Vortex trigger

#endregion
#region SPHERE GRID KEYSTONES (build-defining nodes)
# ============================================
# SPHERE GRID KEYSTONES (build-defining nodes)
# ============================================
var keystone_det_vitality: bool = false  # Bulwark Soul: +2 max HP per DET point, retroactive + ongoing
var keystone_dex_ranged: bool = false    # Deadeye Form: ranged damage scales with DEX instead of STR
# Unbroken Will: Determination's penalty can never push the stat multiplier
# below DET_FLOOR_MODIFIER (instead of the default 0.1) — half your stats is
# the worst low-health can do.
var keystone_det_floor: bool = false
# Wild Abandon: Determination's per-point effect is amplified in BOTH
# directions — a bigger low-health bonus for high DET, a bigger penalty for low.
var keystone_det_amplify: bool = false
# Flurry Form: the DEX attack proc strikes twice, but every attack deals
# DEX_TWIN_STRIKE_DAMAGE_PENALTY less — a faster, lighter flurry.
var keystone_dex_twin_strike: bool = false
# Killing Rhythm: no tempo/mana proc; instead every would-be proc arms a
# DEX-scaled bonus-damage burst on the next attack.
var keystone_dex_flat_damage: bool = false
# Bonus damage armed by Killing Rhythm, spent by the next attack that resolves.
var pending_dex_bonus_damage: int = 0
# Flash Cut: the Sidestep action (3 flash → block) becomes an attack instead —
# spend the same flash to strike the nearest enemy for FLASH_STRIKE_DAMAGE.
var keystone_flash_strike: bool = false
# Weighted Strikes: a one-handed weapon's heft feeds basic attacks (the
# weight-to-damage bonus normally only two-handing grants).
var keystone_str_weight_basic: bool = false
# Balanced Load: items in the chosen slot weigh STR_LIGHT_SLOT_REDUCTION less,
# stacking with other slot weight reductions. str_light_slot_type is the picked
# ItemData.ItemType (-1 until chosen).
var keystone_str_light_slot: bool = false
var str_light_slot_type: int = -1
# Quick Study: when the hand empties, auto-draw 1 card WITHOUT touching the
# timed-draw countdown (handled in Main._on_hand_updated).
var keystone_wis_empty_draw: bool = false
# Tactician's Eye: crit chance rises with the number of cards in hand.
var keystone_wis_hand_crit: bool = false
# Arcane Ward: each mana-regen tick grants armor equal to half your Intelligence.
var keystone_int_regen_armor: bool = false
# Arcane Echo: casting a spell has an INT/3% chance to deal INT/2 damage to a
# random enemy (rolled in Main at the spell-cast site).
var keystone_int_spell_proc: bool = false
# Sanguine Barrier: life steal grants temporary HP instead of healing.
var keystone_lifesteal_temp_hp: bool = false
# Living Bulwark: armor gains become temporary HP instead.
var keystone_armor_temp_hp: bool = false
# Arcane Blood: damage that reaches health is split evenly with mana (health
# takes the odd point and any share mana can't cover; death only at 0 HP).
var keystone_mana_blood: bool = false
# Willspring: Determination's swing is driven by mana percentage, not health.
var keystone_det_mana: bool = false
const CONVERSION_TEMP_HP_TEMPO: int = 5  # duration of keystone-converted temp HP (no design timer yet; 5 for now)
var _det_vitality_hp_applied: int = 0    # HP currently granted by Bulwark Soul (re-synced as DET changes)
const DET_VITALITY_HP_PER_POINT: int = 2
const DET_AMPLIFY_FACTOR: float = 1.5    # Wild Abandon: ×1.5 to the determination swing
const DET_FLOOR_MODIFIER: float = 0.5    # Unbroken Will: raised lower clamp (default 0.1)
const DEX_TWIN_STRIKE_DAMAGE_PENALTY: int = 2   # Flurry Form: per-hit damage traded for the extra strike (placeholder)
const DEX_FLAT_DAMAGE_PER_POINT: float = 0.5    # Killing Rhythm: bonus damage per DEX on each trigger (placeholder)
const STR_LIGHT_SLOT_REDUCTION: float = 0.10    # Balanced Load: chosen slot weighs this much less
const WIS_CRIT_PER_CARD: int = 2                # Tactician's Eye: +crit% per card in hand (placeholder)

func get_hand_size_crit_bonus() -> int:
	## Tactician's Eye: bonus crit chance from cards currently in hand.
	if not keystone_wis_hand_crit:
		return 0
	if inventory and inventory.deck_manager:
		return inventory.deck_manager.hand.size() * WIS_CRIT_PER_CARD
	return 0

func set_str_light_slot(item_type: int) -> void:
	## Balanced Load: choose which equipment slot the 10% weight cut applies to.
	str_light_slot_type = item_type
	if inventory:
		inventory._recalculate_carry_load()
	print("[STATS] Balanced Load slot set to %d" % item_type)

func refresh_det_vitality() -> void:
	## Re-sync Bulwark Soul's HP grant with the CURRENT determination — points
	## gained (or lost) after unlocking adjust max health immediately.
	if not keystone_det_vitality:
		return
	var target := DET_VITALITY_HP_PER_POINT * determination
	var delta := target - _det_vitality_hp_applied
	if delta == 0:
		return
	max_health += delta
	current_health = clampi(current_health + maxi(delta, 0), 1, max_health)
	_det_vitality_hp_applied = target
	health_changed.emit(current_health, max_health)
	print("[STATS] Bulwark Soul: %+d max HP (now %d)" % [delta, max_health])

#endregion
#region SKILL TREE PASSIVES (from archetype choices)
# ============================================
# SKILL TREE PASSIVES (from archetype choices)
# ============================================
var skill_tree_passives: Array[String] = []  # Active passive IDs from skill tree choices

# Stateful tracking for skill tree passives
var st_crit_counter: int = 0          # Eye Scrape: tracks crits toward the rank-scaled invisibility threshold
var st_eye_scrape_last_tempo: int = -100  # Eye Scrape: global tempo of the last invisibility (10 tempo cooldown)
var st_ktg_discard_count: int = 0     # Keep Them Guessing: discards toward the rank-scaled -3t proc
var st_from_hip_tempo_off: int = 0   # From the Hip: tempo the discount took off (added back when it clears)
var st_pop_rocks_last_tempo: int = -100   # Pop Rocks: global tempo of the last burst (rank-scaled cooldown)
var st_nimble_last_tempo: int = -100      # Nimble Assault: global tempo of the last free draw (rank-scaled cooldown)
var st_nysm_last_tempo: int = -100        # Now You See Me: global tempo of the last invisibility (rank-scaled cooldown)
var st_from_hip_card: Card = null     # From the Hip: the card currently discounted
var st_from_hip_mana_off: int = 0  # From the Hip: mana the discount took off (added back when it clears)
var st_from_hip_mana_left: int = 0   # From the Hip: the mana cost the discount left (a different cost = the card re-priced itself)
var st_from_hip_tempo_left: int = 0  # From the Hip: the tempo cost the discount left
var st_enemy_first_strikes: Dictionary = {}  # Surprise Opener: tracks which enemies have been struck
var st_pre_attack_target_id: int = -1  # Pre-hit snapshot (set per attack in arm_pre_attack_passives)
var st_pre_attack_armor: int = 0       # Target's armor before the hit landed
var st_pre_attack_health: int = 0      # Target's health before the hit landed
var st_ladder_discard_count: int = 0   # Ladder Work: non-play discards this cycle
var st_ladder_banked: int = 0          # Ladder Work: last cycle's count, spent on first attack

# Brad passive tracking
var st_defense_cards_played: int = 0  # The Way of the Plate: counts defense cards toward the rank-scaled refund
var st_consecutive_defense: int = 0   # Pristine Armor: counts consecutive defense cards for 3-in-a-row bonus
var st_ancestral_cycle_counter: int = 0  # Ancestral Aid: counts cycles toward the every-5-cycles trigger
var st_pre_attack_damaged: bool = false  # Surprise Opener: had the target taken ANY damage before this strike?
var st_itt_charges: int = 2            # In the Trenches: shared charge pool (2 max)
var st_itt_spent: Array = []           # In the Trenches: global tempo each spent charge was used (each returns 10 later)
var st_redemption_crit: int = 0        # Redemption: crit % armed for the next attack roll (on top of Keen)

# Stephen passive tracking
var st_consecutive_attacks: int = 0   # Skilled Momentum: tracks consecutive attack cards played
var st_scouted_target_id: int = -1    # Scouted: instance_id of the enemy being tracked
var st_scouted_hits: int = 0          # Scouted: consecutive hits on the same enemy
var st_scouted_bonus_active: bool = false  # Scouted: +6 range and auto-crit ready
var st_exposed_blind_spot_crit: float = 0.0  # Exposed Blind Spot: bonus crit % for the next ATTACK roll (fractional, as written)
var st_pre_attack_is_attack: bool = false  # the crit roll in flight belongs to an Attack card / the auto attack
var st_pre_attack_is_offensive: bool = false  # …or to an OFFENSIVE card (attack or tagged spell) / the auto attack
var st_pre_attack_armed: bool = false      # a card (or the auto attack) is resolving between arm and clear
var st_skilled_momentum_echo: bool = false  # Skilled Momentum: main runs the resolving attack a second time
var st_lethal_resource_attacking: bool = false  # Lethal Resourcefulness: guard against recursion
var st_dominate_cooldown: int = 0     # Dominate: remaining cooldown tempo
var st_deadly_crit_active: bool = false  # Deadly: rank-scaled bonus crit damage while resolving an attack on an isolated target
var st_scouted_crit_active: bool = false  # Scouted: rank-scaled bonus crit damage while resolving the scouted attack
var st_lethal_last_tempo: int = -100      # Lethal Resourcefulness: global tempo of the last free attack (rank-scaled cooldown)
var st_skilled_momentum_last_tempo: int = -100  # Skilled Momentum: global tempo of the last double strike (5 tempo cooldown)

# Cory passive tracking
var st_mana_gain_counter: int = 0     # Energy Barrier: counts non-regen mana gains toward every-3rd
var st_expel_charges: int = 2          # Expel Negativity: shared charge pool (2 max); one charge per trigger
var st_expel_last_used_tempo: int = -100  # Expel Negativity: global tempo when charges were last exhausted
var st_enraged_will_last_tempo: int = -100  # Enraged Will: global tempo of the last AOE swing (10 tempo cooldown)
var st_cards_this_cycle: Array[String] = []  # Self Reliance: card types played this tempo cycle
var st_self_reliance_discount: bool = false   # Self Reliance: a discount is owed but no paid card was in hand to take it
var st_budding_types: Array[String] = []     # Budding: card types played (no back-to-back)
var st_budding_last_type: String = ""         # Budding: last card type to prevent back-to-back
var st_serial_killer_enemies: Dictionary = {} # Serial Killer: enemies already triggered (enemy_id -> true)
var st_regrowth_cooldown: int = 0     # Regrowth: remaining cooldown tempo
var st_wither_last_tempo: int = -100  # Wither: global tempo of the last bonus charge (rank-scaled cooldown)
var st_territorial_last_tempo: int = -100  # Territorial Death: global tempo of the last re-apply (rank-scaled cooldown)
var st_stimulant_cooldown: int = 0    # Stimulant: remaining cooldown tempo

# Jeremy passive tracking
var st_arcane_overflow_discount: bool = false  # Arcane Overflow: next spell costs -1 tempo
var st_arcane_overflow_last_tempo: int = -100  # Arcane Overflow: global tempo of the last prime (rank-scaled cooldown)
var st_fresh_start_last_tempo: int = -100      # Fresh Start: global tempo of the last cleanse (rank-scaled cooldown)
var st_mana_spent_window: Array = []  # Mana Surge: [{amount, tempo}] entries within 5 tempo window
var st_whispers_cooldown: int = 0     # Whispers of the Flock: remaining cooldown tempo
var st_whispers_active: bool = false  # Whispers of the Flock: mark currently active
var st_whispers_tempo: int = 0        # Whispers of the Flock: remaining mark duration
var st_whispers_caster = null         # PlayerStats of whoever cast the mark (pays the 8 HP cost); null = self
var st_haunted_rebuke_cooldown: int = 0  # Haunted Rebuke: remaining cooldown tempo
var st_kinetic_armor_tempo: int = 0   # Kinetic Armor: tempo since armor was last at 0
var st_kinetic_armor_triggered: bool = false  # Kinetic Armor: already triggered this armor retention
var st_i_heal_you_tempo: int = 0      # I Heal You: tempo counter for ally healing aura

func has_skill_tree_passive(passive_id: String) -> bool:
	return passive_id in skill_tree_passives

func add_skill_tree_passive(passive_id: String) -> void:
	if passive_id not in skill_tree_passives:
		skill_tree_passives.append(passive_id)
		print("[STATS] Skill tree passive added: %s" % passive_id)

#endregion
#region PASSIVE POINT ALLOCATION (lane view)
# ============================================
# PASSIVE POINT ALLOCATION (lane view)
# ============================================
# Passives are LEVELED with banked passive points (1 point = +1 level, up to
# PASSIVE_MAX_LEVEL). A passive's effect activates at level 1; per-rank
# effect values live in PassiveScaling (Brad's are wired up — the other
# characters' scaling comes in a later balancing pass).
const PASSIVE_POINTS_PER_LEVEL: int = 1  # Passive points banked each level-up
const PASSIVE_MAX_LEVEL: int = 15

var unspent_passive_points: int = 0
var passive_levels: Dictionary = {}  # passive_id -> level (1..PASSIVE_MAX_LEVEL)
## Passive ids that were renamed (old -> new); restore() carries saves over.
const RENAMED_PASSIVES := {"laced_arrow": "elemental_conclusion"}

func get_passive_level(passive_id: String) -> int:
	return int(passive_levels.get(passive_id, 0))

## Spend one banked passive point on a passive. Stage gating (lane point
## requirements) is checked by the caller/UI — this enforces pool and cap.
func allocate_passive_point(passive_id: String) -> bool:
	if unspent_passive_points <= 0:
		print("[STATS] No passive points banked")
		return false
	var lvl := get_passive_level(passive_id)
	if lvl >= PASSIVE_MAX_LEVEL:
		print("[STATS] %s is already at max level %d" % [passive_id, PASSIVE_MAX_LEVEL])
		return false
	passive_levels[passive_id] = lvl + 1
	unspent_passive_points -= 1
	if lvl == 0:
		add_skill_tree_passive(passive_id)  # effect turns on at level 1
	stats_updated.emit()
	print("[STATS] %s leveled to %d (%d passive point(s) left)" % [passive_id, lvl + 1, unspent_passive_points])
	return true

#endregion
#region EXPERIENCE / LEVEL
# ============================================
# EXPERIENCE / LEVEL
# ============================================
const HP_PER_LEVEL: int = 2          # Max health gained automatically each level
const STAT_POINTS_PER_LEVEL: int = 3 # Stat points banked each level

var current_level: int = 1
var current_xp: int = 0
var total_xp: int = 0  # Lifetime XP earned
var unspent_stat_points: int = 0  # Banked from level-ups; spent via the skill tree screen

#endregion
#region GOLD
# ============================================
# GOLD
# ============================================
var gold: int = 0
var holy_water: int = 0  # Vials dropped by enemies; poured into a Healing Fountain to bless it again

# Fountain blessing: +X% to all incoming XP for the next N kills. Bathing in a
# second fountain while it runs refreshes the kill count; it never stacks.
const FOUNTAIN_XP_BOOST_PERCENT := 20
const FOUNTAIN_XP_BOOST_KILLS := 20
var xp_boost_percent: int = 0
var xp_boost_kills_remaining: int = 0

# Permanent bonuses granted by quest choices (The Faithless' shrine): crit
# chance in percentage points, life steal as % of attack damage healed.
var quest_crit_bonus: float = 0.0
var quest_life_steal_bonus: float = 0.0

#endregion
#region EFFECTIVE STATS (with determination modifier)
# ============================================
# EFFECTIVE STATS (with determination modifier)
# ============================================

var strength: int:
	get:
		return max(1, get_effective_stat(base_strength) + _directed_strength_mod())

func _directed_strength_mod() -> int:
	## Brad's Directed Strength passive: +1..15 STR (rank-scaled) below 50% health, lost above.
	if not has_skill_tree_passive("directed_strength"):
		return 0
	# "Below 50% health": exactly half is not below. (Health % counts temp HP,
	# as every other "below X% health" passive reads it.)
	if get_health_percent() >= 0.5:
		return 0
	return int(PassiveScaling.value("directed_strength", "strength", get_passive_level("directed_strength")))

var dexterity: int:
	get:
		return get_effective_stat(base_dexterity) + _ladder_work_mod("dexterity")

var intelligence: int:
	get:
		return get_effective_stat(base_intelligence)

var wisdom: int:
	get:
		return get_effective_stat(base_wisdom)

var agility: int:
	get:
		return get_effective_stat(base_agility) + _ladder_work_mod("agility")

func _ladder_work_mod(key: String) -> int:
	## Ryan's Ladder Work passive: rank-scaled +DEX (1..8) and +AGI (1..15).
	if not has_skill_tree_passive("ladder_work"):
		return 0
	return int(PassiveScaling.value("ladder_work", key, get_passive_level("ladder_work")))

func get_effective_stat(base_value: int) -> int:
	var modifier := get_determination_modifier()
	return max(1, floori(base_value * modifier))

func get_base_stat(stat_name: String) -> int:
	## Base (unmodified) value of a named stat — allocation and permanent
	## growth only, untouched by Determination's combat swings. Used by stat
	## gates.
	match stat_name:
		"strength": return base_strength
		"dexterity": return base_dexterity
		"intelligence": return base_intelligence
		"wisdom": return base_wisdom
		"agility": return base_agility
		"determination": return determination
	return 0

#endregion
#region INITIALIZATION
# ============================================
# INITIALIZATION
# ============================================

func initialize(data: CharacterData) -> void:
	character_data = data

	# Willspring: every mana mutation emits mana_changed, so one self-connection
	# covers all of them — recalc stats when mana crosses a DET threshold.
	if not mana_changed.is_connected(_on_mana_changed_for_det):
		mana_changed.connect(_on_mana_changed_for_det)

	# Base stats (before determination)
	base_strength = data.strength
	base_dexterity = data.dexterity
	base_intelligence = data.intelligence
	base_wisdom = data.wisdom
	base_agility = data.agility
	determination = data.determination
	# Tutorial mode's starting points, set aside at character creation: banked
	# once for the stat screen (a later restore of saved progression carries
	# them from then on).
	if data.banked_stat_points > 0:
		unspent_stat_points += data.banked_stat_points
		data.banked_stat_points = 0
	
	# Resources
	max_health = data.base_health
	current_health = data.base_health
	
	max_mana = data.base_mana
	current_mana = data.base_mana
	base_mana_regen = data.base_mana_regen
	base_draw_timer = data.base_draw_timer
	
	# Reset runtime values
	current_armor = 0
	unerring_armor = 0
	current_temp_health = 0
	temp_health_tempo_remaining = 0
	current_carry_load = 0
	empowered_cards_remaining = 0
	chance_boost = 0.0
	maintained_mana = 0
	_tempo_until_mana_regen = mana_regen_tempo_interval
	current_flash_points = get_max_flash_points()
	current_brain_points = get_max_brain_points()
	brain_draws_bought = 0
	brain_peeks_bought = 0

	# Calculate derived stats
	recalculate_derived_stats()
	
	# Initialize attack counter
	current_attack_counter = get_attack_speed_threshold()
	
	# Emit initial values
	health_changed.emit(current_health, max_health)
	mana_changed.emit(current_mana, max_mana)
	armor_changed.emit(current_armor)

	_print_stats()

## Capture all persistent progression state into a dictionary for world transitions.
## This preserves everything that accumulates during gameplay and must survive scene changes.
# Every equipment-derived channel field _apply_item_bonuses (and the weapon
# synergy recompute) can write. Equipment is re-installed on load by direct
# array assignment with NO _apply_item_bonuses re-run, so every one of these
# must round-trip through save/restore_progression or the equipped item's
# bonus silently vanishes after a world transition.
const EQUIPMENT_SAVE_FIELDS: Array[String] = [
	"equipment_hand_bonus", "ranged_damage_bonus", "healing_bonus", "chance_boost",
	"equipment_crit_bonus", "equipment_lifesteal_bonus", "equipment_resistance_bonus",
	"equipment_defense_card_block", "equipment_armorless_defense_block",
	"equipment_brain_points_bonus", "equipment_peek_discount",
	"equipment_spell_power_every_n", "equipment_spell_power_amount",
	"equipment_sidestep_bonus_armor", "equipment_movement_flash_discount",
	"equipment_highground_damage_percent", "equipment_melee_crit_bonus",
	"equipment_trap_damage_percent", "movement_flash_tempo_threshold",
	"consecutive_attacks_draw_at", "equipment_crit_damage_bonus",
	"equipment_attack_card_damage", "equipment_melee_card_damage",
	"equipment_heal_maxhp_percent", "equipment_armor_loss_regen_threshold",
	"equipment_regen_include_health", "equipment_hp_diff_divisor",
	"equipment_armor_shred", "equipment_attack_speed_penalty",
	"equipment_block_physical_resist", "equipment_flash_bonus",
	"equipment_flat_damage_reduction", "equipment_gold_gain_heal",
	"equipment_low_health_lifesteal", "equipment_ranged_range_bonus",
	"equipment_resist_missing_step", "death_stack_crit_damage",
	"free_hand_stance", "movement_tempo_surcharge",
	"equipment_melee_reach", "equipment_shield_melee_damage",
	"improvised_ammo_crit_bonus",
]

func save_progression() -> Dictionary:
	var out := {
		# Level / XP
		"current_level": current_level,
		"current_xp": current_xp,
		"total_xp": total_xp,
		"unspent_stat_points": unspent_stat_points,
		"unspent_passive_points": unspent_passive_points,
		"passive_levels": passive_levels.duplicate(),
		"gold": gold,
		"holy_water": holy_water,
		"xp_boost_percent": xp_boost_percent,
		"quest_crit_bonus": quest_crit_bonus,
		"quest_life_steal_bonus": quest_life_steal_bonus,
		"xp_boost_kills_remaining": xp_boost_kills_remaining,
		# Sphere grid keystones
		"keystone_det_vitality": keystone_det_vitality,
		"keystone_dex_ranged": keystone_dex_ranged,
		"keystone_det_floor": keystone_det_floor,
		"keystone_det_amplify": keystone_det_amplify,
		"keystone_dex_twin_strike": keystone_dex_twin_strike,
		"keystone_dex_flat_damage": keystone_dex_flat_damage,
		"keystone_flash_strike": keystone_flash_strike,
		"keystone_str_weight_basic": keystone_str_weight_basic,
		"keystone_str_light_slot": keystone_str_light_slot,
		"str_light_slot_type": str_light_slot_type,
		"keystone_wis_empty_draw": keystone_wis_empty_draw,
		"keystone_wis_hand_crit": keystone_wis_hand_crit,
		"keystone_int_regen_armor": keystone_int_regen_armor,
		"keystone_int_spell_proc": keystone_int_spell_proc,
		"keystone_lifesteal_temp_hp": keystone_lifesteal_temp_hp,
		"keystone_armor_temp_hp": keystone_armor_temp_hp,
		"keystone_mana_blood": keystone_mana_blood,
		"keystone_det_mana": keystone_det_mana,
		"_det_vitality_hp_applied": _det_vitality_hp_applied,
		# Base stats (may have been boosted by sphere grid / skill tree)
		"base_strength": base_strength,
		"base_dexterity": base_dexterity - lent_dexterity,  # a timed loan (Donate Cleats) is never saved
		"base_intelligence": base_intelligence,
		"base_wisdom": base_wisdom,
		"base_agility": base_agility - lent_agility,
		"determination": determination,
		# Resource caps (sphere grid can raise these)
		"max_health": max_health,
		"current_health": current_health,
		"max_mana": max_mana,
		"current_mana": current_mana,
		"current_armor": current_armor,
		"unerring_armor": unerring_armor,
		"sphere_bonus_unerring_cap": sphere_bonus_unerring_cap,
		"base_mana_regen": base_mana_regen,
		"base_draw_timer": base_draw_timer,
		# Sphere grid bonuses
		"sphere_grid_passives": sphere_grid_passives.duplicate(true),
		"sphere_bonus_strength": sphere_bonus_strength,
		"sphere_bonus_dexterity": sphere_bonus_dexterity,
		"sphere_bonus_intelligence": sphere_bonus_intelligence,
		"sphere_bonus_wisdom": sphere_bonus_wisdom,
		"sphere_bonus_agility": sphere_bonus_agility,
		"sphere_bonus_health": sphere_bonus_health,
		"sphere_bonus_mana": sphere_bonus_mana,
		"sphere_bonus_block": sphere_bonus_block,
		"sphere_bonus_thorns": sphere_bonus_thorns,
		"sphere_bonus_damage": sphere_bonus_damage,
		"sphere_bonus_heal_power": sphere_bonus_heal_power,
		"sphere_bonus_crit": sphere_bonus_crit,
		"sphere_bonus_armor": sphere_bonus_armor,
		# Sphere combat bonuses that feed non-base fields. These are baked into
		# their own scalars (never re-derived from the grid after load), so they
		# MUST round-trip or they silently reset to 0 on every save / world
		# transition — the "my stats got reset" bug.
		"sphere_bonus_determination": sphere_bonus_determination,
		"sphere_bonus_regen": sphere_bonus_regen,
		"sphere_bonus_armor_per_cycle": sphere_bonus_armor_per_cycle,
		"sphere_bonus_life_steal": sphere_bonus_life_steal,
		"sphere_bonus_resistance": sphere_bonus_resistance,
		"sphere_bonus_range": sphere_bonus_range,
		"sphere_vulnerable_amp": sphere_vulnerable_amp,
		"sphere_weaken_amp": sphere_weaken_amp,
		"sphere_haste_amp": sphere_haste_amp,
		"sphere_keen_amp": sphere_keen_amp,
		"sphere_brace_amp": sphere_brace_amp,
		"sphere_blessed_draw_amp": sphere_blessed_draw_amp,
		"sphere_blessed_amp": sphere_blessed_amp,
		"sphere_strengthen_amp": sphere_strengthen_amp,
		"sphere_bolster_amp": sphere_bolster_amp,
		"sphere_cleanse_amp": sphere_cleanse_amp,
		"sphere_resilient_amp": sphere_resilient_amp,
		"sphere_bleed_amp": sphere_bleed_amp,
		"sphere_stun_amp": sphere_stun_amp,
		"sphere_disarm_amp": sphere_disarm_amp,
		"sphere_silence_amp": sphere_silence_amp,
		"sphere_burn_amp": sphere_burn_amp,
		"sphere_poison_amp": sphere_poison_amp,
		"sphere_curse_amp": sphere_curse_amp,
		"sphere_curse_pain_amp": sphere_curse_pain_amp,
		"sphere_shatter_amp": sphere_shatter_amp,
		"sphere_shock_amp": sphere_shock_amp,
		"sphere_slow_amp": sphere_slow_amp,
		"sphere_root_amp": sphere_root_amp,
		"damage_proc_reduction_chance": damage_proc_reduction_chance,
		"damage_proc_reduction_percent": damage_proc_reduction_percent,
		"damage_resistances": damage_resistances.duplicate(true),
		# Skill tree passives
		"skill_tree_passives": skill_tree_passives.duplicate(),
		# Soul Mourning: each death's spot and what it holds until reclaimed
		"soul_mournings": soul_mournings.duplicate(true),
	}
	# Equipment-derived channel fields (see EQUIPMENT_SAVE_FIELDS).
	for f in EQUIPMENT_SAVE_FIELDS:
		out[f] = get(f)
	return out

## Restore persistent progression state from a dictionary after scene transition.
func restore_progression(data: Dictionary) -> void:
	if data.is_empty():
		return
	# Level / XP
	current_level = data.get("current_level", current_level)
	current_xp = data.get("current_xp", current_xp)
	total_xp = data.get("total_xp", total_xp)
	unspent_stat_points = data.get("unspent_stat_points", unspent_stat_points)
	unspent_passive_points = data.get("unspent_passive_points", unspent_passive_points)
	passive_levels = data.get("passive_levels", passive_levels)
	gold = data.get("gold", gold)
	holy_water = int(data.get("holy_water", holy_water))
	xp_boost_percent = int(data.get("xp_boost_percent", xp_boost_percent))
	quest_crit_bonus = float(data.get("quest_crit_bonus", quest_crit_bonus))
	quest_life_steal_bonus = float(data.get("quest_life_steal_bonus", quest_life_steal_bonus))
	xp_boost_kills_remaining = int(data.get("xp_boost_kills_remaining", xp_boost_kills_remaining))
	# Sphere grid keystones
	keystone_det_vitality = data.get("keystone_det_vitality", keystone_det_vitality)
	keystone_dex_ranged = data.get("keystone_dex_ranged", keystone_dex_ranged)
	keystone_det_floor = data.get("keystone_det_floor", keystone_det_floor)
	keystone_det_amplify = data.get("keystone_det_amplify", keystone_det_amplify)
	keystone_dex_twin_strike = data.get("keystone_dex_twin_strike", keystone_dex_twin_strike)
	keystone_dex_flat_damage = data.get("keystone_dex_flat_damage", keystone_dex_flat_damage)
	keystone_flash_strike = data.get("keystone_flash_strike", keystone_flash_strike)
	keystone_str_weight_basic = data.get("keystone_str_weight_basic", keystone_str_weight_basic)
	keystone_str_light_slot = data.get("keystone_str_light_slot", keystone_str_light_slot)
	str_light_slot_type = data.get("str_light_slot_type", str_light_slot_type)
	keystone_wis_empty_draw = data.get("keystone_wis_empty_draw", keystone_wis_empty_draw)
	keystone_wis_hand_crit = data.get("keystone_wis_hand_crit", keystone_wis_hand_crit)
	keystone_int_regen_armor = data.get("keystone_int_regen_armor", keystone_int_regen_armor)
	keystone_int_spell_proc = data.get("keystone_int_spell_proc", keystone_int_spell_proc)
	keystone_lifesteal_temp_hp = data.get("keystone_lifesteal_temp_hp", keystone_lifesteal_temp_hp)
	keystone_armor_temp_hp = data.get("keystone_armor_temp_hp", keystone_armor_temp_hp)
	keystone_mana_blood = data.get("keystone_mana_blood", keystone_mana_blood)
	keystone_det_mana = data.get("keystone_det_mana", keystone_det_mana)
	_det_vitality_hp_applied = data.get("_det_vitality_hp_applied", _det_vitality_hp_applied)
	# Base stats
	base_strength = data.get("base_strength", base_strength)
	base_dexterity = data.get("base_dexterity", base_dexterity)
	base_intelligence = data.get("base_intelligence", base_intelligence)
	base_wisdom = data.get("base_wisdom", base_wisdom)
	base_agility = data.get("base_agility", base_agility)
	determination = data.get("determination", determination)
	# Resources (preserve current HP/mana — no free heal on world transition)
	max_health = data.get("max_health", max_health)
	current_health = data.get("current_health", max_health)
	max_mana = data.get("max_mana", max_mana)
	current_mana = data.get("current_mana", max_mana)
	current_armor = data.get("current_armor", 0)
	unerring_armor = data.get("unerring_armor", 0)
	sphere_bonus_unerring_cap = data.get("sphere_bonus_unerring_cap", sphere_bonus_unerring_cap)
	base_mana_regen = data.get("base_mana_regen", base_mana_regen)
	base_draw_timer = data.get("base_draw_timer", base_draw_timer)
	# Sphere grid bonuses
	sphere_grid_passives = data.get("sphere_grid_passives", sphere_grid_passives)
	sphere_bonus_strength = data.get("sphere_bonus_strength", sphere_bonus_strength)
	sphere_bonus_dexterity = data.get("sphere_bonus_dexterity", sphere_bonus_dexterity)
	sphere_bonus_intelligence = data.get("sphere_bonus_intelligence", sphere_bonus_intelligence)
	sphere_bonus_wisdom = data.get("sphere_bonus_wisdom", sphere_bonus_wisdom)
	sphere_bonus_agility = data.get("sphere_bonus_agility", sphere_bonus_agility)
	sphere_bonus_health = data.get("sphere_bonus_health", sphere_bonus_health)
	sphere_bonus_mana = data.get("sphere_bonus_mana", sphere_bonus_mana)
	sphere_bonus_block = data.get("sphere_bonus_block", sphere_bonus_block)
	sphere_bonus_thorns = data.get("sphere_bonus_thorns", sphere_bonus_thorns)
	sphere_bonus_damage = data.get("sphere_bonus_damage", sphere_bonus_damage)
	sphere_bonus_heal_power = data.get("sphere_bonus_heal_power", sphere_bonus_heal_power)
	sphere_bonus_crit = data.get("sphere_bonus_crit", sphere_bonus_crit)
	sphere_bonus_armor = data.get("sphere_bonus_armor", sphere_bonus_armor)
	# Sphere combat bonuses that feed non-base fields (see save_progression).
	sphere_bonus_determination = data.get("sphere_bonus_determination", sphere_bonus_determination)
	sphere_bonus_regen = data.get("sphere_bonus_regen", sphere_bonus_regen)
	sphere_bonus_armor_per_cycle = data.get("sphere_bonus_armor_per_cycle", sphere_bonus_armor_per_cycle)
	sphere_bonus_life_steal = data.get("sphere_bonus_life_steal", sphere_bonus_life_steal)
	sphere_bonus_resistance = data.get("sphere_bonus_resistance", sphere_bonus_resistance)
	sphere_bonus_range = data.get("sphere_bonus_range", sphere_bonus_range)
	sphere_vulnerable_amp = data.get("sphere_vulnerable_amp", sphere_vulnerable_amp)
	sphere_weaken_amp = data.get("sphere_weaken_amp", sphere_weaken_amp)
	sphere_haste_amp = data.get("sphere_haste_amp", sphere_haste_amp)
	# Saves from before Enlightened was rolled into Keen carry the old key.
	sphere_keen_amp = data.get("sphere_keen_amp", data.get("sphere_enlightened_amp", sphere_keen_amp))
	sphere_brace_amp = data.get("sphere_brace_amp", sphere_brace_amp)
	sphere_blessed_draw_amp = data.get("sphere_blessed_draw_amp", sphere_blessed_draw_amp)
	sphere_blessed_amp = data.get("sphere_blessed_amp", sphere_blessed_amp)
	sphere_strengthen_amp = data.get("sphere_strengthen_amp", sphere_strengthen_amp)
	sphere_bolster_amp = data.get("sphere_bolster_amp", sphere_bolster_amp)
	sphere_cleanse_amp = data.get("sphere_cleanse_amp", sphere_cleanse_amp)
	sphere_resilient_amp = data.get("sphere_resilient_amp", sphere_resilient_amp)
	sphere_bleed_amp = data.get("sphere_bleed_amp", sphere_bleed_amp)
	sphere_stun_amp = data.get("sphere_stun_amp", sphere_stun_amp)
	sphere_disarm_amp = data.get("sphere_disarm_amp", sphere_disarm_amp)
	sphere_silence_amp = data.get("sphere_silence_amp", sphere_silence_amp)
	sphere_burn_amp = data.get("sphere_burn_amp", sphere_burn_amp)
	sphere_poison_amp = data.get("sphere_poison_amp", sphere_poison_amp)
	sphere_curse_amp = data.get("sphere_curse_amp", sphere_curse_amp)
	sphere_curse_pain_amp = data.get("sphere_curse_pain_amp", sphere_curse_pain_amp)
	sphere_shatter_amp = data.get("sphere_shatter_amp", sphere_shatter_amp)
	sphere_shock_amp = data.get("sphere_shock_amp", sphere_shock_amp)
	sphere_slow_amp = data.get("sphere_slow_amp", sphere_slow_amp)
	sphere_root_amp = data.get("sphere_root_amp", sphere_root_amp)
	damage_proc_reduction_chance = data.get("damage_proc_reduction_chance", damage_proc_reduction_chance)
	damage_proc_reduction_percent = data.get("damage_proc_reduction_percent", damage_proc_reduction_percent)
	damage_resistances = data.get("damage_resistances", damage_resistances)
	# Equipment-derived channel fields (see EQUIPMENT_SAVE_FIELDS).
	for f in EQUIPMENT_SAVE_FIELDS:
		if data.has(f):
			set(f, data[f])
	soul_mournings = (data.get("soul_mournings", []) as Array).duplicate(true)
	# Skill tree passives. assign() converts untyped arrays (JSON-restored
	# saves) into the typed Array[String] instead of failing the assignment.
	if data.has("skill_tree_passives"):
		skill_tree_passives.assign(data["skill_tree_passives"])
	# Renamed passives: an old save keeps the passive and its rank.
	for old_id in RENAMED_PASSIVES:
		var new_id: String = RENAMED_PASSIVES[old_id]
		var at := skill_tree_passives.find(old_id)
		if at >= 0:
			skill_tree_passives[at] = new_id
		if passive_levels.has(old_id):
			passive_levels[new_id] = passive_levels[old_id]
			passive_levels.erase(old_id)
	# Back-compat: passives unlocked under the old one-cost model count as level 1.
	for pid in skill_tree_passives:
		if not passive_levels.has(pid):
			passive_levels[pid] = 1
	# Recalculate derived stats with restored values
	recalculate_derived_stats()
	refresh_flash_points()
	health_changed.emit(current_health, max_health)
	mana_changed.emit(current_mana, max_mana)
	armor_changed.emit(current_armor)
	unerring_changed.emit(unerring_armor, get_unerring_cap())
	print("[STATS] Progression restored: Level %d, XP %d, %d passives" % [current_level, current_xp, skill_tree_passives.size()])

func recalculate_derived_stats() -> void:
	var base_hand := character_data.base_hand_size if character_data else 4
	hand_size = maxi(1, base_hand + get_wisdom_hand_bonus() + equipment_hand_bonus + temp_hand_modifier \
		- get_soul_mourning_hand_penalty())
	refresh_det_vitality()
	_announce_action_point_maxima()
	stats_updated.emit()

var _last_max_flash: int = -1
var _last_max_brain: int = -1

## AGI / WIS feed the Flash / Brain pools: when a stat change moves either
## maximum, the HUD hears about it at once (not only at the next refresh).
func _announce_action_point_maxima() -> void:
	var mf := get_max_flash_points()
	if mf != _last_max_flash:
		_last_max_flash = mf
		flash_points_changed.emit(current_flash_points, mf)
	var mb := get_max_brain_points()
	if mb != _last_max_brain:
		_last_max_brain = mb
		brain_points_changed.emit(current_brain_points, mb)

## Stat points spent on AGI / WIS (level-up points, sphere grid nodes) are
## usable straight away: the pool gains what its maximum gained.
func _grant_action_points_gained(flash_max_before: int, brain_max_before: int) -> void:
	var df := get_max_flash_points() - flash_max_before
	if df > 0:
		current_flash_points += df
		flash_points_changed.emit(current_flash_points, get_max_flash_points())
	var db := get_max_brain_points() - brain_max_before
	if db > 0:
		current_brain_points += db
		brain_points_changed.emit(current_brain_points, get_max_brain_points())

func adjust_temp_hand(delta: int) -> void:
	## Card-driven hand size changes (e.g. Try This ±2) — tracked separately so
	## they survive stat recalculation.
	temp_hand_modifier += delta
	recalculate_derived_stats()

func _print_stats() -> void:
	print("[STATS] === %s ===" % character_data.character_name)
	print("[STATS] Base Stats: STR:%d DEX:%d INT:%d WIS:%d AGI:%d DET:%d" % [
		base_strength, base_dexterity, base_intelligence, base_wisdom, base_agility, determination
	])
	print("[STATS] Effective (at %.0f%% HP): STR:%d DEX:%d INT:%d WIS:%d AGI:%d" % [
		get_health_percent() * 100, strength, dexterity, intelligence, wisdom, agility
	])
	print("[STATS] HP:%d Mana:%d" % [max_health, max_mana])
	print("[STATS] Carry Capacity: %d | Physical Dmg Bonus: +%d" % [
		get_carry_capacity(), get_strength_damage_bonus()
	])
	print("[STATS] Attack Speed Threshold: %d" % get_attack_speed_threshold())
	print("[STATS] Flash: %d/%d | Hand Size: %d | Draw Timer: %.2f" % [
		current_flash_points, get_max_flash_points(), hand_size, get_effective_draw_timer()
	])

#endregion
#region DETERMINATION SYSTEM
# ============================================
# DETERMINATION SYSTEM
# ============================================

func get_health_percent() -> float:
	if max_health <= 0:
		return 1.0
	return float(current_health + current_temp_health) / float(max_health)

func get_mana_percent() -> float:
	if max_mana <= 0:
		return 1.0
	return current_mana / float(max_mana)

func get_determination_resource_percent() -> float:
	## The resource fraction Determination reacts to: health normally, mana
	## when the Willspring keystone is attached.
	if keystone_det_mana:
		return get_mana_percent()
	return get_health_percent()

var _det_mana_last_pct: float = 1.0

func _on_mana_changed_for_det(_cur: float, _max_val: int) -> void:
	## Willspring: mana is the Determination driver, so crossing a threshold on
	## the mana pool re-derives stats the same way health crossings do.
	var new_pct := get_mana_percent()
	if keystone_det_mana and _crossed_threshold(_det_mana_last_pct, new_pct):
		recalculate_derived_stats()
		stats_updated.emit()
	_det_mana_last_pct = new_pct

# DET's swing is deliberately gentle per point: at the cap (~63 DET) the
# death's-door bonus lands near +50%, not the multi-hundred-percent spikes
# an uncapped multiplier produced under the old 1/5/7/10% tiers.
const DET_NEUTRAL: int = 15

func get_determination_modifier() -> float:
	# Returns multiplier for stats based on determination and the driving
	# resource percent — health normally, mana under Willspring.
	# At DET_NEUTRAL: no effect (1.0)
	# Below it: penalties as the resource drains
	# Above it: bonuses as the resource drains

	var health_pct := get_determination_resource_percent()
	var det_diff := determination + get_temp_determination_bonus() - DET_NEUTRAL

	# Determine which threshold and effect percentage
	var effect_per_point = 0.0

	if health_pct <= 0.1:
		# 10% health or below: 1% per point
		effect_per_point = 0.01
	elif health_pct <= 0.4:
		# 40% health: 0.6% per point
		effect_per_point = 0.006
	elif health_pct <= 0.6:
		# 60% health: 0.25% per point
		effect_per_point = 0.0025
	elif health_pct <= 0.8:
		# 80% health: 0.1% per point
		effect_per_point = 0.001
	else:
		# Above 80%: no effect
		return 1.0

	# Calculate total modifier
	var total_modifier = det_diff * effect_per_point

	# Wild Abandon: amplify the whole swing (buff and penalty alike).
	if keystone_det_amplify:
		total_modifier *= DET_AMPLIFY_FACTOR

	# Return as multiplier. The penalty side only clamps at zero (Unbroken Will
	# raises that floor to DET_FLOOR_MODIFIER); the buff side is uncapped — at
	# these per-point rates the reachable ceiling stays modest.
	var floor_clamp := DET_FLOOR_MODIFIER if keystone_det_floor else 0.0
	return max(floor_clamp, 1.0 + total_modifier)

#endregion
#region STRENGTH CALCULATIONS
# ============================================
# STRENGTH CALCULATIONS
# ============================================

# Wielding something two-handed ties up both arms: total carry capacity drops
# to 70%. (The two-handed item's own weight halves — see Inventory's
# two-handed constants — so the trade only pays off for genuinely heavy
# gear.) 0.7 is a deliberate floor: any harsher and a maxed-STR hero
# two-handing the heaviest gear starts losing attack speed, and two-handing
# stops enabling early wields.
const TWO_HAND_CAPACITY_MULT: float = 0.7

var two_hand_active: bool = false   # set by Inventory.set_two_handed
var two_hand_damage_bonus: int = 0  # from the two-handed weapon's ORIGINAL weight
var two_hand_block_bonus: int = 0   # a shield held two-handed: +block on the Block button AND every armor-granting card

func get_carry_capacity() -> int:
	return get_carry_capacity_two_handing(two_hand_active)

func get_carry_capacity_two_handing(two_handing: bool) -> int:
	# Uses effective strength (with determination) — a DET berserker's capacity
	# genuinely spikes at low HP, which can turn a two-hander one-handable.
	var cap = base_carry_capacity + (strength * 10)
	if two_handing:
		cap = floori(cap * TWO_HAND_CAPACITY_MULT)
	return cap

# The basic attack's flat baseline (STR pipeline applies on top).
const BASIC_ATTACK_BASE_DAMAGE := 3

func get_basic_attack_damage() -> int:
	## The deterministic core of a basic swing — baseline through the physical
	## pipeline. Consumable bonuses (Killing Rhythm, Strengthen, crit) land on
	## top of this in the attack path; effects that scale off "auto attack
	## damage" (e.g. Choke) read this value.
	return get_effective_physical_damage(BASIC_ATTACK_BASE_DAMAGE)

func get_strength_damage_bonus() -> int:
	# Uses effective strength: +0.5 melee damage per point (rounds down).
	# temp_strength_bonus is the summed MIGHT buffs (Ragnarok) — damage only.
	return floori((strength + temp_strength_bonus) * 0.5)

func set_carry_load(weight: int) -> void:
	current_carry_load = weight
	print("[STATS] Carry load: %d / %d" % [current_carry_load, get_carry_capacity()])
	carry_changed.emit(current_carry_load, get_carry_capacity())

func set_two_hand_state(active: bool, damage_bonus: int, block_bonus: int = 0) -> void:
	two_hand_active = active
	two_hand_damage_bonus = damage_bonus
	two_hand_block_bonus = block_bonus if active else 0
	print("[STATS] Two-handing %s (+%d damage, +%d block), capacity %d" % [
		"ON" if active else "off", damage_bonus, two_hand_block_bonus, get_carry_capacity()])

## The flat armor added to a card's first armor grant: equipment (Thick
## Steel, Earth Book, Overdraw blades) plus a shield held two-handed.
func get_defense_card_block() -> int:
	return equipment_defense_card_block + two_hand_block_bonus
	carry_changed.emit(current_carry_load, get_carry_capacity())

func is_overburdened() -> bool:
	return current_carry_load > get_carry_capacity()

#endregion
#region AGILITY / FLASH POINTS
# ============================================
# AGILITY / FLASH POINTS
# ============================================

## Flash points: 1 per AGI point, refreshed every FLASH_REFRESH_CYCLES tempo
## cycles — 3 cycles = 15 tempo (TempoManager drives the refresh).
## spend_flash_points() is the generic hook — movement costs FLASH_COST_MOVE;
## dodge-blocks, attack-speed proc ticks etc. draw from the same pool.
const FLASH_REFRESH_CYCLES: int = 3
const FLASH_COST_MOVE: int = 3
const FLASH_COST_BLOCK: int = 3   # "quick enough to get slightly out of the way"
const FLASH_BLOCK_ARMOR: int = 2
const FLASH_STRIKE_DAMAGE: int = 1   # Flash Cut keystone: damage per Sidestep spend (placeholder)
const FLASH_COST_PROC_TICK: int = 5  # advance the attack-speed counter 1 tick

# ---- The free-hand stance ----
# Exactly one hand item (weapon OR shield) with a genuinely empty hand.
# Kept fresh by Inventory. Benefits: the flash parry costs 1 less, and every
# SINGLE_HAND_ECHO_EVERY-th attack echoes — it triggers twice. The echo is
# free: it never advances the attack-speed counter and can't itself echo.
const SINGLE_HAND_ECHO_EVERY: int = 12
var free_hand_stance: bool = false
var _free_hand_attack_count: int = 0
var _pending_free_hand_echo: bool = false

var current_flash_points: int = 0
# HUD toggle (the lightning-bolt button): spending flash on movement is the
# player's CHOICE — off by default, moves cost tempo as normal.
var flash_movement_enabled: bool = false
## Climbing gear (none in the game yet — climbing boots, say): walks up and
## down cliff faces like any step (DungeonManager.can_step is waived).
var climbs_cliffs: bool = false

func get_max_flash_points() -> int:
	# Movement enchantments feed the pool too: each old "+1 free move per tempo"
	# bonus is worth 5 FREE MOVES of flash per refresh window (denominated in
	# moves, so it scales with the move cost).
	return agility + enchantment_movement_bonus * 5 * FLASH_COST_MOVE + equipment_flash_bonus

func refresh_flash_points() -> void:
	current_flash_points = get_max_flash_points()
	flash_points_changed.emit(current_flash_points, get_max_flash_points())

func spend_flash_points(amount: int) -> bool:
	if current_flash_points < amount:
		return false
	current_flash_points -= amount
	flash_points_changed.emit(current_flash_points, get_max_flash_points())
	action_points_spent.emit("flash", amount)
	return true

func gain_flash_points(amount: int) -> void:
	## Restore flash points, capped at max (Hermes Boots on-self).
	if amount <= 0:
		return
	current_flash_points = min(get_max_flash_points(), current_flash_points + amount)
	flash_points_changed.emit(current_flash_points, get_max_flash_points())

func get_flash_block_cost() -> int:
	## The free-hand stance parries cheaper (3 → 2): one hand item, one hand
	## empty, nothing between you and the sidestep.
	return FLASH_COST_BLOCK - 1 if free_hand_stance else FLASH_COST_BLOCK

func spend_flash_for_block() -> bool:
	## Convert flash points into FLASH_BLOCK_ARMOR armor (cost via
	## get_flash_block_cost — the free-hand stance discounts it).
	## Raw armor on purpose — this is a sidestep, not a block card, so
	## enchantment/sphere block bonuses don't apply.
	var cost := get_flash_block_cost()
	if not spend_flash_points(cost):
		return false
	var sidestep_armor := FLASH_BLOCK_ARMOR + equipment_sidestep_bonus_armor  # Titanium Toe Tuckers
	current_armor += sidestep_armor
	armor_changed.emit(current_armor)
	armor_gained.emit(sidestep_armor)
	print("[STATS] Flash block: -%d flash → +%d armor (%d armor total)" % [
		cost, sidestep_armor, current_armor])
	return true

func spend_flash_for_strike() -> bool:
	## Flash Cut: spend the same flash the Sidestep would, but the caller turns it
	## into an attack (FLASH_STRIKE_DAMAGE to the nearest enemy) instead of armor.
	## Pays the free-hand discount exactly like the Sidestep.
	return spend_flash_points(get_flash_block_cost())

func spend_flash_for_proc_tick() -> bool:
	## Buy one tick of the attack-speed counter with flash points ("quick
	## hands"). Reuses register_attack, so reaching 0 fires the proc normally.
	if not spend_flash_points(FLASH_COST_PROC_TICK):
		return false
	register_attack(false)  # a bought tick, not a real attack — no echo credit
	return true

#endregion
#region WISDOM / BRAIN POINTS
# ============================================
# WISDOM / BRAIN POINTS
# ============================================

## Brain points: 1 per WIS point, refreshed every BRAIN_REFRESH_CYCLES tempo
## cycles (5 cycles = 25 tempo — slower than flash on purpose: the body is
## twitchy, the mind is deliberate). Spends are card-economy only, upholding
## the AGI/WIS domain line: flash never touches cards, brain never touches
## tiles. Both pools are independent children of the ACTION POINTS category
## (see the action_points_spent signal).
const BRAIN_REFRESH_CYCLES: int = 5
## Cost of each draw bought within one refresh window (then +5 per extra,
## with no cap — pools above 75 keep buying). The first five total 75, so a
## 75-WIS pool buys the full set in one window; WIS itself has no maximum
## (DET and items push it higher).
const BRAIN_DRAW_COSTS := [5, 10, 15, 20, 25]
const BRAIN_PEEK_BASE_COST: int = 5   # first peek each window
const BRAIN_PEEK_COST_STEP: int = 2   # each further peek costs this much more

var current_brain_points: int = 0
var brain_draws_bought: int = 0   # draws bought this refresh window (escalates the price)
var brain_peeks_bought: int = 0   # peeks bought this refresh window (escalates the price)

var equipment_brain_points_bonus: int = 0  # +max brain points from gear (Scholars Cap)
var equipment_peek_discount: int = 0        # brain-point Peek cost reduction from gear (Scholars Cap)

func get_max_brain_points() -> int:
	return wisdom + equipment_brain_points_bonus

func gain_brain_points(amount: int) -> void:
	if amount <= 0:
		return
	current_brain_points = min(get_max_brain_points(), current_brain_points + amount)
	brain_points_changed.emit(current_brain_points, get_max_brain_points())

func refresh_brain_points() -> void:
	current_brain_points = get_max_brain_points()
	brain_draws_bought = 0
	brain_peeks_bought = 0
	brain_points_changed.emit(current_brain_points, get_max_brain_points())

func get_next_brain_draw_cost() -> int:
	if brain_draws_bought < BRAIN_DRAW_COSTS.size():
		return BRAIN_DRAW_COSTS[brain_draws_bought]
	return BRAIN_DRAW_COSTS[-1] + 5 * (brain_draws_bought - BRAIN_DRAW_COSTS.size() + 1)

func get_next_brain_peek_cost() -> int:
	return max(1, BRAIN_PEEK_BASE_COST + BRAIN_PEEK_COST_STEP * brain_peeks_bought - equipment_peek_discount)

func spend_brain_points(amount: int) -> bool:
	if current_brain_points < amount:
		return false
	current_brain_points -= amount
	brain_points_changed.emit(current_brain_points, get_max_brain_points())
	action_points_spent.emit("brain", amount)
	return true

func spend_brain_for_draw() -> bool:
	## Buy an extra card draw (the caller performs the actual draw).
	var cost := get_next_brain_draw_cost()
	if not spend_brain_points(cost):
		return false
	brain_draws_bought += 1
	print("[STATS] Brain draw bought: -%d brain (%d left, next costs %d)" % [
		cost, current_brain_points, get_next_brain_draw_cost()])
	return true

func spend_brain_for_peek() -> bool:
	## Buy one card of peek depth (the deck manager tracks what's revealed).
	var cost := get_next_brain_peek_cost()
	if not spend_brain_points(cost):
		return false
	brain_peeks_bought += 1
	print("[STATS] Brain peek bought: -%d brain (%d left, next costs %d)" % [
		cost, current_brain_points, get_next_brain_peek_cost()])
	return true

#endregion
#region DEXTERITY / ATTACK SPEED
# ============================================
# DEXTERITY / ATTACK SPEED
# ============================================

# Encumbrance term of the attack-speed threshold. Carrying weight only ever
# SLOWS the counter: a naked character takes no modifier at all, and the
# penalty grows with the FRACTION of carry capacity in use — capacity itself
# (STR) never speeds anything up, it just raises how much you can wear before
# the penalty bites. Speeding the counter up belongs to DEX, items, and other
# effects, which keeps that space open for itemization.
const CAPACITY_SPEED_MAX_PENALTY: int = 7   # penalty at 100% of carry capacity
const OVERBURDENED_SPEED_PENALTY: int = 10  # flat penalty while over carry capacity

func get_capacity_speed_modifier() -> int:
	## 0 while unencumbered; positive (slower) as the load ratio climbs.
	if is_overburdened():
		return OVERBURDENED_SPEED_PENALTY
	var capacity := get_carry_capacity()
	if capacity <= 0 or current_carry_load <= 0:
		return 0
	var ratio := clampf(float(current_carry_load) / float(capacity), 0.0, 1.0)
	return roundi(ratio * CAPACITY_SPEED_MAX_PENALTY)

# DEX pays per-point into crit damage too, so its counter contribution is
# fractional. The minimum of 1 is deliberately reachable by a maxed light
# build — proc-per-attack is the DEX capstone fantasy (Dominate's cooldown
# keeps that from looping). Encumbrance only ever ADDS to the threshold.
const DEX_COUNTER_PER_POINT: float = 0.5
const ATTACK_COUNTER_MIN: int = 1
const DUAL_WIELD_COUNTER_BONUS: int = 4  # attacks shaved while dual wielding

func get_attack_speed_threshold() -> int:
	# Uses effective dexterity
	var threshold = base_attack_speed_counter - floori(dexterity * DEX_COUNTER_PER_POINT) \
			+ get_capacity_speed_modifier() + equipment_attack_speed_penalty
	if inventory and inventory.is_dual_wielding():
		threshold -= DUAL_WIELD_COUNTER_BONUS
	return max(ATTACK_COUNTER_MIN, threshold)

func register_attack(is_real_attack: bool = true) -> Dictionary:
	current_attack_counter -= 1

	# Wizard Hat: every Nth real attack arms bonus spell power on the next spell.
	if is_real_attack and equipment_spell_power_every_n > 0:
		_wizard_attack_counter += 1
		if _wizard_attack_counter >= equipment_spell_power_every_n:
			_wizard_attack_counter = 0
			pending_spell_power_bonus += equipment_spell_power_amount
			print("[STATS] Wizard Hat: next spell gains +%d spell power" % equipment_spell_power_amount)

	# Cyde Livingstons Sneakers: a run of consecutive attacks draws a card.
	if is_real_attack and consecutive_attacks_draw_at > 0:
		consecutive_attacks += 1
		if consecutive_attacks >= consecutive_attacks_draw_at:
			consecutive_attacks = 0
			consecutive_attacks_reached.emit()

	# Free hand: every 12th registered attack echoes. Echoes themselves are
	# never registered, so they can't advance this count or the DEX counter —
	# and bought counter ticks (flash proc-tick) aren't attacks either.
	if free_hand_stance and is_real_attack:
		_free_hand_attack_count += 1
		if _free_hand_attack_count >= SINGLE_HAND_ECHO_EVERY:
			_free_hand_attack_count = 0
			_pending_free_hand_echo = true
			print("[STATS] Free hand echo! The attack strikes twice.")

	print("[STATS] Attack counter: %d / %d" % [current_attack_counter, get_attack_speed_threshold()])
	
	if current_attack_counter <= 0:
		current_attack_counter = get_attack_speed_threshold()
		# Killing Rhythm: trade the tempo/mana proc for a DEX-scaled damage burst
		# armed on the next attack. No dexterity_proc signal (no half tempo/mana).
		if keystone_dex_flat_damage:
			var bonus := get_dex_proc_flat_bonus()
			pending_dex_bonus_damage += bonus
			print("[STATS] Killing Rhythm! Next attack +%d damage (DEX %d)" % [bonus, dexterity])
			return {
				"proc": false,
				"mana_discount": 0,
				"half_tempo": false,
				"flat_damage": bonus
			}
		dexterity_proc.emit()
		print("[STATS] *** DEX PROC! *** Half tempo + 2 mana discount!")
		return {
			"proc": true,
			"mana_discount": 2,
			"half_tempo": true,
			# Flurry Form: the proc-empowered attack strikes twice (read at play time).
			"twin_strike": keystone_dex_twin_strike
		}

	return {
		"proc": false,
		"mana_discount": 0,
		"half_tempo": false
	}

func get_attacks_until_proc() -> int:
	return current_attack_counter

func consume_free_hand_echo() -> bool:
	## True exactly once per armed echo — the attack that was just registered
	## should repeat. Callers fire the repeat WITHOUT registering it again.
	var fire := _pending_free_hand_echo
	_pending_free_hand_echo = false
	return fire

#endregion
#region INTELLIGENCE CALCULATIONS
# ============================================
# INTELLIGENCE CALCULATIONS
# ============================================

func get_intelligence_spell_bonus() -> int:
	# +0.5 spell/heal power per point (flat, like strength; rounds down)
	return floori(intelligence * 0.5)

func get_intelligence_mana_regen_bonus() -> float:
	# +1 mana regen per point — INT is the sustain stat, the way STR is the
	# damage stat. Every point matters on the x10 mana scale: at INT 75 a
	# caster regenerates a big spell (~80 mana) every cycle.
	return float(intelligence)

func get_int_spell_proc_chance() -> float:
	## Arcane Echo: percent chance (INT/3) to echo bonus damage on a spell cast.
	return intelligence / 3.0

func get_int_spell_proc_damage() -> int:
	## Arcane Echo: bonus damage (INT/2) to a random enemy when it echoes.
	return floori(intelligence / 2.0)

#endregion
#region WISDOM CALCULATIONS
# ============================================
# WISDOM CALCULATIONS
# ============================================

func get_wisdom_hand_bonus() -> int:
	# Secondary WIS perk: +1 hand size per 10 points (rounds down). Hand size
	# growth mainly lives on gear and the sphere grid; WIS's primary identity
	# is brain points (1 per point).
	return floori(wisdom / 10.0)

func get_effective_draw_timer() -> float:
	## Card-draw interval in GLOBAL TEMPO — a flat base (default 5 cycles =
	## 25 tempo). WIS no longer accelerates it; extra draws come from
	## brain-point purchases instead.
	return max(1.0, base_draw_timer * 5.0)

#endregion
#region COMBINED CALCULATIONS
# ============================================
# COMBINED CALCULATIONS
# ============================================

func get_effective_mana_regen() -> float:
	return base_mana_regen + get_intelligence_mana_regen_bonus() + enchantment_mana_regen_bonus

func get_tempo_until_mana_regen() -> int:
	## Whole tempo remaining before the next mana-regen tick (shown in the HUD
	## raindrop). Clamped to at least 1 so it never reads 0 between ticks.
	return maxi(1, int(ceil(_tempo_until_mana_regen)))

# Crit damage: every crit multiplies damage by 110% base, and Dexterity adds
# +3% per point on top — DEX's second job alongside the attack-speed proc.
# No stat affects crit CHANCE; that stays on items, cards, and other effects.
const BASE_CRIT_DAMAGE: float = 1.1
const CRIT_DAMAGE_PER_DEX: float = 0.03

func get_crit_damage_multiplier() -> float:
	## Uses effective Dexterity, so Determination swings crit damage too.
	## Deadly adds rank-scaled crit damage (+2%..30%) while resolving an attack
	## on an isolated target; Scouted adds its own (+2%..30%) on the scouted strike.
	var deadly_bonus := 0.0
	if st_deadly_crit_active:
		deadly_bonus = float(PassiveScaling.value("deadly", "crit_damage", get_passive_level("deadly"))) / 100.0
	var scouted_bonus := 0.0
	if st_scouted_crit_active:
		scouted_bonus = float(PassiveScaling.value("scouted", "crit_damage", get_passive_level("scouted"))) / 100.0
	return BASE_CRIT_DAMAGE + dexterity * CRIT_DAMAGE_PER_DEX + deadly_bonus + scouted_bonus + equipment_crit_damage_bonus \
		+ temp_crit_damage_bonus + death_stack_crit_damage

## Mountain Boots: +% damage while attacking from high ground.
func _apply_highground(damage: int) -> int:
	if on_high_ground and equipment_highground_damage_percent > 0.0:
		return floori(damage * (1.0 + equipment_highground_damage_percent / 100.0))
	return damage

func get_effective_physical_damage(base_damage: int) -> int:
	var damage = base_damage + get_strength_damage_bonus() + enchantment_damage_bonus + sphere_bonus_damage + two_hand_damage_bonus
	if keystone_dex_twin_strike:
		damage -= DEX_TWIN_STRIKE_DAMAGE_PENALTY
	return max(1, _apply_highground(damage))

func get_dex_proc_flat_bonus() -> int:
	## Killing Rhythm: DEX-scaled bonus damage granted on each would-be proc.
	return floori(dexterity * DEX_FLAT_DAMAGE_PER_POINT)

func consume_pending_dex_bonus_damage() -> int:
	## Take (and clear) the Killing Rhythm bonus armed for the next attack.
	var b := pending_dex_bonus_damage
	pending_dex_bonus_damage = 0
	return b

func get_effective_spell_damage(base_damage: int) -> int:
	# INT: +0.5 damage per point (flat, rounded down). Wizard Hat: "your next spell card gains
	# +5" — only while that spell card resolves (active_spell_power_bonus), so
	# zone ticks, Harness Lightning or snowballs never pick up the armed bonus.
	return max(1, _apply_highground(base_damage + get_intelligence_spell_bonus() + enchantment_damage_bonus + sphere_bonus_damage + active_spell_power_bonus))

func get_effective_heal_amount(base_heal: int) -> int:
	# INT also boosts healing (flat) + flat healing_bonus from equipment + sphere grid heal bonus
	var amount = base_heal + get_intelligence_spell_bonus() + healing_bonus + sphere_bonus_heal_power
	if healing_boost_percent > 0.0:
		amount = floori(amount * (1.0 + healing_boost_percent))
	return amount

#endregion
#region TURN PROCESSING
# ============================================
# TURN PROCESSING
# ============================================

## Called every global tempo advance. Handles mana regen on its own interval.
## Designer's rule: once Exposed triggers on a unit, that unit cannot be
## Exposed again for this many raw tempo. Mirrors Enemy.EXPOSED_COOLDOWN.
const EXPOSED_COOLDOWN := 10

## A hit just broke this player's armor. True (and the cooldown starts) when
## that counts as Exposed; false inside the cooldown, when the break is just
## armor lost and nothing that reacts to Exposed may fire.
func try_expose() -> bool:
	if exposed_cooldown_tempo > 0:
		print("[STATS] Armor broken — Exposed on cooldown (%d tempo)" % exposed_cooldown_tempo)
		return false
	exposed_cooldown_tempo = EXPOSED_COOLDOWN
	return true

func process_tempo(amount: int) -> void:
	_tick_temp_determination(amount)
	# Exposed's 10-tempo cooldown counts on raw tempo, like the enemy's.
	if exposed_cooldown_tempo > 0:
		exposed_cooldown_tempo = max(0, exposed_cooldown_tempo - amount)
	if elixir_tempo > 0:
		elixir_tempo = max(0, elixir_tempo - amount)
	# Ring pass timers run on raw tempo.
	if invulnerable_tempo > 0:
		invulnerable_tempo = max(0, invulnerable_tempo - amount)
	if shadow_form_tempo > 0:
		shadow_form_tempo = max(0, shadow_form_tempo - amount)
		if shadow_form_tempo <= 0:
			exit_shadow_form()
	# Reverberate Regrowth: each break's armor comes back on its own timer.
	if not pending_armor_returns.is_empty():
		var still_owed: Array = []
		var echoed := 0
		for ret in pending_armor_returns:
			ret["tempo"] = maxi(0, int(ret["tempo"]) - amount)
			if int(ret["tempo"]) <= 0:
				echoed += int(ret["armor"])
			else:
				still_owed.append(ret)
		pending_armor_returns = still_owed
		if echoed > 0:
			add_armor(echoed)
			print("[STATS] Reverberate Regrowth: %d armor echoes back" % echoed)
	# Temporary mana (Bouncing Shield) runs on raw tempo, like the ring timers.
	if current_temp_mana > 0 and temp_mana_tempo_remaining > 0:
		temp_mana_tempo_remaining = max(0, temp_mana_tempo_remaining - amount)
		if temp_mana_tempo_remaining <= 0:
			_expire_temp_mana()
	var regen_amount: int = amount
	if regen_frozen_tempo > 0:
		var frozen: int = mini(regen_frozen_tempo, amount)
		regen_frozen_tempo -= frozen
		regen_amount -= frozen
	_tempo_until_mana_regen -= float(regen_amount)
	if _tempo_until_mana_regen <= 0.0:
		_tempo_until_mana_regen += mana_regen_tempo_interval
		var mana_regen := get_effective_mana_regen()
		current_mana = min(current_mana + mana_regen, get_available_max_mana())
		mana_changed.emit(current_mana, max_mana)
		mana_gained.emit(int(mana_regen), true)
		print("[STATS] Mana regen: +%.1f → %d/%d (reserved: %d)" % [mana_regen, int(current_mana), max_mana, maintained_mana])
		# Arcane Ward: convert each regen tick into armor equal to half INT. Raw
		# armor (like the flash sidestep) — block bonuses don't apply.
		if keystone_int_regen_armor:
			var ward := floori(intelligence / 2.0)
			if ward > 0:
				current_armor += ward
				armor_changed.emit(current_armor)
				armor_gained.emit(ward)
				print("[STATS] Arcane Ward: +%d armor (%d total)" % [ward, current_armor])

## Called once per tempo cycle (every 5 global tempo). Handles armor decay and misc upkeep.
func process_turn(debuff_mgr = null, buff_mgr = null) -> void:
	# Armor decay (check Fortify). The unerring shell decays first — it is
	# the part that grows back — then regular armor takes the remainder.
	if get_total_armor() > 0:
		var should_decay = true
		if buff_mgr and buff_mgr.should_ignore_armor_decay():
			should_decay = false
			print("[STATS] Fortify prevents armor decay")

		if should_decay:
			var decay = armor_decay_per_cycle
			if inventory and inventory.has_passive_effect("stalwart"):
				decay = max(0, decay - 1)
				print("[STATS] Stalwart reduces armor decay by 1")
			if debuff_mgr:
				decay = debuff_mgr.process_armor_decay(decay)
			decay -= _spend_unerring(decay)
			current_armor = max(0, current_armor - decay)
			armor_changed.emit(current_armor)

	# Temp health expiry
	if current_temp_health > 0 and temp_health_tempo_remaining > 0:
		temp_health_tempo_remaining -= 5
		if temp_health_tempo_remaining <= 0:
			var old_pct := get_health_percent()
			current_temp_health = 0
			temp_health_tempo_remaining = 0
			print("[STATS] Temp HP expired")
			health_changed.emit(current_health, max_health)  # the HUD's pink part goes
			if _crossed_threshold(old_pct, get_health_percent()):
				recalculate_derived_stats()

	# Tick healing boost
	if healing_boost_tempo > 0:
		healing_boost_tempo -= 5
		if healing_boost_tempo <= 0:
			healing_boost_percent = 0.0
			print("[STATS] Healing boost expired")

	# Blind ticks per raw tempo in advance_status_tempo, not here.

	recalculate_derived_stats()

## Timed status flags that count RAW tempo — called on every tempo advance
## (any amount), so durations not divisible by 5 work.
func advance_status_tempo(amount: int) -> void:
	if amount <= 0:
		return
	if blind_tempo > 0:
		blind_tempo -= amount
		if blind_tempo <= 0:
			blind_tempo = 0
			is_blinded = false
			print("[STATS] Blind wore off")

#endregion
#region RESOURCE MANAGEMENT
# ============================================
# RESOURCE MANAGEMENT
# ============================================

func get_damage_resistance(damage_type: int) -> float:
	## Percent reduction (0..100) this character has against `damage_type`.
	return float(damage_resistances.get(damage_type, 0.0))

## Health the latest hit actually took (after armor, wards, resistances): 0
## when it was all absorbed. The "drop below X% health" triggers (Tight Rope,
## Preemptive Answer, Feed into the Pain) judge the crossing by it.
var last_health_lost: int = 0

func take_damage(amount: int, debuff_mgr = null, buff_mgr = null, damage_type: int = DamageTypes.Type.PHYSICAL) -> void:
	last_health_lost = 0
	# Marvolo Gaunt: nothing touches you while the ring's grace holds.
	if invulnerable_tempo > 0:
		print("[STATS] Invulnerable — %d damage ignored" % amount)
		return
	# Friendship: split incoming damage 50/50 (pre-modifier). The partner takes
	# its half through its own debuff/buff managers; we keep the remainder.
	if friendship_partner and not _friendship_echo and amount > 1:
		_friendship_echo = true
		friendship_partner._friendship_echo = true
		var partner_half := amount / 2
		amount = amount - partner_half
		friendship_partner.take_damage(partner_half, friendship_partner_debuff, friendship_partner_buff)
		_friendship_echo = false
		friendship_partner._friendship_echo = false

	# Shield of Growth grows by the damage the hit does to you — read before
	# Mind over Matter turns part of it into mana.
	var growth_amount := amount

	# Mind over Matter (Presence of Mind): the armed hit is halved and what is
	# left is paid out of the mana pool, point for point. Mana that can't cover
	# it lets the remainder through the normal pipeline — the ward is spent
	# either way.
	if pending_mana_ward and amount > 0:
		var ward_incoming := amount
		pending_mana_ward = false
		amount = amount - floori(amount * 0.5)
		var ward_paid: int = mini(amount, floori(current_mana))
		if ward_paid > 0:
			_spend_temp_mana_first(ward_paid)
			amount -= ward_paid
		print("[STATS] Mind over Matter: %d damage paid in mana, %d left over" % [ward_paid, amount])
		if amount <= 0:
			# The blow still landed as far as reaction cards are concerned.
			_grow_shield_of_growth(growth_amount, buff_mgr)
			damage_taken.emit(ward_incoming)
			return

	var remaining = amount

	# Stone Skin: 1%..11.5% (rank-scaled) damage resistance against Fire, Physical, and Lightning only.
	if has_skill_tree_passive("stone_skin") and damage_type in [DamageTypes.Type.PHYSICAL, DamageTypes.Type.FIRE, DamageTypes.Type.LIGHTNING]:
		var ss_resist: float = PassiveScaling.value("stone_skin", "resist", get_passive_level("stone_skin"))
		remaining = floori(remaining * (1.0 - ss_resist / 100.0))

	# Per-type resistance (e.g. elemental resists once cards start tagging types).
	# Guardian Greaves' aura adds transient physical resist on top.
	var type_resist = get_damage_resistance(damage_type)
	if damage_type == DamageTypes.Type.PHYSICAL:
		type_resist += aura_physical_resist
		# Smithed Excellence: extra physical resist while you have block up.
		if current_armor > 0 and equipment_block_physical_resist > 0.0:
			type_resist += equipment_block_physical_resist
	type_resist -= burn_resist_drop  # Burn: every resistance lowered; below 0 the hit lands harder
	if type_resist != 0.0:
		remaining = floori(remaining * (100.0 - minf(type_resist, 100.0)) / 100.0)

	# Flat all-damage resistance from the sphere grid ("Resist +X%") plus any
	# equipment resistance (e.g. Thick Steel Helm): percent reduction on all damage.
	var flat_resist := sphere_bonus_resistance + equipment_resistance_bonus
	# Divine Resistance: +X% all-type resist per full step of missing health.
	if equipment_resist_per_missing10 > 0.0:
		var resist_step: int = maxi(1, equipment_resist_missing_step)
		flat_resist += equipment_resist_per_missing10 * int((1.0 - get_health_percent()) * 100.0 / resist_step)
	if flat_resist > 0.0:
		remaining = floori(remaining * (1.0 - minf(flat_resist, 90.0) / 100.0))

	# Shields (Buckler, Vanguard): a flat bite taken out of every hit, applied
	# after the percentage resists so it is worth the most against chip damage.
	if equipment_flat_damage_reduction > 0 and remaining > 0:
		remaining = maxi(0, remaining - equipment_flat_damage_reduction)

	# Cover: a defender within 2 squares (you included) soaks the hit by
	# their hand size, before armor ever sees it.
	remaining = PlayerStats.apply_cover(self, remaining)

	# Iron Bastion: chance to shrug off part of the hit.
	if damage_proc_reduction_chance > 0.0 and remaining > 0 and randf() < damage_proc_reduction_chance:
		remaining = floori(remaining * (1.0 - damage_proc_reduction_percent / 100.0))
		print("[STATS] Iron Bastion! Incoming damage reduced %d%%" % int(damage_proc_reduction_percent))

	# Apply Vulnerable modifier from debuffs
	if debuff_mgr:
		remaining = debuff_mgr.modify_incoming_damage(remaining)

	# Apply Brace and Resilient from buffs (Resilient may be type-gated, e.g. Harden)
	if buff_mgr:
		remaining = buff_mgr.calculate_damage_reduction(remaining, damage_type)

	# Fallen's Wrath: every damage instance stokes the counter, and holding
	# 10+ Wrath means every hit lands half again as hard. Applied before
	# armor so the risk is real.
	if remaining > 0 and inventory and "equipped_weapons" in inventory:
		for fw_w in inventory.equipped_weapons:
			if fw_w and fw_w.wrath_weapon:
				fw_w.wrath = mini(30, fw_w.wrath + 1)
				if fw_w.wrath >= 10:
					remaining = floori(remaining * 1.5)
					print("[STATS] Fallen's Wrath: 10+ Wrath — the hit lands 50%% harder")
				break

	# Vined Encasing (Briarhide Plate): thorns shed value equal to damage received.
	if buff_mgr and remaining > 0 and buff_mgr.has_method("decay_thorns_by_damage"):
		buff_mgr.decay_thorns_by_damage(remaining)

	# Supernova Cuirass: while it has stack room, the plate drinks part of the
	# hit — damage_bank_percent is absorbed into the cuirass (fuel for
	# Detonova) and damage_bank_mitigate_percent simply vanishes.
	if remaining > 0 and inventory and "equipped_chests" in inventory:
		for sn_chest in inventory.equipped_chests:
			if sn_chest and sn_chest.damage_bank_percent > 0.0 \
					and sn_chest.banked_stacks < sn_chest.damage_bank_max_stacks:
				var sn_absorbed: float = remaining * sn_chest.damage_bank_percent / 100.0
				var sn_cut: int = floori(remaining * (sn_chest.damage_bank_percent + sn_chest.damage_bank_mitigate_percent) / 100.0)
				sn_chest.banked_damage += sn_absorbed
				sn_chest.banked_stacks += 1
				remaining -= sn_cut
				print("[STATS] %s absorbed %.1f (%d/%d stacks), hit reduced by %d" % [sn_chest.item_name,
					sn_absorbed, sn_chest.banked_stacks, sn_chest.damage_bank_max_stacks, sn_cut])

	# Default absorption order: Armor -> temp HP -> HP. Armor is always the
	# first line of defense; items, nodes, enemies, or cards may manipulate
	# this later, but this is the baseline.
	# The unerring shell takes the hit first, then regular armor.
	if get_total_armor() > 0 and remaining > 0:
		var armor_before := get_total_armor()
		var armor_broke := false
		remaining -= _spend_unerring(remaining)
		if remaining <= 0:
			print("[STATS] Unerring armor absorbed the hit. Armor: %d (+%d unerring)" % [current_armor, unerring_armor])
			# Return Cut: the whole hit was eaten by armor.
			attack_fully_blocked.emit()
		elif current_armor >= remaining:
			current_armor -= remaining
			remaining = 0
			print("[STATS] Armor absorbed damage. Armor: %d" % current_armor)
			# Return Cut: the whole hit was eaten by armor.
			attack_fully_blocked.emit()
		else:
			remaining -= current_armor
			current_armor = 0
			print("[STATS] Armor broke! %d damage passes through" % remaining)
			# The armor is gone either way; whether that is an Exposed (and
			# sets off what reacts to one) is the cooldown's call.
			armor_broke = try_expose()
			# Reverberate Regrowth reads what the breaking hit actually ate —
			# on every break, Exposed or not ("when your armor is broken through").
			last_exposed_armor = armor_before
			armor_broken_through.emit()

		# Hallowed Trunk: bank the armor THIS hit removed. Computed before the
		# armor_broken reaction below, whose fresh armor (Briarhide/Adimantium)
		# would otherwise corrupt the delta.
		if equipment_armor_loss_regen_threshold > 0 and buff_mgr:
			_armor_loss_accum += armor_before - get_total_armor()
			while _armor_loss_accum >= equipment_armor_loss_regen_threshold:
				_armor_loss_accum -= equipment_armor_loss_regen_threshold
				buff_mgr.apply_buff(Buff.create_regen(1, 15, "Hallowed Trunk"))

		if armor_broke:
			# Exposed: the one event every on-expose consumer hangs off
			# (Briarhide / Adimantium, on_exposed reactions — see
			# main._on_player_armor_broken). The reaction
			# armor arrives AFTER this hit resolves.
			armor_broken.emit()

		armor_changed.emit(current_armor)

	# Temp health absorbs what gets past armor
	if current_temp_health > 0 and remaining > 0:
		if current_temp_health >= remaining:
			current_temp_health -= remaining
			remaining = 0
			print("[STATS] Temp HP absorbed damage. Temp HP: %d" % current_temp_health)
		else:
			remaining -= current_temp_health
			current_temp_health = 0
			print("[STATS] Temp HP broke! %d damage passes through" % remaining)
		health_changed.emit(current_health, max_health)  # the HUD's pink part shrinks

	# Arcane Blood: mana soaks half of what would hit health (health keeps the
	# odd point) at the standing 10-mana-per-1-damage exchange rate. If mana
	# can't cover its share, health takes the leftover — so death still only
	# comes from HP reaching 0.
	if keystone_mana_blood and remaining > 1 and current_mana > 0:
		var mana_share := mini(remaining / 2, floori(current_mana / 10.0))
		if mana_share > 0:
			_drain_mana_as_health(mana_share * 10)
			remaining -= mana_share

	if remaining > 0:
		# Hallowed Trunk Lv3: health lost also banks toward regen stacks.
		if equipment_armor_loss_regen_threshold > 0 and equipment_regen_include_health and buff_mgr:
			_health_loss_accum += remaining
			while _health_loss_accum >= equipment_armor_loss_regen_threshold:
				_health_loss_accum -= equipment_armor_loss_regen_threshold
				buff_mgr.apply_buff(Buff.create_regen(1, 15, "Hallowed Trunk"))
		var old_pct := get_health_percent()
		last_health_lost = mini(remaining, current_health)
		current_health = max(0, current_health - remaining)
		health_changed.emit(current_health, max_health)
		health_damage_taken.emit(remaining)

		if _crossed_threshold(old_pct, get_health_percent()):
			recalculate_derived_stats()

	# Shield of Growth: while the buff holds, all damage done to you grows your
	# armor by the same amount (the armor lands AFTER the hit resolves).
	_grow_shield_of_growth(growth_amount, buff_mgr)

	# Emit damage_taken for reaction card triggers
	damage_taken.emit(amount)

	# Whispers of the Flock: Shepherd's Mark prevents lethal damage
	# When triggered, the marked target survives but the CASTER takes 8 damage
	if current_health <= 0 and st_whispers_active:
		var wf_armor: int = _whispers_scaled("armor")
		current_health = 1
		add_armor(wf_armor)
		st_whispers_active = false
		st_whispers_tempo = 0
		# (The cooldown began when the mark card was granted.)
		health_changed.emit(current_health, max_health)
		_pay_whispers_cost()
		shepherds_mark_triggered.emit()
		print("[STATS] Shepherd's Mark triggered! Survived at 1 HP + %d armor." % wf_armor)

	# Marvolo Gaunt: a lethal blow leaves you at 1 instead. Deliberately AFTER
	# Shepherd's Mark, so the mark wins the race and the ring's 50-tempo
	# cooldown isn't burned when the mark would have saved you anyway.
	_try_marvolo_save()

	if current_health <= 0:
		died.emit()

	# Blood Libation: gain a Sanguine stack whenever Jeremy takes damage.
	if has_skill_tree_passive("blood_libation"):
		sanguine_stacks = min(5, sanguine_stacks + 1)

## Shield of Growth: "all damage done to you increases your armor count" —
## every hit through take_damage, DoT ticks included: a hit that came without
## a buff manager reads this player's own.
func _grow_shield_of_growth(amount: int, buff_mgr = null) -> void:
	var sog_mgr = buff_mgr if buff_mgr else own_buff_manager
	if amount <= 0 or sog_mgr == null or not is_instance_valid(sog_mgr):
		return
	if sog_mgr.get_buff(Buff.BuffType.SHIELD_OF_GROWTH):
		add_armor(amount)
		print("[STATS] Shield of Growth: +%d armor from the hit" % amount)

## Marvolo Gaunt: if lethal damage just landed and the ring is equipped and
## off cooldown, survive at 1 HP, become untouchable for 3 tempo, and heal 25.
## The ring then misunderstands: main applies the purgeable 25-damage-in-7
## debuff off the marvolo_triggered signal (the debuff manager isn't
## reachable from here).
func _try_marvolo_save() -> void:
	if current_health > 0 or inventory == null:
		return
	for r in inventory.equipped_rings:
		if r != null and r.item_name == "Marvolo Gaunt" and int(r.ring_counters.get("cd", 0)) <= 0:
			r.ring_counters["cd"] = 50  # tempo
			current_health = 1
			invulnerable_tempo = 3
			health_changed.emit(current_health, max_health)
			heal(25)
			marvolo_triggered.emit()
			print("[STATS] Marvolo Gaunt: saved at 1 HP — invulnerable 3 tempo, healed 25. The ring misunderstands.")
			return

## The Precious: enter shadow form. Halves the max mana pool (restored on
## exit) and grants 10 brain + 10 flash points that may exceed their caps.
func enter_shadow_form(global_tempo_now: int) -> void:
	if shadow_form_tempo > 0:
		return
	shadow_form_tempo = 10
	shadow_form_entered_at = global_tempo_now
	_shadow_mana_stash = max_mana - floori(max_mana / 2.0)
	max_mana -= _shadow_mana_stash
	current_mana = min(current_mana, max_mana)
	mana_changed.emit(current_mana, max_mana)
	# Deliberately uncapped — the shadow gives generously, beyond the maxima.
	current_brain_points += 10
	brain_points_changed.emit(current_brain_points, get_max_brain_points())
	current_flash_points += 10
	flash_points_changed.emit(current_flash_points, get_max_flash_points())
	stats_updated.emit()
	print("[STATS] Shadow form: mana halved (-%d), +10 brain, +10 flash." % _shadow_mana_stash)

func exit_shadow_form() -> void:
	if shadow_form_tempo <= 0 and _shadow_mana_stash == 0:
		return
	shadow_form_tempo = 0
	max_mana += _shadow_mana_stash
	_shadow_mana_stash = 0
	mana_changed.emit(current_mana, max_mana)
	stats_updated.emit()
	shadow_form_ended.emit()
	print("[STATS] Shadow form ends — the world sharpens back.")

## Whispers of the Flock rank-scaled values, read from the CASTER's rank —
## the mark can sit on an ally who doesn't own the passive.
func _whispers_scaled(key: String) -> int:
	var caster = st_whispers_caster if st_whispers_caster else self
	return int(PassiveScaling.value("whispers_of_the_flock", key, caster.get_passive_level("whispers_of_the_flock")))

func _pay_whispers_cost() -> void:
	## The 8-HP cost of a triggered Shepherd's Mark goes to whoever cast it.
	## A self-cast mark can't re-kill the survivor it just saved — it costs
	## HP down to a floor of 1 instead.
	var caster = st_whispers_caster
	st_whispers_caster = null
	if caster != null and caster != self:
		caster.take_direct_damage(8)
		print("[STATS] Shepherd's Mark cost: caster takes 8 damage.")
	else:
		current_health = max(1, current_health - 8)
		health_changed.emit(current_health, max_health)
		print("[STATS] Shepherd's Mark cost: 8 HP (non-lethal, self-cast).")

func take_direct_damage(amount: int) -> void:
	## Deal damage directly to HP, bypassing armor entirely. Deliberately NOT
	## blocked by Marvolo's invulnerability: this path carries self-paid costs
	## (card health costs, the Bow of Arash's life half, Shepherd's cost, the
	## Misunderstanding itself) — the ring's grace stops enemies, not bills.
	if amount <= 0:
		return
	var old_pct := get_health_percent()
	last_health_lost = mini(amount, current_health)
	current_health = max(0, current_health - amount)
	health_changed.emit(current_health, max_health)
	health_damage_taken.emit(amount)
	if _crossed_threshold(old_pct, get_health_percent()):
		recalculate_derived_stats()
	damage_taken.emit(amount)

	# Whispers of the Flock: Shepherd's Mark prevents lethal damage (direct damage too)
	# When triggered, the marked target survives but the CASTER takes 8 damage
	if current_health <= 0 and st_whispers_active:
		var wf_armor: int = _whispers_scaled("armor")
		current_health = 1
		add_armor(wf_armor)
		st_whispers_active = false
		st_whispers_tempo = 0
		# (The cooldown began when the mark card was granted.)
		health_changed.emit(current_health, max_health)
		_pay_whispers_cost()
		shepherds_mark_triggered.emit()
		print("[STATS] Shepherd's Mark triggered! Survived at 1 HP + %d armor." % wf_armor)

	# Marvolo Gaunt: the same lethal save guards the direct-damage path (a
	# save on only one of the two paths would be a real hole).
	_try_marvolo_save()

	if current_health <= 0:
		died.emit()

	# Blood Libation: gain a Sanguine stack whenever Jeremy takes damage (its own
	# 10-HP burst is applied directly in heal(), so it never reaches here).
	if has_skill_tree_passive("blood_libation"):
		sanguine_stacks = min(5, sanguine_stacks + 1)

func _crossed_threshold(old_pct: float, new_pct: float) -> bool:
	var thresholds := [0.8, 0.6, 0.4, 0.1]
	for t in thresholds:
		if old_pct > t and new_pct <= t:
			return true
		if old_pct <= t and new_pct > t:
			return true
	return false

func _curse_of_the_living_active() -> bool:
	## True while the Coffin Lid's Curse of the Living is being maintained.
	if inventory == null or not ("deck_manager" in inventory) or inventory.deck_manager == null:
		return false
	var dm = inventory.deck_manager
	if not dm.has_method("get_maintained_cards"):
		return false
	for mc in dm.get_maintained_cards():
		if mc and mc.card_id == "curse_of_the_living":
			return true
	return false

## Blood Libation, PERFORMER side: Sanguine stacks boost every heal this
## character performs (+1..15 per stack, rank-scaled). At 5 stacks the heal
## doubles, the stacks are consumed, and the performer takes 10 non-lethal
## damage FIRST — the boosted heal lands after. Ally-targeted heals boost
## ONCE at the call site via this helper, then pass sanguine_applied=true
## into heal() so a caster healing themself in the same sweep isn't boosted
## twice.
func boost_performed_heal(amount: int) -> int:
	if amount <= 0 or sanguine_stacks <= 0 or not has_skill_tree_passive("blood_libation"):
		return amount
	var bl_per_stack: int = PassiveScaling.value("blood_libation", "heal_per_stack", get_passive_level("blood_libation"))
	amount += sanguine_stacks * bl_per_stack
	if sanguine_stacks >= 5:
		amount *= 2
		sanguine_stacks = 0
		current_health = max(1, current_health - 10)
		health_changed.emit(current_health, max_health)
		print("[STATS] Blood Libation burst! Took 10 non-lethal, heal doubled.")
	return amount

func heal(amount: int, from_ally: bool = false, sanguine_applied: bool = false) -> void:
	# A heal that arrives through an ally's card counts as an ally heal
	# whatever the executor passed.
	if _ally_cast:
		from_ally = true
	# Solemn Independence: block ally healing from any source while active
	if from_ally and solemn_active:
		return
	# Poisoned Blood (PlayerStats.heal_to_damage, armed by the heal card's
	# execute): the healing lands as damage on whoever it was meant for.
	if harnessed_mult > 1.0 and amount > 0:
		amount = floori(amount * harnessed_mult)
	if heal_to_damage and amount > 0:
		var poisoned: int = get_effective_heal_amount(amount)
		print("[STATS] Poisoned Blood: %d healing becomes damage" % poisoned)
		take_damage(poisoned)
		return
	# Friendship: the partner receives the same base heal (their modifiers apply).
	if friendship_partner and not _friendship_echo and amount > 0:
		_friendship_echo = true
		friendship_partner._friendship_echo = true
		friendship_partner.heal(amount, true)  # the echo comes from an ally (Solemn refuses it)
		_friendship_echo = false
		friendship_partner._friendship_echo = false
	# Blood Libation boosts healing this character PERFORMS: self-performed
	# heals are boosted here; heals received FROM allies never use the
	# receiver's own stacks (the caster's stacks are applied at the call site).
	if not from_ally and not sanguine_applied:
		amount = boost_performed_heal(amount)
	elif from_ally and not sanguine_applied and ally_heal_caster != null and ally_heal_caster != self:
		amount = ally_heal_caster.boost_performed_heal(amount)  # the performer's Blood Libation
	# Curse of the Living (Coffin Lid, maintained): the dead take half of
	# everything you are given and pass half of the rest to your allies. The
	# share is emitted for main to deliver — allies aren't reachable from here.
	var curse_share := 0
	if amount > 0 and _curse_of_the_living_active():
		var kept: int = amount - floori(amount / 2.0)
		curse_share = ceili(kept / 2.0)
		amount = kept
		print("[STATS] Curse of the Living: heal halved to %d, %d to each ally" % [kept, curse_share])
	var boosted_amount := get_effective_heal_amount(amount)
	# Poison: a quarter of every heal is lost.
	if poison_heal_cut > 0.0 and boosted_amount > 0:
		boosted_amount = floori(boosted_amount * (1.0 - poison_heal_cut))
	var old_health_pct := get_health_percent()

	# (Blood Libation's 5-stack burst damage resolves inside
	# boost_performed_heal, BEFORE the boosted heal lands — on the performer.)

	var old_health := current_health
	current_health += boosted_amount
	current_health = min(current_health, max_health)
	var actual_heal := current_health - old_health
	health_changed.emit(current_health, max_health)
	last_heal_from_ally = from_ally
	if actual_heal > 0:
		healed.emit(actual_heal)

	if curse_share > 0:
		curse_of_the_living_shared.emit(curse_share)

	var new_health_pct := get_health_percent()
	print("[STATS] Healed %d (base %d)! Health: %d/%d" % [actual_heal, amount, current_health, max_health])
	
	# Check if we crossed a determination threshold (healing can restore stats)
	if _crossed_threshold(old_health_pct, new_health_pct):
		var mod := get_determination_modifier()
		print("[STATS] Determination threshold crossed! Modifier: %.0f%%" % (mod * 100))
		recalculate_derived_stats()
		stats_updated.emit()

	if actual_heal > 0 and inventory:
		# Ring counters (Heal Stone, Nibelung) count ACTUAL heals only —
		# regen ticks and lifesteal pass 0 so the trigger still fires but the
		# counters stand still.
		inventory.on_healed(0 if _passive_heal else actual_heal)

func apply_life_steal(amount: int) -> void:
	## Single funnel for all life-steal healing (buff, skill-tree passive, sphere
	## bonus). With the Sanguine Barrier keystone, stolen life becomes temporary
	## HP instead of a heal — uncapped by missing health, but it expires.
	if amount <= 0:
		return
	if keystone_lifesteal_temp_hp:
		add_temp_health(amount, CONVERSION_TEMP_HP_TEMPO)
		print("[STATS] Sanguine Barrier: %d life steal became temp HP" % amount)
	else:
		# Lifesteal is not an "actual heal" — ring heal counters skip it.
		_passive_heal = true
		heal(amount)
		_passive_heal = false

func add_armor(amount: int) -> void:
	if harnessed_mult > 1.0 and amount > 0:
		amount = floori(amount * harnessed_mult)
	var total = amount + enchantment_block_bonus + sphere_bonus_block
	# Thick Steel / Earth Book: the resolving card's first armor grant carries
	# the equipment bonus, whatever the card's type and whichever executor granted it.
	if defense_card_bonus_pending and amount > 0:
		defense_card_bonus_pending = false
		total = maxi(0, total + get_defense_card_block())
	# Living Bulwark: the full armor gain (bonuses included) becomes temp HP.
	# Armor-gain hooks (overhead icon, on_armor_gained item procs) don't fire —
	# no armor was actually gained.
	if keystone_armor_temp_hp:
		if total > 0:
			add_temp_health(total, CONVERSION_TEMP_HP_TEMPO)
			print("[STATS] Living Bulwark: %d armor became temp HP" % total)
		return
	current_armor += total
	armor_changed.emit(current_armor)
	if total > 0:
		armor_gained.emit(total)
	var bonus := enchantment_block_bonus + sphere_bonus_block
	if bonus > 0:
		print("[STATS] Gained %d armor (+%d bonus)! Armor: %d" % [amount, bonus, current_armor])
	else:
		print("[STATS] Gained %d armor! Armor: %d" % [total, current_armor])
	if inventory:
		inventory.on_armor_gained(total)

func add_armor_with_bolster(amount: int, buff_mgr = null) -> void:
	var total = amount + enchantment_block_bonus + sphere_bonus_block
	if buff_mgr:
		total += buff_mgr.consume_bolster()
	# Living Bulwark: converted to temp HP (see add_armor).
	if keystone_armor_temp_hp:
		if total > 0:
			add_temp_health(total, CONVERSION_TEMP_HP_TEMPO)
			print("[STATS] Living Bulwark: %d armor became temp HP" % total)
		return
	current_armor += total
	armor_changed.emit(current_armor)
	if total > 0:
		armor_gained.emit(total)
	print("[STATS] Gained %d armor (incl. bolster/enchantment)! Armor: %d" % [total, current_armor])
	if inventory:
		inventory.on_armor_gained(total)

func add_temp_health(amount: int, duration_tempo: int) -> void:
	var old_pct := get_health_percent()
	current_temp_health += amount
	temp_health_tempo_remaining = max(temp_health_tempo_remaining, duration_tempo)
	print("[STATS] Gained %d temp HP (duration: %d tempo)! Temp HP: %d" % [amount, duration_tempo, current_temp_health])
	# The HUD draws temp HP on the health bar: tell it (nothing else changed
	# health, so nothing announced it before and the bar never showed it).
	health_changed.emit(current_health, max_health)
	if _crossed_threshold(old_pct, get_health_percent()):
		recalculate_derived_stats()

## Bouncing Shield (Steve Rodgers): mana granted ON TOP of the pool, exactly
## as temp health sits on top of health. It lifts the available ceiling too, so
## a maintained card stops squeezing you while the temp mana lasts.
func add_temp_mana(amount: int, duration_tempo: int) -> void:
	if amount <= 0:
		return
	current_temp_mana += amount
	temp_mana_tempo_remaining = maxi(temp_mana_tempo_remaining, duration_tempo)
	current_mana += amount
	mana_changed.emit(current_mana, max_mana)
	mana_gained.emit(amount, false)
	print("[STATS] Gained %d temporary mana for %d tempo (pool: %d/%d)" % [amount, duration_tempo, int(current_mana), get_available_max_mana()])

func _spend_temp_mana_first(amount: int) -> void:
	## Drain the temp pool before the real one — temp mana is the volatile
	## half, so it should be what a cost eats first.
	var from_temp: int = mini(current_temp_mana, amount)
	current_temp_mana -= from_temp
	current_mana = maxf(0.0, current_mana - amount)
	mana_changed.emit(current_mana, max_mana)
	if current_mana <= 0 and maintained_mana > 0:
		_break_maintained_cards()

func _expire_temp_mana() -> void:
	if current_temp_mana <= 0:
		return
	print("[STATS] Temporary mana expired (-%d)" % current_temp_mana)
	current_temp_mana = 0
	temp_mana_tempo_remaining = 0
	current_mana = minf(current_mana, float(get_available_max_mana()))
	mana_changed.emit(current_mana, max_mana)

## Total lifesteal percent from gear, including the Coffin Lid's below-half
## bonus. Sphere-grid lifesteal and per-card riders are added by the caller.
func get_equipment_lifesteal() -> float:
	var pct := equipment_lifesteal_bonus
	if equipment_low_health_lifesteal > 0.0 and get_health_percent() < 0.5:
		pct += equipment_low_health_lifesteal
	return pct

func spend_mana(amount: int) -> bool:
	if current_mana >= amount:
		_spend_temp_mana_first(amount)
		if amount > 0:
			mana_spent.emit(amount)
		return true
	return false

func refund_action_cost(mana_amount: int, health_amount: int = 0) -> void:
	## Voluntary action cancel: give back exactly what the play spent — raw
	## amounts, no healing/regen bonuses, capped at the maxima. Health covers
	## plays paid with Demonic Rage.
	if mana_amount > 0:
		current_mana = minf(current_mana + mana_amount, float(get_available_max_mana()))
		mana_changed.emit(current_mana, max_mana)
	if health_amount > 0:
		current_health = mini(current_health + health_amount, max_health)
		health_changed.emit(current_health, max_health)

func _drain_mana_as_health(amount: int) -> void:
	## Arcane Blood: mana absorbing damage. Mirrors spend_mana's bookkeeping —
	## including breaking maintained cards when the pool hits 0.
	current_mana = max(0.0, current_mana - amount)
	mana_changed.emit(current_mana, max_mana)
	print("[STATS] Arcane Blood: mana absorbed %d damage (mana: %d/%d)" % [amount, int(current_mana), max_mana])
	if current_mana <= 0 and maintained_mana > 0:
		_break_maintained_cards()

func has_mana(amount: int) -> bool:
	return current_mana >= amount

func gain_mana(amount: int) -> void:
	current_mana = min(current_mana + amount, get_available_max_mana())
	mana_changed.emit(current_mana, max_mana)
	mana_gained.emit(amount, false)
	print("[STATS] Gained %d mana! Mana: %d/%d (reserved: %d)" % [amount, int(current_mana), max_mana, maintained_mana])

#endregion
#region MAINTAIN SYSTEM (Power Cards)
# ============================================
# MAINTAIN SYSTEM (Power Cards)
# ============================================

func get_available_max_mana() -> int:
	## Max mana minus mana reserved by maintained cards and the share Soul
	## Mourning holds back, plus any temporary mana — which deliberately
	## eclipses the maximum while it lasts.
	return max(0, max_mana - maintained_mana - get_soul_mourning_mana_lock()) + current_temp_mana

func reserve_mana(amount: int) -> void:
	## Reserve mana for a maintained card
	maintained_mana += amount
	# Cap current mana to new available max
	current_mana = min(current_mana, get_available_max_mana())
	mana_changed.emit(current_mana, max_mana)
	print("[STATS] Reserved %d mana for maintain. Available max: %d/%d" % [amount, get_available_max_mana(), max_mana])

func release_mana(amount: int) -> void:
	## Release reserved mana when a maintained card is discarded
	maintained_mana = max(0, maintained_mana - amount)
	mana_changed.emit(current_mana, max_mana)
	print("[STATS] Released %d maintained mana. Available max: %d/%d" % [amount, get_available_max_mana(), max_mana])

func _break_maintained_cards() -> void:
	## Called when current mana hits 0 - all maintained cards lose their effect
	print("[STATS] Mana hit 0! All maintained cards are broken!")
	maintained_mana = 0
	maintained_cards_broken.emit()

#endregion
#region EMPOWER SYSTEM
# ============================================
# EMPOWER SYSTEM
# ============================================

func apply_empower(card_count: int) -> void:
	empowered_cards_remaining = card_count
	print("[STATS] Empowered! Next %d cards buffed" % card_count)

func consume_empower() -> bool:
	if empowered_cards_remaining > 0:
		empowered_cards_remaining -= 1
		print("[STATS] Empower consumed. %d remaining" % empowered_cards_remaining)
		return true
	return false

func is_empowered() -> bool:
	return empowered_cards_remaining > 0

#endregion
#region EQUIPMENT SUPPORT
# ============================================
# EQUIPMENT SUPPORT
# ============================================

func add_base_stat(stat_name: String, amount: int) -> void:
	# Used by items to modify base stats
	match stat_name:
		"strength": base_strength += amount
		"dexterity": base_dexterity += amount
		"intelligence": base_intelligence += amount
		"wisdom": base_wisdom += amount
		"agility": base_agility += amount
		"determination": determination += amount
	recalculate_derived_stats()

func apply_sphere_grid_stat(stat_name: String, amount: int) -> void:
	## Applies a stat bonus from an unlocked sphere grid node.
	var flash_before := get_max_flash_points()
	var brain_before := get_max_brain_points()
	match stat_name:
		"strength":
			sphere_bonus_strength += amount
			base_strength += amount
		"dexterity":
			sphere_bonus_dexterity += amount
			base_dexterity += amount
		"intelligence":
			sphere_bonus_intelligence += amount
			base_intelligence += amount
		"wisdom":
			sphere_bonus_wisdom += amount
			base_wisdom += amount
		"agility":
			sphere_bonus_agility += amount
			base_agility += amount
		"determination":
			sphere_bonus_determination += amount
			determination += amount
	recalculate_derived_stats()
	_grant_action_points_gained(flash_before, brain_before)
	stats_updated.emit()
	print("[STATS] Sphere grid bonus: %s +%d" % [stat_name, amount])

func apply_sphere_grid_health(amount: int) -> void:
	## Increases max health from a sphere grid node.
	sphere_bonus_health += amount
	max_health += amount
	current_health += amount  # Also heal the gained amount
	health_changed.emit(current_health, max_health)
	print("[STATS] Sphere grid: Max HP +%d (now %d)" % [amount, max_health])

func apply_sphere_grid_mana(amount: int) -> void:
	## Increases max mana from a sphere grid node.
	sphere_bonus_mana += amount
	max_mana += amount
	current_mana = min(current_mana + amount, get_available_max_mana())
	mana_changed.emit(current_mana, max_mana)
	print("[STATS] Sphere grid: Max Mana +%d (now %d)" % [amount, max_mana])

func apply_sphere_grid_combat_bonus(label: String, _description: String) -> void:
	## Applies a neutral combat bonus from a sphere grid node.
	## Parses labels like "Block +2", "Thorns +1", "Damage +3", "Heal +2", "Crit +5%", "Armor +3",
	## "Regen +1", "Arm/Cyc +1", "Life Steal +3%", "Resist +3%", "Range +1",
	## "Vuln Amp +25%", "Weaken Amp +25%", "Haste Amp +1", "Keen Amp +10%",
	## "Brace Amp +10%", "Blessed Draw +1", "Blessed Amp +1", "Strength Amp +5",
	## "Bolster Amp +5", "Cleanse Amp +1", "Resil Amp +10%", and the debuff amps
	## "Bleed/Stun/Disarm/Silence/Burn/Shock/Slow/Root Amp +N", "Poison Amp +5",
	## "Curse Amp +10%", "Curse Pain +10%", "Shatter +5"
	var regex := RegEx.new()
	regex.compile("(.+?)\\s*\\+(\\d+)")
	var result := regex.search(label)
	if not result:
		return
	var bonus_type := result.get_string(1).strip_edges().to_lower()
	var value := int(result.get_string(2))
	match bonus_type:
		"block":
			sphere_bonus_block += value
		"thorns":
			sphere_bonus_thorns += value
		"damage":
			sphere_bonus_damage += value
		"heal":
			sphere_bonus_heal_power += value
		"crit":
			sphere_bonus_crit += float(value)
		"armor":
			sphere_bonus_armor += value
			# Immediately grant the armor
			current_armor += value
			armor_changed.emit(current_armor)
			if value > 0:
				armor_gained.emit(value)
		"regen":
			sphere_bonus_regen += value
		"arm/cyc":
			sphere_bonus_armor_per_cycle += value
		"unerring":
			sphere_bonus_unerring_cap += value
			unerring_changed.emit(unerring_armor, get_unerring_cap())
		"life steal":
			sphere_bonus_life_steal += float(value)
		"resist":
			sphere_bonus_resistance += float(value)
		"range":
			sphere_bonus_range += value
		"vuln amp":
			sphere_vulnerable_amp += float(value)
		"weaken amp":
			sphere_weaken_amp += float(value)
		"haste amp":
			sphere_haste_amp += value
		"keen amp", "enlight amp":
			sphere_keen_amp += float(value)
		"brace amp":
			sphere_brace_amp += value
		"blessed draw":
			sphere_blessed_draw_amp += value
		"blessed amp":
			sphere_blessed_amp += value
		"strength amp":
			sphere_strengthen_amp += value
		"bolster amp":
			sphere_bolster_amp += value
		"cleanse amp":
			sphere_cleanse_amp += value
		"resil amp":
			sphere_resilient_amp += value
		"bleed amp":
			sphere_bleed_amp += value
		"stun amp":
			sphere_stun_amp += value
		"disarm amp":
			sphere_disarm_amp += value
		"silence amp":
			sphere_silence_amp += value
		"burn amp":
			sphere_burn_amp += value
		"poison amp":
			sphere_poison_amp += value
		"curse amp":
			sphere_curse_amp += value
		"curse pain":
			sphere_curse_pain_amp += value
		"shatter":
			sphere_shatter_amp += value
		"shock amp":
			sphere_shock_amp += value
		"slow amp":
			sphere_slow_amp += value
		"root amp":
			sphere_root_amp += value
	stats_updated.emit()
	print("[STATS] Sphere grid combat bonus: %s" % label)

func add_sphere_grid_passive(passive_data: Dictionary) -> void:
	## Registers a passive from an unlocked sphere grid node. A constellation
	## passive (node_id -1) registers once: the same trigger + effect +
	## description is already there after a scene change or a re-apply.
	if int(passive_data.get("node_id", 0)) == -1:
		for p in sphere_grid_passives:
			if int(p.get("node_id", 0)) == -1 and p.get("trigger") == passive_data.get("trigger") \
					and p.get("effect") == passive_data.get("effect") \
					and p.get("description", "") == passive_data.get("description", ""):
				return
	sphere_grid_passives.append(passive_data)
	print("[STATS] Sphere grid passive added: %s → %s" % [passive_data.get("trigger", "?"), passive_data.get("effect", "?")])

func get_sphere_grid_passives_for_trigger(trigger: String) -> Array[Dictionary]:
	## Returns all sphere grid passives that match a given trigger.
	var result: Array[Dictionary] = []
	for passive in sphere_grid_passives:
		if passive.get("trigger", "") == trigger:
			result.append(passive)
	return result

#endregion
#region DEBUG / DISPLAY
# ============================================
# DEBUG / DISPLAY
# ============================================

#endregion
#region EXPERIENCE / LEVELING
# ============================================
# EXPERIENCE / LEVELING
# ============================================

## XP a level costs, per level held: 10 x DungeonManager.WORLD_SCALE. The
## world holds that many times the creatures it did (designer, 2026-12-21:
## bigger areas, a play-through of about 7 hours, "the level reached at the end
## ... the same as it is now"), so each level costs that many times the XP and
## a play-through ends where it always did. Quest XP is scaled the same way
## (QuestManager), so a quest is worth the share of a level it always was.
static func xp_per_level_step() -> int:
	return int(round(10.0 * DungeonManager.WORLD_SCALE))

func get_xp_to_next_level() -> int:
	## XP needed for the NEXT level: one step for level 1→2, two for 2→3, etc.
	return current_level * xp_per_level_step()

func gain_holy_water(amount: int) -> void:
	holy_water += amount
	print("[STATS] +%d Holy Water (now %d)" % [amount, holy_water])

func spend_holy_water(amount: int = 1) -> bool:
	if holy_water < amount:
		return false
	holy_water -= amount
	return true

func gain_gold(amount: int) -> void:
	gold += amount
	print("[STATS] Gained %d gold! (Total: %d)" % [amount, gold])
	# Suit and Tie: obtaining gold heals — any source, Negotiate included.
	if amount > 0 and equipment_gold_gain_heal > 0:
		heal(equipment_gold_gain_heal)

func spend_gold(amount: int) -> bool:
	if gold < amount:
		return false
	gold -= amount
	print("[STATS] Spent %d gold! (Total: %d)" % [amount, gold])
	return true

# Level-gap XP falloff: kills far below the player's level stop paying out.
# Full XP within XP_FALLOFF_GRACE levels of the source; beyond that, XP drops
# XP_FALLOFF_PER_LEVEL per extra level (reaching 0 at grace + ~7 levels over).
const XP_FALLOFF_GRACE: int = 5
const XP_FALLOFF_PER_LEVEL: float = 0.15

func get_xp_multiplier(source_level: int) -> float:
	## Multiplier for XP from a source of the given level (0 = unbanded source,
	## no falloff). Never penalizes fighting above your level.
	if source_level <= 0:
		return 1.0
	var gap := current_level - source_level - XP_FALLOFF_GRACE
	if gap <= 0:
		return 1.0
	return maxf(0.0, 1.0 - XP_FALLOFF_PER_LEVEL * gap)

func apply_xp_boost(percent: int = FOUNTAIN_XP_BOOST_PERCENT, kills: int = FOUNTAIN_XP_BOOST_KILLS) -> void:
	## Fountain blessing: boost incoming XP for the next `kills` kills (refreshes, never stacks).
	xp_boost_percent = maxi(xp_boost_percent, percent)
	xp_boost_kills_remaining = maxi(xp_boost_kills_remaining, kills)

func has_xp_boost() -> bool:
	return xp_boost_kills_remaining > 0 and xp_boost_percent > 0

func gain_xp(amount: int, source_level: int = 0) -> void:
	var mult := get_xp_multiplier(source_level)
	if mult < 1.0:
		var reduced := int(floor(amount * mult))
		print("[STATS] XP reduced %d -> %d (level %d vs enemy level %d)" % [
			amount, reduced, current_level, source_level])
		amount = reduced
	# Fountain blessing: +X% on whatever comes in; each kill burns one charge.
	if has_xp_boost() and amount > 0:
		amount = int(ceil(amount * (1.0 + xp_boost_percent / 100.0)))
		if source_level > 0:
			xp_boost_kills_remaining -= 1
			if xp_boost_kills_remaining <= 0:
				xp_boost_kills_remaining = 0
				xp_boost_percent = 0
				print("[STATS] The fountain's blessing fades.")
	if amount <= 0:
		return
	current_xp += amount
	total_xp += amount
	print("[STATS] Gained %d XP! (%d / %d to level %d)" % [amount, current_xp, get_xp_to_next_level(), current_level + 1])
	xp_changed.emit(current_xp, get_xp_to_next_level())

	# Check for level up (can level multiple times from one XP gain)
	while current_xp >= get_xp_to_next_level():
		_level_up()

func _level_up() -> void:
	current_xp -= get_xp_to_next_level()
	current_level += 1

	# Every level: the health floor rises; stat and passive points bank for
	# allocation from the skill tree screen.
	max_health += HP_PER_LEVEL
	unspent_stat_points += STAT_POINTS_PER_LEVEL
	unspent_passive_points += PASSIVE_POINTS_PER_LEVEL

	# Full health and mana on level up (mana up to what is not held back:
	# maintained cards, Soul Mourning).
	current_health = max_health
	current_mana = get_available_max_mana()
	health_changed.emit(current_health, max_health)
	mana_changed.emit(current_mana, max_mana)

	print("[STATS] *** LEVEL UP! *** Now level %d! +%d max HP, +%d stat points (%d banked). HP and Mana fully restored." % [
		current_level, HP_PER_LEVEL, STAT_POINTS_PER_LEVEL, unspent_stat_points])
	leveled_up.emit(current_level)
	xp_changed.emit(current_xp, get_xp_to_next_level())

#endregion
#region SOUL MOURNING
# ============================================
# SOUL MOURNING
# ============================================
## Dying leaves a Soul Mourning on the tile the hero fell (designer,
## 2026-12-11). Each one holds back 10% of the current level's XP, 1 hand
## size and 10% of max mana. Standing on that tile and pressing Shift
## reclaims it: all of it comes back, the XP included. They stack — a hero
## can carry several, one per spot.
const SOUL_MOURNING_XP_SHARE: float = 0.10    # of the XP the current level needs
const SOUL_MOURNING_MANA_SHARE: float = 0.10  # of max mana, per Soul Mourning
const SOUL_MOURNING_HAND_PENALTY: int = 1     # hand size, per Soul Mourning

signal soul_mournings_changed

## One entry per death: {"world": int, "interior": String, "cell": [x, y],
## "xp": int (the XP it holds), "location": String (for the hover text)}.
## Plain values only, so it saves to disk as it is.
var soul_mournings: Array = []

func get_soul_mourning_count() -> int:
	return soul_mournings.size()

func get_soul_mourning_hand_penalty() -> int:
	return soul_mournings.size() * SOUL_MOURNING_HAND_PENALTY

## Mana Soul Mourning holds back: 10% of max mana for each one carried.
func get_soul_mourning_mana_lock() -> int:
	return floori(max_mana * SOUL_MOURNING_MANA_SHARE * soul_mournings.size())

## The XP held by every Soul Mourning carried.
func get_soul_mourning_xp() -> int:
	var total := 0
	for sm in soul_mournings:
		total += int(sm.get("xp", 0))
	return total

## A death: take the penalty and remember where it can be reclaimed. The XP
## comes out of the current level's bar only — a death never costs a level.
func add_soul_mourning(world_level: int, interior_id: String, cell: Vector2i, location: String = "") -> Dictionary:
	var xp_lost := mini(current_xp, floori(get_xp_to_next_level() * SOUL_MOURNING_XP_SHARE))
	current_xp -= xp_lost
	total_xp = maxi(0, total_xp - xp_lost)
	var entry := {"world": world_level, "interior": interior_id, "cell": [cell.x, cell.y],
		"xp": xp_lost, "location": location}
	soul_mournings.append(entry)
	recalculate_derived_stats()
	current_mana = minf(current_mana, float(get_available_max_mana()))
	mana_changed.emit(current_mana, max_mana)
	xp_changed.emit(current_xp, get_xp_to_next_level())
	soul_mournings_changed.emit()
	print("[STATS] Soul Mourning #%d: -%d XP, -%d hand size, %d mana held back" % [
		soul_mournings.size(), xp_lost, SOUL_MOURNING_HAND_PENALTY, get_soul_mourning_mana_lock()])
	return entry

## Indices of the Soul Mournings left on this tile (newest last).
func soul_mournings_at(world_level: int, interior_id: String, cell: Vector2i) -> Array[int]:
	var out: Array[int] = []
	for i in range(soul_mournings.size()):
		var sm: Dictionary = soul_mournings[i]
		var c: Array = sm.get("cell", [])
		if int(sm.get("world", -1)) == world_level and str(sm.get("interior", "")) == interior_id \
				and c.size() == 2 and int(c[0]) == cell.x and int(c[1]) == cell.y:
			out.append(i)
	return out

## Reclaim every Soul Mourning on this tile: the hand size and mana return,
## and the XP is given back (it can level the hero up). Returns how many.
func reclaim_soul_mournings_at(world_level: int, interior_id: String, cell: Vector2i) -> Dictionary:
	var at := soul_mournings_at(world_level, interior_id, cell)
	if at.is_empty():
		return {"count": 0, "xp": 0}
	var xp := 0
	for i in range(at.size() - 1, -1, -1):
		xp += int(soul_mournings[at[i]].get("xp", 0))
		soul_mournings.remove_at(at[i])
	recalculate_derived_stats()
	mana_changed.emit(current_mana, max_mana)
	soul_mournings_changed.emit()
	if xp > 0:
		current_xp += xp
		total_xp += xp
		xp_changed.emit(current_xp, get_xp_to_next_level())
		while current_xp >= get_xp_to_next_level():
			_level_up()
	print("[STATS] Reclaimed %d Soul Mourning(s): +%d XP" % [at.size(), xp])
	return {"count": at.size(), "xp": xp}

#endregion
#region STAT ALLOCATION
func apply_stat_allocation(allocations: Dictionary) -> bool:
	## Spend banked level-up stat points. allocations: stat name -> points
	## (e.g. {"strength": 2, "agility": 1}). Partial spends are fine — the
	## remainder stays banked.
	var total := 0
	for stat_name in allocations:
		total += maxi(0, int(allocations[stat_name]))
	if total <= 0 or total > unspent_stat_points:
		return false
	var flash_before := get_max_flash_points()
	var brain_before := get_max_brain_points()
	for stat_name in allocations:
		var amount := int(allocations[stat_name])
		if amount > 0:
			add_base_stat(stat_name, amount)
	_grant_action_points_gained(flash_before, brain_before)
	unspent_stat_points -= total
	stats_updated.emit()
	print("[STATS] Allocated %d stat points (%d still banked): %s" % [total, unspent_stat_points, str(allocations)])
	return true

func grant_stat_points(amount: int) -> void:
	## Banks freely-allocatable stat points into the same pool that level-ups feed.
	## Used by sphere-grid FREE_STAT nodes — the player spends them on the stat
	## screen just like level-up points.
	if amount <= 0:
		return
	unspent_stat_points += amount
	stats_updated.emit()
	print("[STATS] Granted %d free stat point(s) (%d banked)." % [amount, unspent_stat_points])
#endregion
