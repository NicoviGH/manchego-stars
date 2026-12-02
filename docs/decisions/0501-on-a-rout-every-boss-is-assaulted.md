---
id: 501
title: "On a Rout, every boss is assaulted"
date: "2026-12-02"
section: "Combat System"
issues: [764, 510]
---

# On a Rout, every boss is assaulted

**Decided (2026-12-02, #764 R8 order item 3, Ch15's half).** Extends the assault (ADR 0425) and
the Rout's win (`M.endsIn`). No new weight; the rank's order is untouched.

**Why.** R7's Ch15 starts stuck in 5 tries, every one beside the last two reds: Valter (charId
0x43) and Caellach (0x53), each on a fort. Vanilla Ch15 on Eirika's route is a Rout
(`DefeatAll`, `ch15a-eventinfo.h:32`), so the win needs both dead. A fort heals 20% of max HP at
the start of the red phase (ADR 0441), so a lone chip is healed back; only several blows in one
turn kill. Building that turn is the assault's job, and its boss was the enemy whose death ends
the chapter (`M.endsIn`). On a Rout that is the last red only. With two left, neither one
ended it, so no assault was built (0 assault plans in replay `k764a`). Each turn judged four
all-wait beams and one advance-builder strike, always over the cap, and the try stalled.

**Decided.** The assault takes its boss as an argument, and one is built for each of these:
the Defeat Boss boss and the seize tile's holder, a Rout's last red, and on a Rout every red
the game marks a boss (`isBoss`, CA_BOSS). The first two were one boss before, the last match;
now every match is assaulted, so a Defeat Boss goal whose boss has no row, which any CA_BOSS's
death ends (`M.isWinBoss`), gets one per CA_BOSS. No such chapter was replayed for this record. Every red is the Rout's
win, and the bosses are the ones the AI keeps on their tile, so they never come to the army.
Each assault's bait (ADR 0425) is offered with it. They are more plans for the rank (ADR 0396).
Each assault and each bait is one more judged plan. On the first board of every vanilla
chapter in the recorded traces (0-22, 27), at most two reds are CA_BOSS (Ch15 and Ch20), so a
turn judges at most two assaults and two baits.

**Tried and dropped.** A second assault that seats only the strikes whose own counter reads
within the cap. Replays `k764a` (Ch15 s4005) and `k764b` (Ch21 s4009) were unchanged by it. On
Ch15 there was no boss to build it on. On Ch21 it was judged on 40 turns and read 0.78-0.94
from Lyon's own phase, not the counter. With the Rout change it was played once, as an over-cap
fallback, and never in the clean try, so it is not kept.

**Measured** (ADR 0430's light proof, Ch15 s4005 at the even style, 2 tries each). R7 and
`k764a` (main): stuck, stuck. `k764d` (this change): won in 27 turns with 3 deaths, an assault
killing Caellach; then stuck at 39 turns with Valter alone at full HP on his fort, every assault
on him reading 0.15-0.99 for a death against the even cap of 0.05. That last stall is the same
one as Ch21's (one fort boss, no strike under the cap), so it joins R8 item 3's other half (#764
comment 7331686751), not this record.
