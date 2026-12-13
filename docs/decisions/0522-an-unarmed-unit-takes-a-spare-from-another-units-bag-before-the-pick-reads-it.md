---
id: 522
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
`Bot.unarm`). Meanwhile the benched Kyle held an Iron Sword and a Steel Lance,
and Forde and Franz held more. `Bot.arms` and `takeWeapons` armed a unit only from the convoy
and the shop; a weapon in another bag was never reassigned.

**Decision.** `takeSpares` (`prep.lua`), run after `takeWeapons` in `Bot.supply` and in
`Bot.arms`, arms a unit still holding no usable weapon from another unit's bag, fielded or
benched. A donor must hold two usable weapons (a staff is not one) and keeps one, so no unit
loses its last weapon to arm another. The weapon the unit can use best goes: a duplicate of a
type the donor keeps first (free to the donor), then the highest rank, then the most uses, then
the lowest donor id. It travels by the convoy (a give, then a take), the acts the game has.
`Bot.arms` runs the same step over the roster's bags (`api.convoy`'s second result, which
carries the per-unit `for` read), so the pick reads the unit armed as the supply will arm it.
The donor still reads holding the item in the pick (its strength is counted once more than it
will be, and it stays armed).

**Skirmish.** The wall (`Bot.unarm`) fields strong escorts with every weapon put away on
purpose (docs/research 0010), and the strongest armed unit, the keeper, wears its weapons out
by design (its docstring). Both are intended, so neither changes; the keeper that breaks its
weapons is now rearmed at the next prep by `takeSpares` when the convoy has none.
