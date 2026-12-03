# New cards — batch H (the Frost cards)

Designer, 2026-12-02: five Frost cards, each with its painting. "Frost" is
the game's **Cold** debuff (Debuff's Cold notes: every 10 Cold is +1 tempo
on the carrier's offensive abilities; each one it performs bites it for
half its Cold and sheds 10). All five live in `scripts/cards/new_cards_h.gd`
(`NewCardsH`). Tests: `tests/test_new_cards_h.gd`.

Hooks: `Card._execute_card` (Frost Armor's armor through `_execute_block`),
`main._apply_card_world_effects_inner` (→ `world_effects`), main's tempo
tick (Frostbitten's clock, the sculptures' snowballs), every enemy's
`action_fired` (the sculpture's chill), `Enemy._cold_offense` (Frostbitten's
+30%), the enemy status row (Frostbitten's badge), `SummonedSkeleton`
(the `ice_sculpture` kind).

**Common to all five — the message gave none of these, so they are
scaffolded:** rarity **Rare**; **no slots** (deck only); element blue
(Cold); none is a spell or offensive. Frost Armor is a **Defense** card (it
is armor); the other four are **Utility**.

---

- **Frozen Joints** (`frozen_joints`) — Rare · 75 mana, 5 tempo (resolves tick 1) · Ranged 7 · targets enemy · Utility
  - Text: Apply 5 Weaken and 5 Cold.
  - Code: `apply_debuff("weaken", 5)` and `apply_debuff("cold", 5)` on the enemy.

- **Frost Armor** (`frost_armor`) — Rare · 15 mana, 2 tempo (resolves tick 1) · Ranged 6 · targets self / ally · Defense
  - Text: Give a hero 15 armor. They gain 15 Cold and are Slowed for 5 tempo.
  - Code: the 15 is the card's block, granted through `Card._execute_block` on the target's stats (so every Defense rider reads it); then 15 Cold and a 5-tempo timed Slow land on that hero.
  - Mismatch / open question: "slow for 5 tempo" is a timed Slow (the hero's moves cost Slow's price for 5 tempo), not a Slow stack. · A hero ally only, not a summon.

- **Frostbitten** (`frostbitten`) — Rare · 60 mana, 2 tempo (resolves tick 2) · Ranged 5 · targets enemy · Utility
  - Text: For 15 tempo, the damage the enemy takes from Cold is increased by 30%.
  - Code: 15 tempo (designer, 2026-12-02) on the enemy, shown on its status row; while it runs, Cold's bite (`Enemy._cold_offense`) deals 30% more, rounded down. A recast restarts the 15.
  - Mismatch / open question: enemies only (Cold's bite on a hero is not raised). It adds no Cold itself.

- **Shatter** (`shatter`) — Rare · 100 mana, 5 tempo (resolves tick 3) · Ranged 5 (designer, 2026-12-02) · targets enemy · Utility
  - Text: Remove all Cold from an enemy. For each Cold removed, strip 1 of its armor and give 1 Cold to a random enemy within 4 squares of it. Then apply 4 Vulnerable to it.
  - Code: the target's Cold is set to 0; its armor drops by that much (never below 0); each Cold removed goes, one by one, to a random other living enemy within 4 grid cells of the target; then `apply_debuff("vulnerable", 4)`.
  - Mismatch / open question: with no other enemy within 4 the Cold is simply gone. The shards never return to the target itself. With no Cold it only applies the Vulnerable.

- **Sculpture** (`sculpture`) — Rare · 140 mana, 7 tempo (resolves tick 1) · a tile within 2 squares · targets point · Utility
  - Text: Summon an ice sculpture (45 health) on a tile within 2 squares. Every 5 tempo it throws a snowball at an enemy for 5 + 30% of your INT. An enemy that acts within 2 squares of it gains 3 Cold.
  - Code: a `SummonedSkeleton` of kind `ice_sculpture`: 45 health, never moves or bites, targetable and healable like any summon, outside the 3-summon cap; it lasts until destroyed. On the aimed tile if free and within 2, else the free tile within 2 nearest it. Every 5 tempo it throws at the nearest visible enemy within 6 tiles: `5 + floor(INT × 0.3)` ice damage (the summoner's INT), the Snow Wraith's snowball flying from it. Every enemy action (any action, a move included — `Enemy.action_fired`) taken within 2 squares of a sculpture adds 3 Cold, per sculpture that close.
  - Mismatch / open question: **no duration was given** — it stands until destroyed. · **No snowball range was given** — 6 tiles, the nearest enemy. · The snowball is flat (no crit). · Several sculptures may stand at once. · **Art**: the winter pack's snowman (`winter_snowman`, the designer's winter board) is the sculpture's body; no pack has an ice statue.
