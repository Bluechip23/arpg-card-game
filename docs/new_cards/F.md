# New cards — batch F (the Shock cards)

Designer, 2026-12-01: ten cards that feed Shock and feed on it, each with
its painting (two messages of five). What the code does for each, in the
style of `docs/CARD_REFERENCE.md`. All ten live in `scripts/cards/new_cards_f.gd`
(`NewCardsF`); the shared files only carry one-line hooks into it. Tests:
`tests/test_new_cards_f.gd`.

Hooks: `Card._execute_card` (the hits and the Shock),
`DeckManager.compute_play_cost` (Energizer's mana), and in `main.gd`:
`play_selected_card` (Generator's and Overload's tempo),
`_is_target_in_card_range` (Shocked Attraction's reach),
`_apply_card_world_effects_inner` (the blink, the repel, the bounce, the
stun, the balls), the tempo tick (the balls of lightning) and
`_update_shock_aim` (a selected card's face following the aimed enemy's
Shock); `BuffManager.sync_flag_buffs` (the balls' badge).

**Common to all ten — the message gave none of these, so they are
scaffolded:** rarity **Rare**; **no slots** (deck only, as Feint was);
element yellow (Shock). A card the message does not call a spell is a
Utility. The six spells (Generator, Energizer, Blue Lightning, Wet Metal,
Shared Current, Overload) are offensive spells (the Spell
frame, INT scaling, Silence stops them, Attune feeds them, Strengthen does
not) dealing lightning damage.

"On the Nth tick" is the card's `resolve_tick`: the effect lands that many
tempo into the card's own tempo.

---

- **Generator** (`generator`) — Rare · 30 mana, 8 tempo (resolves tick 1) · Ranged 3 · targets enemy · slots: none · Spell
  - Text: Deal 14 damage. Costs 1 less tempo for every 2 Shock on the target.
  - Code: one spell hit through `Card._execute_slash` (14, lightning). As the card is played on an enemy, `NewCardsF.tempo_cut` takes `floor(Shock / 2)` off the tempo (designer, 2026-12-14; it was per 5) (never below 0; the log says how much). It applies no Shock itself and spends none.
  - Mismatch / open question: the cut depends on the enemy aimed at: unselected, the face shows 8; selected, it shows the cost for the enemy under the cursor (see Overload). · At 16 Shock it is free of tempo. · The Shock is read as the card is played, not as it lands (the same moment at tick 1).

- **Energizer** (`energizer`) — Rare · 50 mana, 5 tempo (resolves tick 3) · Ranged 5 · targets enemy · slots: none · Spell
  - Text: Deal 2 damage twice, applying 5 Shock with each hit. Costs 1 less mana for each Shock on the target.
  - Code: two spell hits on the same target, each its own roll (INT added to each 2, its own crit), each followed by `apply_debuff("shock", 5)`. A target the first hit kills takes no second. `NewCardsF.mana_cut` takes 1 mana per Shock on the clicked enemy off the price in `DeckManager.compute_play_cost` (never below 0).
  - Mismatch / open question: **no range was given** — scaffolded as Ranged 5. · As Generator, the face shows the price for the enemy under the cursor while the card is selected. · Mana runs on the ×10 scale, so "1 mana per Shock" is small: 10 Shock makes it 40. Is 10 per Shock meant? · With under 50 mana the play is still allowed when the target's Shock brings the price within reach.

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

- **Polarization** (`polarization`) — Rare · 10 mana, 2 tempo (resolves tick 1) · Ranged 4 · targets enemy · slots: none · Utility
  - Text: Choose a Shocked enemy with another Shocked enemy within 2 tiles of it. They repel: each is thrown 3 tiles away from the other.
  - Code: the clicked enemy must carry Shock; its partner is the nearest other living enemy with Shock within 2 grid cells of it. Each is shoved 3 tiles directly away from where the other stood (`Enemy.knockback`: a wall or a unit in the way stops the throw short). No damage; the Shock stays.
  - Mismatch / open question: **"repel 3 spaces away from one another" is read as 3 tiles each** (so up to 6 further apart), not 3 between them. · Only the first enemy is clicked; the second is found for you. Range 4 is to the clicked one. · With no Shocked pair the card is still spent and says why (it is not refused at the click). · Enemies only — a Shocked ally is not a pole. · **Art**: the "+" and "−" signs are painted out of the painting as asked (`tools/clean_polarization_art.py`); the painting is shown whole in the Utility window, since the two figures fill its edges.

- **Shared Current** (`shared_current`) — Rare · 100 mana, 5 tempo (resolves tick 4) · Ranged 7 · targets point · slots: none · Spell
  - Text: Strike a point. The current bounces to every enemy near it that has Shock: 10 damage and 7 Shock each.
  - Code: one spell roll (10 + INT, its own crit) when the card resolves. Every living enemy within the card's area of the aimed tile (`aoe_range` 2.0, Fireball's circle) **that already carries Shock** takes that damage (lightning) and `apply_debuff("shock", 7)`. An enemy with no Shock is passed by.
  - Mismatch / open question: **"near target area" has no size** — Fireball's circle is used. · "Apply 7 Shock" is read as going to the enemies the current bounces to (the Shocked ones); nothing lands on an un-Shocked enemy, so on a field with no Shock the card does nothing. If the strike itself should Shock everything in the area, say so.

- **Paralysis** (`shock_paralysis`) — Rare · 10 mana, 5 tempo (resolves tick 1) · Ranged 5 · targets enemy · slots: none · Utility
  - Text: If the enemy has more than 20 Shock, Stun it for 10 tempo.
  - Code: `shock_on(target) > 20` → `apply_debuff("stun", 10)`. At 20 or less nothing happens (the card is spent and the log says how much Shock it had). It spends no Shock.
  - Mismatch / open question: the Crypt Crawler's card held this name; it is **Webbed** since 2026-12-01 (its id is still `paralysis`, for saves, so this card's id is `shock_paralysis`). · **No trigger tick was given** — it lands on tick 1. · "Over 20" is 21 or more.

- **Overload** (`overload`) — Rare · 10 mana, 1 tempo (resolves tick 1) · Ranged 6 · targets enemy · slots: none · Spell
  - Text: Deal 5 damage. For every 5 Shock on the target: +3 damage and +1 tempo, paid after it lands.
  - Code: `floor(Shock / 5)` steps, read as the card is played. Each step adds 1 tempo (`NewCardsF.tempo_delta`, added after the resolve tick is fixed at 1, so the hit lands on the first tick and the extra tempo follows it) and 3 damage on this hit (`bonus_damage`, before INT). It applies and spends no Shock.
  - The face follows the aim (designer, 2026-12-01): while Overload is the selected card, its tempo, its tempo dots and the damage in its text show the numbers for the enemy under the cursor, in yellow, and go back to the printed 1 and 5 when the cursor leaves (`main._update_shock_aim` → `CardUI.set_aim_delta`). The damage preview over the enemy counts the bonus too. Generator's tempo and Energizer's mana follow the aim the same way.

- **Shock Absorber** (`shock_absorber`) — Rare · 80 mana, 7 tempo (resolves tick 7) · targets self · slots: none · Utility
  - Text: Absorb all Shock from the enemies within 5 tiles of you. Gain 1 ball of lightning for every 10 absorbed, up to 3, for 40 tempo. Every 5 tempo, each ball deals 5 damage to a random enemy within 5 tiles.
  - Code: when it resolves, the Shock on every living enemy within 5 grid cells of the caster is added up **and removed from them** (designer, 2026-12-01); `floor(total / 10)` balls are gained, 3 at most in all. The balls are a standing effect on the caster for **40 tempo** (a "Shock Absorber" badge counts the balls and the tempo left). Every 5 tempo each ball deals 5 lightning damage to a random visible enemy within 5 cells, re-picked per ball, with the lightning arc drawn from the caster.
  - Mismatch / open question: "surrounding shock" / "per 10 shock on the enemy" is read as the total over the enemies within 5 tiles (two enemies with 5 each make a ball). · **All** the Shock in reach is absorbed, also what is left over past a multiple of 10 or past the third ball. · A recast that gains a ball tops the count up (never past 3) and starts the 40 tempo again; one that gains none changes nothing. · The 5 damage is flat (no INT, no crit): a standing effect, not a card hit. · **Art**: the balls have no sprite of their own circling the hero — no pack has one; they show as the badge and as the Shock arc when they strike.

- **Speed Force** (`speed_force`) — Rare · 20 mana, 0 tempo · Ranged 6 · targets enemy · slots: none · Utility
  - Text: Absorb all Shock from an enemy. Your next Glut is cut by 1 tempo for every 3 Shock absorbed.
  - Code: the enemy's Shock is removed and `floor(Shock / 3)` tempo is banked on the caster (a "Speed Force" badge shows it; a second cast adds to it). When a card of theirs next applies Glut (`main._resolve_queued_card`), the bank comes off that Glut — to nothing, if it covers it — and is spent whole.
  - Mismatch / open question: **"your next Glut"**: the whole bank goes on the one next Glut; what is left over is not carried to a later one. · All the enemy's Shock is absorbed, the 1 or 2 past a multiple of 3 included. · It waits with no clock until a Glut comes. · A Glut already running when the card is played is not shortened.
