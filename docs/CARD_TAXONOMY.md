# Card Taxonomy — the card web

The designer's card web is the canonical model for what a card *is*. Read it
before adding a card, a rider, or a passive that says "attack", "spell",
"offensive", "defensive" or "utility".

```
Card
├── Playable
│   ├── Offensive ──┬── Attack ──┐
│   │               └── Spell ───┤
│   ├── Defensive ───── Spell ───┤── Ranged / Melee ── Ally · Self · AOE · Point Click
│   └── Utility ─────── Spell ───┘
├── Instant (reaction)  ╌╌ may also be Offensive / Defensive / Utility
├── Unplayable
└── Enchantment
```

**A card can be several things at once.** A spell and an attack (If Pigs
Could Fly), defensive and offensive, utility and defensive, an instant that
is also a utility spell (Healthy Bliss). The tags on the sheet decide, never
what the card happens to do: a utility that deals damage is not offensive
unless it carries the rider.

## Reading the web

| Word on the sheet / in a passive | What it means | In code |
|---|---|---|
| **Offensive** | The card carries the offensive rider. Every Attack is offensive; a Spell, Utility or Instant is offensive only when tagged. | `Card.is_offensive()` — `card_type == ATTACK or has_keyword("offensive")` |
| **Attack** | The Attack shape under Offensive. Not a spell. | `Card.is_attack()` — tagged `attack`, or an Attack-type card that is not a spell and not tagged plain `offensive` |
| **Spell** | The Spell shape — under Offensive (Fireball), Defensive (none yet) or Utility (Lady Luck). Silence stops it in every role. | `school == CardSchool.SPELL` ⇔ tagged `spell` |
| **Defensive** | The Defense type, or the `defense` tag on an instant / utility (Vengeful Shield). | `card_type == DEFENSE or has_keyword("defense")` |
| **Utility** | The Utility type, or the `utility` tag on an instant (Healthy Bliss). | `card_type == UTILITY or has_keyword("utility")` |
| **Maintain** | Not a type (designer, 2026-12-11: there is no Power type). A card of any type that stays in play while its Maintain mana is held (Halo, Fountain of Health are Utility). Never offensive unless tagged. | `maintain_cost > 0 and auto_maintain` |
| **Instant** | Fires from the hand on its trigger; never played by hand. May carry the riders above. | `card_type == REACTION` + `reaction_trigger` |
| **Ranged / Melee** | The reach of the Attack or Spell. A Conditional card is melee until a bow is held (ranged 5, +1 tempo). | `is_ranged`, `range_modifier`, `conditional` tag |
| **Ally · Self · AOE · Point Click** | Who or where it lands. | `target_types`, `is_aoe` / `aoe_shape` |

"Damage" in a passive's text means **offensive** (the rider), not "deals
damage" and not "attack" (Deadly, Eagle Eye). "Attack" means the Attack
shape (Exposed Blind Spot's crit, Lethal Resourcefulness's "non-attack",
Skilled Momentum, Life Steal). "Spell" means the Spell school.

## The engine's representation

The engine keeps one `card_type` per card because many systems (the DEX
attack-speed counter, Disarm, Tighten String, the Attack card's weapon
adoption…) key on it. An **offensive spell is stored as `card_type ==
ATTACK` with `school == SPELL`** and shows **"Spell"** on its face; the
helpers above are what passives, items and riders read, never the raw
type. Disarm blocks the Attack shape only (`school == PHYSICAL`); Silence
blocks the Spell school in any role.

## Rulings on "attack"-worded systems

Settled by the designer (2026-10-05): these read the **Attack shape**
(`is_attack()`), never offensive spells — Tighten String (ranged attacks;
High Ground moved to offensive cards on 2026-10-30, below), Empower, Wear Down, Armor Break, the DEX attack-speed
counter and its proc (half tempo, mana discount, Killing Rhythm), Collect
Arrows. **Heavy Swing** is worded "offensive" and reads `is_offensive()`.
Disarm blocks the Attack shape; Silence blocks the Spell school.

## Attack and spell are different tags (designer, 2026-10-30)

"Attack and spell cards are distinctly different. Both offensive, but
attack and spell are different tags." Only attacks trigger attack procs,
only spells trigger spell procs, and both trigger offensive ones. So the
raw `card_type == ATTACK` — true for an offensive spell too — is never the
test for an attack proc: use `is_attack()`. Brought in line on this ruling:
"on attack" sphere passives (spells have "on spell cast"), the DEX proc's
spend and Flurry Form, Blind's miss, Staggered's surcharge (Burn's on-attack
tick is gone: Burn only ticks per cycle, 2026-11-14), the Sneakers streak, the Life Steal buff and every attack-lifesteal
(sphere nodes, Hannibals Mask, Coffin Lid, Vitality, Resourceful
Replenish), Boot Holsters and the on-self "attack" rider, Armor Chopper,
Deadeye Form, the ranged-attack bonus, Fallen's Wrath / Purge Wrath and
Nine Ruins (Wrath, Vitality), Monk of the Night, Psionic Flow's attack
mode, Poseidons Trident, the Bottomless Quiver (overflowing spells are
discarded), Blade Barrage's and Best Offense's counts, Mad Scientist's
Attack→Heal, and Scouted's range. Spell procs read `school == SPELL`
(Arcane Overflow's priming, Arcane Current). Surprise Opener, worded for
any offensive card, now snapshots a spell's target too.

Settled on the follow-up questions (designer, 2026-10-30):
- **Strengthen** is for attacks only — except **Circle of Life**'s, which is
  "bonus damage for 3 offensive cards" (`Buff.offensive_reach`).
- **Circe's Wand** and **Reaper Scythe**: "your damaging *offensive cards*"
  Silence / apply Vulnerable (`is_offensive()`).
- **Disarm** blocks every `is_attack()` card — an attack-and-spell card (If
  Pigs Could Fly) included.
- **Budding**: "an *offensive card*, a utility and a defense".
- **High Ground** (+4 damage, +2 range) and **Mountain Boots** (+20%): any
  ranged / any offensive card, spells too — this replaces the 2026-10-05
  "ranged attacks" ruling for High Ground.
- **Scouted**'s auto-crit stays with the next *attack*.

Spells also have their own card frame (the Spell frame), never the Attack one.

## Offensive without one shape (designer, 2026-11-11)

Some offensive cards are **not only an attack or only a spell**: a sheet row
tagged plain "Offensive" (Bastion Battle, Lunge, Static Sting — neither
shape), or a card tagged attack *and* spell (If Pigs Could Fly). They wear
the **Offensive frame** and their type line reads "Offensive"
(`Card.is_mixed_offensive()`, `CardUI.FRAMES["offensive"]`).

A plain Offensive card is stored as `card_type == ATTACK`, `school ==
PHYSICAL`, with the `offensive` keyword and **no** `attack` keyword.
`is_attack()` is false for it, so attack procs, Disarm, Strengthen and the
DEX counter pass it by; it is not a spell either, so Silence and Attune do
too. Everything worded "offensive" still reads it.

**Attune** is Strengthen's twin for spells: +X damage on the next offensive
spell cards. An attack never touches it, as a spell never touches Strengthen.

Open questions for the designer are tracked in `docs/CARD_REFERENCE.md`
(the per-card "Mismatch" lines).
