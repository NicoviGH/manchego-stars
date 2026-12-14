---
id: 534
title: "The story prep stocks the convoy with cheap weapons for the next skirmish, and the skirmish's fighter takes them"
date: "2026-12-14"
section: "Combat System"
issues: [764, 693, 510]
---

# The story prep stocks the convoy with cheap weapons for the next skirmish, and the skirmish's fighter takes them

**Decided (2026-12-14, #764, #693, Nicolas; the stocking covers the armed escort plus the first `M.SKIRMISH_TRAINEES` (two) trainees: Nicolas, 2026-12-14).** ADR 0527 fights a skirmish with the cheapest weapon of each
type among what the army already holds, and buys the missing cheap weapon only at a skirmish's own prep. A
world map has no shop open at most of those preps (the skirmish after Ch9 of the 0527 replay: Seth fought
with a Silver Lance and a Zanbato because no Iron one was ever bought). This closes that half:

1. **Stocking, at a story prep, by weapon type** (`campaign.lua` `between`, `prep.lua` `M.shop`'s
   `stocking`). When the carried team has a trainee (`M.skirmishTrainees`, the test the stop itself
   applies, so a skirmish may follow), the shop stocks the convoy. It does not predict who the stop will
   train: the prep reads the growth before the chapter, the stop after it, and in the replay the two
   lists differed in 2 of the 3 starts, so a copy bought for a predicted unit was wasted. Instead every
   unit able to fight (fielded or benched; a trainee is any unit behind the carried team's curve) that
   holds a weapon type only in costly weapons, or with its cheap weapon nearly spent (`costlyOnly`: a costly one at
   `M.COSTLY_USE` a use up and no cheap one with `M.SPARE` of a full weapon left; `costlier` keeps the costly one
   beside a spent cheap one, the one owner of the test `cheapWants` also reads) is owed one cheap weapon of the type (the cheapest by
   `usePrice` it can use that is not costly), and per type the shop covers the armed escort
   (`M.keeper`) and at most `M.SKIRMISH_TRAINEES` of the others. A cheap copy already in the convoy
   covers one of them (`cheapestCopy`: the one selector, also the skirmish prep's take: cheapest per
   use, then the most uses, with at least `M.SPARE` of a full weapon left); only the rest are bought.
   The fielded unit with the most room buys a copy and `purchase` gives it to the convoy (`p.convoy`);
   a full convoy buys none, and a convoy that refuses leaves it in the buyer's bag, said in the log and
   as `stored = false` in the shop record. The convoy and the bags are read after the sales, just before
   the shop buys. A copy left over stays in the convoy for a later skirmish, so none is wasted.
2. **The budget is what the plan left.** The stocking is the last step of `M.shop`, after the arms,
   the Vulneraries and the keys, with the gold and the bag room they left, and `M.wanted` /
   `M.armsWanted` never see it, so no sale (ADRs 0513, 0524) is made to pay for it. It comes before the
   hoard's upgrades, which spend what is above the reserve; a cheap weapon is 360 to 600 gold, and the
   reserve counts it as spent.
3. **The skirmish's prep takes it** (`M.unarm`, `stockedFor`). Whoever the stop really trains, holding a
   type only costly, takes the convoy's `cheapestCopy` of it. The pick is read as held by the rule that
   puts the costlier weapons away (so the Silver Sword goes beside an Iron Sword taken) and by the
   strike read (`answered`: `api.needs`' `arms` carries the picks, its `gives` the weapons that go),
   which keeps the whole bag when the cheap one answers fewer of the band. The weapons that go leave
   first, so a full bag has the slot. A copy under `M.SPARE` of a full weapon is not a pick (`costlier`
   keeps the dear weapon beside a spent one, so the fighter would hold both); with only healthy picks
   the dear weapon of each pick's type always goes, so a pick always has its slot and no capacity check
   is needed. The 0527 spare for the escort reads the same `cheapCopyFor`.

**Stocked to the wear of a stop (Nicolas, 2026-12-14).** One cheap copy per fighter did not last a stop: in
the Ch12-start replay the escort wore 21, 24 and 20 Iron Lance uses in the first three skirmishes, the
lance was at 4 of 45 by the fourth, and no copy was left, so a Short Spear (50 a use) was swung for 650 and
the trainee's Heavy Spear (75 a use) for 300. A fighter now counts as covered for a type it holds a costly
weapon of only when its healthy cheap uses of the type (plus the cheap copies waiting in the convoy) reach
`M.SKIRMISH_WEAR * M.SKIRMISHES_PER_STOP`, and the shop buys copies until they do (still last in the
buying order, still the escort and `M.SKIRMISH_TRAINEES` per type, so it spends leftover gold only). The copy
that saves the most gold per gold paid is bought first (the saving: a use of the fighter's costly weapon less a
use of the cheap one, times the uses the copy covers of its need; a copy already in the convoy is free), so every
fighter's first copy comes before a second and a short purse goes where the costly weapon is dearest. A first
replay that bought type by type in name order spent 3,340 of 3,475 gold on three Anima Fires (560 each) and left
no Iron Lance (first skirmish 902); a second, round by round, spent 1,660 on two Anima Fires and an item of
another type, with the same result.
`M.SKIRMISH_WEAR` is 13: the 75th percentile of the cheap-weapon uses (priced under `M.COSTLY_USE` a use)
one fighter swung of one weapon in one skirmish, over the 94 fighter-weapon rows of the first stop's six
skirmishes in `sim/vanilla/c25b145e3745`'s campaign `chp4-l828-g764-cs-s4003` Ch12-start runs (cst3, cst5,
cst6, cst7 and the lap; median 8, 90th percentile 22, most 32). A stop has `M.SKIRMISHES_PER_STOP` (6)
skirmishes in all five runs: 13 x 6 = 78 uses, two Iron Lances. (Per fighter across weapons the 75th is 20
uses, 120 a stop; the per-type 78 is used because the shop buys by type.) `M.unarm` already takes a fresh
copy at each skirmish when the held cheap weapon is under `M.SPARE` of a full one (`costlyOnly`,
`stockedFor`), so a worn copy is replaced from the convoy.

**The replay** (ADR 0430: the three starts of one campaign; store `sim/vanilla/c25b145e3745`,
`chp4-l828-g764-cs-s4003`, each resumed at a start with `--start-only` the next one, one attempt: the
story chapter and the skirmishes after it; "before" is the same bot with the story prep's stocking off).
`weapon_gold` is the SKIRMISH record's gold of the weapon uses (ADR 0527), the first skirmish's last try.
- **Ch10 start (the take).** The prep shop spent the same 3,360 gold either way (5,420 to 2,060) and
  stocked nothing: the convoy already held two Iron Swords, so Seth, who held only a Silver Sword of the
  sword type, was owed one that waited there. The first skirmish (trainees 18 and 5, both runs won) cost
  **1,500 before and 450 after**: before, Seth's Silver Sword lost 17 uses (1,275); after, an Iron
  Sword lost 30 (300). Before this PR's `answered` read held the picks, the same take never happened
  (`stk5`: Seth's bag was full and the Silver Sword stayed in his hands).
- **Ch12 start (the buy).** The prep stocked one Iron Lance for 360 gold (3,475 to 1,455; 1,815 without it)
  and gave it to the convoy. The first skirmish (trainees 24 and 34) cost 751 either way: the fighter it
  was for did not train there.
- **Ch12 start, with the worn-cheap rule (d8da56fe).** Unit 34 held a Javelin at 8 of 20 uses (20 a use)
  beside a Heavy Spear (75 a use): the Javelin counted as its cheap lance, `costlier` kept the Spear
  beside a spent one, and 375 of the 751 was the Spear. A cheap weapon under `M.SPARE` of a full one no
  longer covers its type. The prep stocked an Iron Sword (460) beside the lance and anima copy (3,475 to
  435), and the first skirmish cost **352** (751 before).
- **Ch11 start (the buy).** The prep stocked an Iron Lance (360) and an Iron Sword (460): 3,635 left
  against 4,455 without. Both skirmishes cost the same, 1,807 and 1,075: the stocked units (32 and 17)
  were not the skirmish's (22, 8, then 12).
The take is shown to cut a skirmish's weapon gold. The buy of the first version (by predicted trainee)
spent 360 to 820 gold of a story prep's without paying back, because the prediction missed: that is why
the stock is by type, above. The convoy keeps what was bought for the next skirmish that needs it.

**Not decided here.** A tuned `M.COSTLY_USE`.
