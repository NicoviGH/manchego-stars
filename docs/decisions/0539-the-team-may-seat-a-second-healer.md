---
id: 539
title: "The team may seat a second healer: one that heals from afar, or on a retry after a staff ran dry"
date: "2026-12-15"
section: "Combat System"
issues: [754, 640, 510]
---

# The team may seat a second healer: one that heals from afar, or on a retry after a staff ran dry

**Decided (Nicolas, 2026-12-15, #754, #510 step 9).** The map still demands one healer (the
`sustain` demand, need 1). A second is allowed, never required: "It shouldn't be always two...
It just should allow two." Before this nothing barred a second healer, but the fill ranks the
free slots by strength on an enemy class, so one never won a slot.

**Why.** On vanilla Ch21 (s4003, lap v347) the one healer fielded, L'Arachel, ran her Mend dry on
turn 14 of a 37-turn attempt. Natasha and Moulder sat on the bench with Heal staves, and the
convoy's Physic went unused: L'Arachel's rank cannot use it. The guides bring two healers to the
late maps (`docs/research/0017`: Ch19, the final chapter).

**The rule** (`prep.lua` `M.team`, after the map's demands and the dancer, ahead of the fill,
while a slot is left):
1. **A healer who heals from afar** (`M.reachHealer`): a unit holding, or able to take from the
   convoy, a healing staff whose range is not one tile. The game gives a Physic max range 0,
   read as the holder's power halved, at least 5 (bmunit.c `GetUnitMagBy2Range`). Seated when no
   fielded unit already heals from afar. Nicolas: such healing "has to be worth more or as much
   as a good fighter". Physic needs a promoted rank, so this comes with the late game.
2. **On a retry, a second healer** when an earlier attempt's healer ran its staves dry
   (`Timeline.driedHealers`: it started the map holding a healing staff with uses and, at the
   last player phase it stood in, held none) and fewer than two healers are fielded. A healer
   that started short is restocked by ADR 0538; this is for a staff that was full and still ran
   out.
3. **The supply hands over the Physic** (`takeReach`): when no fielded unit holds a staff that
   heals from afar, the first fielded unit that can use the convoy's takes it, though its own
   staff is full.

**Record.** A timeline's setup keeps each blue unit's bag at the last player phase it stood in
(`setup.closing`), the read `driedHealers` makes.

**Measure.** A replay of Ch21 from s4003's lap-v347 save, reported on #754. A first replay with
two healers required on every map (the version this replaced) won its first Ch21 attempt in 26
turns.
