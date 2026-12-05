# New cards — batch G (the Burn cards)

Designer, 2026-12-01: eight fire cards, each with its painting (five that
spend Burn, then Wielded Flame of Anor, Phoenix Whelming and Rolling Flame
with its token, Ember). What the code does for each, in the style of
`docs/CARD_REFERENCE.md`. All live in `scripts/cards/new_cards_g.gd` (`NewCardsG`) and resolve on the
board. Tests: `tests/test_new_cards_g.gd`.

Hooks: `Card._execute_card` (a `pass`), `main._apply_card_world_effects_inner`
(→ `NewCardsG.world_effects`), main's click handler (the enemy pick now
takes a card's own `on_pick`; Cauterize Wound's melee reach on an ally),
`main._update_smoke_zones` (a cloud may carry its picture on the ground),
`DeckManager.play_card` (Wielded Flame of Anor pays the mana in Burn),
`main._on_erase_counted` (Phoenix Whelming's memory), `main._on_card_discarded`
and the tempo tick (Rolling Flame), `BuffManager.sync_flag_buffs` (badges).

**Common to all of them — the message gave none of these, so they are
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
  - Mismatch / open question: X is the player's choice, made as the card resolves. · Released cards go to the discard pile (the engine's jail rule).

- **Wielded Flame of Anor** (`wielded_flame_of_anor`) — Rare · 10 mana, 1 tempo · targets self · slots: none · Utility
  - Text: The mana cost of your next 5 cards is paid in Burn on yourself instead: 1 Burn per 5 mana. Does not work with Maintain cards.
  - Code: puts 5 charges on the caster (a badge counts them; a recast sets 5 again). In `DeckManager.play_card`, while charges remain, a card with a mana cost and no Maintain is not charged mana and needs none: the caster gains `ceil(cost / 5)` Burn (designer, 2026-12-01) and a charge is spent. The cost read is the final one, after every discount and surcharge.
  - Mismatch / open question: **a card that costs 0 mana uses none of the five** (nothing to pay), and neither does a Maintain card, which pays mana as ever. · It goes before Demonic Rage: a card paid in Burn spends no Rage charge. · Health costs (Mind Mend, the Bow of Arash's half) are still paid in health. · Cards played from the Quiver or by Manifest do not go through this path and pay mana. · No duration: the five wait until used.

- **Phoenix Whelming** (`phoenix_whelming`) — Rare · 180 mana, 0 tempo · targets self · slots: none · Utility
  - Text: Every card of yours erased in the last 25 tempo returns, shuffled into your draw pile.
  - Code: every Erase a deck suffers (`DeckManager.erase_counted`: an Erase fuse running out, erase-on-play, an enemy's erase) is noted with the tempo it happened. Playing the card shuffles each one noted in the last 25 tempo (designer, 2026-12-01) into the draw pile, its Erase fuse whole again, and forgets it.
  - Mismatch / open question: **the cards an enemy or a drawback forced on you are not brought back** (Webbed, Lightly Dazed, Minor Wounds, a Djinn's Wish, Infest…) — say if they should be. · Tokens come back like any card (Embers, an Energy Barrier). · "Place them in your draw pile" is read as shuffled in. · The memory is not written to save files.

- **Rolling Flame** (`rolling_flame`) — Rare · 80 mana, 0 tempo · targets self · slots: none · Utility
  - Text: For 25 tempo, whenever a card goes to your discard pile, put an Ember in your hand.
  - Code: a 25-tempo clock on the caster (a badge counts it; a recast restarts it). While it runs, every card that reaches the discard pile — played or discarded — adds an Ember to the hand (`DeckManager.card_discarded`, read only when the card really is in the discard pile).
  - A played Ember is erased (since 2026-12-05), not discarded, so it makes no new Ember. · A full hand takes no Ember (it is lost). · Rolling Flame's own trip to the discard pile makes none. · Cards that go elsewhere when played (jailed, maintained, erased, a Sticky card back to hand) make none. · In co-op only the first hero's deck is listened to.

- **Ember** (`ember`) — Basic token · 25 mana, 1 tempo · Ranged 5 · targets enemy · Erase 5 · Offensive
  - Text: Deal 5 damage. Erased after use. Erase 5.
  - Erased on play (designer, 2026-12-05): a played Ember is removed from the deck instead of going to the discard pile (`erase_on_play`) — so a played Ember no longer feeds Rolling Flame a new one. Phoenix Whelming can still bring an erased Ember back.
  - Code (designer, 2026-12-01: an Offensive card that scales with INT): a plain Offensive card — neither attack nor spell, the Offensive frame. Its 5 fire damage goes through the shared hit roll on the INT side (`Card._roll_hit_damage(..., spell = true)`): +INT, its own crit, Circle of Life's offensive Strengthen, the Cursed cut, on-hit debuff riders. Not being a spell, Silence and Attune pass it by; not being an attack, so do Disarm, Strengthen and the DEX counter. Never in drops or the Card Dealer's shop.
  - Erase 5 is 5 tempo, to the tempo (designer, 2026-12-01). **This changed Erase for every card**: fuses used to fall 5 at each cycle (so "Erase 5" went 1 to 5 tempo after arriving); `DeckManager._process_erase_timers` now runs on every tempo (`tick_temp_mods`) and takes off exactly the tempo that passed. Jail clocks count per tempo the same way since the same day (`DeckManager._process_jail_timers`): Jail 30 is 30 tempo.
  - Mismatch / open question: **no range was given** — range 5. · **Art**: the designer's painting of the burning boulder rolling on the campfire (2026-12-05).
