---
id: 538
title: "A healer's stock is the staves it heals with"
date: "2026-12-15"
section: "Combat System"
issues: [754, 640, 510]
---

# A healer's stock is the staves it heals with

**Decided (2026-12-15, #754, #510 step 9).** Extends rule B of the prep screen's spare rule
(`prep.lua` `shortfall`; Nicolas 2026-11-15, #510 comment 6896261936): a unit takes a spare of a
type before its last one breaks. It already ran on staves, but it never fired for a healer.

**The fault (vanilla Ch21 s4003, lap v347).**
- L'Arachel (0x19) came with a Mend at 6 of 20 and a Torch. The convoy held a full Mend.
- The rule counted every staff as stock: 6 + 10 = 16 uses. Its bar was half the fewest full uses
  on offer, and a Rescue or Latona holds 3, so the bar was 1.5 uses. She took nothing.
- Her Mend ran out on turn 14. Ephraim, one of the two units whose weapons hurt Lyon, sat at
  3 HP for the 17 turns left, so every plan that struck Lyon risked the game, and the attempt
  ended stuck.

**The rule.**
1. **A staff heals only if the bot heals an ally with it** (`Sight.HEAL_STAVES`: Heal, Mend,
   Recover, Physic). The game's heal amount (`GetUnitItemHealAmount`, bmitem.c) adds the
   holder's power for any staff, so a Torch read as a 7-HP heal. Every prep heal read goes
   through one harness helper, `INSPECT.healOf`, which reports none for any other staff.
2. **A healer's staff stock is its healing staves** (`counts`): the uses of those alone. A Torch,
   a Barrier or a Restore is no heal and answers no shortage, in the convoy take, the shop and a
   full bag alike.
3. **The bar is the healer's own staff**: half the fewest full uses among the healing staves it
   holds, not the fewest on offer. Weapons keep their rule unchanged.

4. **A staff that heals nothing arms no one** (`arms`: `M.armed` and the ledger's). A Cleric
   holding only a Torch is served with the unarmed, first, not after them.

**What changes.** A healer whose staff is under half its full uses takes the convoy's best
healing staff that it can use, or the shop sells it one. A unit holding only a staff that does
not heal (a Cleric with a Torch, a Sage with a Restore) is read as holding no heal and is given
one: a staff user with a heal is one more healer, which is what the team asks for (ADR 0539).
Nothing else in prep reads a staff differently.

**Not decided here.** Whether a lord should be risked near the 16-quiet-phase stall limit
(ADR 0439 ranks any game-over risk below holding) waits for a measure with the healer stocked.

**Measure.** One replay of the stalled game (ADR 0430): Ch21 from s4003's lap-v347 save.
