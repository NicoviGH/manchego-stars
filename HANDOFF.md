# Handoff - Manchego Stars live state

**Read this from main** (`git show main:HANDOFF.md`): on a feature branch this file is the copy
from when the branch was cut, and may be days old.

`HANDOFF.md` is live state only: where the tree is, what is in flight, what is owed, what to do
next. **Settled decisions live in `docs/decisions.md`**; how-tos live in the files they are about;
operating rules in `CLAUDE.md`/`AGENTS.md`; findings, scope and backlog on GitHub issues. Nothing
here should still be true in a month. Before a context rollover, warn Nicolas, refresh this file,
and start a fresh instance; don't rely on auto-compaction.

**#510's work, issues and PRs, is tracked on GitHub only:** #510 → #640 (step 9) → #764 (the
redesign, worked now) and the symptom groups #752, #753, #754; step 10 is #751. The day-by-day
log that used to sit here is in this file's git history and on the issues.

## Next session starts here (2026-12-05; main is b4a9918a + HANDOFF commits)

**Do next: build the playout judge (#764 plan comment 7427701687).** For each decision, take
today's search's 4 finalist plans and play each through the game's own enemy phase, cut and
rewound, 4 times with different dice (`INSPECT.skippedPhase`, PR #820). Pick by actual deaths,
then goals. Compare against main on the frozen Ch19 starts. Whole-army positions offered to the
judge come next; a learned reranker only if the judge cannot afford enough plans.

- **Merged: PR #820 (b4a9918a, ADRs 0508, 0509; #764 comment 7442476112).** It records why the
  four army principles are parked: on Ch19, 5 starts x 3 attempts, 0 vs 0 clean clears, 8 vs 9
  wins, 70 vs 92 player deaths; code on `park/764-army-principles`. It also keeps the
  `PT_SKIPCHECK=1` probe. A cut enemy phase takes 1,834-2,739 frames against 3,924-5,491 in
  full, and ended on the same board on 3 of 4 turns. On the fourth, one extra random draw (in
  GenerateBestMovementScript) shifted the arriving reinforcements' stats. It was reviewed
  (`/code-review high`), every finding was fixed, and a fresh subagent re-reviewed the fixes.
- **Untested:** which call makes that extra draw (lead: the reinforcements' scripted moves,
  muctrl.c); the cut phase's CPU time.
- **Superseded:** the one-death-at-a-time Ch19 work below (PRs #817-#819) is history; the
  turn-3 over-cap death it named next is not being chased.

- **Merged: PR #818 (d47ffdd1, ADR 0506; #764 comment 7425816799), Ch19's turn-5 escort drop.**
  A Drop now pays the exposure of the unit it sets down (the carrier's Canto tile alone had made
  every Drop outscore the Wait that kept Mansel carried, and the per-unit cut dropped the Wait).
  Replay `k19i`: Mansel carried turns 5-9, won on turn 13 (main's `k19g`: lost turn 5).
- **Merged: PR #817 (4c523114, ADR 0505; #764 comments 7388251350, 7395060428), Ch19's first
  over-cap turn.** Ch19 sized (R7, 15 tries, 0 clean): first blocker no plan under the cap 6,
  fog killer read 0 6, Mansel lost 2, dice 1; 47 of 73 deaths came from over-cap plans. The
  forecast is calibrated (refuted as a cause). On turn 2 a 1-HP Syrene was offered only tiles
  an enemy reached (worst case 0 there tied with ten unreached tiles; board order won). A hold,
  a canto step, a step aside and the retreat now break that tie by the danger zone. Replay
  `k19g`: turns 2-4 under the cap (main over from turn 2), then the turn-5 escort drop above.
  Later over-cap turns (5, 8-10) had no unreached tile at all: Ch19's ~48 reinforcements.

- **On hold 2026-12-03, only clean chapters left:** #730 (Ch10 Amelia), #766 (Ch14), #767
  (Ch16 owed replay), #711 (Ch16 keys; Ch21's rows not reproduced). Each has one comment
  saying what reopens it.
- **Not shown clean on current code (#510 audit, 2026-12-03):** R4-R7 measured only Ch10, 13,
  14, 15, 16, 19, 21. Ch9, Ch11, Ch12, Ch17, Ch18 and Ch20 rest on the Nov-21 `b640e` lap (old
  code, some under 10/10). The final chapter cleared clean once (s4007, attempt 10, Nov-21). The
  Ephraim route is unmeasured past I_13. Whether to re-measure them, and when, is Nicolas's
  call. Not asked yet.
- **R8 item 4 dropped, both halves (#764 comment 7387588518).** Ch13 (5/5 clean in R7) and Ch10
  (4/5) already clear, so the item could move no chapter to its first clean clear. The Ch13 change
  (attempt 1 told a scripted recruit is coming, not where) was not landed: branch deleted
  unpushed, no ADR, ADR 0446 stands. The finding it left (an on-board recruit's Talk job reads
  net-negative, loss ~ his whole worth) is on that comment, untested as a cause.

- **Merged: PR #814 (20efd818, ADR 0504; #764 comment 7360676640), the looter-closed chest.**
  The ledger reads a chest its known looter closes as a kill of the looter would, so the chest
  keeps a row; only a sure kill (composed odds >= 1 - DUST, `killOdds`) keeps it unforfeited.
  Replay `k764p` (Ch16 s4009 a2): both chests opened, won on turn 18 (main's `k764m`: turn 14,
  both missed); one RNG-tail death on both. A strike gate on the row was tried and dropped
  (`k764o` played as main: the striker had acted by the turn's last replan).
- **Merged: PR #812 (d68fff60, ADR 0503; #764 comment 7359370701), Ch16 s4009 a2.** The
  assault seats the heaviest blows first; Myrrh (0x1E) carried it to 0.155 while Ephraim,
  Gerik and Saleh read 0.011, 0.013, 0 (instrumented `k764k`). A refused assault is now judged
  again without its deadliest striker, until admitted, under two strikers, or no lower. Replay
  `k764m` vs main's `k764j`: **try 2 won on turn 14** (was stuck on 47); try 1 unchanged. Cost:
  try 1's judged enemy phases 777 -> 894 (+15%). `Board.capDie` is now the one read of a
  protected unit's admitted death (planner and botrun).
- **Merged: PR #810 (8e592584, ADR 0502; #764 comment 7356337521), the lone fort boss.** A
  strike's counter is now read at the HP the plan's earlier blows leave the boss, exactly, off the
  game's hit order (`Sight.counterAt`, `Sight.cutOf`). Replays (2 tries each): **Ch21 s4009
  `k764i`: try 1 won in 24 turns** (main's `k764b`: stuck 48), three strikers on Lyon at death
  0.004; try 2 still stuck at 49. Ch15 s4005 `k764h`: try 2 won in 29 (`k764d`: stuck 39), but
  by an over-cap plan that landed; Valter's assault reads fell to 0.15-0.19, still over the cap.
- **Left, a cap question for Nicolas, not a fix:** on Ch21 s4009 a2 Lyon's counter kills every
  striker but Duessel (Ephraim 0.834 after Duessel's blow, instrumented `k764g`), so only a
  wear-down over turns wins; R6 won that start so. A safest-first assault order and the capped
  assault were both tried and dropped (ADR 0502). Recommend the next R set measure how often
  this shape stalls before any cap change.
- **Merged: PR #809 (14380906, ADR 0501; #764 comment 7352669724), item 3's Ch15 half.** Ch15
  is a Rout, and the assault's boss was only the last red, so with Valter and Caellach left on
  forts no assault was built. Now each boss gets one. Replay `k764d` (Ch15 s4005, vs `k764a`
  stuck/stuck): won in 27 turns with 3 deaths, then stuck with Valter alone (every assault on
  him over the even cap, 0.15-0.99).
- **Merged: PR #808 (524d7bb6, ADR 0500; #764 comment 7328753175), R8 item 2.** The item was
  not one cause. Ch16's looted (3,12) chest was lost in 3 of 4 tries because the thief stole
  after looting: the game appends the stolen item, and the thief drops only its last, so the
  kill gives back the theft, not the chest's Tomahawk. The planner now counts a looter's theft
  as spoiling. Replay `l808b` (Ch16 s4005, vs main's `l808a`): the chest was won back in both
  tries that looted; not clean (two over-cap deaths, item 3). **Left:** a thief that outruns
  its striker (1 of 4: the loot release sits on its current tile). **Ch19's west chests are
  item 3's:** the thief arrives fogged (ADR 0386 keeps it out of memory), the chest jobs drop
  once route loss climbs, and 79% of loot turns had no admitted plan.
- **PR #807 merged (3222fa12, no ADR, refactor):** claims and prep shopping moved from `bot.lua`
  to `prep.lua` (bot.lua's 200-local ceiling: 1 -> 24 slots free); four tile-key copies folded
  into `Board.tileKey`. No behaviour change.
- **Merged today: PR #806 (cb4019c7, ADR 0499; #766 comment 7326943215), R8 item 1, Ch14's
  door gate.** A release reads the door's walk to its front with holders not counted as walls
  (R7: the door's room held them, the release listed no strikers or talkers, and the door
  opened on turn 1). A talker's waiting spot is kept for it: no other unit waits there while
  any other tile is left (in `d766b` a striker stood on L'Arachel's (22,19) for 11 turns).
  Replay `d766c` (Ch14 s4007 a2): door on turn 5, **L'Arachel talks Rennac over on turn 5**,
  18 turns, every reward taken, 1 death (Lute, killed by a berserked Tana: #743). One start
  only; the next R set measures it on all of Ch14.
- **R7 (main 0931b663, tags `r7a<N>`, R6's 34 starts, 3 tries each): 16 of 34 clean (R6 12).**
  Ch10 4/5, Ch13 5/5, Ch14 2/5, Ch15 3/5, Ch16 2/5, Ch19 0/5, Ch21 0/4. Blue deaths 131 (R6
  119; Ch19 73, Ch21 23).
- **Settled by R7:** Ch15's stall rule (ADR 0439) stays and the item is closed: 0 deaths from
  forced over-cap assaults (R6: 5). #739 stays on hold (comment 7261185380: Ch19's read-0
  deaths are fog-hidden killers, not the copy's targeting). #711's Ch21 chest rows are not
  reproduced on main (comment 7261362052).
- **The R8 order (my proposal from the sizing; Nicolas took item 1 as proposed, 2026-12-01):**
  1. ~~Ch14's gate~~: merged, PR #806.
  2. ~~A release's striker that never arrives~~: merged, PR #808 (above).
  3. An army idle beside its objective with no plan under the cap that strikes: Ch15's half
     merged (PR #809); the lone fort boss's counter read merged (PR #810); Ch16 s4009 a2's
     reseat merged (PR #812); left: Ch21 s4009 a2's cap question (above). Was: Ch15 (5
     stuck; 3 with no attack plan considered at all), Ch16 s4009 a2, Ch21 (Lyon never struck;
     s4009's Heal staff gone by T28-T37, Ephraim at 6-7 HP).
  4. ~~Ch13's west-edge walk, Ch10 s4009's Amelia Talk~~: dropped (above).
- **No owed checks.** Ch16's (the Lockpick loss, PR #803's change-off replay) are dropped with
  #767 on hold: Ch16 is beaten clean.
- **Replay how-to:** `montecarlo.py resume --game vanilla --tag <t> --campaigns b640e-cs-s<seed>
  --chapter <n> --last <n> --attempts <k> --scout --route 1 --seal-at 10` (R6/R7's campaigns
  are `b640e-cs-s*`). Traces: `references/sim/vanilla/c25b145e3745/traces/<tag>-b640e-cs-s<seed>/`.
  A plan record's `considered[].rank` holds key/admitted/max_die; `jobs[].chosen` marks a fresh
  solve only (a held job is in `goals`); `releases[]` carries each release's strikers and talkers.
- **One checkout:** a replay reads this tree's code, so never switch branches while one runs.

**The work is #764, the bot redesign** (Nicolas, 2026-11-24). Read its body, which is the plan.
R1 #765 done (PR #769); R2 #766's stage job, route loss and Talk-recruit fix merged (PR #773);
PR #777 (ADR 0473, closed #775) added the best-meeting Talk job and the Rogue's locks in the
forecast. Rennac is still missed on s4005: his Talk job dies on the corridor's danger (#766
comment 7176696969). R4 is to size that for PR #774's merge call (#767 comment).

**PR #778 merged (2026-11-25, ADR 0474, closed #742): the verdict now compares tries to the
first clean clear.** A chapter cell replays each start with memory up to the cap (12); the
verdict bounds the share of pairs where Manchego Stars needed more tries minus the share where
the twin did (ADR 0385's bounds, looks, N and margin unchanged). First-try deaths are a
reported column. Cells now cost the old cost times the mean tries; `pilot` estimates an
unmeasured start at all 12 tries, so its 8-hour refusal (SC-007) trips more often. Proof run:
vanilla Ch2 cleared on tries 1, 1, 2; Manchego Stars ch02 had no clean clear in 12 on 3 starts
(both chwinga lost every try, the known ch02 block).

**R4 #768 is done (closed): 8 of 34 clean within 3 tries, m740c 7 of 34.** Every blocker's
root cause is on the issue that owns it, and **the work order is #764's body, "After R4"**
(Nicolas, 2026-11-26: fix them all, one PR each, back to back, then one R4 set over the batch).
**Item 1 is merged: PR #779 (cf4cf3ed, ADR 0475).** The planner forfeits what the clean clear
loses (a spoiling theft, an owed recruit's death whatever its Talk row). **A clean clear is the
chapter's end state** (Nicolas, 2026-11-26): the record counts a theft only if no later drop from
that same thief gave the item back, and the planner forfeits only a theft by a thief that keeps its
loot (no `US_DROP_ITEM`). The mend tries a robbed unit's way out first (its acts, every unit's
strike on its thief). Results: Ch10 s4003 Amelia no longer killed (still not recruited: every Talk
plan over the cap). **Ch16 s4005's Knight Crest is not saved:** thief 129 keeps its loot and Colm's
only escape is a dead-end corner; it needs a hand-off before turn 14 (Trade, or a mid-map convoy
give: #688, item 4; findings on #711 and #688). A move-list gate that kept Colm out of reach was
tried and dropped (ADR 0475). Not built: a job that sends the army after a thief that will drop
a spoiling item (the record judges it at the end).

**Item 2 is merged: PR #780 (b522735f, ADR 0476, closed #698).** A march under the cap is idle
unless some goal reads nearer than the army's best so far (botrun's `lows`, passed as
`opts.lows`; `Goals.nearer` is the one test, shared with botrun's progress count). Replays of
s4003 a1 (tags `n698a15`, `n698a21`): Ch15 won in 22 turns (R4 24), one death fewer; Ch21 in 33
(R4 40). Neither was a stuck try. Ch21 s4005 still waits: its only advance is a game-over assault
on Lyon; striking past the counter-kill refusal is built only if the R4 set shows it is needed.

**Item 3 (#766, Rennac) is merged: PR #782 (8b2f0180, ADR 0478).** A release is staged once
every striker the job can send is ready, so a door that brings more reds than the army can
gather never holds for good. It builds on
PR #781 (ADR 0477, roofed rooms in the forecast).
- **The rule:** memory lists each door that brought reds (`Timeline.releases`, an arrival's
  `by`) and what its units lost. A plan that opens one before enough units can strike its front
  that turn forfeits that loss; the nearest free strikers are sent to the door meanwhile. The
  reach is read on the map the door's change leaves (roofed tiles are unreached before it).
- **Replay `s766t` (Ch14 s4005 a2):** staged by turn 2, door opened turn 3, **L'Arachel talked
  Rennac over on turn 4**, won in 14 turns (`q766e` a2: 16, Rennac lost). **Not clean:** a red
  staff user berserked Cormag on turn 7, and he killed L'Arachel, Artur and Tana on turns 9-11
  in turns with no plan under the cap (line on #743).
- `s766r`/`s766s` were the first version, which read no unit as ready (shut-map fields); their
  turn-6 recruit came from the forfeit's hold alone. They showed the own-tile hold lead, now
  under #764's item 5.
- **Plan records carry `releases`** (door, need, ready, staged); a stager's goal row is `stage`.

**Item 4, keys, first half is merged: PR #783 (44b1f008, ADR 0479), Trade for keys.** A Chest
Key on a teammate is a way only once its holder's own trip to that chest stalled
(`Goals.spareKey`; never a door's), priced by the taker's walk alone; a unit a teammate spares
the key pairs with the own-key openers. Replays of Ch21 s4009 a1 against main's control
`c688m` (30 turns, 0 deaths, (2,18) stalled): `t688d` is main's game to turn 21, then makes real
Trades; same result. The earlier versions (`t688a`, `t688b`) lost units: table in the PR.
**Next:** (2,18) on that start is missed for causes outside Trade (#688 comment of 2026-11-26):
Eirika's job reads loss 0 behind a Draco Zombie that one-shots her (lead, untested: `routeLoss`
returns 0 with no field through the shut (4,18) door), and the chest stalls only on turn 21
because `goalQuiet` counts only event-free phases. Test the route-loss lead first, then one key
per chest (#711 item 1), then items 5, 6, then one R4 set over the batch (#764's body).

**PR #784 is merged (5c1e8f40, ADR 0480): a job's way through a door is priced leg by leg.**
A job behind a shut door read loss 0, because its field never reached the unit. Now the loss is
read along the march's own chain (`chainTo`/`breachFor` take a start). It does not save (2,18):
replays `r688a`/`r688b` won in 38 turns with 0 deaths (main's `c688m`: 30 turns), chest still missed.

**2026-11-28 (latest): R6 fix order item 2 is merged: PR #797 (8a748ee2, ADR 0490). Next: item 3.**
- Each self-heal kind a unit holds is offered (`Sight.mends`), not the first in the bag; the
  planner's price picks. Replay `h754a` (Ch21 s4005 a1): the unit whose Elixir hid its Vulnerary
  heals three times (R6: never); 1 death vs 2; still stuck on the Lyon assault (item 6).
- **PR #798 merged (ADR 0491, Nicolas's rule):** a heal's thrown-away HP is counted up to the
  unit's max HP, so an Elixir beats a Vulnerary once its overheal is less than what the
  Vulnerary leaves short (36-HP unit: below 13 HP). Replay `x491a`: Elixir used on turn 4; still
  stuck; one more death, a turn-8 sacrifice both runs made (0.96-0.98 read), lost on the roll.
- **Next: item 3** on #764's body, "After R6": a decline-the-win plan for any win act (#754).

**2026-11-28: R6 fix order item 1 is merged: PR #796 (34be69fd, ADR 0489).**
- The game-over set and the boss are read over every row of `gDefeatTalkList` (`Sight.endings`),
  not only the units on the map, so Ch15's Ephraim (arrives turn 2) is in it.
- Replay `e764a` (Ch15 s4009, 2 tries): set `[1, 15]` (R6 `[1]`); try 1 not lost on turn 7 (0
  deaths) but both tries stall, which is item 3.

**2026-11-28: R6 done and sized. Next: the R6 fix order below, one PR each.**
- **R6: 12/34 clean within 3 tries** (R5 11/34): #764 comment 7241958823, tags `r6a<N>`.
- **Sizing: #764 comment 7242561523.** Of 120 blue deaths, 11 are strength, 90 planning and 19
  untested, so the growth fixes (#640) and a fresh prologue lap wait (Nicolas agreed, 2026-11-28).
- **The fix order is #764's body, "After R6"** (each item names its issue; cross-referenced by
  meaning over every open issue and those closed since 2026-11-10). Item 1 is next: the game-over
  set misses a lord who arrives mid-map (Ch15's Ephraim).

**2026-11-27: item 2's second half is merged: PR #795 (fdc70bcf, ADR 0488).** Nicolas: #764's fix PRs may merge after review + CI + proof replay.
- **Root cause (#764 comment 7232559830, instrumented replay `d730c`):** in all 34 Talk plans the death over the cap was Amelia's own (0.75 to 0.98), not Franz's. Once Talked she is a 16 HP blue unit beside the ambush Mages, and no job sent the army to kill them first.
- **The rule:** `Bot.joinsOf`: a Talkable red recruit whose tile reds reach is a release in the door's shape (`join:<id>`); the stage job sends strikers to her. No forfeit: the cap still judges the Talk. A loose recruit is no front.
- **Replays `j764a`/`j764b` (Ch10 s4005 a1):** Amelia Talked over on turn 11 and lived; won in 17 turns, 0 deaths. Not clean: the Mercenary closed the (11,15) village.
- **Next: R6**, recommended to Nicolas (2026-11-27), not yet started; ask before starting. Same 34 starts as R5 (#764 comment 7223186698 has the command) over everything since R5: Ch14 (#787), Ch16 (#790-#793), Ch10 (#794, #795), the green rule (#789). R6 also re-sizes what blocks each unclean start. Still open from R5's sizing (#764 comment 7224984293): Ch19 blue deaths and chests, Ch10 villages ((11,15) closed by the Mercenary in every replay), Ch21 Lyon assault and (21,18) chest, Ch15 Sleep staff and Natasha, Ch13 boss killed before Cormag, Ch14 berserk (#743).

**2026-11-28 item 2's first half (Ch10's Amelia) is merged. Next: its second half, the talker's danger.**
- **PR #794 (fcaf009e, ADR 0487):** when our counter may fell a recruit, the mend tries each struck
  unit's own planned act holding the weapon that spares her (`Bot.sparingTwin`, uncapped), and it
  goes on past the cap while the best plan still fells a recruit (`fells`, beside `robbed`).
- **R5 Ch10 (`r5a10`):** Amelia was missed in 9 of 10 unclean tries: 6 by our own counters, 3 by the
  talker's trip priced away by its route loss.
- **Replay `t730b` (Ch10 s4005 a1):** she lives past turn 5 (R5: killed there), but is not
  recruited. Every Talk plan was over the cap (Franz's death 0.97 on turn 9, 0.75 on turn 11), and
  she died on turn 11, the last before the script removes her. Next is that half: why every Talk
  is over the cap (route loss reads enemies where they stand now, `bot.lua` routeLoss/legLive;
  also untested: which unit's death makes the over-cap Talk plans' max_die). #764 comment 7232245754.
- **Settled by data (#764 comment 7232371199): the recruit forfeit stays binary.** Small reads are
  calibrated (1.4% realised at 0-2%), and recruits are not over-represented where a forfeit beat more ground.

**2026-11-27: Ch16 s4005's thefts are fixed and merged. Next: #764 fix order item 2 (Ch10's Amelia).**
- **PR #792 (ADR 0485):** a theft's hand-off gives a key only to a unit it opens for, and a
  Trade of a holder's last chest opener leaves it keyless in the planner.
- **PR #793 (ADR 0486):** the closings forecast reads a thief's Lockpick chest opening (a
  use-item act, not a pillage), so every Lockpick thief was invisible to it before.
- **Replay `m793a` on main (28fdf099):** Ch16 s4005 won clean on attempt 1, 18 turns, 0 deaths.
  Other Ch16 starts wait for the R6 set. Leads still open on Ch16 (#764 comment 7231819665):
  the arrived thief's kill has no worth, the staging job can't fire on attempt 1, and the turn-8
  forecast missed (3,12) in `p786a` a2.
- **Diagnosis by cheap readers:** every claim went to a Sonnet reader as a hypothesis with its
  refuting test (Nicolas, 2026-11-27: "send cheap subagents to investigate claims instead of
  guess"). The temporary closings log is at
  `/private/tmp/claude-501/-Users-Yonick-Projects-manchego-stars/b47e8e25-c355-4ac8-ab28-d519ee831e38/scratchpad/debug-closings.patch`
  (PT_DEBUG_CLOSE=<file>; it trips one source-count test in test_sight.lua).

**2026-11-27 (night, end): Ch16's item 1 and its keys are merged. Next: Ch16's thefts.**
- **PR #790 merged (cea6061b, ADR 0483):** the thief answers. The mend for a key holder, a
  looter's kill keeps its chest (a remembered closer is named by `sight.keyOf`, so Ch16's two
  same-class thieves are told apart), a hand-off by Trade of the items the judged phase steals
  (planner `st.stolen`), and strikers at a calendar thief's arrival. Replay `l764f`: 3 and 2 of 4
  chests (main's R5: 2 and 0), no Chest Key stolen, not clean.
- **PR #791 merged (ebc58b86, ADR 0484, #711 item 2):** the shop buys the keys a chapter's locks
  still want, after the arms (`Bot.supply`'s `short`, `api.stock`'s `opens`). (20,1) was an
  opener shortage: 3 openings for 4 chests. Replay `k711a`: one Chest Key bought, (20,1) opened
  in both tries; a2 has 0 deaths and all 4 chests. Not clean: thefts.
- **Next:** what spoils Ch16 s4005 now is thefts (`k711a` a1: the west thief robs Colm early, so
  (3,12) is never offered, and the east thief loots (20,5); a2: item 0x65 stolen from Marisa on
  turn 14). Read those turns first, then continue #764's fix order (comment 7226248041).
  Findings and tables: #764 comment 7228174747, the PRs.

**2026-11-27 (late): R5 sized, the green rule merged. Next: the fix order on #764 (comment
7226248041), Ch16's east thief first.**
- **R5: 11/34 clean vs R4's 8/34** (#764 comment 7223186698). Merged today: PRs #785, #786,
  #787 (Ch14's talker), and **PR #789** (38e65889, ADR 0482, #788).
- **Sizing (After R5 item 2) is done:** one Sonnet trace reader per chapter, table on #764
  comment 7224984293. Largest blockers: Ch16's east thief (8/9 tries), Ch10's Amelia (Talk route
  loss read from enemies' current tiles, 8/9), Ch13 (no plan declines a boss kill while Cormag is
  owed), Ch21 (Lyon assaulted with Ephraim hurt; (21,18) chest job dropped), Ch15 (Sleep staff).
- **The clean rule (Nicolas, 2026-11-27):** every recruit, no blue death, no reward missed; a
  green's death counts only if the green gates a reward, read from the ROM (the ending's
  `CHECK_ALIVE`s). The planner charges greens the same way. Ch19 s4002 a1: 5 blue deaths -> 3
  (`g788a` -> `g788e`); Ch19 is still unclean on blue deaths and chests (53 of 90 emptied by
  thieves on phases 7-9).
- **Next:** item 1 of #764's fix order (Ch16's east thief, and Ch19's chests: same cause), one PR
  each down the list, then R6; Ch19's blue deaths are re-sized on R6 (#764 comment of 2026-11-27).
- **Lessons:** a closed lid sleeps the Mac and pauses runs (pmset log); it is not a hang. Long runs
  go under `caffeinate -i` with the lid open. Never edit bot files while a replay plays from this
  checkout: each attempt loads them fresh.

**PR #774 (the clear job, ADR 0472) was closed unmerged** (Nicolas, 2026-11-27); R3 makes
clear-blocker jobs on top of the stage job instead.

**Where the traces live:** `references/sim/vanilla/c25b145e3745/traces/<tag>-b640e-cs-s400N/`.
Recent tags: `m793a` (PRs #792+#793 on main), `p786a`, `h785a`, `d785a` (instrumented), `l764e`/`l764f` (PR #790), `k711a`/`k711b` (PR #791), `s766r`-`s766t` (PR #782, Ch14 s4005), `q766a`-`q766f` (item 3, Ch14 s4005), `h766a`-`h766e`, `h775a`-`h775c` (Ch14), `f475a10`/`f475a16` (item 1's proofs),
`i730b`-`i730j` (Ch16 s4005 theft replays, ADR 0475). Replay a start with `montecarlo.py resume --game vanilla --tag <tag> --campaigns
b640e-cs-s400N --chapter 14 --last 14 --attempts 2 --scout --jobs 1`.

**Holds to revisit:** #569 waited on R1 (read its hold comment: does it reopen?). #727 waits on
R2/R3, #639 on R4. #745 (the recorder misses a thief's drop) stays open.

**Worktrees:**
- `.claude/worktrees/` holds old reviewer worktrees (untracked, deletable).

## Parked or owed elsewhere

- **Draft PR #485** (ch07 moves to Distant Blade's map): parked until #510's difficulty and roster
  work is done (Nicolas, 2026-10-28).
- **Nicolas's next playtest** owes the items on #31.
- **Chapter work:** #27 (ch07, waits on #486), #493 (the wiki's remaining findings), #486
  (planning the rest of the campaign with Nicolas).
- **Where a chapter stands** is `make chapter CH=chNN`, never this file.

## Before you touch anything

This list is the INDEX; do not re-inline the content.

- **How to work here** → `CLAUDE.md` / `AGENTS.md`.
- **Why anything is the way it is** → `docs/decisions.md` (index; open the two or three you need).
  Most likely to bite: *"Playtest runs are the most expensive thing in this repo"*, *"A scenario
  written against the old design will FAIL ON SUCCESS"*, *"An artifact is not its inputs"*, and
  for injector work 0300 and 0304.
- **What is left to build** → GitHub issues; #20–#28 per chapter; the open epics are #510 (parity) and #302
  (chapter as code).
- **Which asset the FE-Repo has** → `docs/fe-repo-scouting.md` (its table says where an anim
  LIVES, not what it does).
