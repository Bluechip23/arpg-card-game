# CLAUDE.md - AI Development Guidelines

## Game Design Direction

**This is a TRUE RPG. It is not a roguelike.**

This distinction is critical and must guide every design and implementation decision:

### What this game IS:
- A persistent-character action card RPG
- The player builds ONE character and carries them through the entire story
- Character progression (sphere grid, equipment, deck, stats) is permanent and cumulative
- Story-driven with a beginning, middle, and end
- Multi-act progression where the player's state carries forward between acts (planes of existence)
- The end-game is being redesigned from scratch (designer, 2026-11-07). The old town-building loop (resources sent home, buildings, expeditions, raids, trials) was removed; the Town Hall stands in town as scenery only. Don't build on or bring back pieces of the old city loop

### What this game is NOT:
- Not a roguelike or roguelite
- No permadeath
- No run-based progression or meta-currencies that persist across "runs"
- No procedurally generated content that resets
- No starting over with a fresh character after death

### Core RPG Pillars:
1. **Persistent Character** - One character, one journey. Stats, equipment, cards, and sphere grid unlocks are permanent
2. **Story Progression** - The player progresses through a narrative across 4 acts (Earth, Hell, Heaven, and a final return to Earth)
3. **Meaningful Builds** - Sphere grid, equipment, and deck choices define a unique character build
4. **World Continuity** - Waypoints, quests, NPCs, and town vendors persist across the entire game

### There are no "fights"

The designer has said this many times (again on 2026-12-01): **the game has no fights, battles, combats or encounters.** The world is one continuous place on one clock, tempo. So:

- Never write "fight", "battle", "combat" or "encounter" in card text, tooltips, logs, docs or replies, and never describe an effect as lasting "the rest of the fight" or ending "when the fight ends".
- A lasting effect has a duration in **tempo** (or a Maintain, or "until X happens"). If the designer gives none, ask for one or flag it — do not tie it to enemies being defeated.
- Do not hang new behaviour on `_on_all_enemies_defeated` / `on_battle_end`-style hooks. Older code and names that still say "battle" are legacy, not a model.

When adding new features or mechanics, always ask: "Does this support a persistent, story-driven RPG experience?" If a mechanic feels like it belongs in a roguelike (temporary buffs that reset between runs, random reward pools, death-and-restart loops), rethink the approach.

## Length and Pacing

One play-through is meant to take **about 7 hours** and end at the level a full clear always ended at, about 48 (designer, 2026-12-21). One number carries that: **`DungeonManager.WORLD_SCALE`** — how many times the original content every roaming area holds (map area, rooms, packs). The cost of a level (`PlayerStats.xp_per_level_step`), quest XP (`QuestManager.paced_xp`), per-kill loot and gold (`DropRates.pace()`) and the chance of a chest in an ordinary room all follow it, so the road gets longer without the character ending any richer or higher. Retune the length there, not by editing map sizes or drop tables one at a time; sealed rooms (bosses, guardians) do not scale. Written up in `docs/STORY.md`, "The size of the world"; `tests/test_world_scale.gd`.

## Open Design Notes

Things the designer asked to be raised again when the related system is reworked:

- **Buff / debuff rework → revisit Cory's *Wither*.** It adds "+1 charge" via `enemy.apply_debuff(name, 1)`. Since the 2026-10-11 status rework that means +1 stack (5 tempo) on stack debuffs and +1 tempo on the additive timers (Disarm, Root, Curse); it is still a no-op on max-timers (Stun, Silence, Narashimha, Polymorph), still shortens Mark (overwrite) *(2026-10-22: no longer — since 2026-10-12 a re-applied Mark keeps the longer timer, so Wither's +1 is a no-op on Mark too. 2026-11-11: Tripped was folded into Slow — Trip leaves Slowed 2, a stack debuff, so Wither's +1 is +1 Slow stack there)*, and still fires on debuffs from any source, not only Cory's. *(2026-12-18: the statuses applied outside apply_debuff — Taunt, Fear, Tree, Exposed, Wear Down, zone Weaken, Lowered Defense, Frostbitten — now reach Wither too, given a provisional charge: +1 tempo, +1 attack, +1 stack, or a real Weaken stack for the zone; Exposed is skipped)* Decide what a charge means per debuff.

## Art: Packs First

The purchased packs (catalogued in [`docs/ASSET_PACKS.md`](docs/ASSET_PACKS.md): Craftpix tilesets and props, MonsterKit battlers, the NPC packs, the Mana Seed base) are the game's art. **Whenever a pack already shows a thing, use that piece — never design your own version of it.** High ground is the pack's cliff tiles, a gate is the pack's arch, a headstone is the pack's headstone, a digger wears an NPC sheet; procedural meshes or coloured boxes standing in for any of these are wrong. Bespoke art is for what the packs genuinely lack (the Rat King's nest, say): draw it in the packs' palette and texel size so it sits in unison with them, and say in a comment that no pack covers it. The point is one look, with nothing that reads as placeholder.

**Enemies have no walk cycles** (designer, 2026-11-04): only their attack and action boards animate. Moving, an enemy shows its idle pose and steps (`SpriteEnemyFigure._drop_walk_cycle`); don't cut or wire enemy walk strips.

## Card Taxonomy

The designer's card web — Playable (Offensive / Defensive / Utility — there is no Power type; a card that stays in play is a Maintain card of its own type), Instant, Unplayable, Enchantment; Attack and Spell as the shapes under Offensive; tags, not behaviour, decide — is written down in [`docs/CARD_TAXONOMY.md`](docs/CARD_TAXONOMY.md). Read it before adding a card or anything that says "attack", "spell" or "offensive", and use `Card.is_offensive()` / `Card.is_attack()` rather than the raw `card_type`.

## Narrative Canon

The story, world, and characters are documented in [`docs/STORY.md`](docs/STORY.md) — the canonical worldbuilding bible (Olorin, the four Acts, the bestiary, and how the narrative maps to existing systems). Read it before adding story, quest, world-theme, or enemy content, and keep it updated when story decisions are made.
