---
id: 512
title: "The playout judge picks by default"
date: "2026-12-08"
section: "Combat System"
issues: [764, 510]
---

# The playout judge picks by default

**Decided (2026-12-08, Nicolas, #764).** The bot judges each decision's finalist plans by playing
them through the game's own enemy phase. Each phase is cut and rewound as described in ADR 0509,
with `Planner.PLAYOUT_DICE` dice each. The pick goes by the deaths met there, then by the rank.
This is on unless `PT_PLAYOUT=0` or `off` is set, which leaves the rank alone to pick, as the old
bot did. `PT_PLAYOUT=all` also plays every judged plan, but the pick is still made among the
finalists. `Planner.playoutMode` owns the reading of the switch.

**Measured** (the #764 laps; judge-on s4002's Ch20 to Ch21x is the replay `r9v`, since its first resume `r9z` ran without the judge; vanilla, campaigns s4002, s4003, s4005 and s4007, played from Ch8 to
the end of the game with bot c0417618; 96 chapter runs played under both settings):

| | judge off | judge on |
|---|---|---|
| chapter runs cleared clean | 81 | 83 |
| units lost | 658 | 428 |
| units lost per attempt | 1.80 | 1.23 |
| Ch21x cleared clean | 1 of 4 | 3 of 4 |
| CPU hours per attempt | 0.19 | 0.22 |

**Why.** With the judge on, the laps lost about a third fewer units (428 against 658), cleared two more chapter
runs clean and beat the final boss clean in two more campaigns. The pick still orders the same
outcomes (ADR 0396); the judge only reads them from the game's own phase instead of the bot's
imagined one.

**Cost.** Each attempt costs about 14% more CPU. CI plays no game, so CI is not slower. A
`make matrix` run or a montecarlo set pays the same 14%.

**Not settled.** One campaign, s4002, went the other way: 18 chapter runs clean with the judge on
against 21 with it off, and 191 units lost against 147. With the judge on it also missed a clean clear in
Ch13, Ch14 and Ch15, which the judge-off run cleared clean. Ch19 was never clean under either setting. The
per-campaign rows are on #764.
