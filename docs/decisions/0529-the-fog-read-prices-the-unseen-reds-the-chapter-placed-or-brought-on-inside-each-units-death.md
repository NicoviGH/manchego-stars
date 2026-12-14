---
id: 529
title: "The fog read prices the unseen reds the chapter placed or brought on, inside each unit's death"
date: "2026-12-13"
section: "Combat System"
issues: [764, 510]
---

# The fog read prices the unseen reds the chapter placed or brought on, inside each unit's death

**Decided (2026-12-13, #764).** A fix of the threat model and of where its reading counts. It
amends ADR 0400 §3 (the fog read is a tie-break) and ADR 0456 (its sum), and retires the
strike of the strongest kit seen so far, stood at the nearest unseen tile within six tiles.
**It changes how every plan on a fog chapter is scored:** the fog read now enters admission.

**The model error.** A death survey of the vanilla trace store (`c25b145e3745`) found 49 player
deaths (19 events) on plans that read 0% death, the killer each time a red in fog. In all 49
the victim had no fog read at all. Two are from Dec 12 (lap `l828`, vanilla chapter index 61),
on main's fog read:
- **s4005 attempt 1, turn 2.** A Pegasus Knight (charId 0x22) on (0,9) died to a bow
  Bonewalker (slot 164) that stood since turn 1 on (0,16), never seen. The fog is the
  chapter's vision 3, a thief's 8 (`GetUnitFogViewRange`; this fits every red's fogged flag
  in both traces, 0 mismatches). The thief on (0,7) saw every tile within 6 of (0,9), so the
  read found no unseen tile in its six-tile reach and read 0. The Bonewalker's reach was 7
  (MOV 5, bow 2).
- **s4007 attempt 1, turn 8.** A mage (charId 0x0C) on (0,15) took three strikes: a Revenant
  the judged phase played (7), then a Bonewalker (slot 163) and a Mogall (slot 156) that
  had stood in fog since the chapter began, never seen (6 and 3). The read had unseen tiles in
  reach, but it priced one strike, the strongest seen kit's, which alone kills nothing.
Neither killer was an arrival (ADR 0456 reads those): both were placed by the chapter before
turn 1. And the read could not have mattered anyway: it ranked after `value`, last.

**The call.**
1. **What is read.** Every red the game's data puts on the field that no one has seen this
   attempt (`seen`, botrun's) and no retry remembers:
   - **the reds the chapter placed** (`sight.garrison`): botrun tells the sight, with each red
     on the attempt's first board (its turn-0 stamp, ADR 0449), the tile it stood on, fogged
     or not. That is the chapter's own unit placement, not where the red stands now.
     `Bot.unseenGarrison` keeps the ones still in their slot under the same character;
   - **the arrivals of the turn events**, as ADR 0456 reads them (`Bot.unseenArrivals`).
   A red seen this attempt is a ghost (ADR 0455), and a remembered one the retry's (ADR 0399):
   the judged phase plays both. Nothing else is read: the strongest seen kit is gone, as every
   red it stood in for is now read from the game's data.
2. **Where it stands, and how likely.** As ADR 0456 has it for an arrival: a placed red first
   acts in turn 1's enemy phase, so before turn T's it has moved T − 1 times
   (`Bot.GARRISON_TURN`). On turn 1 it stands on its placement tile; later it may be on any
   unseen tile its moves reach from there, each alike, and strikes from the nearest one in its
   own MOV + reach (its MOV, its longest weapon range: `Board.itemsReach`), counted by the share of
   those tiles in reach (`arrivalRegion`, `arrivalFrom`, `present`). No fixed reach: each red
   reaches as far as it does.
3. **Where it counts.** In each unit's death: `1 − (1 − phase)(1 − fog)` (`protect` in
   `Planner.plan`), so both admission stages, the over-cap order, `max_die`, `sum_die` and
   botrun's grading read it; a paid green's fog joins `green_die` the same way. `fog` is no
   rank key any more (`M.outranks`); it is recorded on the rank and each protected entry.
   - **Only where the chapter goes on:** the fog is scaled by `1 − won` (`st.fogPaid`, the one
     owner protect, `green_die` and the mend read). A plan that wins this turn meets no enemy
     phase.
   - **The mend reads it:** its units at risk are read on the capped death (`Board.capDie`), so
     a plan over the cap for its fog alone has the fogged unit try its other acts.
4. **Stage 3 of admission (#843, decided on the data below).** It applies when no plan the game
   lets be played passes stage 2 with the fog, but one passes with the fog part taken out
   (`Board.capDieFree`, the next phase's death less its fog: `Board.without`, the one owner of
   taking an independent part out, which botrun's `givenCounter` now calls).
   - The decision stands at stage 3 (`restage()`), and admission keeps each plan's third
     verdict (`admitted3`).
   - Inside it the fog still counts in each death the rank reads (`max_die`, `sum_die`), so of
     two plans alike up to there the one with less fog wins.
   - With none admitted even without the fog, stage 2 stands and the fallback is ADR 0517's.
   - The record counts these plans (`stage3_admits`), and botrun's fallback anomaly reads
     stage 3 as it does (`Botrun.capMax`).
   - **Why.** The case for the fog in admission is the 41 of 49 deaths where a plan passed the
     cap with the fog, and stages 1 and 2 still choose among those. Stage 3 changes only the
     turns where none passes with it. There the fog is an estimate spread over unseen tiles, and
     the replay before it (`fp2`, below) fell back 14 times, each over the cap for the fog alone.
     It cost an attempt nine turns, and neither side lost anyone.
5. **The finalists' calm tile** (ADR 0530, #842) counts the same unseen reds. A tile is calm
   only when no known red reaches it and the fog read's own reach read (`reaches`: the region
   and reach `die` reads) finds no unseen one there (`Planner.calmOf`).

**Why admission, not ranking (the data).** Of the 49 deaths, 41 had at least one plan the
planner admitted that left the victim farther from the killer than the killer's own strike
reached (the decision's `considered` plans, killer on its true tile). The fog read ranked
after progress and `value`, which almost never tie, so a tie-break could change none of
them. Only admission can.

**The risk ADR 0400 records.** Priced inside the cap, the old read froze the bot on Ch6: it
stood the strongest kit on the nearest unseen tile, for certain, beside every unit near the
fog. Its calibration in the survey's 622 games bears this out: 17 unit-turns read 0.7 or more
and none died, while the 49 that died read 0. The new read counts each red once, from where the
game placed it, by the chance it can be there, which spreads as it could have moved. It is
still an estimate (below). What to watch in the laps: `stage2_admits` and fallbacks on fog
chapters, and turns with no progress.

**Estimates, said where they are made.**
- Inherited from ADR 0456: Manhattan reach with no terrain (it over-reads), the tiles of the
  region taken alike, the arrivals' stats one draw of the RNG, and the read using which
  unseen tiles a hidden unit holds (`held`).
- A placed red's strike is asked once per kit and tile, from the first of its reds' tiles
  asked. The kit is what the strike reads: class, items, level and AI (`ai_config`, `ai1`,
  `ai2`, so a red that holds its tile and one that roams are asked apart). The tile it strikes
  from, and stats beyond its level's draw, may differ. The cost is one AI decision a kit, not a
  red.
- The fog's strikes are read on the HP the phase is expected to leave and joined to it as
  independent, and against the board as it stands, not as the plan leaves it (a unit the plan
  moves to block a path does not block it here).
- A red loaded otherwise (an area, a death, a talk, a single spawn) is not read.

**The five tests (ADR 0396).**
1. It names quantities the game produces (its placements, its loader, its AI's strike) and the
   planner's own (the chance to die, the cap).
2. It bans nothing: it raises a death the cap orders, as any other.
3. It holds on every objective and style: it reads only where the fog hides tiles, and every
   style's cap judges it.
4. It repeats no ordering: the fog key is removed, the death is the one owner.
5. Its rule names no unit, chapter or turn; the witnesses are above.

**Ch19 (the #764 blocker).** Its traces are not on disk; its records are. Since ADR 0456 (463
Ch19 attempts) 409 green deaths had a killer the judged phase never played: 343 were reds the
chapter placed (264 on turn 1, 63 on turn 2), 49 arrivals, 17 unknown. The placed ones are now
read, and the arrivals now count. A green is not admitted on: its death ranks through
`green_die`, within a turn of the most progress. On turn 1 every plan meets the same placed
reds where they stand, so the read will rarely tell those plans apart (estimate above).

## Proof

- Unit tests, each failing on main (run against main's `bot.lua`, `planner.lua`, `sight.lua`
  and `botrun.lua`: 15 assertions fail in `test_bot.lua`, one in `test_botrun.lua`, and
  `test_sight.lua` raises): a unit beside the tile a placed, unseen red stood on reads its
  strike as its death, careful's cap refuses it and the unit walks away; on turn 1 the red
  strikes from its tile; one too far reads none; a red seen is never asked; two placed reds of
  one kit are asked once and kill together; a free tile, its own tile free to it; never from
  the unit's tile; a green meets it; the fog is no rank key; botrun tells the sight each start
  red's tile, never an arrival's; the sight keeps it across a re-told stamp and drops it for an
  arrival in the slot.
- Stage 3 and the calm read, each test failing with its change reverted:
  - every plan over the cap through the fog alone is admitted at stage 3, with no fallback, and
    the tile with less fog is played;
  - `capMax` reads stage 3 without the fog;
  - `stage3_admits` counts such a plan;
  - a tile only a hidden placed red reaches is not calm;
  - the fog read's strikes go through the phase's memo: the same board asks nothing more, a
    moved neighbour asks again;
  - a plan that wins for certain asks the fog read nothing.
- A guard, already true before the cuts: a unit the phase kills for certain asks no fog strike.
- More tests, from the review of #843, each failing with its change reverted: a plan that wins
  meets no fog; placed reds of another level or AI are asked apart; the mend mends a plan over
  the cap for its fog alone. Three guard tests fail when the rule they guard is removed: with no
  tile hidden the read is none; a red seen and hidden again, a dead one and one in sight are not
  read.
- **Cost in real play.** Vanilla index 61 from `l828-g764-cs-s4005`, `attempts --attempts 3
  --jobs 3`, run back to back. Branch `fp2` started at load 29.5 and ended at 7.5 (`uptime`);
  main `fp2c` (0aa89309) started at 7.1 and ended at 14.3.

  | | user+sys CPU | decisions | CPU s a decision, per attempt | turn 1 (same board, 9 decisions) |
  |---|---|---|---|---|
  | branch | 774 s | 553 | 1.71, 0.95, 1.59 | 26,965 frames |
  | main | 787 s | 449 | 2.23, 1.19, 1.80 | 28,192 frames |

  These runs play different decisions, so they do not compare a decision's cost; the
  measurement on identical boards is below.
- **The same games' play** (one start, a lead):

  | | a1 | a2 | a3 |
  |---|---|---|---|
  | branch | won, 14 turns, chest skipped | **clean**, 23 turns | **clean**, 14 turns |
  | main | won, 11 turns, chest never offered | won, 16 turns, chest closed | **clean**, 14 turns |

  - No deaths on either side.
  - The branch had 14 fallback decisions (0, 5, 9) and main none. In every one, each unit over
    the cap was over it for the fog alone: its death without the fog was under the cap. This is
    ADR 0400's risk, measured. The fallback still plays the least excess, the fog in it, so no
    unit died and two of three attempts cleared clean.
  - It cost a2 nine turns. Stage 3 (call 4) was built on this.
- **With stage 3 and the calm read**, the same 3 `attempts`, back to back. Branch `fp3` ran
  from load 5.1 to 6.0; main `fp3c` (b7759e32, with #842) from 5.7 to 6.4.

  | | a1 | a2 | a3 |
  |---|---|---|---|
  | branch | won, 14 turns, 1 death | **clean**, 13 turns | **clean**, 11 turns |
  | main | won, 14 turns, 1 death | won, 16 turns, chest closed | **clean**, 14 turns |

  - **Deaths.** Branch: 0x09, turn 9, over the cap (read 0.32, no fog on it; no plan passed
    the cap even without the fog). Main: 0x05, turn 13, over the cap (read 0.81).
  - **Fallback turns:** branch 1 (turn 9 of a1), main 1 (turn 13 of a1).
  - **Admission:** stage 3 admitted 18 plans (2, 3, 13) and stage 2 two; main admitted 3 at
    stage 2.
  - **First clean attempt:** branch 2, main 3.
  - **Cost:** CPU user+sys 804 s over 420 decisions against 753 s over 478. These are not the
    same decisions; see the next item.
- **Cost on identical boards (#843 re-review).** In one run, each decision of turns 1 to 5 was
  planned by both main's planner (b7759e32, loaded from its own copy) and the branch's, on the
  same board, back to back. Each had its own phase cache, they took turns going first, and only
  the branch's plan was played. This was a temporary harness, not committed. 3 attempts gave
  33 decisions; the load went from 6.9 to 6.0.

  | | planning CPU | per decision | main first | branch first |
  |---|---|---|---|---|
  | branch | 270.8 s | 8.21 s | 146.6 s | 124.2 s |
  | main | 250.5 s | 7.59 s | 139.8 s | 110.8 s |

  - **Result:** the branch is **8% slower** a decision (1.081 in total; 1.049 and 1.121 by
    who went first; median per decision 1.037). That is outside the noise between the two
    orders.
  - **Cause, profiled** on the branch over 74 decisions of 3 attempts (730 s of planning):
    - the fog read's death took 45.2 s, nearly all of it (44.4 s) in `sight.strike`: 6,745
      strikes, about 6.6 ms each, about 91 a decision. These are the placed reds' kit strikes
      this ADR adds; main asks only the arrivals' and one seen kit's.
    - The candidates the re-review named cost almost nothing: the calm read and its
      `reaches` 0.00 s (110 calls), `capDieFree` 0.01 s (14,628 calls), and the region walk
      and odds 0.7 s.
  - **Memoisation tried, not kept:**
    - Keeping each death per unit, tile and HP for the decision changed no game and saved
      under 1 s of 730.
    - Keeping the kit strikes for the phase, keyed by kit, tile and unit, cut them by 24%
      (5,133). But it changed the games: a strike was reused after the units beside the tile
      had moved.
  - **Two exact cuts, kept** (the re-review's):
    - **The phase's strike memo.** The fog read asks its strikes through the bot's own strike
      memo (`strike`), on its exact key (`strikeKey`): the target and the striker with their
      HP, level and items, the tile, `from`, the map, every unit not red, and the reds the
      striker's AI reads, each with its tile. A board the strike cannot tell apart asks the
      game nothing; a neighbour that moved asks again.
    - **No read on a plan that wins for certain.** Its fog is paid at 0, so no fog death is
      asked for it. A unit the phase leaves no HP already read none (the read's `hp <= 0`),
      and a red with no chance to reach the tile was already asked no strike.
    - **Same games.** The same 3 attempts played the same plans, acts, phases and deaths,
      turn by turn, as the run before the cuts (151, 151 and 118 decisions).
    - **No time saved.** Each run emulated the same frames (652,257, 554,317 and 430,879),
      so neither cut spared a strike here. Every decision follows a unit's move, which changes
      the exact key. A winning plan's tile is also read by the plans that do not win, which
      share the decision's memo.
  - **Re-timed** with the same harness, cuts in (`uptime` load 6.5 to 6.4):

    | | planning CPU | per decision | main first | branch first |
    |---|---|---|---|---|
    | branch | 326.8 s | 9.90 s | 177.2 s | 149.6 s |
    | main | 301.0 s | 9.12 s | 169.3 s | 131.7 s |

    The ratio is 1.086 (1.047 and 1.136 by order; median 1.057), the same 8% as before the
    cuts.
  - **Accepted: the read the deaths showed missing.** The residual is the strikes this
    decision adds, one per kit, tile and unit, and each is a real game read. That is about
    0.6 s on a decision of about 8 s.
