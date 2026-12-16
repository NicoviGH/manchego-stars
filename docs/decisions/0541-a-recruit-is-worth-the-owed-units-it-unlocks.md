---
id: 541
title: "A recruit is worth the owed units it unlocks, and a win ends an open chain"
date: "2026-12-16"
section: "Combat System"
issues: [849, 510]
---

# A recruit is worth the owed units it unlocks, and a win ends an open chain

**Decided (2026-12-16, #849, #510 step 9).** Amends ADR 0452 (an owed recruit no one may Talk yet
is a recruit to spare) and ADR 0475 (the planner forfeits what the record's clean clear loses).
No new weight; the rank and the cap are untouched.

**The gap.** An owed unit no blue may Talk yet can still be had through a chain: an owed recruit R
on the field that the game would let Talk it once R joins. Nothing priced the chain. Recruiting R
was worth one unit, so the chain ran late, and a win that ended the chapter with the last link
unrecruited forfeited nothing for it (only its death was priced, ADR 0452).

**What changed.**
1. **The chain (`bot.lua` `recruitsOf`).** For each talker recruit R (owed or not: a Talkable recruit that alone opens the way to an owed unit chains too), `unlocks` lists the owed
   units on the field no blue may Talk yet (a loose red, or a green no blue may Talk) that R may
   Talk over (`mayTalkOver` with R as the talker: the game's `CheckForCharacterEvents` reads the
   two charIds and the event flags, never R's side), and on through each of them, transitively.
   `ctx.recruitUnlocks` carries it; `Goals.recruits`/`Goals.list` put it on R's goal (`g.unlocks`).
2. **Its worth has one owner, `Goals.worth`:** a recruit's goal is worth one more `W.death` per
   unit it unlocks (their items are not read, as a loose unit's are not). The planner's goal term,
   its win-want read and the Talk job (`talkWorth`, which now passes `g.unlocks`) all read it.
3. **A win ends an open chain (`Goals.forfeited`).** An owed unit a feasible recruit row unlocks
   is forfeit (`owed:<id>`) when the plan wins, or when it shuts every feasible row that unlocks
   it (the unlocker's death, its date). The planner's `owed` set takes the units a FEASIBLE row unlocks too
   (a green no blue may Talk yet included; a stalled row's chain holds nothing). One predicate,
   a row's own goal or a goal it needs shut, says a row is gone, for the ledger and the chain. ADR 0452's reason for no forfeit on a win, "a row
   nobody can take would hold the Seize for good", does not hold here: the unlocking row can be
   taken, and it stalls as any row does (`ctx.quietGoals`), which ends the chain's hold too. With
   no feasible unlocking row, only the death counts, as before.
4. **The record (`botrun.lua`).** A red unit first seen gone in the act or phase that ended the
   chapter (the ending unloads every unit) is no departure: its reason is `ended_unrecruited`
   (where `left_map` stood in the order), with no `boardTurn`, so no retry remembers a departure
   for it. It is decided where the run ends, on a record count: a departure first seen in the last
   record, or in the one before it when that was an act able to end the chapter (a Seize or a
   kill) whose unload `api.won()` flipped a frame after, is the ending's; any other departure,
   in whatever phase, stays `left_map`.
5. **The memory (`timeline.lua`).** A green recruit whose blue entry loads in another slot is
   `turned`, as a red one already was (a green that walks off while a same-character green or
   red loads stays `left`: only a red's change of side, or a green's to blue, counts). Read as `left`, `Timeline.deadlines` dated its recruit
   goal (`Goals.scriptedCloses`) to close on the turn an earlier attempt Talked it over.

**No chain, no change.** With no owed unit that no blue may Talk, `unlocks` is empty: no new
`canTalk` read is made, no goal carries `unlocks`, `Goals.worth` and `Goals.forfeited` return
what they did. Items 4 and 5 change no score: 4 is the record's label, 5 the memory of a green
recruit (a retry's behaviour changes only where an earlier attempt recruited one into a new slot).

**A win is charged once.** A loose unit an untaken recruit goal unlocks is priced through that
goal: its worth counts the unit and its chance carries the `(1 - pWin)` discount, so the win's
cost to the unit is paid there. The planner's loose-unit term (ADR 0452: `W.death * (spared - 1)`)
then reads only the blows on such a unit, not the win's discount again; a taken goal's chance is 1,
so its unlocked unit still pays the win in its own term; so does one whose row is not feasible (nothing of it is held). The rank's forfeit (item 3) orders the
win before either is read.

**Measured (lap v350g, vanilla Ch10, campaign s4005: Marisa missed in 8 of 11 attempts).**
- Every `left_map` Marisa had `boardTurn` = the attempt's last turn: alive at the Seize.
- Attempts 7 and 11 (#849's question): Gerik joined on turn 6, his Talk job on Marisa was assigned
  every turn after (`chosen` 1), and no Talk was ever offered: every march that brought him into
  her reach read over the death cap (`march.best.max_die` 0.21 to 0.74), and she strikes him. On
  the last turn her row was feasible and the Seize forfeited it (`forfeits` 1); every plan
  without the Seize was over the cap, so the Seize was the one admitted plan (`M.outranks`:
  admission before forfeits). Not a separate pricing gap: the cap decided, as ADR 0384 has it.
- Innes, Gerik and Tethys (greens recruited into new slots) were remembered as `left` on the turn
  after their Talk, which dated their recruit goals in every retry (item 5).

**Proof.** Each fails on the code before its change. `test_bot.lua`: I's recruit unlocks G and,
through G, M; I's goal and L's Talk job are worth three units; the Seize forfeits G and M beside
I's row (pass on purpose: no chain prices I as one unit; a stalled row or no chain forfeits as
before). `test_goals.lua`: a row shut through a goal it needs ends the chain; the win, the only unlocker's death and a win in the plan that takes the
unlocker forfeit the chained unit; another feasible row or taking the unlocker keeps it; a stalled
row does not; `Goals.worth` counts each unlocked unit. `test_botrun.lua`: a recruit on the field
when the chapter ends (player act and enemy phase) is `ended_unrecruited` with no departure turn.
`test_timeline.lua`: a green recruit's new slot is `turned`, `deadlines` remembers no departure, and a green walking off beside a same-character green stays `left`. `test_bot.lua` also: a non-owed Talkable recruit chains; a win is charged once; only a feasible row's unlocked units are owed. `test_botrun.lua`: an unload a step before `api.won()` flips is still `ended_unrecruited`, an earlier or mid-phase escape `left_map`.
