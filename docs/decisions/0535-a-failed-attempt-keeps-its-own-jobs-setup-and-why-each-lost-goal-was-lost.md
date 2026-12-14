---
id: 535
title: "A failed attempt keeps its own jobs, its setup, and why each lost goal was lost"
date: "2026-12-14"
section: "Combat System"
issues: [849, 764, 510]
---

# A failed attempt keeps its own jobs, its setup, and why each lost goal was lost

**Decided (2026-12-14, #849 step 1, part of #764).** A retry remembered only what the enemies and
the map did (ADR 0467). It kept nothing of its own plan, so a goal lost with no death left no trace,
and every Ch9 retry of lap v344 sent the same unit from the same tile into the same failure. The
attempt's timeline (`timeline.lua`, still the one owner of what a retry knows) now also keeps:

1. **`setup`**: the prep's team pick, the deploy order, each unit's start tile and bag, the style
   played, botrun's trades and bag sends, and campaign.lua's buys and supply (`Timeline.withPrep`:
   botrun never sees the prep, so campaign.lua puts it on the timeline it keeps).
2. **`jobs`**: one per goal (a village, chest or recruit), keyed between attempts by
   `Timeline.goalKey` (a recruit by its character, since its slot differs on a retry). One reading a
   turn, from the turn's first decision that priced jobs: the holder (the unit whose chain took it,
   else the unit the decision sent there: a chain is not every sending), its turns there, chance,
   HP, and its march's `admitted` and worst death chance; the ledger's status and closing. When a
   goal has no holder on a reading, the last holder's own price is kept (`was`). The ending comes from
   the end record: taken (turn, by whom), or the record's own reason (closed, left_map,
   killed_before_talk, ...) and the last turn it could be had on.
3. **Why a lost goal was lost** (`Timeline.jobWhy`), in this order: `unassigned` (no holder at any
   reading), `holder_died`, `forfeited`, `late`, `stalled`. A read is in time when its way there ends
   by the last turn the goal could be had on. **Forfeited**: once in time, the holder's best plan was
   over the cap, or it dropped the job while in time, or the decision's plan gave the goal up (the
   ledger's `closed`). **Late**: no read of the holder was ever in time.
4. **Each death** gains the job its unit held and the move that exposed it (its last player-phase act).

The record changes no play. It is what R9 steps 2 and 3 read: who to send, with whom, and from where.

**Why forfeited comes before late.** On the 36 Ch9 attempts of lap v344 (s4002, s4003, s4007), every
lost (11,15) village and almost every lost Amelia reads `forfeited`: the holder was in time, was hurt
on the way, and dropped the job in reach over the cap. On s4003 attempt 1, Tana was one turn from the
village on 2 HP on turn 4. Sending a sturdier or closer unit would fix that, but so would an escort or
healer, which needs no new team. So the record names the forfeit, and keeps the holder's distance at
every reading for the prep to read.

Proof: `test_timeline.lua` covers each cause, the readings and the setup on synthetic events, and the
recorded Ch9 witness (`fixtures/timeline-ch9-v344-s4003-a1.jsonl`).
