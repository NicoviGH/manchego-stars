---
id: 500
title: "A looter's theft buries its chest's item"
date: "2026-12-01"
section: "Combat System"
issues: [767, 764, 510]
---

# A looter's theft buries its chest's item

**Decided (2026-12-01, #764 R8 order item 2).** Builds on the looter's loot goal (ADR 0498) and
the theft forfeit (ADR 0475). No new weight; the rank's order is untouched.

**Why.** R8 item 2 read "a release's striker that is sent but never arrives" (Ch16 loot, Ch19's
west chests). Three trace readers and one instrumented replay (`l808a`, Ch16 s4005, 3 tries)
showed that the missing striker is not what loses Ch16's looted chest. In R7, four Ch16 tries
lost the west thief's (3,12) chest. In three of them (R7 s4005 a2, s4007 a1, `l808a` a3), the
thief stole from a unit beside it *after* looting and was then killed, and the kill gave back
the stolen item, not the chest's. In one (`l808a` a2) the thief outran the striker and the
chapter was won with it alive.

The game decides it. `ActionSteal` puts the stolen item in the thief's first empty slot
(`UnitAddItem`, bmmind.c), after the chest's item, and a thief the game flagged `US_DROP_ITEM`
(the referee's read: a decision reads the bag only while it is in sight, ADR 0498's 2026-12-10
amendment; ADR 0389, 0455, 0399) drops only its last
item (`GetUnitLastItem`, bmunit.c:1374, read at bmmind.c:649). So a looter's theft loses the
chest whatever it takes.
`sight.pilfer` already flags a theft that pushes a *spoiling* item out of the drop slot
(`lostBefore`), but "spoiling" is the steal list's rank above the boosters (ADR 0379). (3,12)
holds a Tomahawk, a weapon, which is on no steal list (`AiGetItemStealRank` -1). So the theft
read as given back, and the planner left the unit beside the looter (in `l808a` a3, Marisa
wounded it to 9 HP, stood beside it, and was robbed twice).

## What changed

- **Planner (judge's theft loop):** a theft by a red that holds a loot goal (`st.loots`)
  spoils the clean clear like a theft by a thief that keeps its loot: it forfeits
  `stolen:<robbed id>` and records the thief for the mend (`st.thieves`). The mend then moves
  the robbed unit out of reach or kills the looter first. The stolen item is not offered to the
  hand-off (`st.stolen`): the chest is buried whatever item is taken. A holder the same way
  surely kills is still charged its death only.
- **The planner owns this read, not `sight.pilfer`:** sight cannot tell a looted chest's item
  from a unit's own drop item; the loot goals that can are the planner's.
- Nothing changes for a thief that looted nothing: its theft is still given back at its fall.

## Not done

- **The chase** (`l808a` a2): the loot release sits on the thief's current tile, and a thief
  moving 6 a turn toward its escape stays ahead. One case of four.
- **Ch19's west chests** are not a striker problem. The thief arrives in fog (ADR 0386: no
  arrival is remembered unseen) and loots on turns 7-9 while the army is 6-10 tiles away. The
  chest jobs drop once their route loss climbs past the middle wave, and 79% of loot-turn plans
  were fallbacks with no admitted plan: R8 item 3.

## Proof

- `test_bot.lua`: a looter's theft of a non-spoiling item moves the robbed unit off the thief's
  tile and forfeits nothing; the same theft by a thief that looted nothing leaves it there.
  Fails on main.
- Replay `l808b` (Ch16 s4005, 3 tries) against main's `l808a`. Try 1 is the same game (no
  looting). Try 2 is the same game until turn 10, the first turn a loot goal exists and so the
  first the rule can act. The west thief looted (3,12) in tries 2 and 3, and **the chest was
  won back in both** (main: lost in both, to a chase in try 2 and a theft in try 3). Neither
  try is clean: Innes died on turn 17 of try 2 and Moulder on turn 13 of try 3, both on turns
  where every plan read over the cap, with no theft forfeit in the chosen plan (R8 item 3).
