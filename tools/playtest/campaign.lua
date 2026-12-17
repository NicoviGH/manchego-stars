-- campaign.lua -- the bot plays chapter to chapter (#510 step 9, PR E).
--
-- Its own chunk, reached the way botrun.lua is: harness.lua's `campaign` scenario builds an
-- `api` table and calls Campaign.run(api). Nothing here touches emu, SYM or a harness global,
-- so test_campaign.lua drives it with a fake api and no emulator.
--
-- The loop, per chapter: ride the game to the chapter's start (arrive: the scenes, the world
-- map's walk to its next story node, the route split), save a state there, then attempt it.
-- An attempt draws a style (drawStyle; every style is tried before one is drawn again), picks the team
-- (Bot.team, over what the map asks: api.needs, read once per chapter start since every attempt
-- starts from the same state), buys at the shops the world map has open (Bot.shop, through the
-- game's own shop screen), takes from the convoy before it and gives seals and boosters back
-- (Bot.supply), spends seals and boosters after it (Bot.uses), and plays the chapter
-- (botrun.lua). A
-- clean clear (the record's `clean`: won, no blue unit lost nor a green the ending tests, #788,
-- every owed recruit
-- joined, every village and chest taken) moves on and its team is CARRIED into the next
-- chapter's pick; anything else loads the chapter-start state back and attempts again, at most
-- MAX_ATTEMPTS times (the retry cap, ADR 0399; api.attempts bounds it lower). The team follows
-- from the claims a style follows (a carry claim's units); once every style has been tried they
-- are drawn again, and the chapter stops only at the cap.
-- Retries get different dice (ADR 0404): loading the chapter start back restores the game's RNG,
-- so a style replayed from it would replay the same game. Attempt k therefore plays with the
-- game's own generator advanced (k - 1) * DICE_STRIDE draws from that saved state, the effect a
-- player gets by redrawing a movement path (api.advanceDice, just before api.play). It never
-- re-seeds: FE8 seeds its RNG once at power-on, and this only moves along the stream it is on.
-- Attempt 1 advances none, so every measured cell (ADR 0385) plays as it always did, and a run
-- stays reproducible: the same start and the same attempt number are the same dice.
-- A retry remembers what earlier failed attempts at this start showed on screen, from attempt 2
-- on: style.memory = { attempts = { timeline, ... } }, each failed attempt's visible timeline
-- (botrun's rec.timeline, timeline.lua: who appeared when and after what, where each enemy
-- walked, who killed whom, which tile closed when, who left the map), oldest first (#765, ADR
-- 0467). Every reader asks timeline.lua (the march's hold, the remembered enemies, the pending
-- recruits, the deadlines); nothing here keeps a second copy. Never a dice result. A skirmish's
-- retry remembers its band's failed tries the same way (M.memoryOf).
-- One attempt alone (api.only = k, montecarlo.py's pool, #510 step 9 PR F): the k-th style
-- this chapter start would draw is played, and nothing else. Every attempt loads the same
-- start state; the style draws restart at each chapter start (api.seed) and never read a
-- result; and the start carries the team the campaign carried in (api.save, arrive). So attempt
-- k plays the style, team and dice it would after k - 1 failures, but it is an independent
-- attempt, not the campaign's k-th try: it has no memory (the workers side by side share no
-- results, ADR 0386), and it ends at the style count (no_style). Attempt 1, every measured cell
-- (ADR 0385), is the same either way. It saves no state (the workers share the start's files)
-- and moves on to no chapter.
-- A campaign stops when:
--   done        the game has no next chapter (arrive says "end")
--   played      api.only: its attempt was played (whatever the record says)
--   no_style    api.only: this chapter start has fewer than k styles
--   infeasible  Manchego Stars: a chapter used its attempts (the cap) without a clean clear: no later
--               chapter is reached by a clean run, so none is played
--   bot_fault   the same on vanilla, which strong players clear clean: the bot is what failed,
--               never the chapter (#510 step 9 design, decision 2). The chapter line's failures
--               carry what spoiled each attempt and its trace
--   capped      api.attempts is below MAX_ATTEMPTS and a chapter used them without a clean clear:
--               the run was cut short on purpose, so it says nothing of the chapter or the bot
--               (never infeasible or bot_fault)
--   (api.scout, the scout lap: a chapter with no clean clear in its attempts is passed from its
--   best win, its chapter line `scouted` with `scouted_from` = that attempt, and every line
--   carries `scout = true`; a chapter with no win still stops it)
--   timeout     an attempt's decision ran past its frame budget (botrun's outcome,
--               M.DECISION_FRAMES): the bot failing to decide. Never retried: the next
--               attempt meets the same board and would spend the same budget
--   crashed     an attempt crashed (botrun's outcome), or the harness could not do a step
--               between chapters. A crash is the harness failing, never the bot: it is never
--               retried, so it cannot hide behind a restart.
--
-- api (harness.lua builds it; test_campaign.lua fakes it):
--   Bot, Json             bot.lua and json.lua
--   info = { game, rom_hash, mode, seed, campaign, route }: route = which branch of a route
--                         split (vanilla's Ch8) the campaign takes, a SETTING, never drawn (#510
--                         plan comment, "Lords"); a split with none set raises in Bot.route
--   random()              a float in [0, 1): the campaign's own draws (styles)
--   seed(chapter)         restart random()'s draws for this chapter start, from (seed, chapter)
--   arrive(route)         ride the game to the next chapter's start; at a route split the
--                         harness calls route(options) -> index. Returns { chapter = n,
--                         carried = {charIds}|nil (a resumed start: the team carried in),
--                         carriedUnknown = true|nil (a start saved before records kept it),
--                         bots = the start record's bots (a resumed start; nil: a record saved
--                         before they were kept) | {} (the first map New Game reaches) | nil (a
--                         start this run reached by playing the chapter before) } |
--                         "end" | nil, why
--   snapshot(chapter)     what the game holds at the start: { gold, party = { { charId, classId,
--                         level, items = { { id, uses } } } }, convoy = { { id, uses } },
--                         shops = the open world map nodes }
--   save(chapter, record) write the chapter-start state and `record` (startRecord's: the
--                         snapshot and the carried team) beside it; true | nil, why
--   load(chapter)         load that state back; true | nil, why
--   roster()              bot.lua's roster entries: every unit the player could field this
--                         chapter, in slot order, each with its classId
--   teamGroups()          groups, maxima: class id (string) -> team group, and each group's
--                         most fielded (team_groups.py)
--   needs(roster, arms)   { demands, answers, strength } for Bot.team, read at the prep screen;
--                         a unit in `arms` ({ [charId] = { { id, uses }... } }, Bot.arms) is
--                         read holding them (uses nil: as the shop makes the item)
--   cap()                 the prep screen's deploy cap, or nil when the chapter has no prep
--                         screen (the game fields its own list; nothing is picked)
--   deploy(charIds)       pick exactly these on the prep screen; true | nil, why
--   gold(), stock()       the party's gold; the stock of every shop the world map has open
--                         at this point (bot.lua's stock entries; {} when none)
--   buy(purchase)         one Bot.shop entry, through the shop screen; true | nil, why
--   convoy(roster)        convoy, weighed: the convoy's items, each with the game's facts and
--                         `for[charId] = { usable, promotes, gains }` over the roster, and a
--                         copy of `roster` whose every non-weapon item has its full kind and
--                         `for` (Bot.fullBag and Bot.supply weigh them). nil when the game gives
--                         the party no convoy (HasConvoyAccess)
--   give(act), take(act)  one Bot.supply / Bot.uses act: the unit's item to the convoy, the
--                         convoy's item (id and uses) to the unit; true | nil, why
--   use(act)              the unit uses that item (a seal or a booster) by its Item command;
--                         true | nil, why
--   claims(chapter)       that chapter's resolved claims (bot.lua's Claims)
--   play(style, claims, attempt, pick, dice) -> botrun's record (it emits its own BOTRUN line);
--                         `pick` is the team pick as the record keeps it (between()'s
--                         team.pick, nil without a prep screen): the record's `team`; `dice`
--                         is advanceDice's answer: the record's `dice_advanced`
--   only                  OPTIONAL: the one attempt to play (see above)
--   attempts              OPTIONAL: an integer in 1..MAX_ATTEMPTS bounding a chapter's attempts
--                         in place of MAX_ATTEMPTS (montecarlo.py `resume --attempts`)
--   scout                 OPTIONAL: true for the scout lap (montecarlo.py `resume --scout`,
--                         ADR 0409 as #664 amends it)
--   keep()                the game's state now (the end of a won attempt), held in memory: a
--                         token for restore; the scout lap only
--   restore(token)        put that state back, to carry on from it; true | nil, why
--   advanceDice(n)        advance the game's RNG n draws (Sight.advance) and return how many
--                         were advanced: the count the record keeps as `dice_advanced`
--   startOnly             OPTIONAL: a chapter index; the campaign stops once that chapter's start
--                         state is saved, unplayed (montecarlo.py `starts`: a cell loads only it)
--   diag                  OPTIONAL, with only: that attempt is a diagnostic replay (botrun.lua's
--                         api.diag; a table, `dice_advanced` = the draws its original's record
--                         says it advanced, absent on a record from before ADR 0404). Its
--                         one DIAG line is all it writes: no CAMPAIGN line, so no endpoint is
--                         recorded, and it hands no record back
--   emit(line), log(s)
-- Campaign.run(api) -> ok, why, chapters. Each chapter emits ONE stdout line,
-- `CAMPAIGN <json>`, and the campaign a last one with `chapter = nil`.

local M = {}

M.PREFIX = "CAMPAIGN "
-- the retry cap a chapter start (Nicolas, 2026-11-10; ADR 0399): late chapters need many
-- restarts, so styles are drawn again once every one has been tried (each retry has its own
-- dice, ADR 0404)
M.MAX_ATTEMPTS = 12
-- The scout lap (api.scout, montecarlo.py `resume --scout`; ADR 0409 as #664 amends it): a
-- campaign that carries on past a chapter it cannot clear clean, so the walls after it can be
-- seen at all. A chapter still gets every attempt for a clean clear (a clean clear on a later
-- attempt is a clean clear: Nicolas, 2026-11-19); each win that is not clean is kept (api.keep,
-- only the best so far), and at the cap the lap carries on from it (scoutBetter). Its chapter
-- line's `attempts` is then the cap (every attempt was played) and `scouted_from` the attempt
-- carried on from; `failures` lists every attempt that was not a clean clear, that one too.
-- Its chapter lines say `scouted`, never `cleared`: a scout lap finds harness faults and
-- missing abilities; it never says how hard a chapter is (its party is smaller than a clean
-- one's).
-- The better of two unclean wins: the fewer player units lost (the party the lap carries on
-- with), then the fewer recruits and rewards missed (what the later chapters lose for good).
-- Strict on both, so of two equal wins the earlier stays kept and no state is saved for nothing.
-- `win` and `kept` are { dead = count, missed = count }; kept is nil before any win
function M.scoutBetter(win, kept)
    if kept == nil then return true end
    if win.dead ~= kept.dead then return win.dead < kept.dead end
    return win.missed < kept.missed
end

-- Draws of the game's RNG each retry moves on: attempt k advances (k - 1) * DICE_STRIDE.
-- Measured: run call1b (stride 1), campaign 4001 attempt 2 started one draw ahead, drew 59 in
-- turn 1 where the unshifted game drew 60, and was on the same dice from turn 2 and played the
-- same game; a turn on vanilla Ch8 drew 7 to 147 dice in those games. Run call1c (stride
-- 1009): attempts 2 and 3 of campaigns 4001 and 4004 were on different dice at turn 2 and played
-- different games from main's. NOT proven: that a 1009-draw lead can never be given back; if it
-- happens it shows as equal `rn` words in two attempts' traces. The cause of call1b is a lead,
-- not confirmed: the game draws a die for each tied direction of a unit's path
-- (GenerateBestMovementScript, bmidoten.c:218-226), so a shifted die can use one draw fewer.
M.DICE_STRIDE = 1009

-- the draws attempt `attempt` advances the game's RNG (0 for attempt 1: a measured cell, ADR 0385)
function M.diceFor(attempt) return (attempt - 1) * M.DICE_STRIDE end

local function pick(random, list) return list[math.floor(random() * #list) + 1] end

-- A style for one attempt, never one already tried since `tried` was last emptied: the
-- aggression uniform over Bot.STYLES, each claim the bot can play followed with p = 0.5, the
-- campaign's route. A claim Bot.unplayed names plays the same followed or not, so it is no
-- part of a style (vanilla Ch5: four such claims made 48 styles that played as 3). `tried` is
-- the keys drawn so far. Returns the style and the claims followed, or nil when every style
-- has been tried (the loop then empties `tried` and draws again; one attempt alone says
-- no_style).
local function styleKey(aggression, ids) return aggression .. "|" .. table.concat(ids, ",") end

function M.drawStyle(Bot, random, claims, route, tried)
    local unplayed, playable = {}, {}
    for _, id in ipairs(Bot.unplayed(claims)) do unplayed[id] = true end
    for _, c in ipairs(claims) do
        if not unplayed[c.id] then playable[#playable + 1] = c end
    end
    claims = playable
    local total, n = #Bot.STYLES.aggression * 2 ^ #claims, 0
    for _ in pairs(tried) do n = n + 1 end
    if n >= total then return nil end
    while true do
        local followed, ids = {}, {}
        for _, c in ipairs(claims) do
            if random() < 0.5 then
                followed[#followed + 1] = c
                ids[#ids + 1] = c.id
            end
        end
        local aggression = pick(random, Bot.STYLES.aggression)
        local key = styleKey(aggression, ids)
        if not tried[key] then
            tried[key] = true
            return { aggression = aggression, claims = ids, route = route }, followed
        end
    end
end

-- The chapter-start record kept beside the saved state (references/sim/<game>/.../<n>.json):
-- the game's snapshot (gold, each unit's bag with its uses left, the convoy's items, the open
-- shops) and the team carried in (nil = unknown, left out; see arrive). Pure, so a test reads
-- it without an emulator. bots = the bot versions (montecarlo.py's instrument) that played the
-- chapters before this start, oldest first, each once in a row; nil when a start it was resumed
-- from never kept them (ADR 0417: montecarlo.py resume says such a start is stale). unarmed =
-- the acts of a skirmish's wall (Bot.unarm) no prep has undone yet: this start's prep takes its
-- gives back (Bot.rearm; the armed escort's spare, a take, stays with it), a resumed one too.
-- chests = the most chest tiles any chapter before this start had (Bot.supply's `most`: a key
-- reserve for the next chapter's chests); nil in a start saved before it was kept, which
-- resumes with none until a chapter with chests is played.
function M.startRecord(game, ch, snap, carried, bots, unarmed, chests)
    return { game = game, chapter = ch, gold = snap.gold, party = snap.party,
             convoy = snap.convoy, shops = snap.shops, carried = carried, bots = bots,
             unarmed = unarmed, chests = chests }
end

-- The bots that played every chapter before the next start: `bots` with this run's version
-- after it, unless it is already the last (nil stays nil: unknown stays unknown).
function M.withBot(bots, instrument)
    if bots == nil then return nil end
    local out = { table.unpack(bots) }
    local me = instrument or "unversioned"
    if out[#out] ~= me then out[#out + 1] = me end
    return out
end

-- The chapter's (or a skirmish's) api.needs, each unit read holding what the supply and the shop
-- will give it (Bot.arms): the convoy's weapons and keys, a spare from another unit's bag, the
-- shop's. api.convoy's second result is the roster's bags with the game's per-unit `for` read,
-- which the spare needs (a donor's item is judged for the one who would hold it).
function M.needsArmed(api)
    local roster0 = api.roster()
    local convoy0, weighed0 = api.convoy(roster0)
    local arms, gives = api.Bot.arms(api.gold(), api.stock(), weighed0 or roster0, convoy0 or {})
    return api.needs(roster0, arms, gives)
end

-- The weapons the `deploy` units hold, { [charId] = { { id, uses, usePrice }... } }, from
-- api.growth's `items` (Bot.weaponUse's before and after).
function M.weaponBags(growth, deploy)
    local fielded, out = {}, {}
    for _, id in ipairs(deploy) do fielded[id] = true end
    for _, g in ipairs(growth) do
        if fielded[g.charId] then out[g.charId] = g.items or {} end
    end
    return out
end

local function byCharId(roster)
    local out = {}
    for _, u in ipairs(roster) do out[u.charId] = u end
    return out
end

-- Between the chapter's start and its first move: the team, the shops, the seals. `need` is
-- the chapter's api.needs (nil without a prep screen); `carried` the last cleared team (on the
-- scout lap, scouted); `chests` the most chest tiles any chapter played so far had (the key
-- reserve, Bot.supply); `style.memory` the retry's (its lost goals start their holders nearest
-- them, Bot.formation). Returns the team ({ deploy, reasons, pick, formation (Formation's
-- { asked, made }, api.deploy's; nil on an attempt with no lost goal) }; deploy =
-- the units fielded; pick = the whole pick for
-- the attempt's record, { cap, demands, units = { { charId, group, forced, carried, answers =
-- the demand ids it answers, why ("benched" for one left out), covers } }, uncovered = the
-- ids of the demands of another kind than an enemy class that a roster unit answers and no
-- fielded unit does (ADR 0402: the case its rule does not cover, so it shows when it happens)
-- }, so a pick can be read without the worker's log) or nil, why when the harness could not do
-- a step, and, once the supply has begun, the team so far (its supply and buys: the acts that
-- ran before the failed one).
local function between(api, style, followed, need, carried, first, limit, unarm, rearm, chests)
    local Bot = api.Bot
    local roster = api.roster()
    local cap, cwhy = api.cap()
    if cwhy then return nil, "cap: " .. cwhy end
    -- a skirmish fields fewer than the map allows: its trainees and their escorts
    if cap and limit then cap = math.min(cap, limit) end
    local team = { deploy = {}, reasons = {} }
    local party = {}
    if cap then
        local groups, maxima = api.teamGroups()
        for _, u in ipairs(roster) do u.group = groups[tostring(u.classId)] end
        team = Bot.team({ roster = roster, cap = cap, maxima = maxima, demands = need.demands,
                          answers = need.answers, strength = need.strength, carried = carried,
                          -- a retry after a healer ran its staves dry seats a second (ADR 0539)
                          dried = Bot.Timeline.driedHealers(style.memory, api.healStaves()),
                          style = Bot.applyClaims(followed, { deploy = { table.unpack(first or {}) } }) })
        local said, answered, fielded = {}, {}, {}
        team.pick = { cap = cap, demands = need.demands, units = {} }
        for _, u in ipairs(roster) do
            local r = team.reasons[u.charId]
            local answers = {}
            for _, d in ipairs(need.demands) do
                if (need.answers[u.charId] or {})[d.id] then
                    answers[#answers + 1] = d.id
                    answered[d.id] = true
                    fielded[d.id] = fielded[d.id] or r ~= nil
                end
            end
            local p = { charId = u.charId, group = u.group, forced = u.forced or nil,
                        refresher = u.refresher or nil,
                        carried = carried[u.charId] or nil, answers = answers,
                        why = r and r.why or "benched", covers = r and r.demands }
            team.pick.units[#team.pick.units + 1] = p
            said[#said + 1] = string.format("0x%02X %s%s%s=%s", p.charId, tostring(p.group),
                p.forced and " forced" or "", p.carried and " carried" or "", p.why)
        end
        team.pick.uncovered = {}
        for _, d in ipairs(need.demands) do
            if d.kind ~= "enemy" and answered[d.id] and not fielded[d.id] then
                team.pick.uncovered[#team.pick.uncovered + 1] = d.id
            end
        end
        api.log("campaign: team (cap " .. cap .. "): " .. table.concat(said, ", ")
            .. (#team.pick.uncovered > 0
                and ("; uncovered: " .. table.concat(team.pick.uncovered, ", ")) or ""))
        -- a retry starts each goal its failed attempts lost with that goal's holder on the
        -- start tile nearest it (#849, R9 step 3: Bot.formation, the game's own Formation)
        local lost = Bot.Timeline.lostGoals(style.memory)
        local arrange
        if #lost > 0 then
            local fixed = {}
            for _, u in ipairs(roster) do
                if u.forced then fixed[u.charId] = true end
            end
            arrange = function(view)
                local sight = api.sight()
                return Bot.formation(view, lost, function(u, g, t)
                    local field = sight.march(u, g)
                    return field and field[t.y] and field[t.y][t.x]
                end, fixed)
            end
        end
        local ok, made = api.deploy(team.deploy, arrange)
        if not ok then return nil, "deploy: " .. tostring(made) end
        team.formation = made
        -- the fielded units in roster (slot) order, not deploy order: Bot.arms reads the
        -- roster's unarmed in that order before the pick, so serving the fielded in the same
        -- order is what makes a unit it reads armed armed (its docstring)
        local fielded = {}
        for _, charId in ipairs(team.deploy) do fielded[charId] = true end
        for _, u in ipairs(roster) do
            if fielded[u.charId] then party[#party + 1] = u end
        end
    else
        party = roster
        for _, u in ipairs(roster) do team.deploy[#team.deploy + 1] = u.charId end
    end
    -- The convoy (api.convoy: nil when the game gives the party none, HasConvoyAccess), then
    -- the shop for what it could not give, then the seals and boosters (Bot.supply, Bot.uses).
    -- Each step re-reads the bags: a take, a give or a purchase changes what a unit holds.
    -- -> the fielded units, the convoy, and the roster's other units (the benched: Bot.supply
    -- takes their seals and boosters and what they cannot use), each re-read now.
    local function fieldedNow(withConvoy)
        local now = api.roster()
        local convoy, weighed
        if withConvoy then convoy, weighed = api.convoy(now) end
        now = weighed or now
        local by = byCharId(now)
        local out, isFielded, benched = {}, {}, {}
        for _, u in ipairs(party) do
            out[#out + 1] = by[u.charId] or u
            isFielded[u.charId] = true
        end
        for _, u in ipairs(now) do
            if not isFielded[u.charId] then benched[#benched + 1] = u end
        end
        return out, convoy, benched
    end
    team.supply, team.promotions = {}, {}
    local function apply(acts)
        for _, a in ipairs(acts) do
            -- a seal's use is handed the branch rule (Bot.pickBranch) and answers with what it
            -- chose: the second result, a promotion record, is kept for the BOTRUN record
            local ok, why = api[a.act](a, Bot.pickBranch)
            if not ok then
                return nil, string.format("%s 0x%02X item 0x%X: %s", a.act, a.unit, a.item,
                    tostring(why))
            end
            if type(why) == "table" then
                why.item = a.item
                team.promotions[#team.promotions + 1] = why
            end
            team.supply[#team.supply + 1] = a
        end
        return true
    end
    local fielded, convoy, benched = fieldedNow(true)
    local short   -- the lock uses neither bags nor convoy open: the shop's keys (#711)
    -- the weapons the last skirmish's wall put away (`rearm`: Bot.unarm's acts) back first,
    -- here at a prep screen: the world map after the skirmish gives no convoy (HasConvoyAccess,
    -- run trs8), and the supply below would hand an unarmed escort some other weapon
    if rearm and convoy then
        local all = {}
        for _, u in ipairs(fielded) do all[#all + 1] = u end
        for _, u in ipairs(benched) do all[#all + 1] = u end
        local left
        team.rearmed, left = Bot.rearm(rearm, all, convoy)
        for _, l in ipairs(left) do
            api.log(string.format("campaign: rearm: 0x%02X's item 0x%X (%d uses) found no room and "
                .. "no cheaper weapon to swap: it stays in the convoy", l.unit, l.item, l.uses))
        end
        local ok, why = apply(team.rearmed)
        if not ok then return nil, "rearm: " .. why, team end
        fielded, convoy, benched = fieldedNow(true)
    end
    if convoy then
        local acts
        acts, short = Bot.supply(fielded, convoy, benched, need and need.demands, chests)
        local ok, why = apply(acts)
        if not ok then return nil, "supply: " .. why, team end
        fielded = fieldedNow(false)   -- the shop weighs the bags only
    end
    team.buys, team.short = {}, short
    -- The shop's record (what reaches the chapter line, prep[n].shop): the gold before and after,
    -- the reserve the upgrades stopped at, each purchase with its price and why, and the sales
    -- (only money items, and only for a wanted plan the purse cannot pay: #711). Gold is the
    -- purse read back, never the plan's arithmetic. The sales first, then the essentials and
    -- keys; then the hoard (Bot.upgrade) from the bags re-read after them.
    local gold0 = api.gold()
    team.shop = { gold_before = gold0, bought = {}, sold = {}, stored = {} }
    -- `price` is what the purse paid, read before and after each buy: the listing is not it
    -- (the prep screen's price read adds half again, GetItemPurchasePrice's BM_FLAG_PREPSCREEN,
    -- and a Silver Card halves it; the shop opened from here sells at the item's cost).
    -- A purchase whose full bag must give an item to the convoy first (`store`) gives it, then
    -- buys; a convoy that cannot take it skips that purchase and leaves the bag as it was.
    local function purchase(plan)
        for _, p in ipairs(plan) do
            local stored = true
            if p.store then
                stored = api.give({ act = "give", unit = p.unit, item = p.store.item,
                                    uses = p.store.uses, why = "room for " .. p.why })
                if stored then
                    team.supply[#team.supply + 1] = { act = "give", unit = p.unit,
                        item = p.store.item, uses = p.store.uses, why = "room for " .. p.why }
                    team.shop.stored[#team.shop.stored + 1] = { item = p.store.item,
                                                                from_charId = p.unit }
                end
            end
            if stored then
                local before = api.gold()
                local ok, why = api.buy(p)
                if not ok then
                    team.shop.gold_after = api.gold()
                    return nil, "buy: " .. tostring(why)
                end
                team.buys[#team.buys + 1] = p
                team.shop.bought[#team.shop.bought + 1] = { item = p.item,
                    price = before - api.gold(), listed = p.price, for_charId = p.unit, why = p.why }
                -- a stocked weapon goes on to the convoy, for the skirmish's fighter (ADR 0534); a
                -- convoy that refuses it leaves it in the buyer's bag
                if p.convoy then
                    local give = { act = "give", unit = p.unit, item = p.item, uses = p.uses,
                                   why = "stocked for the skirmish" }
                    local sent, gwhy = api.give(give)
                    if sent then
                        team.supply[#team.supply + 1] = give
                    else
                        -- the weapon stays in the buyer's bag: say so in the record and the log
                        team.shop.bought[#team.shop.bought].stored = false
                        api.log(string.format("campaign: stock: 0x%02X's item 0x%X was not stored in "
                            .. "the convoy (%s): it stays in the bag", p.unit, p.item, tostring(gwhy)))
                    end
                end
            end
        end
        return true
    end
    -- A wanted plan the purse cannot pay (essentials and keys: never the upgrades) sells money
    -- items first: the gap is the plan's list price over the purse, and the bags and convoy are
    -- weighed (api.convoy: each item's kind and sell price) only when there is a gap. A convoy
    -- item is taken to a bag, then sold from it, through the game's own shop screen. A sale
    -- frees a slot, so the plan is priced again against the new purse and bags, and sold for
    -- again while it is short; each round sells at least one of the money items there are.
    local stock = api.stock()
    -- a skirmish's fighters are also bought a cheap weapon of a type held only costly (ADR 0527)
    local cheap = unarm and Bot.fighters(fielded, unarm) or nil
    local gap = Bot.wanted(stock, fielded, short, cheap) - gold0
    while gap > 0 do
        local weighed, stored = fieldedNow(true)
        -- once no money item is left, a weapon is sold too when a unit still holds none and the
        -- plan buys one (the army's surplus, Bot.sales)
        local sales = Bot.sales(gap, weighed, stored or {}, Bot.armsWanted(stock, weighed, short, cheap))
        if #sales == 0 then break end
        for _, a in ipairs(sales) do
            local before = api.gold()
            local ok, why = api[a.act](a)
            if not ok then
                team.shop.gold_after = api.gold()
                return nil, a.act .. ": " .. tostring(why), team
            end
            if a.act == "take" then
                team.supply[#team.supply + 1] = a
            else
                team.shop.sold[#team.shop.sold + 1] = { item = a.item, price = api.gold() - before,
                                                        from_charId = a.unit, why = a.why }
            end
        end
        fielded = fieldedNow(false)
        gap = Bot.wanted(stock, fielded, short, cheap) - api.gold()
    end
    local gold1 = api.gold()
    -- A story prep a skirmish may follow stocks the convoy for it (ADR 0534): the stop after the
    -- chapter fights when the carried team has a trainee (M.skirmishTrainees). It cannot tell who
    -- (the replay's lists, before and after the chapter, differed in two of three starts), so
    -- the stock is by weapon type for every unit able to fight, fielded or benched (a trainee is
    -- any unit behind the carried team's curve), the armed escort named (Bot.keeper) and
    -- SKIRMISH_TRAINEES the count of the rest the shop covers. Read here, after
    -- the sales above, so the bags and the convoy are what the shop buys against.
    local stocking
    if not style.skirmish and not unarm and carried and api.growth and convoy
            and M.skirmishTrainees(Bot, api.growth(), carried) then
        local now, stored, others = fieldedNow(true)
        local fighters = {}
        for _, list in ipairs({ now, others }) do
            for _, u in ipairs(list) do
                if Bot.fights(u) then fighters[#fighters + 1] = u end
            end
        end
        stocking = { fighters = fighters, escort = Bot.keeper(now, {}),
                     limit = M.SKIRMISH_TRAINEES, convoy = stored or {} }
    end
    local ok, why = purchase(Bot.shop(gold1, stock, fielded, short, cheap, stocking))
    if not ok then return nil, why, team end
    local after = fieldedNow(false)
    local now = api.gold()
    -- a skirmish's prep buys the essentials alone: an upgrade there spends the next chapter's
    -- money on a five-unit training team before the story's team is picked (run tr764g: the
    -- first kept skirmish after Ch8 spent 9,900 of 11,440 gold, Ch9 and Ch10 bought nothing
    -- more, and Seth reached Ch10 with a 6-use Silver Sword and stalled at its boss)
    local plan, info = {}, { reserve = 0 }
    if not style.skirmish then plan, info = Bot.upgrade(now, gold1 - now, stock, after) end
    team.shop.reserve = info.reserve
    ok, why = purchase(plan)
    if not ok then return nil, why, team end
    team.shop.gold_after = api.gold()
    api.log(string.format("campaign: shop gold %d -> %d, reserve %d, %d bought, %d sold",
        gold0, team.shop.gold_after, info.reserve, #team.shop.bought, #team.shop.sold))
    -- Re-read after the shop: a seal bought changes what each unit holds. Without a convoy only
    -- what a unit carries can be used.
    fielded, convoy = fieldedNow(true)
    local ok, why = apply(Bot.uses(fielded, convoy or {}, style))
    if not ok then return nil, "use: " .. why, team end
    -- a skirmish's wall (Bot.unarm): the escorts (all fielded but `unarm`, the trainees) put
    -- their weapons in the convoy, last, so the supply above does not hand them back
    if unarm and convoy then
        local now, stored = fieldedNow(true)
        local note
        -- the strike read on the band's own units, as the team pick reads them (api.needs): the
        -- enemy demands one unit's strike kills holding its bag, plus the stocked weapons it
        -- would take (`added`), less `away`
        local function answered(charId, away, added)
            local need = api.needs({ { charId = charId } },
                                   added and #added > 0 and { [charId] = added } or nil,
                                   #away > 0 and { [charId] = away } or nil, charId)
            local n = 0
            for _, d in ipairs(need.demands) do
                if d.kind == "enemy" and need.answers[charId][d.id] then n = n + 1 end
            end
            return n
        end
        team.unarmed, note = Bot.unarm(now, stored or {}, unarm, answered)
        if note then api.log("campaign: skirmish wall: " .. note) end
        ok, why = apply(team.unarmed)
        if not ok then return nil, "unarm: " .. why, team end
    end
    -- who trains this attempt (Bot.trainees): the fielded units behind the team's level curve,
    -- read after the seals (a promotion changes who is behind). Only a fielded unit earns in a
    -- chapter, so a benched one takes no slot here (it trains in a skirmish).
    local inTeam, onField = {}, {}
    for _, charId in ipairs(team.deploy) do inTeam[charId] = true end
    for _, u in ipairs(api.roster()) do
        if inTeam[u.charId] then onField[#onField + 1] = u end
    end
    team.trainees = Bot.trainees(onField, inTeam)
    local ids = {}
    for _, charId in ipairs(team.trainees.ids) do ids[#ids + 1] = string.format("0x%02X", charId) end
    api.log(string.format("campaign: trainees %s (the team's level curve %s)",
        #ids > 0 and table.concat(ids, ",") or "none", tostring(team.trainees.target)))
    return team
end

-- ── Skirmishes (army growth) ────────────────────────────────────────────────────────────
-- Between chapters, where the world map shows a monster band (the game spawns them once the
-- next story chapter is Ch9 or later: worldmap_timemons.c), the campaign may stop to train:
-- docs/research 0010 and 0004, an occasional skirmish to catch a unit that fell behind up. The
-- rule, in plain words: at each world map stop, if the carried team has a trainee (Bot.trainees:
-- a growing unit behind the team's level curve), walk to the first band the cursor reaches and
-- fight it with the trainees first and the strongest units filling the rest (Bot.team, its
-- `claim` slots); the state before the walk is kept, and a try that loses a unit, or does not
-- win, is loaded back. A lost try is tried again on other dice (diceFor), at most
-- SKIRMISH_TRIES times, then the stop skips its skirmish and goes on to the next band, or the
-- Tower of Valni once no band is left, up to SKIRMISHES_PER_STOP a stop.
-- The skirmish's record is its own `SKIRMISH <json>` line: never a BOTRUN line, never a chapter
-- attempt, so a lap's chapter records stay comparable with one played without skirmishes.
M.SKIRMISH_TRIES = 2
-- A band the story walk is blocked by must be beaten to go on, so a band given up as skipped is
-- fought again (on later dice, remembering the failed tries) up to this many rounds of
-- SKIRMISH_TRIES; then the campaign stops with the reason (a bot fault, never an imputed win)
M.BLOCKED_ROUNDS = 3
-- the units a blocking band's fight fields when the game sets no deploy cap
M.BLOCKED_TEAM = 8

-- The most steps the game's route search follows (worldmap_path.c sub_80BCCFC: unk_20 = 0x10, a
-- route's node list of 16 with the start in it): a way of more steps is no way
M.WM_ROUTE_STEPS = 15

-- The band nodes that block the walk `from` to `to` over the game's node links (`links[node]` =
-- its neighbours; worldmap_path.c sub_80BCCFC: the walk's search steps on no band's node, the
-- target apart, and goes at most WM_ROUTE_STEPS steps). nil: no band blocks: a way avoiding
-- every band exists (the game would walk), or `to` cannot be reached even with the bands gone
-- (something else refuses the walk). Else the bands any one of which, gone, opens a way; none
-- such (it takes several): the bands on some route from `from` to `to`, the others being passable.
function M.blockingBands(links, from, to, bandNodes)
    -- the fewest steps from `start` to every node it reaches, walking round `skip`
    local function steps(start, skip)
        local dist, queue, i = { [start] = 0 }, { start }, 1
        while queue[i] do
            local n = queue[i]
            i = i + 1
            for _, m in ipairs(links[n] or {}) do
                if dist[m] == nil and (m == to or m == start or not skip[m]) then
                    dist[m] = dist[n] + 1
                    queue[#queue + 1] = m
                end
            end
        end
        return dist
    end
    local function reaches(skip)
        local d = steps(from, skip)[to]
        return d ~= nil and d <= M.WM_ROUTE_STEPS
    end
    local all = {}
    for _, b in ipairs(bandNodes) do all[b] = true end
    if reaches(all) or not reaches({}) then return nil end
    local out = {}
    for _, b in ipairs(bandNodes) do
        local others = {}
        for k in pairs(all) do if k ~= b then others[k] = true end end
        if reaches(others) then out[#out + 1] = b end
    end
    if #out > 0 then return out end
    local df, dt = steps(from, {}), steps(to, {})
    for _, b in ipairs(bandNodes) do
        if b ~= from and b ~= to and df[b] and dt[b] and df[b] + dt[b] <= M.WM_ROUTE_STEPS then
            out[#out + 1] = b
        end
    end
    if #out == 0 then return nil end
    return out
end

-- A retry's style.memory from the failed attempts' timelines (`list`, oldest first): its own
-- list, so no reader edits the one kept; nil for none (attempt 1, or an attempt alone). The
-- one builder: a chapter's retry and a skirmish's retry both take it
function M.memoryOf(list)
    if #list == 0 then return nil end
    return { attempts = table.move(list, 1, #list, 1, {}) }
end

-- A failed attempt's timeline (botrun's rec.timeline) onto the retry's memory `list`. Every
-- attempt botrun finished hands one back: one missing would shrink the retry's memory with
-- nothing said, so it is refused. -> true, or false when the record has none. The one keeper:
-- a chapter's attempt and a skirmish's try both take it
function M.remember(list, rec)
    if not rec.timeline then return false end
    list[#list + 1] = rec.timeline
    return true
end
M.SKIRMISH_PREFIX = "SKIRMISH "
-- A stop plays skirmishes until its trainees reach the curve they were behind, at most
-- SKIRMISHES_PER_STOP. The game shows at most three bands at once (WM_MONS_AMT; one a stop
-- before Ch9 to Ch11, two before Ch13 to Ch16: worldmap_timemons.c) and each band fought is
-- gone, but the Tower of Valni is offered after them (harness arrive), each trip one floor, and
-- a trip with no band left spawns a new set (worldmap_main.c). Six: twice the most bands a stop
-- shows; a skirmish costs 350 to 800 s of CPU over its tries (runs tr764c, tr764d)
M.SKIRMISHES_PER_STOP = 6
-- A skirmish fields the first SKIRMISH_TRAINEES of the trainees still behind (the stop's order:
-- the most to gain first) and SKIRMISH_ESCORTS escorts, the strongest units, a forced lord among
-- them: a wall of strong units around a trainee or two (docs/research 0010, GF-TRAINQA), the
-- strongest armed and the others' weapons put away (Bot.unarm), so the kills fall to the
-- trainees. Every trainee behind and the weakest escorts at or over the curve (the earlier rule)
-- fielded up to seven weak units: of the 73 stops of the four Ch19-start campaigns 7 won, 57
-- failed both tries, most losing four to seven units, and the trainee named at 20 of 20 stops
-- (s4005's Ross) reached Ch19 at level 2. Three escorts: the
-- forced lord takes one whatever its level (s4005's Eirika was level 3 after Ch8), leaving the
-- armed keeper and one wall.
M.SKIRMISH_TRAINEES = 2
M.SKIRMISH_ESCORTS = 3

-- The escorts: units of the carried team (`carried`, a set) alive in `growth`, no trainee
-- (`trainees`, ids), able to fight and at or above the curve `target` (a forced unit at any
-- level); a forced unit first (the game fields it anyway), then the strongest (the highest
-- experience level: the wall that holds a band off the trainees; the planner charges a
-- skirmish kill it takes, and Bot.unarm leaves only the strongest a weapon). At most `n`.
-- `fights`: Bot.fights, the one read of the flag. Pure.
function M.escorts(growth, carried, trainees, target, n, fights)
    local skip = {}
    for _, id in ipairs(trainees) do skip[id] = true end
    local list = {}
    for i, g in ipairs(growth) do
        local level = g.expLevel or g.level
        -- a forced unit escorts whatever its level: the game fields it anyway
        if carried[g.charId] and not g.dead and not skip[g.charId] and fights(g)
                and (g.forced or level >= (target or 0)) then
            list[#list + 1] = { id = g.charId, forced = g.forced and true or false,
                                level = level, i = i }
        end
    end
    table.sort(list, function(a, b)
        if a.forced ~= b.forced then return a.forced end
        if a.level ~= b.level then return a.level > b.level end
        return a.i < b.i
    end)
    local out = {}
    for k = 1, math.min(n, #list) do out[k] = list[k].id end
    return out
end

-- Whether the stop wants a skirmish, and its trainees: the units alive now (`growth`: api.growth's
-- list) the carried team (`carried`: a set) holds. -> trainees ({ ids, target }) when any. Pure.
function M.skirmishTrainees(Bot, growth, carried)
    local alive = {}
    for _, g in ipairs(growth or {}) do
        if not g.dead then alive[#alive + 1] = g end
    end
    local t = Bot.trainees(alive, carried)
    return #t.ids > 0 and t or nil
end

-- the team a chapter line keeps: who was fielded, and why each was
local function teamLine(team)
    local out = { deploy = team.deploy, reasons = {} }
    for _, charId in ipairs(team.deploy) do
        local r = team.reasons[charId] or { why = "fielded" }
        r.charId = charId
        out.reasons[#out.reasons + 1] = r
    end
    return out
end

function M.run(api)
    local Bot, Json, info = api.Bot, api.Json, api.info
    if api.attempts ~= nil and not (math.type(api.attempts) == "integer"
            and api.attempts >= 1 and api.attempts <= M.MAX_ATTEMPTS) then
        error(string.format("campaign: attempts is %s, and a chapter start gets 1 to %d",
            tostring(api.attempts), M.MAX_ATTEMPTS))
    end
    local route = info.route
    local chapters = {}
    local function line(t)
        if api.diag then return end   -- a diagnostic writes only its DIAG line (botrun.lua)
        t.campaign, t.game, t.rom_hash, t.mode, t.seed =
            info.campaign, info.game, info.rom_hash, info.mode, info.seed
        t.scout = api.scout and true or nil
        api.emit(M.PREFIX .. Json.encode(t))
    end
    local function stop(outcome, why)
        line({ outcome = outcome, why = why, route = route, chapters = #chapters })
        api.log(string.format("campaign: %s after %d chapters (%s)", outcome, #chapters,
            tostring(why)))
        return outcome == "done" or outcome == "played" or outcome == "no_style", why, chapters
    end

    -- a chapter with no clean clear left to try: on vanilla the bot's fault, on
    -- Manchego Stars infeasible; with the cap lowered by api.attempts, only `capped`
    local function noClean(entry)
        local fault = info.game == "vanilla"
        local lowered = api.attempts ~= nil and api.attempts < M.MAX_ATTEMPTS
        entry.outcome = lowered and "capped" or fault and "bot_fault" or "infeasible"
        line(entry)
        return entry.outcome, string.format("chapter %d: no clean clear in %d attempts%s",
            entry.chapter, entry.attempts,
            lowered and string.format(", the cap lowered from %d", M.MAX_ATTEMPTS)
            or fault and ", a bot fault" or "")
    end

    local function play()
        local carried = {}
        -- the weapons a skirmish's wall put away and no prep has given back yet (Bot.unarm's
        -- acts): the next prep screen's between() takes them back
        local unarmed
        -- the bots that played every chapter before this start (ADR 0417); nil: unknown
        local bots, arrived = nil, false
        -- the most chest tiles any chapter played so far had (a start record keeps it: Bot.supply's
        -- key reserve; M.startRecord)
        local chestsSeen = 0
        -- this world map stop: the chapter before it, its trainees (fixed at its first band, with
        -- the curve they are behind), every unit's growth then, the skirmishes finished, the
        -- nodes skipped; `cur`, the skirmish under way: its node, the state kept before the walk,
        -- its tries, reloads, the growth before it and the trainees still behind
        local function newStop(after)
            return { after = after, done = false, count = 0, skipped = {}, unreached = {} }
        end
        -- what each band node has cost so far, kept across stops (a band skipped at one stop that
        -- blocks the next is fought on later dice, remembering its failed tries): the tries used,
        -- the clearing rounds skipped (a training skip is no round: BLOCKED_ROUNDS is the way's
        -- budget), the failed tries' timelines. A win clears the band's. Keyed by node and class,
        -- so another band arriving on the node starts from nothing.
        local bandTries, bandRounds, bandMemories = {}, {}, {}
        local function bandKey(m) return m.node .. ":" .. tostring(m.classId or "") end
        -- the tries a band under way has cost, kept when it is dropped: skipped, unreached, or
        -- left when a chapter starts
        local function park(c)
            local key = c.key
            bandTries[key] = c.prior + #c.tries
            bandMemories[key] = c.memory
        end
        local stop, cur = newStop(nil), nil
        local function behind(growth)
            local now, out = {}, {}
            for _, g in ipairs(growth) do now[g.charId] = g end
            for _, id in ipairs(stop.trainees.ids) do
                local g = now[id]
                if g and not g.dead and (g.expLevel or g.level) < stop.trainees.target then
                    out[#out + 1] = id
                end
            end
            return out
        end
        local skirmishLine   -- below: each skirmish's line
        -- `refused`: arrive asks again after the walk to the band chosen (cur) was refused, with
        -- the bands still left; that band is written off as unreached and skipped
        -- `blocked`: the walk to the next story node was refused (a band stands on its way), so
        -- a band is fought whatever the stop's training says: no trainee, the six skirmishes
        -- spent, or a stop already done (runs l828: three stops ended at the cap with a band left
        -- on the way and the cursor cycled until the boot allowance ran out). A list of nodes
        -- (M.blockingBands) names the bands that block: only those are fought; `true` names none.
        local function choose(monsters, refused, blocked)
            if refused and cur then
                skirmishLine("unreached", refused, {}, nil)
                -- unreached from where the lord stands: a skirmish fought moves it, so the band
                -- is offered again after one (stop.unreached is cleared then)
                park(cur)
                stop.unreached[cur.node], cur = true, nil
            end
            if api.only or not api.growth then return nil end
            -- a try under way (cur) is asked again after its reload whatever the stop says
            if stop.done and not cur and not blocked then return nil end
            if not cur then
                local growth = api.growth()
                if not stop.trainees then
                    stop.trainees = M.skirmishTrainees(Bot, growth, carried)
                    stop.before = stop.before or growth
                    if not stop.trainees then
                        if not blocked then stop.done = true; return nil end
                        stop.trainees = { ids = {}, target = 0 }
                    end
                end
                local left = behind(growth)
                local band
                local blocking = {}
                for _, n in ipairs(type(blocked) == "table" and blocked or {}) do blocking[n] = true end
                local function eligible(m)
                    return not (type(blocked) == "table" and next(blocking) and not blocking[m.node])
                end
                for _, m in ipairs(monsters) do
                    if eligible(m) and not stop.skipped[m.node] and not stop.unreached[m.node] then
                        band = band or m
                    end
                end
                -- a blocking band given up on is the way's only hope when no other is left
                if blocked and not band then
                    for _, m in ipairs(monsters) do
                        if eligible(m) and not stop.unreached[m.node]
                                and (bandRounds[bandKey(m)] or 0) < M.BLOCKED_ROUNDS then
                            band = band or m
                        end
                    end
                end
                if (not blocked and (stop.count >= M.SKIRMISHES_PER_STOP or #left == 0)) or not band then
                    api.log(string.format("campaign: the stop after chapter %s trains no more (%d "
                        .. "skirmishes, %d trainees behind, %s)", tostring(stop.after), stop.count,
                        #left, band and "a band left" or "no band left"))
                    stop.done = true
                    return nil
                end
                cur = { node = band.node, tower = band.tower, token = api.keep(), tries = {}, reloads = 0,
                        deathsReloaded = 0, clock = os.clock(), before = growth, behind = left,
                        memory = {}, blocked = blocked and true or nil,
                        -- tries this band had before (a blocking band fought again): the next
                        -- ones are on later dice and remember the failed ones' timelines
                        key = bandKey(band), prior = bandTries[bandKey(band)] or 0 }
                if bandMemories[cur.key] then
                    cur.memory = table.move(bandMemories[cur.key], 1, #bandMemories[cur.key], 1, {})
                end
            end
            api.log(string.format("campaign: skirmish %d at node %d after chapter %s, try %d; "
                .. "trainees behind %s", stop.count + 1, cur.node, tostring(stop.after),
                #cur.tries + 1, table.concat(cur.behind, ",")))
            return cur.node
        end
        -- each skirmish's SKIRMISH line: what it did to every unit it fielded, and where the
        -- stop's trainees stand against the level they started the stop at. `outcome` is "won"
        -- (a try won with no unit lost), "skipped" (the band given up: after its SKIRMISH_TRIES,
        -- whatever the last try did, a try that won with units lost counts too; or at once on a
        -- crashed or timed-out try; `why` says which) or
        -- "unreached" (no way to the band); a `tries` entry holds each try's own outcome.
        function skirmishLine(outcome, why, deploy, rec)
            local fielded = {}
            for _, charId in ipairs(deploy or {}) do fielded[charId] = true end
            local start = {}
            for _, g in ipairs(cur.before or {}) do
                if fielded[g.charId] then
                    local c = {}
                    for k, v in pairs(g) do c[k] = v end
                    c.onField = true
                    start[#start + 1] = c
                end
            end
            local now, was = {}, {}
            local growth = api.growth()
            for _, g in ipairs(growth) do now[g.charId] = g end
            for _, g in ipairs(stop.before or {}) do was[g.charId] = g end
            local standing = {}
            for _, id in ipairs(stop.trainees.ids) do
                standing[#standing + 1] = { charId = id, level_stop = was[id] and was[id].level,
                                            exp_stop = was[id] and was[id].exp,
                                            level_now = now[id] and now[id].level,
                                            exp_now = now[id] and now[id].exp }
            end
            local last = cur.tries[#cur.tries]
            api.emit(M.SKIRMISH_PREFIX .. Json.encode({
                campaign = info.campaign, game = info.game, seed = info.seed,
                after_chapter = stop.after, index = stop.count + 1, node = cur.node,
                tower = cur.tower, blocked = cur.blocked,
                chapter = cur.chapter, trainees = stop.trainees, behind = cur.behind,
                training = cur.training,
                units = deploy, outcome = outcome, why = why,
                exp = Bot.growthRecord(start, growth, rec and rec.kills),
                kills_enemy_phase = rec and rec.kills_enemy_phase,
                escorts_unarmed = cur.unarmed, rearmed = cur.rearmed,
                -- what the fielded units' weapons cost (Bot.weaponUse): in `tries`, per try
                weapon_gold = last and last.weapon_gold, weapon_uses = last and last.weapon_uses,
                stop_trainees = standing,
                tries = cur.tries, reloads = cur.reloads, deaths_reloaded = cur.deathsReloaded,
                turns = last and last.turns, cpu_s = os.clock() - cur.clock }))
        end
        -- one try at the skirmish `at` arrived at (its prep screen): the first
        -- SKIRMISH_TRAINEES trainees still behind, then SKIRMISH_ESCORTS strong units
        -- (M.escorts), no more
        local function skirmish(at)
            cur.chapter = at.chapter
            local style = { aggression = "careful", claims = {}, route = route,
                            sealAt = info.sealAt or 10, skirmish = true }
            local cap, cwhy = api.cap()
            if cwhy then return nil, "cap: " .. cwhy end
            local need
            if cap then
                need = M.needsArmed(api)
            end
            -- a band that blocks the story walk is beaten, not trained on: the strongest units to
            -- the deploy cap, every weapon in hand, no trainee's kills to leave (runs wm764c/d:
            -- the trainee wall lost 3 to 4 units to node 10's band on every try)
            local train = cur.blocked and {}
                or { table.unpack(cur.behind, 1, math.min(#cur.behind, M.SKIRMISH_TRAINEES)) }
            local first = { table.unpack(train) }
            local escorts = cur.blocked and (cap or M.BLOCKED_TEAM) or M.SKIRMISH_ESCORTS
            -- the other trainees still behind are no escort: they wait for the next skirmish
            for _, id in ipairs(M.escorts(api.growth(), carried, cur.blocked and {} or cur.behind,
                                          cur.blocked and 0 or stop.trainees.target, escorts,
                                          api.Bot.fights)) do
                first[#first + 1] = id
            end
            -- a retry remembers what the failed tries showed, as a chapter's retry does (#765):
            -- the reload puts the same band on the same tiles (run tr764i: band 6's second try
            -- lost three units to enemies the first had seen, in fog, with no memory of them).
            -- Before the prep: Formation reads it (#849)
            style.memory = M.memoryOf(cur.memory)
            local team, bwhy = between(api, style, {}, need, carried, first,
                                       #train + escorts, (not cur.blocked) and train or nil,
                                       unarmed, chestsSeen)
            if not team then return nil, bwhy end
            cur.unarmed, cur.rearmed = team.unarmed or {}, #(team.rearmed or {})
            cur.training = train
            -- the trainees credited are the ones this skirmish fields, whatever the curve of
            -- this small team says
            style.trainees = { ids = train, target = stop.trainees.target }
            local n = #cur.tries + 1
            local dice = api.advanceDice(M.diceFor(n + cur.prior))
            local bagsBefore = M.weaponBags(api.growth(), team.deploy)
            local rec = api.play(style, {}, n + cur.prior, team.pick, dice)
            local spent, gold, unpriced = Bot.weaponUse(bagsBefore, M.weaponBags(api.growth(), team.deploy))
            local dead = {}
            for _, d in ipairs(rec.deaths or {}) do
                if d.faction == "blue" then dead[#dead + 1] = d.charId end
            end
            -- a try's own kills: a reloaded try's are in no other record (run trs10)
            cur.tries[n] = { outcome = rec.outcome, turns = rec.turns, deaths = dead,
                             trace = rec.trace, steered = rec.steered, kills = rec.kills,
                             kills_enemy_phase = rec.kills_enemy_phase,
                             weapon_uses = spent, weapon_gold = gold, weapon_unpriced = unpriced }
            if rec.outcome == "won" and #dead == 0 then
                -- the wall's weapons go back at the next prep screen; a reload below loads the
                -- world map from before this prep, so `unarmed` stays as it was then
                unarmed = cur.unarmed
                skirmishLine("won", nil, team.deploy, rec)
                -- the band is gone: its mark, tries and memory with it (a crash or reload before
                -- here leaves the skipped mark where it was)
                stop.skipped[cur.node] = nil
                bandTries[cur.key], bandRounds[cur.key], bandMemories[cur.key] = nil, nil, nil
                stop.count, cur, stop.unreached = stop.count + 1, nil, {}
                return true
            end
            -- a try that lost a unit or did not win: the world map before the walk is loaded back,
            -- its timeline kept for the retry (M.remember; a crash or timeout ends the band below),
            -- with this try's prep on its setup (the job record, #849)
            Bot.Timeline.withPrep(rec.timeline, team)
            if not M.remember(cur.memory, rec) and rec.outcome ~= "crashed"
                    and rec.outcome ~= "timeout" then
                return nil, string.format("skirmish at node %d try %d: no timeline in its record",
                                          cur.node, n)
            end
            cur.reloads = cur.reloads + 1
            cur.deathsReloaded = cur.deathsReloaded + #dead
            local ok, rwhy = api.restore(cur.token)
            if not ok then return nil, "restore: " .. tostring(rwhy) end
            if n >= M.SKIRMISH_TRIES or rec.outcome == "crashed" or rec.outcome == "timeout" then
                skirmishLine("skipped", string.format("%d tries, the last %s with %d lost",
                    n, tostring(rec.outcome), #dead), team.deploy, nil)
                stop.skipped[cur.node] = true
                if cur.blocked then bandRounds[cur.key] = (bandRounds[cur.key] or 0) + 1 end
                park(cur)
                stop.count, cur = stop.count + 1, nil
            end
            return true
        end
        while true do
            local at, why = api.arrive(function(options)
                return Bot.route(options, { route = route })
            end, choose)
            if at == "end" then return "done", "the game has no next chapter" end
            if not at then return "crashed", "arrive: " .. tostring(why) end
            if at.skirmish then
                local ok, swhy = skirmish(at)
                if not ok then return "crashed", "skirmish: " .. tostring(swhy) end
                goto continue
            end
            -- a chapter starts: the next world map stop is a new one
            if cur then
                -- the walk to the band never reached it (arrive went on to the chapter)
                skirmishLine("unreached", at.skirmishRefused, {}, nil)
                park(cur)
            end
            stop, cur = newStop(at.chapter), nil
            -- this chapter's preps (every attempt loads the start again) give them back
            -- (a resumed start reads them from its start record, M.startRecord's `unarmed`)
            local rearm
            rearm, unarmed = unarmed or at.unarmed, nil
            local ch = at.chapter
            -- a resumed start or New Game's first map says who played before it; any later start
            -- was reached by this run playing the chapter before
            -- the chest memory is the same: the first start's own (none when its record predates
            -- the field), then this run's, which no later arrival carries
            if arrived then
                bots = M.withBot(bots, info.instrument)
            else
                bots, chestsSeen = at.bots, at.chests or 0
            end
            arrived = true
            api.seed(ch)
            if at.carried then
                carried = {}
                for _, charId in ipairs(at.carried) do carried[charId] = true end
            end
            if not api.only then
                -- a team the start's record never kept stays unknown when it is saved again
                local list
                if not at.carriedUnknown then
                    list = {}
                    for charId in pairs(carried) do list[#list + 1] = charId end
                    table.sort(list)
                end
                local ok, swhy = api.save(ch, M.startRecord(info.game, ch, api.snapshot(ch), list,
                                                            bots, rearm, chestsSeen))
                if not ok then return "crashed", "save: " .. tostring(swhy) end
                if api.startOnly == ch then
                    return "done", string.format("chapter %d's start is saved", ch)
                end
            end
            local claims = api.claims(ch) or {}
            -- start_bots: who played the chapters before this start (absent: unknown);
            -- montecarlo.py's records_of judges each attempt stale against it (ADR 0417)
            local entry = { chapter = ch, attempts = 0, failures = {},
                            carried_unknown = at.carriedUnknown or nil, start_bots = bots }
            chapters[#chapters + 1] = entry
            local cap, cwhy = api.cap()
            if cwhy then return "crashed", string.format("chapter %d: cap: %s", ch, cwhy) end
            -- a unit the convoy or the shop will arm, or the one a stored key only some units
            -- open with opens a lock for (a thief's Lockpick, ADR 0511), is read holding what
            -- it will get (Bot.arms), so the pick does not bench it for
            -- what the supply is about to fix
            local need
            if cap then
                need = M.needsArmed(api)
            end
            entry.demands = need and need.demands or nil
            -- a player who has met a six-chest chapter expects more: the key reserve (Bot.supply)
            -- is this chapter's chests or the most any chapter before it had
            chestsSeen = math.max(chestsSeen, Bot.chestLocks(entry.demands))
            local tried = {}
            -- the scout lap's best unclean win so far (M.scoutBetter): its state, record, team
            local kept
            local attemptCap = api.attempts or M.MAX_ATTEMPTS
            -- a retry's memory (#765): each failed attempt's timeline, oldest first
            local memory = { attempts = {} }
            -- #639: the promotion level is stamped on every style drawn, here and nowhere else.
            -- A record always says 10 or 20 (no sealAt on the campaign is policy 10) so a reader
            -- tells the arms apart; Bot.uses alone reads a missing sealAt as "no floor of ours"
            -- (its unit tests), which this default never reaches.
            local function draw()
                local style, followed = M.drawStyle(Bot, api.random, claims, route, tried)
                if style then style.sealAt = info.sealAt or 10 end
                return style, followed
            end
            -- the chapter is passed with an attempt's team: its fielded units, less its dead,
            -- are carried into the next chapter's pick
            local function carryOn(outcome, r, t, dead)
                entry.outcome, entry.turns = outcome, r.turns
                entry.team = teamLine(t)
                carried = {}
                for _, charId in ipairs(t.deploy) do
                    if not dead[charId] then carried[charId] = true end
                end
            end
            while true do
                local style, followed = draw()
                -- one attempt alone: the styles before it are drawn, never played
                while style and api.only and entry.attempts + 1 < api.only do
                    entry.attempts = entry.attempts + 1
                    style, followed = draw()
                end
                if not style and api.only then
                    entry.outcome = "no_style"
                    line(entry)
                    return "no_style", string.format("chapter %d has %d styles, not %d", ch,
                        entry.attempts, api.only)
                end
                if not style then
                    -- every style tried: draw them again (ADR 0399); a retry has its own dice
                    tried = {}
                    style, followed = draw()
                end
                entry.attempts = entry.attempts + 1
                -- what the failed attempts before it showed (#765); attempt 1, and any attempt
                -- alone, has none. Its own list: no reader edits a timeline. Before the prep:
                -- Formation reads it (#849)
                style.memory = M.memoryOf(memory.attempts)
                local team, bwhy, partial = between(api, style, followed, need, carried, nil, nil,
                                                    nil, rearm, chestsSeen)
                -- what the shop bought and the convoy gave, one entry an attempt (each attempt
                -- loads the start and preps again), the acts that ran before a failed one too
                -- (they changed the bags); montecarlo.py's records_of files each on its
                -- attempt's BOTRUN record, so resume-runs.jsonl keeps it
                local prepped = team or partial
                if prepped then
                    entry.prep = entry.prep or {}
                    entry.prep[#entry.prep + 1] = { attempt = entry.attempts,
                                                    supply = prepped.supply, buys = prepped.buys, shop = prepped.shop,
                                                    short = prepped.short, promotions = prepped.promotions,
                                                    formation = prepped.formation }
                end
                if not team then
                    entry.outcome = "crashed"
                    line(entry)
                    return "crashed", string.format("chapter %d attempt %d: %s", ch,
                        entry.attempts, bwhy)
                end
                -- the trainees ride on the style: the planner credits their experience, and
                -- the attempt's record keeps them (botrun's rec.trainees)
                style.trainees = team.trainees
                -- after the prep screen and before the first move, so the draws land on the
                -- play's dice whatever the screens above drew (they run the same every attempt)
                -- a replay burns what its original's record says (api.diag.dice_advanced; a
                -- record from before the switch has none: 0), never what its attempt number says
                local dice = api.advanceDice(api.diag and (api.diag.dice_advanced or 0)
                                             or M.diceFor(entry.attempts))
                local rec = api.play(style, followed, entry.attempts, team.pick, dice)
                if api.diag then
                    return "played", string.format("chapter %d attempt %d: diagnostic replayed", ch,
                        entry.attempts)
                end
                if api.only then
                    entry.outcome, entry.turns = rec.outcome, rec.turns
                    line(entry)
                    return "played", string.format("chapter %d attempt %d: %s", ch,
                        entry.attempts, tostring(rec.outcome))
                end
                if rec.clean == true then
                    carryOn("cleared", rec, team, {})
                    break
                end
                -- the scout lap keeps a win that was not clean, to carry on from at the cap
                local deadSet, nDead = {}, 0
                for _, d in ipairs(rec.deaths or {}) do
                    if d.faction == "blue" and not deadSet[d.charId] then
                        deadSet[d.charId], nDead = true, nDead + 1
                    end
                end
                local missed = rec.clear and (#(rec.clear.recruits_missing or {})
                                              + #(rec.clear.rewards_missing or {})
                                              + #(rec.clear.gates_missing or {})) or 0
                local win = { dead = nDead, missed = missed }
                if api.scout and rec.outcome == "won" and M.scoutBetter(win, kept) then
                    kept = { state = api.keep(), attempt = entry.attempts, dead = nDead,
                             missed = missed, deadSet = deadSet, rec = rec, team = team }
                end
                -- the failure's style less its memory: the earlier failures are this line's own
                -- (their traces), and a copy in each would grow the line with every retry
                local played = {}
                for k, v in pairs(style) do played[k] = v end
                played.memory = nil
                played.remembered = style.memory and #style.memory.attempts or nil
                entry.failures[#entry.failures + 1] = { attempt = entry.attempts, style = played,
                    team = team.deploy, outcome = rec.outcome, deaths = rec.deaths,
                    clear = rec.clear, trace = rec.trace }
                if rec.outcome == "crashed" then
                    entry.outcome = "crashed"
                    line(entry)
                    return "crashed", string.format("chapter %d attempt %d crashed", ch,
                        entry.attempts)
                end
                if rec.outcome == "timeout" then
                    entry.outcome = "timeout"
                    line(entry)
                    return "timeout", string.format("chapter %d attempt %d: %s", ch,
                        entry.attempts, tostring(rec.why))
                end
                -- its timeline kept for the retry (M.remember), with this attempt's prep on its
                -- setup (the job record, #849: botrun never sees the prep)
                Bot.Timeline.withPrep(rec.timeline, prepped)
                if not M.remember(memory.attempts, rec) then
                    entry.outcome = "crashed"
                    line(entry)
                    return "crashed", string.format("chapter %d attempt %d: no timeline in its record",
                        ch, entry.attempts)
                end
                if entry.attempts >= attemptCap then
                    if not kept then return noClean(entry) end
                    -- a state that does not read back as kept is the harness failing (the
                    -- emulator's load), never the bot: a crash, as a failed api.load is
                    local rok, rwhy = api.restore(kept.state)
                    if not rok then
                        entry.outcome = "crashed"
                        line(entry)
                        return "crashed", "restore: " .. tostring(rwhy)
                    end
                    local r = kept.rec
                    carryOn("scouted", r, kept.team, kept.deadSet)
                    entry.scouted_from = kept.attempt
                    entry.deaths = r.deaths
                    entry.missed = r.clear and { recruits = r.clear.recruits_missing,
                                                 rewards = r.clear.rewards_missing,
                                                 gates = r.clear.gates_missing }
                    kept = nil   -- the state buffer and the trace are not held into the next chapter
                    break
                end
                local lok, lwhy = api.load(ch)
                if not lok then
                    entry.outcome = "crashed"
                    line(entry)
                    return "crashed", "load: " .. tostring(lwhy)
                end
            end
            line(entry)
            ::continue::
        end
    end

    -- a Lua error keeps the traceback of where it was raised (Board.traced, #849)
    local ok, outcome, why = xpcall(play, api.Bot.Board.traced)
    if not ok then return stop("crashed", "Lua error: " .. tostring(outcome)) end
    return stop(outcome, why)
end

return M
