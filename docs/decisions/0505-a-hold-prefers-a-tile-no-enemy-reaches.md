---
id: 505
title: "A hold prefers a tile no enemy reaches"
date: "2026-12-03"
section: "Combat System"
issues: [764, 510]
---

# A hold prefers a tile no enemy reaches

**Decided (2026-12-03, #764, found sizing vanilla Ch19).** The candidate list's safety order
(`bySafety`: the holds, the safest canto step, a step aside) and the retreat break a tie in the
worst case by how many enemies the game's danger zone has reaching the tile (`sight.danger`:
those in sight, remembered ones and ghosts), fewest first, before the own tile, the ground gained
and board order. The retreat is `bySafety` over the tiles that gain ground, one ordering. No new weight; the cap, the rank and the fog read
are untouched.

**Why.** `worstCase` sums each reaching enemy's strike as the game's AI would play it. A sum of 0
where an enemy reaches means only that the AI is read to pass the unit by; where none reaches, no
enemy the player knows of can strike. Board order put those two alike. In vanilla Ch19 s4009
attempt 1, turn 2 (traces `k19a`, `k19f`), Syrene (charId 0x21) stood at 1 HP. Her three holds
were row-5 tiles a Sniper reached and read 0 against. Ten tiles no enemy reached were left out,
because they came later in board order. Healed at (19,5), she showed a fogged Warrior two
tiles off. The judged phase read her death at 0.505, and all 22 plans were over the cap. Probes
placing her on three of the unreached tiles judged 0.02, admitted. The try went over the cap from
there.

**Every unit, not only a wounded one.** A healthy unit on a tile an enemy reaches and is read to
pass now steps to an equally safe tile none reaches, rather than hold. A read of 0 is the one the
fog and a misread break: 19 of R7's 73 Ch19 deaths were read 0. Holding still wins among tiles
equally reached, and the march, careful and retreat acts still offer ground.

**Not a fog price.** The fog read (Bot.fogRead) would order these tiles too, but costs a strike
read per tile; the danger grid is one read per board, already made. The fog read stays a tie-breaker
of whole plans (M.outranks).
