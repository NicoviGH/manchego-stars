---
id: 516
title: "A refused story walk fights the band in the way with the whole team, and a band's map can carry the chapter just played"
date: "2026-12-12"
section: "Combat System"
issues: [764, 510]
---

# A refused story walk fights the band in the way with the whole team, and a band's map can carry the chapter just played

**Decided (2026-12-12, #764).** Two fixes to the world-map stop (runs l828 crashed all four campaigns
there; replays wm764a to wm764f).

1. **The game refuses a walk past a band.** A on the next story node leaves the lord where it stands
   when a band sits on every way to it (`worldmap_path.c` `sub_80BCCFC` searches ways that avoid band
   nodes). The stop used to end at its six skirmishes with a band left, then cycle the cursor until the
   boot allowance ran out. Now `arrive` sees the lord unmoved after A on the story node and asks
   `skirmish(bands, nil, true)`: a band is fought whatever the stop's training says (no trainee, six
   skirmishes spent, a band skipped before). A skipped band is fought again, on later dice with the failed
   tries remembered, up to `BLOCKED_ROUNDS` (3) rounds of `SKIRMISH_TRIES`; then the campaign stops with
   the reason, a bot fault never imputed as a win. The Tower of Valni is not offered then (it clears no
   band).
2. **A clearing fight is for winning, not training.** The trainee wall lost three to four units to node
   10's band on every try (replays wm764c, wm764d). A blocked fight fields the strongest units to the deploy
   cap, every weapon in hand (no `Bot.unarm`), no trainee credited. Its `SKIRMISH` line says `blocked`.
3. **A band's map may carry the chapter id just played** (node 10's is Ch11's). `arrive` took a
   prep screen with `chapter == played` for an unsupported state; the walk to a band is what says the
   battle is a skirmish, so the id is no longer compared.
