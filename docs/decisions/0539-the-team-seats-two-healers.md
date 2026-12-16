---
id: 539
title: "The team seats two healers"
date: "2026-12-15"
section: "Combat System"
issues: [754, 640, 510]
---

# The team seats two healers

**Decided (Nicolas, 2026-12-15, #754, #510 step 9): "go ahead and allow two healers and see".**
The team pick's `sustain` demand (`Sight.demandsOf`) asked for one unit holding a staff it heals
with, on every map. It now asks for two (`Sight.HEALERS`).

**Why.** On vanilla Ch21 (s4003, lap v347) the one healer fielded, L'Arachel, ran her staff dry
on turn 14 of a 37-turn attempt. Moulder and Natasha sat on the bench, each with a Heal staff,
and the convoy's Physic went unused because L'Arachel's rank cannot use it. ADR 0538 stocks the
fielded healer; this seats a second one.

**What does not change.** An army with only one healer fields that one: a demand the roster
cannot fill is seated as far as it goes. Which healers are seated is still the pick's
(a healer answers `sustain` with any staff it heals with, and ties go by the pick's own order).

**Measure.** "And see": a replay of Ch21 from s4003's lap-v347 save, with ADR 0538, reported on
#754. If two healers cost a fighter the map needed, this comes back with the count.
