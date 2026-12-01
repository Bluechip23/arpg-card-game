# New cards — batch F (the Shock cards)

Designer, 2026-12-01: five cards that feed Shock and feed on it, each with
its painting. What the code does for each, in the style of
`docs/CARD_REFERENCE.md`. All five live in `scripts/cards/new_cards_f.gd`
(`NewCardsF`); the shared files only carry one-line hooks into it. Tests:
`tests/test_new_cards_f.gd`.

Hooks: `Card._execute_card` (the hits and the Shock),
`DeckManager.compute_play_cost` (Energizer's mana), and in `main.gd`:
`play_selected_card` (Generator's tempo), `_is_target_in_card_range`
(Shocked Attraction's reach) and `_apply_card_world_effects_inner` (its
blink).

**Common to all five — the message gave none of these, so they are
scaffolded:** rarity **Rare**; **no slots** (deck only, as Feint was);
element yellow (Shock). The four spells are offensive spells (the Spell
frame, INT scaling, Silence stops them, Attune feeds them, Strengthen does
not) dealing lightning damage.

"On the Nth tick" is the card's `resolve_tick`: the effect lands that many
tempo into the card's own tempo.

---

- **Generator** (`generator`) — Rare · 30 mana, 8 tempo (resolves tick 1) · Ranged 3 · targets enemy · slots: none · Spell
  - Text: Deal 14 damage. Costs 1 less tempo for every 5 Shock on the target.
  - Code: one spell hit through `Card._execute_slash` (14, lightning). As the card is played on an enemy, `NewCardsF.tempo_cut` takes `floor(Shock / 5)` off the tempo (never below 0; the log says how much). It applies no Shock itself and spends none.
  - Mismatch / open question: the cut depends on the enemy clicked, so the **hand face always shows 8** — the real cost is only known at the click (it is logged). · At 40 Shock it is free of tempo. · The Shock is read as the card is played, not as it lands (the same moment at tick 1).

- **Energizer** (`energizer`) — Rare · 50 mana, 5 tempo (resolves tick 3) · Ranged 5 · targets enemy · slots: none · Spell
  - Text: Deal 2 damage twice, applying 5 Shock with each hit. Costs 1 less mana for each Shock on the target.
  - Code: two spell hits on the same target, each its own roll (INT added to each 2, its own crit), each followed by `apply_debuff("shock", 5)`. A target the first hit kills takes no second. `NewCardsF.mana_cut` takes 1 mana per Shock on the clicked enemy off the price in `DeckManager.compute_play_cost` (never below 0).
  - Mismatch / open question: **no range was given** — scaffolded as Ranged 5. · As Generator, the hand face shows the printed 50. · Mana runs on the ×10 scale, so "1 mana per Shock" is small: 10 Shock makes it 40. Is 10 per Shock meant? · With under 50 mana the play is still allowed when the target's Shock brings the price within reach.

- **Blue Lightning** (`blue_lightning`) — Rare · 60 mana, 3 tempo (resolves tick 3) · Ranged 5 · targets enemy · slots: none · Spell
  - Text: Deal 12 damage. Apply 5 Shock and 5 Burn.
  - Code: one spell hit (12, lightning), then `apply_debuff("shock", 5)` and `apply_debuff("burn", 5)` on a surviving target.
  - Mismatch / open question: it is a lightning spell that also burns: not flagged a fire spell, so it neither counts toward nor takes Fireball's fire-spell discount.

- **Wet Metal** (`wet_metal`) — Rare · 100 mana, 2 tempo (resolves tick 1) · Ranged 5 · targets enemy · slots: none · Spell
  - Text: Deal 8 damage. If this crits, it deals +2% crit damage for each Shock on the target. Then apply 8 Shock.
  - Code: the Shock on the target is read first; for this one roll the caster's crit damage is raised by 2% per Shock (`PlayerStats.temp_crit_damage_bonus`, the field the Feathered Hat uses), then put back. One spell hit (8, lightning), then `apply_debuff("shock", 8)`.
  - Mismatch / open question: **"an additional 2% of crit damage per Shock"** is read as +2% on the crit-damage stat (110% + 3% per DEX): at 10 Shock a crit is 130% + DEX instead of 110% + DEX. The other reading — 2% of the crit hit's damage, on top — comes out within a point or two at these numbers. · Its own 8 Shock do not count toward its own crit. · **No range was given** — scaffolded as Ranged 5.

- **Shocked Attraction** (`shocked_attraction`) — Rare · 60 mana, 4 tempo (resolves tick 3) · Ranged 3, +1 per 5 Shock on the enemy · targets enemy · slots: none · Utility
  - Text: Blink to an enemy and apply 7 Shock. Range 3, +1 for every 5 Shock on the enemy.
  - Code: on tick 3 the caster blinks (`Player.blink_to`, a displacement) to the free tile beside the enemy nearest to them — Acro-medic's landing rule, so already beside it they stay put — and the enemy gets `apply_debuff("shock", 7)`. `NewCardsF.range_bonus` adds `floor(Shock / 5)` to the reach when that enemy is clicked.
  - Mismatch / open question: **the message gives two costs** — "60 mana 4 tempo" and then "mana 0 tempo 3". Coded as 60 mana, 4 tempo, blinking on tick 3; which is meant? · **No type was given** — scaffolded Utility (not a spell, not offensive: Silence, Attune and offensive riders pass it by). · With no free tile beside the enemy the Shock still lands and the caster stays. · The range ring shows the base 3; an enemy further out is accepted when its Shock reaches it.
