# New cards — batch G (the Burn cards)

Designer, 2026-12-01: five cards that spend Burn, each with its painting.
What the code does for each, in the style of `docs/CARD_REFERENCE.md`. All
five live in `scripts/cards/new_cards_g.gd` (`NewCardsG`) and resolve on the
board. Tests: `tests/test_new_cards_g.gd`.

Hooks: `Card._execute_card` (a `pass`), `main._apply_card_world_effects_inner`
(→ `NewCardsG.world_effects`), main's click handler (the enemy pick now
takes a card's own `on_pick`; Cauterize Wound's melee reach on an ally), and
`main._update_smoke_zones` (a cloud may carry its picture on the ground).

**Common to all five — the message gave none of these, so they are
scaffolded:** rarity **Rare**; **no slots** (deck only); element red (Burn);
type **Utility** (none is called a spell or an attack, so none is offensive:
no Strengthen, Attune, crit or on-hit riders, and Silence and Disarm pass
them by).

Burn, for reference: every 2 tempo it deals the Burn + 3, and 2 more to
armor, then 5 Burn is used up.

---

- **Detonate Flames** (`detonate_flames`) — Rare · 80 mana, 8 tempo (resolves tick 1) · Ranged 5 · targets enemy · slots: none · Utility
  - Text: Remove all Burn from an enemy. It takes all the damage that Burn would have dealt, at once.
  - Code: `NewCardsG.burn_total` adds up every tick the enemy's Burn had left (`Debuff.burn_tick_damage` at B, B − 5, B − 10 …; 12 Burn = 17 + 12 + 7 = 36). The Burn is removed and the total lands as one damage-over-time hit (`Enemy._dot_hit`, so armor soaks it as it soaks a tick).
  - Mismatch / open question: "the burn damage associated with the amount" is read as **everything the Burn would have dealt had it burned out**, the +3 and the +2-to-armor of each tick included. · The Burn Amp sphere node's extra per tick is not added. · The hit is taken after the Burn is gone, so the Burn's own resistance drop does not raise it.

- **Flame Thrower** (`flame_thrower`) — Rare · 150 mana, 5 tempo (resolves tick 1) · targets self, then up to 3 enemies within 5 · slots: none · Utility
  - Text: Choose 3 enemies within 5 tiles. Each gains a third of your Burn. Remove your Burn.
  - Code: when it resolves, the caster's Burn is read and removed. Each chosen enemy gets `apply_debuff("burn", floor(Burn / 3))` (designer: they receive Burn, not damage). With 3 or fewer living, visible enemies within 5 tiles they are all taken; with more, the game waits for three clicks (`_pending_enemy_pick`, the same pick Life Swap uses), one enemy each.
  - Mismatch / open question: **no range was given** — 5 tiles. · With fewer than 3 enemies each still gets a third; the rest of your Burn is simply gone. · With no Burn on you the card does nothing (it is still spent). · The three must be different enemies.

- **Extinguish** (`extinguish`) — Rare · 60 mana, 1 tempo · Ranged 3 · targets enemy · slots: none · Utility
  - Text: Remove all Burn from an enemy. A cloud of smoke rises around it for 1 tempo per 15 Burn removed.
  - Code: the enemy's Burn is removed (no damage). `floor(Burn / 15)` tempo of smoke is laid on its tile: the Smoke Bomb's cloud (`main._smoke_zones` — allies within 2 tiles are unseen and hold +10% crit), with a grey ground-smoke picture over its tiles that goes when the cloud does.
  - Mismatch / open question: **"making a cloud of smoke based on burn" is read as putting the Burn out** (it is removed) — say if the enemy should keep burning. · The cloud is the Smoke Bomb's; if this smoke should do something else, say what. · Under 15 Burn there is no smoke. · **Art**: no pack has smoke; the Territorial Mark's ground-smoke disc is used, greyed, as Thickened Nature's fog does. (The Smoke Bomb's own cloud still has no picture.) · **No trigger tick was given** — tick 1 of 1.

- **Cauterize Wound** (`cauterize_wound`) — Rare · 50 mana, 3 tempo (resolves tick 1) · melee · targets enemy / ally / yourself · slots: none · Utility
  - Text: Deal 20 damage to an ally or an enemy and remove 2 of its debuffs. It regains 4 health every 3 tempo for 15 tempo.
  - Code (designer, 2026-12-01: a flat 20, not based on Burn; allies and enemies): the target takes 20 fire damage (armor and resistances apply), then 2 of its debuffs are removed whole, then five heals of 4 are scheduled, one every 3 tempo. **Whoever was hit is the one who regains it** — an enemy heals back too (`Enemy._regenerate`); a hero through `PlayerStats.heal`, so healing bonuses apply.
  - Mismatch / open question: **which 2 debuffs** is not chosen by the player: on a hero the two that have been on longest, on an enemy the first two in the game's debuff order (Poison, Burn, Shock, Cold, Bleed, Vulnerable, Weaken, Slow …). · The damage lands before the debuffs go, so a Vulnerable target takes more than 20. · The amount regained is always 20 in five parts, whatever armor soaked. · Clicking empty ground casts it on yourself. · Hero allies only, not summons.

- **Ash to Riches** (`ash_to_riches`) — Rare · 90 mana, 1 tempo · targets self · slots: none · Utility
  - Text: Jail any number of cards from your hand for 30 tempo, then draw that many.
  - Code: when it resolves, the hand picker opens (toggle any cards, Done). Each chosen card goes to the jail pile for 30 tempo (designer, 2026-12-01) through `NewCardsB.jail_card`, then the deck draws one card per card jailed (ordinary draws). Choosing none jails and draws nothing.
  - Mismatch / open question: X is the player's choice, made as the card resolves. · Jail clocks fall 5 per cycle, so "30 tempo" is 6 cycle ticks, as every jail. · Released cards go to the discard pile (the engine's jail rule).
