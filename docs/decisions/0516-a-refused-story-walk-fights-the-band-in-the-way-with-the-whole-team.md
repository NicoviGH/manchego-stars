---
id: 516
title: "A refused story walk fights the band in the way with the whole team, and a band's map can carry the chapter just played"
date: "2026-12-12"
section: "Combat System"
issues: [764, 510]
---

# A refused story walk fights the band in the way with the whole team, and a band's map can carry the chapter just played

**Decided (2026-12-12, #764).** Three fixes to the world-map stop (runs l828 crashed all four campaigns
there; replays wm764a to wm764g; every run is a line in `resume-runs.jsonl` or `skirmish-runs.jsonl` of the
store `manchego-stars-assets/sim/vanilla/c25b145e3745/`).

1. **The game refuses a walk past a band.** A on the next story node leaves the lord where it stands
   when a band sits on every way to it (`worldmap_path.c` `sub_80BCCFC` searches ways that avoid band
   nodes, at most 15 steps). The stop used to end at its six skirmishes with a band left, then cycle the
   cursor until the boot allowance ran out. Now `arrive` sees the lord unmoved after A on the story node
   and asks `skirmish(bands, nil, blockers)`: a band is fought whatever the stop's training says (no
   trainee, six skirmishes spent, a band skipped before). A skipped band is fought again, on later dice
   with the failed tries remembered, up to `BLOCKED_ROUNDS` (3) rounds of clearing it (a training skip is
   no round); then the campaign stops with the reason, a bot fault never imputed as a win. The Tower of
   Valni is not offered then (it clears no band).
   **Which band blocks is read, not guessed:** a lord unmoved after A on the story node counts as a
   block only when a breadth-first search over the game's node links (`gUnknown_0201AFF0`, the table
   `sub_80BCCFC` walks, 15 steps at most as the game's) finds no way that avoids the bands' nodes
   (`Campaign.blockingBands`). Otherwise it was a dropped A (or a route the game does not walk, or none
   at all): A again, at most three times, then the run stops with the reason, never the boot allowance.
   The bands whose removal alone opens a way are the ones fought, first and only; when it takes
   several, the bands on some route from the lord to the node. What a band has cost (tries used, failed
   tries' timelines) is kept across stops, whether it was skipped, written off as unreached, or left
   when a chapter started, and a win clears it. The tries are counted as used, not assumed
   `SKIRMISH_TRIES` a round. A band is keyed by its node and its class: a band that moved to another
   node is taken for a new one, and a different band arriving on a node starts from nothing. The
   search is the harness's own copy of the game's rule: the game's second search (`sub_80BCBAC`, flag 1,
   in `worldmap_main.c`) is not modelled.
2. **A clearing fight is for winning, not training.** The trainee wall lost three to four units to node
   10's band on every try (replays wm764c, wm764d). A blocked fight fields the strongest units to the deploy
   cap, every weapon in hand (no `Bot.unarm`), no trainee credited. Its `SKIRMISH` line says `blocked`.
3. **A band's map may carry the chapter id just played** (node 10's is Ch11's). `arrive` took a
   prep screen with `chapter == played` for an unsupported state; the walk to a band, with the lord
   standing on that band's node, is what says the battle is a skirmish, so the id is no longer compared.
