---
id: 511
title: "A stored key is read for the units only it opens for"
date: "2026-12-07"
section: "Combat System"
issues: [711, 767, 764, 510]
---

# A stored key is read for the units only it opens for

**Decided (2026-12-07, #711).** The team pick reads a key in the convoy as held by the units it
opens a lock for, but only when it opens for some units and not for every unit. A thief's Lockpick
in the convoy now answers the chapter's chests and doors for the thief, so the thief is fielded and
`takeKeys` hands the Lockpick back. A Door Key or Chest Key opens for anyone, so it is the party's:
it is read for no unit, and `takeKeys` hands it to whoever is fielded.

**Why.** In vanilla Ch8 the Lockpick had gone to the convoy, so the pick read no unit that could
open the three chests and benched Colm in all 96 lap attempts. Every chest stayed shut. The first
fix read every stored key for every unit it opens for. A Door Key then answered every lock for the
whole roster, so the pick benched the thief: in vanilla Ch14, s4003 and s4005 fielded no Colm from
Ch10 on, and 24 of 24 Ch14 attempts missed a chest.

**Two more Ch8 causes fixed with it.**
- `blockersOf` reads the goals' own way (`ctx.turnsTo`, `turnsOn` with holders cleared), through
  doors and walls. The game's walk alone finds no way to a chest behind a closed door, so the Armor
  Knight on the (1,5) door's one front tile was no blocker.
- `stepsOnto` reads a leg past an obstacle on the field with the holders standing
  (`sight.legFields`), else the walk past it and its fall, and keys its memo by the plan's kills.
  The march field had dropped the holders where the unit was cut off, so a way through the (4,8)
  wall then the door read the knight as no bar.

**Measured.** Ch8 replays from the lap saves (2 campaigns x 3 attempts, judge off and on): clean
clears 0 of 12 before, 3 of 10 after; all three chests opened in 6 of 10. After the key fix, Ch14
fields Colm again in s4003 and s4005.
