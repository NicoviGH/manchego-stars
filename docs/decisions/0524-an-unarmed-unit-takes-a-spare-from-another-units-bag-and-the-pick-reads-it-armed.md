---
id: 524
title: "An unarmed unit takes a spare from another unit's bag, and the pick reads it armed"
date: "2026-12-13"
section: "Combat System"
issues: [764]
---
# An unarmed unit takes a spare from another unit's bag, and the pick reads it armed

Vanilla Ch13 of s4003 (bot v332): Seth, a level-20 Paladin, was benched in all 12 attempts.
His bag held a Torch, the convoy held no sword or lance and the shop bought nothing, so the
game's can-use read gave him no weapon and `sight.answer` scored him 0. Between Ch12 and
Ch13 eight skirmishes had claimed him; his lances broke in the keeper's role (see
`Bot.unarm`). Meanwhile the benched Kyle held an Iron Sword and a Steel Lance, and Forde and
Franz held more. `Bot.arms` and `takeWeapons` armed a unit only from the convoy and the shop;
a weapon in another bag was never reassigned.

**Decision.** `takeSpares` (`prep.lua`), run after `takeWeapons` in `Bot.supply` and in
`Bot.arms`, arms a unit still holding no usable weapon from another unit's bag, fielded or
benched.
- A donor must hold two healthy fighting weapons. Healthy is the shop's own test of a spare
  worth holding (uses of at least `M.SPARE` of a full weapon), so a nearly spent weapon neither
  arms a unit nor is the one a donor is left with. A staff is no weapon here, nor is one its
  holder cannot use.
- The donor gives its least valuable weapon the recipient can use and keeps the rest, never its
  top weapon of a type it holds twice. Order: a copy of a type it keeps, then a type it holds
  once, then the lowest rank, then the fewest uses, then the lowest charId. Franz with a Steel
  Lance, an Iron Lance and an Iron Sword gives the Iron Lance; Kyle with one of each gives the
  Iron Sword.
- It goes by the convoy (a give, then a take), and the give is undone when the take fails.
- `Bot.arms` runs the same step over the roster's bags (`api.convoy`'s second result, which
  carries the per-unit `for` read), so the pick reads the unit armed as the supply will arm it.
  Its second result, `gives`, names what each donor hands over, and `api.needs` reads the donor
  without those items (`sight.holding`'s `without`), so one lance never answers a demand for
  the unit that gave it and the unit it arms.

**A staff holder is unarmed here.** "Unarmed" for the arms read and for `takeSpares` is: no
fighting weapon, not `M.armed` (which a staff satisfies). Saleh, a level-1 Sage holding only a
Restore staff, answered no demand in Ch13 of s4003 (sa2: `answers=[]`, benched) with Thunder,
Elfire and Lightning in the convoy: `Bot.arms` read him armed by the staff and gave the pick
nothing, though the supply would have armed him once fielded. The shop still reads him armed.

**Skirmish.** The wall (`Bot.unarm`) fields strong escorts with every weapon put away on
purpose (docs/research 0010), and the strongest armed unit, the keeper, wears its weapons out
by design (its docstring). Both stay. But `takeSpares` runs in the supply before the wall, so
a unit it arms now holds a weapon the wall can keep or put away: who keeps changes. The keeper
is now the strongest unit holding a fighting weapon: a staff holder was counted armed while its
spare count (`held`) was not, so a staff-only unit could be keeper and fight with no weapon
(the same cause, fixed here). The keeper that breaks its weapons is rearmed at the next prep by
`takeSpares` when the convoy has none.
