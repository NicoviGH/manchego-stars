---
id: 513
title: "The shop reserves chest keys for the most chests seen, and sells money for them"
date: "2026-12-10"
section: "Combat System"
issues: [711, 764, 510]
---

# The shop reserves chest keys for the most chests seen, and sells money for them

**Decided (2026-12-10, #711).** Two rules at each prep screen with a shop.

1. **The key reserve.** The campaign remembers the most chest tiles any chapter it has played so
   far had (a player who has seen a six-chest chapter expects more). It is kept in each start
   record (`chests`) and raised at each prep from the chapter's own chest demand. The chest uses
   wanted are the most of this chapter's chest tiles and that number. The chest-opening uses the
   army already holds count against it: a bag's spare uses for the unit holding it (a Lockpick only
   for a thief, the game's own `opens` read), and the convoy's. What is still wanted beyond this
   chapter's own locks joins `short.chests`, and the shop's existing key loop buys it, before the
   upgrades. The convoy takes stay for this chapter's locks alone: the reserve is only bought.
2. **Selling money.** Before the shop's purchases the wanted plan (the essentials and the keys,
   never the upgrades) is priced at the buyers' own prices. When it costs more than the purse, the
   bot sells items of the game's `money` kind (no use effect: gems, gold bars) until the purse
   covers it: the smallest sell price that closes the gap by itself first, else the largest first.
   A money item in the convoy is taken to a unit with room, then sold from its bag. The sale goes
   through the game's own shop screen (`api.sell`: the Buy/Sell prompt answered Sell, the sell
   list, the price asked). Each sale is in the record's `shop.sold` as item, the purse's rise,
   the unit it was sold from and why.

**The reserve applies in a chapter with no chests too, and so may be what a sale funds.** That is
meant: the key stock is what vanilla Ch19 lacked, the chapters before it had no use for the gold,
and a gem's sell price does not change by waiting. A sale frees a slot, so after the sales the wanted
plan is priced again against the new purse and bags, and sold for again while it is short, until no
money item is left.

**What the sell rule trusts.** The game's own kind read: a "money" item is one with no use effect
(and no key, passive or heal read), as `unitItemFacts` reads it, and a shop buys it when
`IsItemSellable` says so (its price is `GetItemSellPrice`). No reward-gate item is guarded beyond
that: no clean-clear reward or gate item is checked separately, so one the game reads as money
would be sold. None is known to be; the sale is bounded by the wanted plan's gap alone.

**Keys are never sold.** Only `money` is sold, and an item the game reads as a key for any roster
unit is held back: a Lockpick in a bag that is no thief's reads as `money` for its holder, and
would otherwise be sold. Seals, potions, weapons and staves are not money.

**Why.** Vanilla Ch19 has six chests. Campaigns `g764-cs-s4002` and `g764s-k13-g764-cs-s4007`
reached it with no chest opener: Colm's Lockpick had worn out by honest use in Ch9 to Ch16, and
nothing replaced it. The key buyer bought only for the current chapter's locks. s4002 entered
Ch17, which has no locks, with 5,180 gold and spent about 4,170 of it on upgrades; Ch18 and Ch19
had 160 gold, so at Ch19 `short = {chests = 6}` and nothing could be bought. The bot never sold
anything, and Innes holds a White Gem (sells for half its 20,000) at the Ch19 start in three of
four starts. A reserve bought in the chapters before, and a gem sold when the purse is short, each
cover that case.

**Where keys are sold in vanilla** (`worldmap_shop_data.c`): a Chest Key (one use, 300) at the
Port Kiris and Bethroen vendors; a Lockpick (15 uses, thief or rogue only) at the Grado Keep and
Jehanna Hall secret shops. The stock is whatever `api.stock` reads for the open nodes, so a
reserve is bought only where a shop lists a key the buyer can use.

**Left as it is.** Without a convoy (`HasConvoyAccess`: the world map after a skirmish) the supply
does not run, so neither the key purchase nor the reserve does.

**Amended (2026-12-13, #764): a weapon is sold when a unit holds none.** Vanilla Ch13 of s4003:
gold 170, no money item, Seth holding a Torch. The plan wanted a lance he could not afford, while
the convoy held an Iron Axe and a Handaxe, and Franz an Iron Lance beside his Steel Lance. When
the plan buys a weapon for a unit that holds none (`Bot.armsWanted`), and no money item is left,
`M.sales` (the one seller) goes on to weapons while the gap stays open: the convoy's dead stock
first (no roster unit can use it: the game's `for` read), then each fielded unit's spare
(`spares`, the owner `takeSpares` also asks: a copy of a type it keeps before a lone type, the
lowest rank first, one a unit). Never a unit's last healthy fighting weapon, its top weapon of a
type it holds twice, a staff, a seal, a key or any other non-weapon. A weapon's price is the
game's (`GetItemSellPrice`, half its cost for the uses left, `IsItemSellable`), read once per
item and uses in `api.convoy`. The sale walks the same sell menu as a gem (`api.sell`, by the
item's slot). Selling a staff duplicate is left out: the armed-spare rule has no staff.
