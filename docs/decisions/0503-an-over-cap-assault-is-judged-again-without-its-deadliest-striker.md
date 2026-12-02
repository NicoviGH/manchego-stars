---
id: 503
title: "An over-cap assault is judged again without its deadliest striker"
date: "2026-12-02"
section: "Combat System"
issues: [764, 510]
---

# An over-cap assault is judged again without its deadliest striker

**Decided (2026-12-02, #764 R8 order item 3, Ch16 s4009 a2).** The planner's assault gets a
second build. No new weight; the cap and the rank are untouched.

**Why.** The assault (ADR 0501, 0502) seats the heaviest blows first until the plan counts the
boss dead. A fragile hard hitter seated early carries the plan over the cap, and no other
assault was built, so lighter strikers that could kill the boss together within the cap were
never judged as one plan. On vanilla Ch16 s4009 try 2 (R7 `r7a16`, replay `k764j` on main
8e592584), Orson (charId 0x6D) stood alone on (13,3) with 48 HP from turn 13 and the army waited
beside him until it was stuck on turn 47. The one assault read a 0.155 death every turn.
An instrumented replay (`k764k`) put all of it on Myrrh (0x1E, 20 HP): 0.074 her own counter,
the rest Orson's phase. Ephraim (0x0F), Gerik (0x14) and Saleh (0x17) read 0.011, 0.013 and 0.
The beam kept only all-wait plans on that 11-unit board.

**Decided.** After the plans are judged, each assault the admission refuses is built again
without the seated striker whose death (the admission's reading, `capDieOf`: its counter and
the phase's strikes alike) is worst over the cap, and judged. That repeats until one is under
the cap, no seated striker is over it, fewer than two strikers are left (a lone strike is the
beam's), the build is a plan already judged, or the rebuild leaves the plan's worst death no
lower. The last stops a death the strikes did not cause (a second boss's phase) from shedding
strikers one by one, each at a judged phase's cost. So a refused assault adds at most one plan
per striker, and in practice one or two. Each is one more plan for the rank (ADR 0396). The
bait is the first assault's alone.

The capped assault that ADR 0501 and 0502 dropped left out every striker whose own counter was
over the cap before any judging; on Ch21 s4009 that left one striker. The reseat leaves out
one striker at a time, by the judged phase, so it never drops a striker the cap does not.

**Measured** (ADR 0430's light proof, 2 tries, the even style). Ch16 s4009, `k764m` (this
code; `k764l` was the first version, without the last stop, and played the same games) against
main's `k764j`: try 2 **won on turn 14** (was stuck on turn 47). On turn 12 the reseated assault
(Ephraim, Gerik, Dozla 0x1A; death 0.039) was played; Ephraim killed Orson on turn 14. Try 1
played main's game (won on turn 15, Duessel 0x1D lost to Orson at 0.025). Neither try is clean:
Lute's (0x0C) turn-7 death is before the change, and try 2 left chests (20,1) and (20,3) shut
(below).

**Cost.** The reseat judges plans only on a turn with a refused assault, not every turn. Try 1
is the same game on main and here, so its judged enemy phases (each plan's `screen.phases`)
compare the work: 777 on main, 894 here (+15%), assaults judged 5 against 10, over 18
decisions. Without the last stop it was 973 (+25%). Try 2 fell from 2473 to 1110, as the game
now ends on turn 14. `test_bot.lua` takes the same CPU (0.44-0.45 s, base and branch back to
back).

**Left.** Try 2's chests: from turn 13 a red Thief (charId 0x64, no named constant) holding a
Lockpick stood by them, so the decision board read both closed before Colm (0x09) arrived. The
ledger is built from that board, so neither chest had a row, and the turn-14 plan that killed
both the Thief and Orson read no forfeit. That is the ledger's, not this record's (#764).
