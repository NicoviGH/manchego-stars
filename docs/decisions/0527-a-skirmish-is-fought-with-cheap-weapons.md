---
id: 527
title: "A skirmish is fought with cheap weapons: the costly ones go to the convoy and come back for the story"
date: "2026-12-13"
section: "Combat System"
issues: [764, 510]
---

# A skirmish is fought with cheap weapons: the costly ones go to the convoy and come back for the story

**Decided (2026-12-13, #764, Nicolas).** A battle the campaign plays only for experience (a
skirmish; the Tower of Valni runs go through the same prep) spends gold on weapons that a story
chapter needs. Silver, Killer, Brave and other costly weapons are for the story.

1. **Who fights with what** (`prep.lua` `M.unarm`, `costlier`). The fighters are the fielded
   trainees and the one armed escort (`M.keeper`, `M.fighters`). For each weapon type a fighter
   holds, it keeps the cheapest weapon by `usePrice` (the bot's one price of a use, `Sight.usePriceOf`,
   read in `harness.lua` `itemFacts`; a weapon the game gives no price, costPerUse 0, is the dearest:
   Siegmund, Vidofnir, Audhulma, Gleipnir) that can hurt, and puts the costlier weapons of
   that type in the convoy. A tie goes to the weapon with more uses. If the cheapest is not
   healthy (under `M.SPARE` of a full weapon, `healthy`) the next one is kept too, so a fighter
   is never left with a nearly broken weapon alone. A type held in one weapon only keeps it.
2. **"Can hurt" is the weapon's own Mt above 0.** The prep reads no enemy's defense, so it cannot
   tell that an Iron Lance fails to kill a band the Silver Lance kills. A fighter's costly weapon
   is therefore never put away when it has no cheaper weapon of its type, and a cheaper one only
   replaces it when its Mt is above 0. If a skirmish then stalls on an unkillable band, its
   retries show it; this is not guessed ahead.
3. **The escort's spare is cheap** (`M.unarm`): the cheap convoy weapon with the most uses, never
   a costly one (it used to be any weapon with the most uses, which handed Seth's Silver Lance
   straight back).
4. **A fighter holding a type only costly is bought a cheap one** (`wants`, `M.shop`'s `cheap`;
   `campaign.lua` `between`, so a skirmish's prep only). A weapon is costly from
   `M.COSTLY_USE` (40) gold a use up: Iron and Slim weapons cost 8 to 16, a Javelin 20, Silver,
   Killer, Brave and the Steel Blade 50 and up (the Steel Sword is 20). The shop buys the cheapest weapon of that type
   the unit can use when it is not costly, in the existing wanted plan (essentials, ADR 0513's
   order: the purse, `Bot.sales`, then the shop). A full bag buys nothing, and the unit keeps
   the costly weapon.
5. **Back at the story prep** `M.rearm` already returns every put-away weapon by item and uses,
   whoever put it away, so the cheap-weapon gives return with the wall's. A weapon bought for a
   skirmish stays in its buyer's bag.

6. **The strike read keeps a weapon a fighter needs to kill** (`M.unarm`'s `answered`,
   `campaign.lua` `between`, `api.needs`' `only`). The skirmish's prep screen has the band on the
   map, and the team pick already reads each unit's strike on a unit of each enemy class there
   (the "enemy" demands: our strike kills it and no counter can kill ours). Before a fighter puts
   costly weapons away, that read is taken with and without them; if the cheap bag answers fewer
   enemy demands than the whole bag, the fighter keeps the whole bag. It reads one strike on one
   unit of each class, not the band's whole fight, and not its trainees' share of the kills.
7. **Nothing is left behind silently.** A full convoy stops the wall and `M.unarm` returns the
   note; `M.rearm` with a full bag gives the cheaper weapon of the returning one's type to the
   convoy first, and returns what it could not place (`left`), which `campaign.lua` logs.
8. **The record counts the gold.** Each `SKIRMISH` try has `weapon_uses` (per fielded unit, item,
   uses lost and gold at the use price: `Bot.weaponUse`, from the bags before and after the try,
   `api.growth`'s `items`), `weapon_gold` and `weapon_unpriced` (uses of weapons the game prices at
   nothing); the line carries the last try's.

**Measured** (store `sim/vanilla/c25b145e3745`, laps `l828-g764-cs-s400{2,3,5,7}`, the final
attempt of each story chapter; skirmish traces are not kept, only the `SKIRMISH` records). Uses
spent are the non-missed blows of each player unit's weapon; gold is uses times `costPerUse`.
Story chapters Ch9 to Ch13 cost 6,800 to 13,000 gold of weapon uses a campaign, 60 to 66 gold a
kill, and 70% of it is weapons at 40 gold a use or more (Rapier 150, Silver Bow 80, Lancereaver
120, Killer 65, Silver Lance 60). The 11 to 20 won skirmishes a campaign killed 200 to 380 enemies.
A skirmish's own uses cannot be read; at the story's 60 gold a kill that is up to 12,000 to 22,000
gold a campaign, an upper bound (a band dies to fewer blows than a story chapter's soldiers). The
weapons a wall gave away were not rearmed in 19 to 23 gives a campaign.

**The replay** (ADR 0430: one, after the review's fixes; tag `chp4`). Campaign `l828-g764-cs-s4003`
from its Ch9 start (a scout lap): Ch9 won clean, then 6 skirmishes, all won; the first lost units
8, 13 and 19 on try 1 and 13 on try 2, so it is recorded "skipped". The weapons the six skirmishes
spent, from the record's `weapon_uses` (each skirmish's last try): 392 + 316 + 362 + 400 + 1,450 +
1,705 gold, 4,625 in all; with the first's other try (524) counted too, the six cost 5,149. The first four are Iron weapons and a Steel Sword. The fifth and
sixth are Seth's Zanbato (84 a use), Heavy Spear (75) and Silver Lance (60): he held no cheap weapon
of those types, and no shop was open, so the rule kept them (a type held in one weapon only). That is
where the gold is left; an Iron Lance or Iron Sword in his bag would have cost a tenth of it.

**The deaths of the first skirmish are not the cheap weapons'.** An earlier replay (`chp2`, before
the strike read) put the Silver Lance and a Steel Bow away in that skirmish and lost 8, 13 and 19
(34 turns), then 13. The same skirmish with the strike read (`chp3`, `chp4`) kept every weapon (the
read found the cheap bag killed fewer of the band's classes) and lost the same units in the same 34
turns, then 13 again. The old lap of the start lost three on its first try too (7, 19 and 4).

**Not decided here.** Whether the cheap weapon kills the bands as often (the replay in the PR
shows one skirmish); a tuned `M.COSTLY_USE`.
