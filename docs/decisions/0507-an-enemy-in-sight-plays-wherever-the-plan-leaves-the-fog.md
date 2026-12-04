---
id: 507
title: "An enemy in sight plays wherever the plan leaves the fog"
date: "2026-12-04"
section: "Combat System"
issues: [764, 739, 510]
---

# An enemy in sight plays wherever the plan leaves the fog

**Decided (2026-12-04, #764, found sizing vanilla Ch19; answers #739's open hypothesis).** A red
unit in sight on the board the plan is read on plays in both judged enemy phases, and its tile is
lifted out of the fog for their danger reads, whatever fog the plan's staged units leave it in.
`sight.plays(u)` now says yes for such a unit (`inSight`: the board read's reds not `fogged`),
beside a retry's memory (ADR 0399) and a placed ghost (ADR 0455). No new weight; the cap, the rank
and the fog read are untouched.

**Why.** Every enemy decision in the judged phase starts with the game's map refresh
(`M.decisionCalls`: RefreshEntityBmMaps). In the red phase that rewrites each red's US_BIT9 to
what our units see where the plan stood them (bmmap.c RefreshUnitsOnBmMap, the "yes red phase"
branch). `decides` reads that bit, so a plan that walked away from an enemy in plain sight hid it
from every decision after the first, and the enemy read no strike. The game's AI ignores the fog
and strikes. Vanilla Ch19 s4009 attempt 1 (trace `k19i`, turn 3): Marisa (charId 22) used a
Vulnerary on (19,19), out of sight of Druid 153 (classId 0x2F, Nosferatu) that stood in sight on
(22,17). The two plans that moved her read her death at 0. Two replans later, with the Druid now
fogged at the board read and played as a ghost from that same tile, the same position read 0.39.
The Druid struck from (20,18) for 18 and killed her. A ghost covered only an enemy already fogged
when the board was read, so the plan that hid the enemy was the one plan that could not see it.

**The army's reply strikes only what it could target.** Between the two judged phases the army's
reply (`armyReply`) may now strike more reds standing in fog: a remembered one, a ghost, or one in
sight at the read that the first phase walked into fog. The game lists no unit on a fogged tile
as a target (bmtarget.c), so a strike on a red whose fog bit is set is read only from a tile
within the striker's fog view range (`M.replyStrikable`; the range is the game's own
GetUnitFogViewRange: the chapter's vision, +5 for a thief, plus the Torch's turns). Before, a
long-range tome could read a kill on an enemy six tiles into the fog.

**What it is not.** It does not lift the fog: an enemy the board read shows nowhere still plays
only as a retry remembers it or as a ghost. Closings' looter replay (`s.closings`) still asks
`s.knows`: there no plan is staged, and a looter that walks into fog on its own move is the case
#713 left out on purpose. In the lookahead's second phase an enemy that was in sight keeps
playing even if the first phase walked it into fog, as a ghost already does.

**Proof.** The new `test_sight.lua` check fails on main (`plays: a red in sight on the board as
read`). Replay `k19j` (Ch19 s4009 a1, vs main's `k19i`): Marisa's turn-3 read is 0.12 against
the Druid and enemy 146 (main: 0), and she lives. The game is not better for it: every plan on
turns 3-5 is now over the cap (main read some under it falsely), and the try is lost on turn 11
(main won on 13), with Innes, Dozla and Ephraim dying to over-cap plans and Vanessa and Saleh on
turn 7 to four enemies all in fog at the turn's start. Those are Ch19's known blockers (no plan
under the cap with ~48 reinforcements; killers in fog), now read honestly instead of at 0.

**Cost.** More enemies decide in each judged phase. Turns 1-2 of `k19i` and `k19j` played the same
plans on the same boards; their decision frames were 4,565 -> 4,494 (turn 1) and 87,767 -> 93,708
(turn 2, +6.8%). The two whole tries are not comparable (455 s for 13 turns against 708 s for 11:
the branch's try had more turns with no plan under the cap, which search wider).
