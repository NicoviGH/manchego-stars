---
id: 534
title: "The story prep stocks the convoy with cheap weapons for the next skirmish, and the skirmish's fighter takes them"
date: "2026-12-14"
section: "Combat System"
issues: [764, 693, 510]
---

# The story prep stocks the convoy with cheap weapons for the next skirmish, and the skirmish's fighter takes them

**Decided (2026-12-14, #764, #693, Nicolas).** ADR 0527 fights a skirmish with the cheapest weapon of each
type among what the army already holds, and buys the missing cheap weapon only at a skirmish's own prep. A
world map has no shop open at most of those preps (the skirmish after Ch9 of the 0527 replay: Seth fought
with a Silver Lance and a Zanbato because no Iron one was ever bought). This closes that half:

1. **Stocking, at a story prep** (`campaign.lua` `between`, `prep.lua` `M.shop`'s `stocking`). When the
   carried team has a trainee (`M.skirmishTrainees`, the test the stop itself applies, so a skirmish may
   follow), the shop stocks the convoy: each fighter of that skirmish (`M.fighters`: the trainees, benched
   ones too, and the armed escort) holding a weapon type only in costly weapons (`costlyOnly`: every one at
   `M.COSTLY_USE` a use up, the one owner of the test `cheapWants` also reads) is owed one cheap weapon of
   the type: the cheapest by `usePrice` (`Sight.usePriceOf`) the fighter can use that is not costly. A cheap
   copy already in the convoy that the fighter can use (`cheapCopyFor`: its `for` read, Mt above 0, under
   `M.COSTLY_USE`) is the fighter's, and one copy serves one fighter; only a fighter with none is bought one.
   The fielded unit with the most room buys it and `purchase` gives it to the convoy (`p.convoy`); a full
   convoy buys none, and a convoy that refuses leaves it in the buyer's bag.
2. **The budget is what the plan left.** The stocking is the last step of `M.shop`, after the arms,
   the Vulneraries and the keys, with the gold and the bag room they left, and `M.wanted` /
   `M.armsWanted` never see it, so no sale (ADRs 0513, 0524) is made to pay for it. It comes before the
   hoard's upgrades, which spend what is above the reserve; a cheap weapon is 360 to 600 gold, and the
   reserve counts it as spent.
3. **The skirmish's prep takes it** (`M.unarm`, `stockedFor`). A fighter holding a type only costly takes
   the convoy's cheapest cheap copy it can use. The pick is read as held by the rule that puts the costlier
   weapons away (so the Silver Sword goes beside an Iron Sword taken) and by the strike read (`answered`:
   `api.needs`' `arms` carries the picks, its `gives` the weapons that go), which keeps the whole bag when
   the cheap one answers fewer of the band. The weapons that go leave first, so a full bag has the slot; a
   pick that fits in no case (a full bag whose costly weapon cannot go) is not taken. The 0527 spare for
   the escort reads the same `cheapCopyFor`.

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
- **Ch11 start (the buy).** The prep stocked an Iron Lance (360) and an Iron Sword (460): 3,635 left
  against 4,455 without. Both skirmishes cost the same, 1,807 and 1,075: the stocked units (32 and 17)
  were not the skirmish's (22, 8, then 12).
So the take is shown to cut a skirmish's weapon gold; the buy is shown to spend 360 to 820 gold of a
story prep's, and it has not yet been shown to pay back: the story prep's trainees are the ones behind the
curve before the chapter, the stop's are the ones behind after it, and the lists differed in both starts.
The convoy keeps what was bought for the next skirmish that needs it.

**Not decided here.** Whether the stocking should be narrowed to the armed escort and the first
`M.SKIRMISH_TRAINEES` of the trainees; a tuned `M.COSTLY_USE`.
