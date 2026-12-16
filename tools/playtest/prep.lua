-- prep.lua -- a run's claims and the prep screen's shopping and supply (#327: split out of
-- bot.lua, which ran out of Lua's local slots). Pure; bot.lua re-exports every M.* name here,
-- so callers keep reading them as Bot.<name>.

local M = {}

local Board = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/board.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "board.lua"))

-- ── Claims ───────────────────────────────────────────────────────────────────────────────

local function malformed(claim, what)
    error("bot.lua: claim " .. tostring(claim.id) .. " (" .. tostring(claim.kind) .. ") "
        .. what, 3)
end

local function isInteger(v) return type(v) == "number" and v % 1 == 0 end

-- A claim reaches the bot resolved: every unit, class and turn is an integer id. A name left
-- in (unit = {"some-name"}, turns = {"3"}) would never match anything, silently.
local function needIds(claim, field, what)
    local v = claim[field]
    local ok = type(v) == "table" and #v > 0
    for _, x in ipairs(ok and v or {}) do
        if not isInteger(x) then ok = false end
    end
    if not ok then malformed(claim, "needs " .. field .. " = " .. what) end
    return v
end

local function needVs(claim)
    local vs = claim.vs
    if vs == "boss" or vs == "all" then return vs end
    return needIds(claim, "vs", '{classIds}, "boss" or "all"')
end

-- Before any dispatch: a claim with no id could not be reported, one with no kind not played.
local function needClaim(claim)
    if type(claim.id) ~= "string" or type(claim.kind) ~= "string" then
        error("bot.lua: a claim needs a string id and kind (got id " .. tostring(claim.id)
            .. ", kind " .. tostring(claim.kind) .. ")", 3)
    end
    return claim
end

-- the index of `list`'s first entry that is item `id` at `uses` (nil: none), the one search a
-- plan's item is found by (an act names its item by id and uses, never by slot)
local function indexOfCopy(list, id, uses)
    for i, it in ipairs(list or {}) do
        if it.id == id and it.uses == uses then return i end
    end
end

local function copyList(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = v end
    return out
end

-- A copy of `style` with `entry` appended to its list `field`; the given style is not edited
-- (the runner samples one style and may apply claims to it more than once).
local function withEntry(style, field, entry)
    local out = Board.copy(style)
    out[field] = copyList(style[field])
    out[field][#out[field] + 1] = entry
    return out
end

local function byUnit(field)
    return function(claim, style)
        return withEntry(style, field, { units = needIds(claim, "unit", "{charIds}"),
                                         vs = needVs(claim) })
    end
end

M.CLAIM_BEHAVIOURS = {
    -- the carried units go AHEAD of any other claim's: Bot.team takes style.deploy in list
    -- order, so appended they were cut whenever an earlier list already filled the cap
    carry = function(claim, style)
        local out = byUnit("carries")(claim, style)
        local deploy = copyList(claim.unit)
        for _, c in ipairs(style.deploy or {}) do
            if not Board.listed(deploy, c) then deploy[#deploy + 1] = c end
        end
        out.deploy = deploy
        return out
    end,
    answer = byUnit("answers"),
    wall = byUnit("walls"),
    terrain = function(claim, style)
        if not isInteger(claim.tile) then malformed(claim, "needs tile = a terrain id") end
        return withEntry(style, "terrains", { tile = claim.tile, vs = needVs(claim) })
    end,
    -- an end-of-chapter reward (the game gives `item` when every goal `needs` names is taken)
    reward = function(claim, style)
        if not isInteger(claim.item) then malformed(claim, "needs item = an item id") end
        if claim.needs ~= "villages" and claim.needs ~= "chests" and type(claim.needs) ~= "table" then
            malformed(claim, "needs needs = villages | chests | { {x, y} }")
        end
        return withEntry(style, "rewards", { item = claim.item, needs = claim.needs })
    end,
    recruit = function(claim, style)
        local by = claim.by ~= nil and needIds(claim, "by", "{charIds}") or nil
        return withEntry(style, "recruits", { units = needIds(claim, "unit", "{charIds}"),
                                              by = by })
    end,
    keys = function(_claim, style)
        local out = Board.copy(style)
        out.keys = true
        return out
    end,
    heal = function(claim, style) return withEntry(style, "heals", { vs = needVs(claim) }) end,
    avoid = byUnit("avoids"),
    priority = function(claim, style)
        return withEntry(style, "priorities", { vs = needVs(claim) })
    end,
}

function M.applyClaims(claims, style)
    for _, c in ipairs(claims) do
        local behaviour = M.CLAIM_BEHAVIOURS[needClaim(c).kind]
        if behaviour then style = behaviour(c, style) end
    end
    return style
end

function M.unplayed(claims)
    local ids = {}
    for _, c in ipairs(claims) do
        if not M.CLAIM_BEHAVIOURS[needClaim(c).kind] then ids[#ids + 1] = c.id end
    end
    return ids
end

-- ── Between chapters ─────────────────────────────────────────────────────────────────────

-- Slot order is roster order; table.sort is not stable, so order carries its index.
local function byLevel(units)
    local order = {}
    for i, u in ipairs(units) do order[i] = { u = u, i = i } end
    table.sort(order, function(a, b)
        if a.u.level ~= b.u.level then return a.u.level > b.u.level end
        return a.i < b.i
    end)
    local out = {}
    for i, o in ipairs(order) do out[i] = o.u end
    return out
end

function M.team(t)
    local roster, cap, maxima = t.roster, t.cap, t.maxima
    local deploy, reasons, taken, count = {}, {}, {}, {}
    for _, u in ipairs(roster) do
        if u.group == nil then
            error(string.format("bot.lua: unit 0x%02X has no team group", u.charId), 2)
        end
    end
    local function fits(u)
        return not taken[u.charId] and #deploy < cap
            and (maxima[u.group] == nil or (count[u.group] or 0) < maxima[u.group])
    end
    local function take(u, reason)
        taken[u.charId] = true
        count[u.group] = (count[u.group] or 0) + 1
        deploy[#deploy + 1] = u.charId
        reason.carried = t.carried[u.charId] == true
        reasons[u.charId] = reason
    end
    local left = {}
    for _, d in ipairs(t.demands) do
        -- the covering's tie-break reads it: without one an enemy class would pass for another kind
        if d.kind == nil then error("bot.lua: demand " .. tostring(d.id) .. " has no kind", 2) end
        left[d.id] = d.need
    end
    local function answers(u, id)
        return (t.answers[u.charId] or {})[id] == true
    end
    -- A forced unit is fielded for the map's rule, not for a Talk: when another unit can talk the
    -- recruit over, the forced one does not count as the talker and that unit still takes its
    -- seat in the covering below (Ch9: the lord covered the Talk and the dedicated talker was
    -- benched on strength; the recruit joined in 13 of 35 attempts with him fielded, 1 of 24
    -- without). With no other talker the forced unit covers it, as before.
    local function settle(u, forced)
        for _, d in ipairs(t.demands) do
            if answers(u, d.id) and left[d.id] > 0 then
                local other = false
                if forced and d.kind == "talk" then
                    for _, c in ipairs(roster) do
                        if c ~= u and not c.forced and answers(c, d.id) then other = true end
                    end
                end
                if not other then left[d.id] = left[d.id] - 1 end
            end
        end
    end
    -- the best unit by `key` (higher wins), ties to a carried unit, then slot order
    local function best(key)
        local top, topKey
        for _, u in ipairs(roster) do
            if fits(u) then
                local k = key(u)
                if k > 0 and (not top or k > topKey
                        or (k == topKey and t.carried[u.charId] and not t.carried[top.charId])) then
                    top, topKey = u, k
                end
            end
        end
        return top
    end

    for _, u in ipairs(roster) do
        if u.forced and not taken[u.charId] then
            take(u, { why = "forced" })
            settle(u, true)
        end
    end
    for _, charId in ipairs(t.style.deploy or {}) do
        for _, u in ipairs(roster) do
            if u.charId == charId and fits(u) then
                take(u, { why = "claim" })
                settle(u)
                break
            end
        end
    end
    while true do
        -- the scarcest open demand: counting "the most demands answered" alone benched the one
        -- unit that could open a chest behind fighters answering three enemy classes each
        local scarce, fewest
        for _, d in ipairs(t.demands) do
            local n = 0
            if left[d.id] > 0 then
                for _, c in ipairs(roster) do
                    if fits(c) and answers(c, d.id) then n = n + 1 end
                end
            end
            -- equally scarce: a demand of another kind (a chest, a door, a village, the fog,
            -- the healing) goes unanswered without its unit, an enemy class is still fought
            -- by the rest of the party
            if n > 0 and (not fewest or n < fewest
                    or (n == fewest and scarce.kind == "enemy" and d.kind ~= "enemy")) then
                scarce, fewest = d, n
            end
        end
        local u = scarce and best(function(c)
            if not answers(c, scarce.id) then return 0 end
            local n = 0
            for _, d in ipairs(t.demands) do
                if left[d.id] > 0 and answers(c, d.id) then n = n + 1 end
            end
            return n
        end)
        if not u then break end
        local covered = {}
        for _, d in ipairs(t.demands) do
            if left[d.id] > 0 and answers(u, d.id) then covered[#covered + 1] = d.id end
        end
        take(u, { why = "covers", demands = covered })
        settle(u)
    end
    -- the unit that refreshes an ally (the game's Dance or Play, `refresher` read off its class
    -- attributes): the guides always field her (docs/research 0008, 0011, 0013-0017), and the
    -- planner's Dance gives an acted ally a second act. Taken once the map's demands are met,
    -- ahead of the fill, while a slot is left
    local dancer = best(function(c) return c.refresher and 1 or 0 end)
    if dancer then take(dancer, { why = "dance" }) end
    -- a second healer, ahead of the fill, while a slot is left (ADR 0539). The fill ranks by
    -- strength on an enemy class, so a healer past the one the map demands never got a slot:
    --   a. one that heals from afar (M.reachHealer: a Physic), when no fielded unit does: the
    --      guides bring two healers to the late maps (docs/research 0017: Ch19, the final), and
    --      a Physic reaches the wounded lord the fight left far off (Nicolas, 2026-12-15: "worth
    --      more or as much as a good fighter");
    --   b. on a retry, any healer, when an earlier attempt's healer ran its staves dry
    --      (Timeline.driedHealers) and fewer than two healers are fielded.
    local byChar = {}
    for _, u in ipairs(roster) do byChar[u.charId] = u end
    local function fielded(test)
        local n = 0
        for _, id in ipairs(deploy) do
            if test(byChar[id]) then n = n + 1 end
        end
        return n
    end
    if fielded(M.reachHealer) == 0 then
        local reacher = best(function(c) return M.reachHealer(c) and 1 or 0 end)
        if reacher then take(reacher, { why = "reach heal" }) end
    end
    local sustain
    for _, d in ipairs(t.demands) do
        if d.kind == "sustain" then sustain = d.id end
    end
    local function heals(c) return sustain ~= nil and answers(c, sustain) end
    if #(t.dried or {}) > 0 and fielded(heals) < 2 then
        local second = best(function(c) return heals(c) and 1 or 0 end)
        if second then take(second, { why = "second healer" }) end
    end
    local biggest
    for _, d in ipairs(t.demands) do
        if not biggest or d.need > biggest.need then biggest = d end
    end
    while true do
        local u = best(function(c)
            -- every unit fills; its strength on the biggest demand ranks it
            return 1 + (biggest and ((t.strength or {})[c.charId] or {})[biggest.id] or 0)
        end)
        if not u then break end
        take(u, { why = "fill" })
    end
    return { deploy = deploy, reasons = reasons, give = {} }
end

-- ── Who trains (the army's growth) ──────────────────────────────────────────────────────
-- The guides' habit (docs/research 0010, 0006): concentrate experience on the 3 to 5 growing
-- units that will be in the late core team, let the strong ones (the lords, the promoted)
-- soften enemies, and catch a unit that fell behind up on the side (a skirmish). In plain
-- words, a unit may train when:
--   1. it can still grow: not promoted, and the game still gives it experience (exp is not
--      0xFF, the level cap);
--   2. the army needs it: it is in the team (fielded this chapter, or carried from the last
--      one), and the game does not force it (a lord is fielded every map and fights anyway);
--   3. it is behind: its experience level (the game's GetUnitExpLevel: the level, plus 20 once
--      promoted) is below the army's level curve, the median experience level of the team;
--   4. it fights: it has a rank in a weapon (the staff aside). A unit with only a staff trains
--      by its heals, and one healer may train so only when no healer of the team is at or
--      above the curve (the army needs one that keeps up).
-- Of those, the ones that will grow most train: the highest combat growth (its character's HP,
-- Pow, Skl, Spd and Def growths summed: what a level gives it, the game's own rates), then the
-- furthest behind; at most TRAINEES_MAX (the guides' upper bound). Nothing here names a unit or
-- a chapter: every fact is the game's.
M.TRAINEES_MAX = 5

-- The team's level curve: the lower median of its units' experience levels (nil: no team).
-- Formation (#849, R9 step 3): where a retry starts its units, from what the failed attempts
-- lost. A player who saw a goal lost starts its holder on the start tile nearest it next time.
-- For each goal `lost` names (Timeline.lostGoals: soonest deadline first), its last holder, when
-- fielded and the game lets it move (not `fixed`, a force-deployed unit), gets the free start
-- tile with the shortest march to the goal (`march(unit, goal, tile)`: its own movement costs,
-- nil for no way), ties to the tile nearer the goal on the grid, then by tile. A holder already
-- placed keeps its first goal's tile. `view` is the harness's Formation view ({ tiles, units }).
-- -> { { charId, x, y } }, one per holder placed (it may already stand there).
function M.formation(view, lost, march, fixed)
    fixed = fixed or {}
    local unitOf, taken = {}, {}
    for _, u in ipairs(view.units) do
        unitOf[u.charId] = u
        if fixed[u.charId] then taken[u.x .. "," .. u.y] = true end
    end
    local out, placed = {}, {}
    for _, g in ipairs(lost or {}) do
        local u = g.charId and unitOf[g.charId]
        if u and not fixed[u.charId] and not placed[u.charId] then
            local best, bestKey
            for _, t in ipairs(view.tiles) do
                if not taken[t.x .. "," .. t.y] then
                    local d = march(u, g, t)
                    if d then
                        local key = { d, math.abs(t.x - g.x) + math.abs(t.y - g.y), t.y, t.x }
                        local i = 1
                        while bestKey and i < #key and key[i] == bestKey[i] do i = i + 1 end
                        if not bestKey or key[i] < bestKey[i] then best, bestKey = t, key end
                    end
                end
            end
            if best then
                taken[best.x .. "," .. best.y] = true
                placed[u.charId] = true
                out[#out + 1] = { charId = u.charId, x = best.x, y = best.y, goal = g.key }
            end
        end
    end
    return out
end

function M.levelCurve(team)
    local levels = {}
    for _, u in ipairs(team) do levels[#levels + 1] = u.expLevel or u.level end
    if #levels == 0 then return nil end
    table.sort(levels)
    return levels[(#levels + 1) // 2]
end

-- A unit able to fight: the roster and growth reads set `fights` false only for a unit with no
-- weapon rank (a healer, a dancer); nil means it fights. The one read of that flag (ADR 0534). Pure.
function M.fights(u) return u.fights ~= false end

-- units: roster entries ({ charId, level, exp, promoted, expLevel, combatGrowth, fights, heals });
-- team: a set of the charIds the army fields or carried, whose levels make the curve. Any unit
-- given may train, fielded or benched (a benched unit trains in a skirmish), a forced lord too:
-- only a unit that gains no more (exp 0xFF), came promoted, or stands at the curve already is
-- out. A unit with neither weapon nor staff rank (a dancer) earns no credit the planner counts,
-- so it takes no slot. -> { ids = { charId... } (the most stat points to gain catching up
-- first), target = the level curve (nil: no team) }. Pure.
function M.trainees(units, team)
    local inTeam = {}
    for _, u in ipairs(units) do
        if team[u.charId] then inTeam[#inTeam + 1] = u end
    end
    local target = M.levelCurve(inTeam)
    local function levelOf(u) return u.expLevel or u.level end
    -- a healer that keeps up: one of the team at or above the curve
    local healerUp = false
    for _, u in ipairs(inTeam) do
        if u.heals and target and levelOf(u) >= target then healerUp = true end
    end
    local fighters, healers = {}, {}
    for i, u in ipairs(units) do
        local level = levelOf(u)
        if not u.promoted and u.exp ~= 0xFF and target and level < target then
            local growth = u.combatGrowth or 0
            -- the stat points it gains catching up to the curve: growth per level times the
            -- levels it is behind, so a high-growth unit far behind outranks one a little
            -- stronger that is nearly caught up
            local c = { u = u, gain = growth * (target - level), growth = growth, level = level,
                        i = i }
            if M.fights(u) then fighters[#fighters + 1] = c
            elseif u.heals and not healerUp then healers[#healers + 1] = c end
        end
    end
    local function better(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.growth ~= b.growth then return a.growth > b.growth end
        if a.level ~= b.level then return a.level < b.level end
        return a.i < b.i
    end
    table.sort(fighters, better)
    table.sort(healers, better)
    if healers[1] then fighters[#fighters + 1] = healers[1] end
    table.sort(fighters, better)
    local ids = {}
    for k = 1, math.min(M.TRAINEES_MAX, #fighters) do ids[k] = fighters[k].u.charId end
    return { ids = ids, target = target }
end

-- Each unit fielded at the start (`start`: api.growth's list, { charId, level, exp, promoted,
-- onField }), its level and experience then and at the end (`finish`, the same read; a unit it
-- lacks keeps its start), and its kills (rec.kills, by charId string). A promotion in between
-- shows as promoted_end. Pure.
function M.growthRecord(start, finish, kills)
    local now = {}
    for _, g in ipairs(finish or {}) do now[g.charId] = g end
    local out = {}
    for _, g in ipairs(start) do
        if g.onField then
            local e = now[g.charId] or g
            out[#out + 1] = { charId = g.charId, level_start = g.level, exp_start = g.exp,
                              level_end = e.level, exp_end = e.exp,
                              promoted_end = (e.promoted and not g.promoted) or nil,
                              kills = (kills or {})[tostring(g.charId)] or 0 }
        end
    end
    return out
end

-- the cheapest stock entry `want` accepts, at `u`'s prices
local function cheapest(stock, u, want)
    local best
    for _, s in ipairs(stock) do
        if want(s) and (not best or s.price[u.charId] < best.price[u.charId]) then best = s end
    end
    return best
end

local function holdsAny(u, want)
    for _, it in ipairs(u.items) do
        if want(it) then return true end
    end
    return false
end

-- A weapon or staff the game says the unit can use (its rank, its class), and the one test of
-- "can use" (Bot.fullBag's weighing and the shop's arming both ask it); not a rank it forbids.
-- A weapon is the game's own flag (IA_WEAPON or IA_STAFF, kind "weapon"), not a named type: a
-- Dragonstone or a Ballista's type (bmitem.h ITYPE_DRAGN, ITYPE_BLLST) has no shop type name,
-- and its holder is still armed.
local function canUseWeapon(it)
    return it.kind == "weapon" and it.usable == true
end

-- A weapon the game says the unit cannot use: the matching "unusable".
local function cannotUseWeapon(it)
    return it.kind == "weapon" and it.usable ~= true
end

-- A weapon or staff the unit can use now: the game's can-use and uses left (a broken tome, or
-- a lance its rank forbids, arms nobody).
local function usableWeapon(it)
    return canUseWeapon(it) and (it.uses or 0) > 0
end

-- A weapon that fights: a usable weapon that is no staff (a heal is no kill, and a staff is no
-- spare). The one test of "a weapon" for the skirmish's keeper (M.unarm) and the spare a unit
-- gives (takeSpares).
local function fighting(it)
    return usableWeapon(it) and not it.staff
end

-- the item as `charId` would hold it: its facts for that unit on top
local function forUnit(it, charId) return (it["for"] or {})[charId] or {} end

-- A convoy weapon (or staff) `charId` can use with uses left (its `for`: api.convoy)
local function usableFor(it, charId)
    return it.kind == "weapon" and forUnit(it, charId).usable and (it.uses or 0) > 0
end

-- A convoy weapon `charId` can use that fights (a usable weapon, no staff): `fighting`'s test
-- for an item judged by its `for` read, not its holder's.
local function fightingFor(it, charId)
    return usableFor(it, charId) and not it.staff
end

-- How many of `bag`'s items satisfy `want`.
local function countOf(bag, want)
    local n = 0
    for _, it in ipairs(bag) do
        if want(it) then n = n + 1 end
    end
    return n
end

-- Whether `key` beats `other`: arrays of numbers, compared from the first, the higher winning
-- (the one comparator of every "best of" pick below: the convoy's weapon, a donor's spare).
local function keyBeats(key, other)
    for i = 1, #key do
        if key[i] ~= other[i] then return key[i] > other[i] end
    end
    return false
end

-- The units not armed and the armed (armed(u)), each in party order: the one split the shop
-- and the convoy both serve the unarmed first by.
local function splitArmed(party, armed)
    local unarmed, out = {}, {}
    for _, u in ipairs(party) do table.insert(armed(u) and out or unarmed, u) end
    return unarmed, out
end

-- A weapon's full uses (ItemData maxUses): the harness reads it for every stock, convoy and bag
-- weapon (INSPECT.itemFacts); one without it raises, so a missing read never passes as "holds
-- none".
local function fullUses(x)
    return x.maxUses or error(string.format("item 0x%X has no maxUses", x.item or x.id or -1))
end

-- How many uses short of the type `t` the unit holding `items` is (> 0: short, so a spare is
-- wanted), when the weapons on offer of the type start at `offered` full uses: one full weapon
-- (the fewest full uses among those on offer and the ones it holds; for staves the healer's own
-- healing staff alone, below) times M.SPARE, less the uses its usable weapons of the type hold
-- together (for staves, only those that heal: counts). A spare comes before the last weapon
-- breaks, not after (Nicolas, 2026-11-15: rule B of #510 comment 6896261936); a unit holding
-- nothing of the type is short, as before. The one test of "short of a type": lackedTypes (the
-- shop, the convoy, Bot.arms) and Bot.fullBag (a weapon arriving in a full bag) both ask it.
-- M.SPARE is half a weapon (Nicolas, 2026-11-15, to be tuned if it costs): at one whole, a unit
-- that had spent one use (an Elfire at 29 of 30) bought a spare at every chapter start.
M.SPARE = 0.5

-- the HP an item heals for `charId` (a bag item holds the number, a stock entry one per buyer)
local function healOf(x, charId)
    local h = x.heal
    if type(h) == "table" then h = h[charId] end
    return h or 0
end

-- The HP a staff heals `charId` (the harness's INSPECT.healOf): a bag's or a stock's own read
-- (healOf), else the convoy's per-unit read (api.convoy's `for`); 0 for a staff the bot heals no
-- ally with (a Torch, a Barrier, a Latona: not Sight.HEAL_STAVES) and for anything that is no
-- staff.
local function staffHeals(it, charId)
    if not it.staff then return 0 end
    local h = healOf(it, charId)
    if h == 0 then h = forUnit(it, charId).heal or 0 end
    return h
end

-- Whether `it` counts toward type `t` for `charId`: every item of the type, but for staves only
-- one that heals. A healer's staff stock is its heals: a Torch at 10 uses beside a Mend at 6 of
-- 20 read as 16 staff uses, so the healer never took the convoy's Physic, and her Mend ran out on
-- turn 14 of a 37-turn Ch21 (vanilla s4003 a11, lap v347; Ephraim sat at 3 HP for 17 turns).
local function counts(it, t, charId)
    return it.type == t and (t ~= "staff" or staffHeals(it, charId) > 0)
end

-- Whether staff `it` heals `charId`'s ally from afar: a healing staff (staffHeals) whose range is
-- not the one tile. The game's item data gives a Physic max range 0, read as the holder's power
-- halved, at least 5 (bmunit.c GetUnitMagBy2Range), so the test is "not 1", not "more than 1".
local function reaches(it, charId)
    return it.staff and it.usable and it.maxRange ~= nil and it.maxRange ~= 1
        and staffHeals(it, charId) > 0
end

-- Whether roster unit `u` could heal from afar this chapter: a staff that reaches (above) in its
-- bag or the convoy's (`stored`, api.roster's), one the supply hands it (takeReach). The team
-- pick's test of the long-range healer (M.team, ADR 0539).
function M.reachHealer(u)
    for _, list in ipairs({ u.items or {}, u.stored or {} }) do
        for _, it in ipairs(list) do
            if reaches(it, u.charId) then return true end
        end
    end
    return false
end

-- Whether `it` arms `charId`: a usable weapon, or a usable staff it heals with. A Torch or a
-- Barrier arms no one: read as armed, a Cleric holding only a Torch was served after the units
-- holding nothing, so the shop's gold or the convoy's staff could run out before her heal
-- (review of #855). The one test of "armed": M.armed (the shop's order) and the ledger's.
local function arms(it, charId)
    return usableWeapon(it) and (not it.staff or staffHeals(it, charId) > 0)
end

function M.armed(u)
    return holdsAny(u, function(it) return arms(it, u.charId) end)
end

-- `charId`: the holder, for whether its staves heal (counts).
-- For staves the one full staff is the healer's own (the fewest full uses among the healing
-- staves it holds), not the fewest on offer: a Latona or a Rescue holds 3 uses, and a bar of
-- 1.5 uses leaves a Mend at 6 of 20 never short.
local function shortfall(items, t, offered, charId)
    local held, need, own = 0, offered, nil
    for _, it in ipairs(items) do
        if counts(it, t, charId) and usableWeapon(it) then
            held = held + it.uses
            if t == "staff" then
                own = math.min(own or math.huge, it.maxUses or offered)
            else
                need = math.min(need, it.maxUses or need)
            end
        end
    end
    return (own or need) * M.SPARE - held
end

-- The weapon or staff types among `list` (stock entries or convoy items) the unit can use
-- (usable(x): the game's can-use for it; a staff only if it heals the unit: counts), in name
-- order, that it is short of (shortfall), and by how many uses each: one owner for what the
-- shop buys and the convoy gives, one item of each. `u.charId`: the unit (counts' heal read).
local function lackedTypes(u, list, usable)
    local types, full = {}, {}
    for _, x in ipairs(list) do
        if x.type ~= nil and usable(x) and counts(x, x.type, u.charId) then
            if not full[x.type] then types[#types + 1] = x.type end
            full[x.type] = math.min(full[x.type] or math.huge, fullUses(x))
        end
    end
    table.sort(types)
    local out, gap = {}, {}
    for _, t in ipairs(types) do
        local short = shortfall(u.items or {}, t, full[t], u.charId)
        if short > 0 then
            out[#out + 1] = t
            gap[t] = short
        end
    end
    return out, gap
end

-- What one use of a weapon costs in gold: the harness reads it for every stock, convoy and bag
-- weapon with the bot's one price (Sight.usePriceOf, sight.lua: `usePrice`; 0 for an unbreakable
-- weapon). The game gives some weapons none (costPerUse 0: Siegmund, Vidofnir, Audhulma, Gleipnir),
-- which Sight reads as the dearest use there is, and so does this.
local function useCost(x)
    return x.usePrice or math.huge
end

-- A weapon is costly to fight a skirmish with from this price per use up (ADR 0527). Read off the
-- game's own prices: Iron and Slim weapons are 8 to 16 a use, javelins 20, the Steel Sword and steel
-- lances 16 to 20; Silver, Killer, Brave and the Steel Blade are 50 and up, a weapon with no price
-- (usePrice nil) the dearest. A story chapter keeps the costly ones.
M.COSTLY_USE = 40

-- A weapon a skirmish can put in a fighter's hands as a cheap one: one that fights (`fighting`)
-- and can hurt. The prep reads no enemy's defense, so "can hurt" is the weapon's own Mt above 0.
local function cheapPick(it)
    return fighting(it) and (it.might or 0) > 0
end

-- A convoy weapon that is a cheap one for `charId` (ADR 0527, 0534): it fights for that unit
-- (its `for` read, not its holder's), can hurt, and costs less than M.COSTLY_USE a use.
local function cheapCopyFor(it, charId)
    return fightingFor(it, charId) and (it.might or 0) > 0 and useCost(it) < M.COSTLY_USE
end

-- The slot in `pool` (convoy weapons) of the cheap copy of type `t` that `charId` takes: the
-- cheapest by what a use costs, the most uses breaking a tie (the first slot after that), among the
-- copies with at least M.SPARE of a full weapon left: a nearly spent one does not make the dear
-- weapon of its type go (`costlier` keeps the dear one beside it), so the fighter would hold both.
-- The one selector for the convoy's stock: the story prep's count of copies waiting (M.shop's `stocking`)
-- and the skirmish prep's take (stockedFor) read the same copy, so a copy counted is the copy taken.
local function cheapestCopy(pool, charId, t)
    local best
    for i, it in ipairs(pool) do
        if it.type == t and cheapCopyFor(it, charId) and it.uses >= M.SPARE * fullUses(it)
                and (not best or useCost(it) < useCost(pool[best])
                    or (useCost(it) == useCost(pool[best]) and it.uses > pool[best].uses)) then
            best = i
        end
    end
    return best
end

-- A weapon worth holding as a spare: fighting, with uses of at least M.SPARE of a full weapon
-- (the shop's own `shortfall` test), so a nearly spent one neither arms a unit nor is what a
-- donor keeps.
local function healthy(it)
    return fighting(it) and (it.uses or 0) >= M.SPARE * fullUses(it)
end

-- The weapon types a bag holds no healthy cheap weapon of while it holds a costly one (M.COSTLY_USE a
-- use up), in name order: the ones a skirmish fighter is owed a cheap weapon of (ADR 0527). A cheap
-- weapon under M.SPARE of a full one does not cover its type: `costlier` keeps the costly weapon
-- beside it, so the fighter fights with the costly one (the replay's first skirmish after Ch12: a
-- Javelin at 8 of 20 uses beside a Heavy Spear, 375 gold of its 751). The one owner of that test.
local function costlyOnly(items)
    local costly, covered = {}, {}
    for _, it in ipairs(items) do
        if cheapPick(it) then
            if useCost(it) >= M.COSTLY_USE then costly[it.type] = true
            elseif healthy(it) then covered[it.type] = true end
        end
    end
    local types = {}
    for t in pairs(costly) do
        if not covered[t] then types[#types + 1] = t end
    end
    table.sort(types)
    return types
end

-- The cheap weapons a skirmish fighter is sold (ADR 0527): for each type `u` holds only costly
-- (costlyOnly) and is not `lacked` (bought above as an essential), the cheapest weapon of that
-- type in the stock it can use, when that one is not costly. A skirmish's prep (`wants`) and the
-- story prep that stocks the convoy for the next skirmish (M.shop's `stocking`) both read it.
local function cheapWants(u, stock, lacked)
    local out = {}
    local usable = function(s) return (u.canUse or {})[s.item] end
    for _, t in ipairs(costlyOnly(u.items)) do
        local s = not lacked[t] and cheapest(stock, u, function(s)
            return usable(s) and s.type == t and (s.might or 0) > 0 end)
        if s and useCost(s) < M.COSTLY_USE then out[#out + 1] = s end
    end
    return out
end

-- What the shop would buy for one unit, in order: a Vulnerary when it holds none, then for each
-- weapon or staff type among the stock it can use that it is short of (lackedTypes, type names
-- in order), the cheapest stock item of that type it can use. Bag room and gold are the
-- caller's.
local function wants(u, stock, cheap)
    local out = {}
    if not holdsAny(u, function(it) return it.vulnerary end) then
        local s = cheapest(stock, u, function(s) return s.vulnerary end)
        if s then out[#out + 1] = s end
    end
    local usable = function(s) return (u.canUse or {})[s.item] end
    local lacked = {}
    for _, t in ipairs(lackedTypes(u, stock, usable)) do
        lacked[t] = true
        out[#out + 1] = cheapest(stock, u, function(s) return usable(s) and counts(s, t, u.charId) end)
    end
    -- A skirmish fighter (`cheap`, M.fighters) holding a type only in costly weapons is sold a
    -- cheap one of it (cheapWants): M.unarm then puts the costly ones away. A unit already short
    -- of the type bought above.
    if cheap then
        for _, s in ipairs(cheapWants(u, stock, lacked)) do out[#out + 1] = s end
    end
    return out
end

-- `party` as { u, i } entries, the unit with the most free slots first (`roomOf(u)`), ties to
-- party order: who takes a key from the convoy (takeKeys) or is bought one (Bot.shop).
local function roomiest(party, roomOf)
    local order = {}
    for i, u in ipairs(party) do order[#order + 1] = { u = u, i = i, room = roomOf(u) } end
    table.sort(order, function(a, b)
        if a.room ~= b.room then return a.room > b.room end
        return a.i < b.i
    end)
    return order
end

-- ── the upgrades the hoard buys (the army-growth shop; #693) ────────────────────────────────
-- Every number is the game's own ItemData or its heal formula (the harness reads them: might,
-- hit, crit; GetUnitItemHealAmount per buyer), never an item name.

-- What a weapon is worth per swing from its own stats: might, times the chance to land it, times
-- what its crit chance adds (a crit triples the damage: +2 might-equivalents per crit point).
-- Weight, range and effectiveness are left out: an effective weapon counts only through these.
local function weaponValue(x)
    return (x.might or 0) * (x.hit or 0) / 100 * (1 + 2 * (x.crit or 0) / 100)
end
M.weaponValue = weaponValue

-- What the next chapter's essentials will want again: one chapter's worth, what this stop's
-- own cost (`spent`, at the price the purse paid: the Vulneraries and weapons it had to
-- replace), bought once more. Gold above it is the hoard. Read off the spend, not a count of
-- units: a fielded unit that still holds its Vulnerary adds nothing.
-- The reserve's single owner (what the essentials cost): a later reserve adds to it here.
function M.reserve(spent)
    return spent
end

-- What an item is worth to its holder when two of one type compete: a healing staff by the HP it
-- heals, a weapon by weaponValue; nil for an item that never competes (a staff that does not
-- heal, a key, a potion).
local function worth(it, charId)
    if it.kind ~= "weapon" then return nil end
    if it.staff then
        local h = healOf(it, charId)
        return h > 0 and h or nil
    end
    return it.type and weaponValue(it) or nil
end

local function isSpent(it)
    return it.kind == "weapon" and ((it.uses or 0) <= 0 or it.usable == false)
end

-- The item a full bag sends to the convoy to make room for a bought `type` item worth `new`, or
-- nil: first a weapon the unit cannot use or that has broken, then one a better item of its type
-- in the bag already beats, then the weakest of the bought item's own type that it beats (the
-- one the upgrade replaces). A potion, a key, a seal and a unit's only healing item are never
-- sent away, nor an item bought this stop (no id or uses to give yet).
local function toStore(bag, charId, type, new)
    local pick, pickRank, pickWorth
    local function consider(it, rank)
        local w = worth(it, charId) or 0
        if not pick or rank < pickRank or (rank == pickRank and w < pickWorth) then
            pick, pickRank, pickWorth = it, rank, w
        end
    end
    for _, it in ipairs(bag) do
        if it.kind == "weapon" and not it.bought and it.id and it.uses then
            if isSpent(it) then
                consider(it, 1)
            else
                local w = worth(it, charId)
                if w then
                    for _, o in ipairs(bag) do
                        local ow = o ~= it and o.type == it.type and o.kind == "weapon" and not isSpent(o)
                            and worth(o, charId)
                        if ow and ow >= w then consider(it, 2) break end
                    end
                    if it.type == type and w < new then consider(it, 3) end
                end
            end
        end
    end
    return pick
end

-- After the essentials, while the gold stays above `reserve`: for each fielded unit (party
-- order breaking ties) the purchases that make it better. In this order, each the best by the
-- game's own numbers that the unit can use (canUse) and beats what it holds:
--   1. a healing staff that heals more for it than the staff it holds (a healer's stronger staff),
--   2. a weapon of a type it uses with more value (weaponValue) than its best of that type, the
--      largest gain first,
--   3. a healing item that is not a staff (a potion that heals more than the unit's own) for a
--      unit that fights with a weapon and holds no healer's staff, when it heals more than any
--      item of that kind it holds.
-- A full bag first sends one item to the convoy (toStore); with none to send, it buys nothing.
-- -> the purchases, each { unit, item, price, why, store = { item, uses } or nil }.
local function planUpgrades(party, stock, reserve, gold, out)
    local bags = {}
    for _, u in ipairs(party) do bags[u.charId] = copyList(u.items) end
    local function candidates()
        local list, budget = {}, gold - reserve
        if budget <= 0 then return list end
        for i, u in ipairs(party) do
            local mine = bags[u.charId]
            local usable = function(s) return (u.canUse or {})[s.item] end
            local afford = function(s) return (s.price[u.charId] or math.huge) <= budget end
            local ownStaff, ownBlow, ownItem, fights, heals = 0, {}, 0, false, false
            for _, it in ipairs(mine) do
                local h = healOf(it, u.charId)
                if it.staff and h > 0 and (it.usable ~= false) then
                    ownStaff, heals = math.max(ownStaff, h), true
                elseif not it.staff and it.kind ~= "weapon" and h > 0 then
                    ownItem = math.max(ownItem, h)
                elseif it.kind == "weapon" and not it.staff and it.usable ~= false then
                    fights = true
                    -- a weapon with no shop type (a Dragonstone, a Ballista) is held, not compared
                    if it.type then
                        ownBlow[it.type] = math.max(ownBlow[it.type] or 0, weaponValue(it))
                    end
                end
            end
            -- the item a full bag gives up for `s` (false: it cannot), nil when there is room
            local function room(s, type, new)
                if #mine < Board.ITEM_COUNT then return nil end
                return toStore(mine, u.charId, type, new) or false
            end
            local best = {}   -- the best candidate of each category for this unit
            for _, s in ipairs(stock) do
                if s.kind == "weapon" and usable(s) and afford(s) then
                    if s.staff then
                        local gain = healOf(s, u.charId) - ownStaff
                        if healOf(s, u.charId) > 0 and gain > 0 and
                            (not best.staff or gain > best.staff.gain) then
                            local v = room(s, "staff", healOf(s, u.charId))
                            if v ~= false then
                                best.staff = { u = u, s = s, rank = 1, gain = gain, i = i, why = "heal", v = v }
                            end
                        end
                    elseif s.type then
                        local gain = weaponValue(s) - (ownBlow[s.type] or 0)
                        local cur = best[s.type]
                        if gain > 0 and (not cur or gain > cur.gain) and
                            (ownBlow[s.type] == nil or gain >= 0.1 * ownBlow[s.type]) then
                            local v = room(s, s.type, weaponValue(s))
                            if v ~= false then
                                best[s.type] = { u = u, s = s, rank = 2, gain = gain, i = i, why = "upgrade", v = v }
                            end
                        end
                    end
                elseif s.kind ~= "weapon" and not s.vulnerary and fights and not heals and afford(s)
                    and healOf(s, u.charId) > ownItem then
                    local gain = healOf(s, u.charId) - ownItem
                    if not best.item or gain > best.item.gain then
                        local v = room(s, nil, 0)
                        if v ~= false then
                            best.item = { u = u, s = s, rank = 3, gain = gain, i = i, why = "heal", v = v }
                        end
                    end
                end
            end
            for _, c in pairs(best) do list[#list + 1] = c end
        end
        table.sort(list, function(a, b)
            if a.rank ~= b.rank then return a.rank < b.rank end
            if a.gain ~= b.gain then return a.gain > b.gain end
            if a.i ~= b.i then return a.i < b.i end
            return a.s.item < b.s.item
        end)
        return list
    end
    while true do
        local c = candidates()[1]
        if not c then return end
        local price = c.s.price[c.u.charId]
        gold = gold - price
        local bag = bags[c.u.charId]
        local entry = { unit = c.u.charId, item = c.s.item, price = price, why = c.why }
        if c.v then
            for k, it in ipairs(bag) do
                if it == c.v then table.remove(bag, k) break end
            end
            entry.store = { item = c.v.id, uses = c.v.uses }
        end
        local bought = Board.copy(c.s)
        bought.bought = true
        bag[#bag + 1] = bought
        out[#out + 1] = entry
    end
end

-- M.upgrade(gold, spent, stock, party) -> plan, { reserve }: what the hoard buys once the
-- essentials are bought. `party` is the fielded units re-read after them (their bags hold what
-- the shop and the convoy gave), `gold` the purse read back, `spent` what the essentials took
-- from it (the purse's own change, not the list prices). The plan is purchases in the shape
-- M.shop's are, each with its listed price, why ("upgrade" or "heal") and, when a full bag
-- must give an item to the convoy first, `store`.
function M.upgrade(gold, spent, stock, party)
    local out = {}
    local reserve = M.reserve(spent)
    planUpgrades(party, stock, reserve, gold, out)
    return out, { reserve = reserve }
end

-- The shop's spend order, the one owner (Bot.arms asks it too, so the two cannot drift): bag
-- room is FE8's five slots (Board.ITEM_COUNT), spent by every purchase in order; a unit with no
-- usable weapon or staff keeps one slot free of a Vulnerary for what arms it. `short` (Bot.supply's
-- second value; nil: no keys bought) is bought after the arms. `cheap` (M.fighters; nil: none) is a
-- skirmish's: the units that fight it are also bought a cheap weapon of a type they hold only
-- costly. `stocking` ({ fighters = units, escort = charId|nil, limit = n, convoy = items }; nil: none)
-- is a story prep's, when a skirmish may follow it: the convoy is stocked last of all, after the
-- keys, by type (ADR 0534: `limit` trainees and the escort a type), with the gold and
-- the bag room the rest left (ADR 0534). M.wanted and M.armsWanted never pass it, so no sale
-- is made to pay for it.
function M.shop(gold, stock, party, short, cheap, stocking)
    local out, room = {}, {}
    local why = "essential"
    for _, u in ipairs(party) do room[u.charId] = Board.ITEM_COUNT - #u.items end
    local function buy(u, s)
        if room[u.charId] <= 0 or s.price[u.charId] > gold then return end
        gold = gold - s.price[u.charId]
        room[u.charId] = room[u.charId] - 1
        out[#out + 1] = { unit = u.charId, item = s.item, vulnerary = s.vulnerary,
                          price = s.price[u.charId], why = why }
    end
    -- Vulneraries first, then weapons, within one group of units.
    local function spend(group)
        local list = {}
        for _, u in ipairs(group) do list[u.charId] = wants(u, stock, cheap and cheap[u.charId]) end
        for _, u in ipairs(group) do
            local w = list[u.charId]
            if w[1] and w[1].vulnerary then
                local arms = not M.armed(u) and w[2] ~= nil
                if room[u.charId] > (arms and 1 or 0) then buy(u, w[1]) end
            end
        end
        for _, u in ipairs(group) do
            for _, s in ipairs(list[u.charId]) do
                if not s.vulnerary then buy(u, s) end
            end
        end
    end
    -- The unarmed are paid for before the armed, so no armed unit's Vulnerary takes the gold
    -- that arms a fielded unit, and Bot.arms (this loop over the roster's unarmed) is the
    -- shop's own prefix.
    local unarmed, armed = splitArmed(party, M.armed)
    spend(unarmed)
    spend(armed)
    -- Then the keys the chapter's locks still want (`short`, Bot.supply's: what neither the bags
    -- nor the convoy open; #711 item 2, vanilla Ch16 s4005: two Chest Keys and a two-use Lockpick
    -- for four chests and a door, (20,1) skipped, a Chest Key on the vendor's shelf). Per kind in
    -- name order, the cheapest stock item the game says opens it for the buyer (`opens`, api.stock:
    -- Sight.keyOpens), by the unit with the most room (ties to party order), until its uses
    -- cover the want or nothing more can be bought. After the arms, so a key never takes the
    -- gold or the slot that arms a unit.
    local kinds = {}
    for kind, n in pairs(short or {}) do
        if n > 0 then kinds[#kinds + 1] = kind end
    end
    table.sort(kinds)
    why = "key"
    for _, kind in ipairs(kinds) do
        local want = short[kind]
        while want > 0 do
            local bought
            for _, o in ipairs(roomiest(party, function(u) return room[u.charId] end)) do
                local u = o.u
                local s = cheapest(stock, u, function(s)
                    return ((s.opens or {})[u.charId] or {})[kind] == true
                end)
                if s and room[u.charId] > 0 and s.price[u.charId] <= gold then
                    buy(u, s)
                    bought = s
                    break
                end
            end
            if not bought then break end
            -- a key with no uses read still answers one lock, so the want always falls
            want = want - math.max(1, bought.maxUses or 1)
        end
    end
    -- The convoy's stock (ADR 0534), by weapon TYPE, not by a predicted unit: the story prep cannot
    -- tell which units the skirmish after the chapter will train (the replay's lists differed in
    -- two of three starts), so it stocks for the carried fighters who could be one
    -- (`stocking.fighters`, fielded or benched; `stocking.escort` first). For each type some of them
    -- hold only costly, the first `stocking.limit` of the fighters owed it (the skirmish's trainees)
    -- and the escort, if it is owed it, are covered: a cheap copy waiting in the convoy covers one
    -- (the one selector, cheapestCopy), else one is bought by the fielded unit with the most room
    -- and marked `convoy`: the harness gives it to the convoy, where the skirmish's prep (M.unarm)
    -- hands it to whoever the stop really trains. A copy left over stays there for a later skirmish.
    if stocking then
        why = "stock"
        local pool = copyList(stocking.convoy)
        local space = Board.CONVOY_ITEM_COUNT - #stocking.convoy
        local owed, types = {}, {}
        for _, f in ipairs(stocking.fighters) do
            -- cheapWants reads `canUse`: a unit without it is owed nothing, never an error
            for _, s in ipairs(cheapWants(f, stock, {})) do
                if not owed[s.type] then owed[s.type] = {}; types[#types + 1] = s.type end
                table.insert(owed[s.type], { f = f, s = s })
            end
        end
        table.sort(types)
        local unbuyable = {}   -- the stock items no unit could buy now (gold or room): not asked again
        for _, t in ipairs(types) do
            local trainees = 0
            for _, o in ipairs(owed[t]) do
                local escort = o.f.charId == stocking.escort
                if escort or trainees < stocking.limit then
                    if not escort then trainees = trainees + 1 end
                    local waiting = cheapestCopy(pool, o.f.charId, t)
                    if waiting then
                        table.remove(pool, waiting)
                    elseif space > 0 and not unbuyable[o.s.item] then
                        local bought
                        for _, r in ipairs(roomiest(party, function(u) return room[u.charId] end)) do
                            local before = #out
                            buy(r.u, o.s)
                            if #out > before then
                                out[#out].convoy, out[#out].uses = true, o.s.maxUses
                                space, bought = space - 1, true
                                break
                            end
                        end
                        unbuyable[o.s.item] = not bought or nil
                    end
                end
            end
        end
    end
    return out
end

-- The weapons in `bag` its holder can do without, the one owner of "a spare" (takeSpares hands
-- them to an unarmed unit, M.sales sells them for one): { { k = slot, it, key } }. A holder of
-- two healthy fighting weapons or more keeps one: it never gives its top weapon of a type it
-- holds twice (a Steel Lance stays when an Iron Lance is the spare), so only a copy of a type
-- it keeps or the lone weapon of a type is listed. `key` orders them, higher first: a copy
-- before a lone type, then the lowest rank, then the fewest uses.
local function spares(bag)
    local out = {}
    if countOf(bag, healthy) < 2 then return out end
    for k, it in ipairs(bag) do
        if healthy(it) then
            -- `others`: its type's other healthy weapons; `beaten`: one of them is better (rank,
            -- then uses, then the earlier slot), so this one is a copy
            local others, beaten = 0, false
            for j, o in ipairs(bag) do
                if j ~= k and healthy(o) and o.type == it.type then
                    others = others + 1
                    beaten = beaten or keyBeats({ o.rank or 0, o.uses, -j }, { it.rank or 0, it.uses, -k })
                end
            end
            if others == 0 or beaten then
                out[#out + 1] = { k = k, it = it, key = { beaten and 1 or 0, -(it.rank or 0), -it.uses } }
            end
        end
    end
    return out
end

-- ── what the shop sells (#711: vanilla Ch19, six chests, a White Gem held and no gold) ──────
-- What the wanted plan (M.shop: the essentials and the keys, never the upgrades) costs at the
-- buyers' own prices, against a purse without a limit. The purse falling short of it is what
-- M.sales closes.
function M.wanted(stock, party, short, cheap)
    local cost = 0
    for _, p in ipairs(M.shop(math.huge, stock, party, short, cheap)) do cost = cost + p.price end
    return cost
end

-- A bag item with the game's full facts for its holder (api.convoy's read of a non-weapon): its
-- kind, what a shop pays when that kind is money (`sell`: Bot.sales reads it, so a bag read that
-- drops it hides the gem from the sale, #711: Innes's White Gem at Ch19), and the lock each
-- roster unit opens it with (`forMap`). `facts` = the game's read (unitItemFacts).
function M.weighed(it, facts, forMap)
    local c = Board.copy(it)
    c.kind, c.sell, c["for"] = facts.kind, facts.sell, forMap
    return c
end

-- Whether the bot may sell `it`: only the game's "money" kind (api.convoy's read: no use effect,
-- gems and gold bars) that the game says a shop buys (`sell`, its price), and that opens no lock
-- for any roster unit. Keys, seals, potions and weapons are never sold: their kind is not money,
-- and a key read as money for a holder it opens nothing for (a Lockpick in a bag that is no
-- thief's) is held back by the `opens` check.
local function sellable(it)
    if it.kind ~= "money" or (it.sell or 0) <= 0 then return false end
    for _, f in pairs(it["for"] or {}) do
        if f.opens and (f.opens.chests or f.opens.doors) then return false end
    end
    return true
end

-- ── the convoy gives back (#510 comment 6872948037; the party plan's PR 2) ─────────────────
-- Every "can this unit use it" is the game's own answer, handed in per unit as an item's
-- `for[charId] = { usable, promotes, gains }` (harness.lua api.convoy: CanUnitUseWeapon /
-- CanUnitUseStaff, CanUnitUsePromotionItem, CanUnitUseStatGainItem). A bag item's top-level
-- usable / promotes / gains are its holder's.

-- how many kinds of lock (chests, doors) `it` opens for `charId`: the game's read (`opens`)
local function lockKinds(it, charId)
    local n = 0
    for _, yes in pairs(forUnit(it, charId).opens or {}) do
        if yes then n = n + 1 end
    end
    return n
end

local function asHeld(it, charId)
    local h, f = Board.copy(it), forUnit(it, charId)
    h.usable, h.promotes, h.gains, h.heal = f.usable, f.promotes, f.gains, f.heal
    return h
end

-- The supply's working copy: each unit's bag (the fielded, and for Bot.supply the benched)
-- and the convoy, and the acts that changed them, in order. `swap` lets a full bag give first
-- what Bot.fullBag would send (it needs every held item's kind: api.convoy's read, not the
-- roster's).
local function ledger(party, convoy, swap, benched)
    local L = { acts = {}, bags = {}, pool = {} }
    for _, u in ipairs(party) do L.bags[u.charId] = copyList(u.items) end
    for _, u in ipairs(benched or {}) do L.bags[u.charId] = copyList(u.items) end
    L.pool = copyList(convoy)
    -- false when the convoy is full (api.give would refuse it): the item stays in the bag
    function L.give(charId, i, why)
        if #L.pool >= Board.CONVOY_ITEM_COUNT then return false end
        local it = table.remove(L.bags[charId], i)
        L.pool[#L.pool + 1] = it
        L.acts[#L.acts + 1] = { act = "give", unit = charId, item = it.id, uses = it.uses, why = why }
        return true
    end
    -- the convoy's i-th item into the unit's bag; false when there is no room for it
    -- `kind`: what the bag holds it as when the convoy's read has none (a key is "other" there,
    -- and Bot.fullBag keeps a key it is handed: "key")
    function L.take(charId, i, why, kind)
        local it, bag = L.pool[i], L.bags[charId]
        local h = asHeld(it, charId)
        h.kind = kind or h.kind
        if #bag >= Board.ITEM_COUNT then
            if not swap then return false end
            local slot, swhy = M.fullBag(bag, h, false)
            if slot == 0 then return false end
            if not L.give(charId, slot, "room: " .. swhy) then return false end
            -- the given item is appended after i: i still names the item taken
        end
        table.remove(L.pool, i)
        bag[#bag + 1] = h
        L.acts[#L.acts + 1] = { act = "take", unit = charId, item = it.id, uses = it.uses, why = why }
        return true
    end
    -- the give just made, undone (the item back in slot `i` of its giver, its act dropped): a
    -- hand-over whose take then fails leaves no weapon stranded in the convoy
    function L.ungive(charId, i)
        table.insert(L.bags[charId], i, table.remove(L.pool))
        table.remove(L.acts)
    end
    function L.armed(charId)
        return holdsAny({ items = L.bags[charId] }, function(it) return arms(it, charId) end)
    end
    return L
end

-- The unarmed first, then the armed (the shop's own order, splitArmed), each in party order.
local function unarmedFirst(party, armed)
    local a, b = splitArmed(party, armed)
    for _, u in ipairs(b) do a[#a + 1] = u end
    return a
end

-- The convoy's staff that heals from afar (reaches: a Physic) for the first fielded unit that can
-- use one, when no fielded unit holds one: the pick seated that unit for it (M.team's reach
-- heal, ADR 0539), and without the take a healer whose own staff is full never reached for it.
-- The highest heal for the taker, then the most uses, then the first.
local function takeReach(L, party)
    for _, u in ipairs(party) do
        for _, it in ipairs(L.bags[u.charId]) do
            if reaches(it, u.charId) then return end
        end
    end
    for _, u in ipairs(party) do
        local best, bestKey
        for i, it in ipairs(L.pool) do
            local held = asHeld(it, u.charId)
            if reaches(held, u.charId) then
                local key = { staffHeals(held, u.charId), it.uses or 0 }
                if not best or keyBeats(key, bestKey) then best, bestKey = i, key end
            end
        end
        if best then
            L.take(u.charId, best, "a staff that heals from afar")
            return
        end
    end
end

-- The convoy's weapons and staves: for each type lackedTypes names (the shop's own test), the
-- convoy's best of that type for the unit: one whose uses end the shortage first (else the
-- shop would buy another after it), then the highest rank, then the most uses, then the first.
-- Not the shop's cheapest, on purpose: a stored item costs nothing, so the best one is taken.
local function takeWeapons(L, party)
    for _, u in ipairs(unarmedFirst(party, function(v) return L.armed(v.charId) end)) do
        local function usable(it) return usableFor(it, u.charId) end
        local types, gap = lackedTypes({ charId = u.charId, items = L.bags[u.charId] }, L.pool, usable)
        for _, t in ipairs(types) do
            local best, bestKey
            -- one whose uses end the shortage first, then the highest rank, then the most uses
            local function key(it)
                return { it.uses >= gap[t] and 1 or 0, it.rank or 0, it.uses }
            end
            for i, it in ipairs(L.pool) do
                if counts(it, t, u.charId) and usable(it) and (not best or keyBeats(key(it), bestKey)) then
                    best, bestKey = i, key(it)
                end
            end
            L.take(u.charId, best, "a usable " .. t)
        end
    end
end

-- A spare weapon from another unit's bag, for a unit the convoy and the shop (takeWeapons) left
-- unarmed (#764, vanilla Ch13 of s4003: the level-20 Paladin's bag held a Torch, the convoy no
-- sword or lance, and the benched Kyle held an Iron Sword and a Steel Lance, so the pick read
-- him weaponless and benched him in all 12 attempts). A donor is any other unit in the ledger
-- (fielded or benched, `L.bags`) that holds two healthy fighting weapons: healthy is the shop's
-- own test of a spare worth holding (uses of at least M.SPARE of a full weapon, `shortfall`'s),
-- so a nearly spent weapon neither arms a unit nor is the one a donor is left with. It gives
-- its least valuable weapon the recipient can use and keeps the rest, never its top weapon of a
-- type it holds twice (a Steel Lance stays when an Iron Lance is the spare): a copy of a type
-- it keeps goes first, then a type it holds once, then the lowest rank, then the fewest uses,
-- then the lowest charId (no pairs() order in the pick). It goes by the convoy (a give, then a
-- take: the acts the game has), undone when the take fails. Bot.arms runs the same step over
-- the same bags, so the pick reads the unit armed as the supply will arm it.
local function takeSpares(L, party)
    for _, u in ipairs(party) do
        if countOf(L.bags[u.charId], fighting) == 0 then
            local best, bestKey
            for donor, bag in pairs(L.bags) do
                if donor ~= u.charId then
                    for _, sp in ipairs(spares(bag)) do
                        if usableFor(sp.it, u.charId) then
                            local key = { sp.key[1], sp.key[2], sp.key[3], -donor }
                            if not best or keyBeats(key, bestKey) then
                                best, bestKey = { donor = donor, k = sp.k }, key
                            end
                        end
                    end
                end
            end
            if best and L.give(best.donor, best.k, string.format(
                    "a spare for 0x%02X, who holds no weapon", u.charId)) then
                if not L.take(u.charId, #L.pool, string.format("a spare from 0x%02X", best.donor)) then
                    L.ungive(best.donor, best.k)
                end
            end
        end
    end
end

-- Whether the wanted plan buys a weapon for a unit that still holds none after the supply's
-- arming step (takeSpares over these bags: a spare another unit gives costs nothing, so a unit
-- it arms is not unarmed, and no sale strips the weapon that would arm it): the one reason a
-- weapon is sold (M.sales). The plan is M.shop's, priced against a purse without a limit.
function M.armsWanted(stock, party, short, cheap)
    local L = ledger(party, {}, true)
    takeSpares(L, party)
    local after = {}
    for i, u in ipairs(party) do
        after[i] = Board.copy(u)
        after[i].items = L.bags[u.charId]
    end
    local unarmed = {}
    for _, u in ipairs(after) do
        if not M.armed(u) then unarmed[u.charId] = true end
    end
    for _, p in ipairs(M.shop(math.huge, stock, after, short, cheap)) do
        if unarmed[p.unit] and not p.vulnerary and p.why == "essential" then return true end
    end
    return false
end

-- A convoy weapon no roster unit can use: dead stock (the game's own `for` read says no for
-- anyone), the surest surplus.
local function deadStock(it)
    if it.kind ~= "weapon" or it.staff or (it.sell or 0) <= 0 then return false end
    for _, f in pairs(it["for"] or {}) do
        if f.usable then return false end
    end
    return true
end

-- M.sales(gap, party, convoy, spareWeapons) -> acts: what to sell for the `gap` of gold the
-- purse lacks. The items are the fielded bags' and the convoy's money items (`sellable`). The
-- smallest sell price that closes the gap alone goes first; when none does, the largest, and the
-- rule runs again on what is left, until the gap closes or nothing is left. A convoy item is
-- taken first by the unit with the most room (the supply's own take), then sold from that bag.
-- Room is modelled exactly: a take uses a slot, and every sale gives one back, so a take and its
-- sale leave a bag as it was, and a convoy item with no room anywhere waits until a sale frees a
-- slot, then is tried again.
-- `spareWeapons` (M.armsWanted: a unit holds no weapon and the plan buys one): once no money item
-- is left, weapons are sold too, one at a time while the gap stays open: the convoy's dead stock
-- (no roster unit can use it), then a fielded unit's spare (`spares`: the donor order, a copy
-- before a lone type, the lowest rank first). Never a unit's last healthy fighting weapon or
-- its top weapon of a type it holds twice, a staff, a seal, a key or any other non-weapon; a
-- weapon with no sell price (`sell`, api.convoy's read) is not offered.
-- acts = { act = "take" | "sell", unit, item, uses, price (sell only), why }. Pure.
function M.sales(gap, party, convoy, spareWeapons)
    local blocked = {}
    local room = {}
    for _, u in ipairs(party) do room[u.charId] = Board.ITEM_COUNT - #(u.items or {}) end
    local acts, lacking = {}, gap
    -- sells from `list` (entries { it, unit | from = "convoy" }) while the gap is open; `pickOf`
    -- names the entry to sell next, `resort` puts the list back in order after a sale
    local function drain(list, pickOf, resort, why)
        for i, e in ipairs(list) do e.i = i end
        resort(list)
        while gap > 0 and #list > 0 do
            local e = table.remove(list, pickOf(list))
            if e.from == "convoy" then
                local at
                for _, o in ipairs(roomiest(party, function(u) return room[u.charId] end)) do
                    if room[o.u.charId] > 0 then at = o.u break end
                end
                if at then
                    e.unit = at.charId
                    room[e.unit] = room[e.unit] - 1
                    acts[#acts + 1] = { act = "take", unit = e.unit, item = e.it.id, uses = e.it.uses,
                                        why = why.take }
                else
                    blocked[#blocked + 1] = e
                end
            end
            if e.unit then
                acts[#acts + 1] = { act = "sell", unit = e.unit, item = e.it.id, uses = e.it.uses,
                    price = e.it.sell, why = why.sell .. lacking .. " more than the purse" }
                gap = gap - e.it.sell
                room[e.unit] = room[e.unit] + 1
                -- the freed slot may take a convoy item that found no room before
                for _, w in ipairs(blocked) do list[#list + 1] = w end
                blocked = {}
                resort(list)
            end
        end
        blocked = {}
    end
    local money = {}
    for _, u in ipairs(party) do
        for _, it in ipairs(u.items or {}) do
            if sellable(it) then money[#money + 1] = { it = it, unit = u.charId } end
        end
    end
    for _, it in ipairs(convoy or {}) do
        if sellable(it) then money[#money + 1] = { it = it, from = "convoy" } end
    end
    -- a stable order, so equal prices sell the same item each run
    local function byPrice(a, b)
        if a.it.sell ~= b.it.sell then return a.it.sell < b.it.sell end
        return a.i < b.i
    end
    drain(money, function(list)
        for k, e in ipairs(list) do
            if e.it.sell >= gap then return k end
        end
        return #list
    end, function(list) table.sort(list, byPrice) end,
        { take = "a money item to sell", sell = "the wanted plan costs " })
    if gap <= 0 or not spareWeapons then return acts end
    -- the weapons: the convoy's dead stock first, then the fielded units' spares, each in order
    local extra = {}
    -- a spare a unit holding none can use is never sold: it would arm that unit for nothing
    local function arms(it)
        for _, u in ipairs(party) do
            if countOf(u.items or {}, fighting) == 0 and usableFor(it, u.charId) then return true end
        end
        return false
    end
    for _, it in ipairs(convoy or {}) do
        if deadStock(it) then extra[#extra + 1] = { it = it, from = "convoy", tier = 0, key = { 0 } } end
    end
    for _, u in ipairs(party) do
        -- one a unit: a second sale would be read against a bag the first already changed
        local top
        for _, sp in ipairs(spares(u.items or {})) do
            if (sp.it.sell or 0) > 0 and not arms(sp.it) and (not top or keyBeats(sp.key, top.key)) then
                top = sp
            end
        end
        if top then
            extra[#extra + 1] = { it = top.it, unit = u.charId, tier = 1,
                                  key = { top.key[1], top.key[2], top.key[3], -u.charId } }
        end
    end
    local function byValue(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.tier == 1 and keyBeats(a.key, b.key) ~= keyBeats(b.key, a.key) then
            return keyBeats(a.key, b.key)
        end
        return a.i < b.i
    end
    drain(extra, function() return 1 end, function(list) table.sort(list, byValue) end,
        { take = "a weapon no one can use, to sell", sell = "no weapon arms a unit: the plan costs " })
    return acts
end

-- The checks api.sell makes, pure so they can be tested off the emulator. The item at the slot
-- the hand will sell must be the one named (id and uses), read from the bag just before the
-- price is asked; and the purse must rise by exactly the price Bot.sales read for it (the game's
-- GetItemSellPrice), or the sale stops the prep with the mismatch said. nil: all is as named.
function M.saleSlotError(items, row, p)
    local held = items[row + 1]
    if held and held.id == p.item and held.uses == p.uses then return nil end
    return string.format("slot %d of 0x%02X holds %s, not item 0x%X at %s uses", row, p.unit,
        held and string.format("0x%X at %s uses", held.id, tostring(held.uses)) or "nothing",
        p.item, tostring(p.uses))
end

function M.saleGainError(gained, p)
    if p.price == nil or gained == p.price then return nil end
    return string.format("selling item 0x%X paid %d, not the %s asked", p.item, gained, tostring(p.price))
end

-- The chest tiles a chapter's demands count (`locks`: the tiles a key may still be needed for,
-- else `need`): the one read of a chapter's chests, the key supply's and the campaign's memory
-- of the most any chapter had.
function M.chestLocks(demands)
    local n = 0
    for _, d in ipairs(demands or {}) do
        if d.kind == "chests" then n = n + (d.locks or d.need or 1) end
    end
    return n
end

-- The keys a chapter's chests and doors need (#699: vanilla Ch21's two chests, a Chest Key in
-- the convoy and nobody holding one -- 134 of 135 recorded attempts missed a chest). A `demands`
-- entry of kind chests or doors wants one use per lock tile it counts (`locks`: the tiles a key
-- may still be needed for, #711; a Chest Key opens one chest, vanilla Ch21 has two), less the
-- uses the fielded bags already open. An item the game says opens the kind for its holder
-- (`for[charId].opens`: GetUnitKeyItemSlotForTerrain, so a Lockpick counts only for a thief; no
-- id lives here) has `uses` of them, and one Lockpick's uses are spent once across the kinds: the
-- narrowest opener is counted first, so a Chest Key answers chests before a Lockpick is. What is
-- still wanted is taken from the convoy, one item per pass, by the unit with the most free slots
-- then (ties to party order): the take costs it nothing, and a full bag gives first what
-- Bot.fullBag would send, so the next in order is tried when that gives nothing up. What the
-- convoy cannot give either is returned, { [kind] = uses still wanted }: the shop buys it.
-- `most` (nil: none) is the most chest tiles any chapter the campaign has played had: a chest key
-- is wanted for that many, not for this chapter's chests alone (vanilla Ch19, #711: the army
-- reached its six chests with no opener, its Lockpick worn out by the chapters before). What
-- the army holds beyond this chapter's own locks (a bag's spare uses, the convoy's) answers it
-- first; the rest joins `short.chests`. The takes above stay for this chapter's locks: the
-- reserve is only bought.
local function takeKeys(L, party, demands, most)
    local short = {}   -- kind -> the lock uses still wanted (the return)
    local spare = {}   -- a held item -> its uses not yet counted against a lock
    local function left(it)
        if spare[it] == nil then spare[it] = it.uses or 1 end
        return spare[it]
    end
    local function spend(it, want)
        local n = math.min(left(it), want)
        spare[it] = spare[it] - n
        return want - n
    end
    local function opensKind(it, charId, kind) return (forUnit(it, charId).opens or {})[kind] end
    for _, d in ipairs(demands or {}) do
        if d.kind == "chests" or d.kind == "doors" then
            local function opens(u, it) return opensKind(it, u.charId, d.kind) end
            local want, held = d.locks or d.need or 1, {}
            for _, u in ipairs(party) do
                for _, it in ipairs(L.bags[u.charId]) do
                    if opens(u, it) then
                        held[#held + 1] = { it = it, kinds = lockKinds(it, u.charId), i = #held }
                    end
                end
            end
            table.sort(held, function(a, b)
                if a.kinds ~= b.kinds then return a.kinds < b.kinds end
                return a.i < b.i
            end)
            for _, h in ipairs(held) do want = spend(h.it, want) end
            -- a pass takes one item for the unit with the most free slots; the next pass counts
            -- the slot the take used, so a second key goes to the next unit with room
            while want > 0 do
                local took = false
                for _, o in ipairs(roomiest(party, function(u)
                    return Board.ITEM_COUNT - #L.bags[u.charId]
                end)) do
                    for i, it in ipairs(L.pool) do
                        local why = "the " .. d.kind .. " key"
                        if opens(o.u, it) and L.take(o.u.charId, i, why, "key") then
                            local bag = L.bags[o.u.charId]
                            want, took = spend(bag[#bag], want), true
                            break
                        end
                    end
                    if took then break end
                end
                if not took then break end
            end
            -- what neither the bags nor the convoy open: the shop's to buy (Bot.shop, #711)
            if want > 0 then short[d.kind] = (short[d.kind] or 0) + want end
        end
    end
    -- The reserve applies in a chapter with no chests too, and so may be what a sale funds (Bot.sales
    -- sells a gem for the wanted plan, keys included). That is meant: the key stock is what vanilla
    -- Ch19 lacked, the chapters before it had no use for the gold, and a gem's sell price does not
    -- change by waiting.
    local extra = (most or 0) - M.chestLocks(demands)
    if extra > 0 then
        -- the uses still unspent that open a chest: a bag's, for the unit holding it (a Lockpick
        -- only for a thief), and the convoy's, for any roster unit that it opens for
        local spareUses = 0
        for charId, bag in pairs(L.bags) do
            for _, it in ipairs(bag) do
                if opensKind(it, charId, "chests") then spareUses = spareUses + left(it) end
            end
        end
        for _, it in ipairs(L.pool) do
            for charId in pairs(it["for"] or {}) do
                if opensKind(it, charId, "chests") then
                    spareUses = spareUses + left(it)
                    break
                end
            end
        end
        if extra > spareUses then short.chests = (short.chests or 0) + extra - spareUses end
    end
    return short
end

-- Why a unit gives an item to the convoy before the shop, or nil when it keeps it: what it
-- cannot use this chapter (rule A of #510 comment 6896261936). A weapon or staff the game says
-- it cannot use (cannotUseWeapon, Bot.fullBag's own test); a seal or booster (the item's `use`)
-- the game says it cannot use now; and a benched unit's every seal and booster, since only a
-- fielded unit uses one (api.use is the map's Item command). From the convoy the existing
-- rules hand each to a fielded unit that can use it (takeWeapons, Bot.uses), now or later.
local function cannotUseNow(it, fielded)
    if it.kind == "weapon" then
        return cannotUseWeapon(it) and "a weapon it cannot use" or nil
    elseif it.use then
        if not fielded then return "a " .. it.use .. " a benched unit cannot use" end
        if not (it.promotes or it.gains) then return "a " .. it.use .. " it cannot use" end
    end
    return nil
end

-- Why a unit gives back the key it holds: the chapter's demands (api.needs') name no lock it
-- opens (#699: takeKeys took it for an earlier chapter's chests, and a key left in the bag costs
-- a slot for good). `opens` is the game's read for the holder (api.convoy's `for`); nil without
-- demands (no prep screen: nothing is known), for a non-key, or for a key a demand names.
local function unneededKey(it, charId, demands)
    local opens = demands and it.kind == "key" and forUnit(it, charId).opens
    if not opens then return nil end
    for _, d in ipairs(demands) do
        if opens[d.kind] then return nil end
    end
    return "a key no lock of this chapter needs"
end

-- the note when a give found the convoy full: the fighters' costly weapons stay in the bags
local CONVOY_FULL = "the convoy is full: the wall is not complete"

local function setOf(ids)
    local out = {}
    for _, id in ipairs(ids or {}) do out[id] = true end
    return out
end

-- The one escort a skirmish leaves armed: the highest experience level among the fielded units
-- that are no trainee and hold a weapon that fights, or nil.
function M.keeper(party, trainees)
    local isTrainee = setOf(trainees)
    local keeper, best
    for _, u in ipairs(party) do
        local level = u.expLevel or u.level or 0
        if not isTrainee[u.charId] and holdsAny(u, fighting) and (not best or level > best) then
            keeper, best = u.charId, level
        end
    end
    return keeper
end

-- The units that fight a skirmish with weapons: the fielded trainees and the armed escort
-- (M.keeper). -> { [charId] = true }, M.shop's `cheap`.
function M.fighters(party, trainees)
    local out = {}
    local keeper = M.keeper(party, trainees)
    if keeper then out[keeper] = true end
    for _, id in ipairs(trainees or {}) do out[id] = true end
    return out
end

-- The convoy's cheap weapons a skirmish fighter takes (ADR 0534, stocked at the story prep
-- before): for each type its bag `held` only costly, the cheapest cheap copy it can use (the most
-- uses breaks a tie). -> the convoy's slots, `L.pool` indices, highest first.
local function stockedFor(L, charId)
    local picks = {}
    for _, t in ipairs(costlyOnly(L.bags[charId])) do
        local best = cheapestCopy(L.pool, charId, t)
        if best then picks[#picks + 1] = best end
    end
    table.sort(picks, function(x, y) return x > y end)
    return picks
end

-- The weapons in `bag` a skirmish fighter puts away (ADR 0527): per weapon type it holds, the
-- fighting weapons that can hurt (cheapPick) in order of what a use costs, then the most uses;
-- it keeps them from the cheapest up to the first healthy one (a spare when the cheapest is
-- nearly spent: it is never left without a weapon of the type) and the dearer ones go. A weapon
-- that cannot hurt (Mt 0), one it cannot use and a staff are not touched. -> { [item] = true }.
local function costlier(bag)
    local byType, types = {}, {}
    for _, it in ipairs(bag) do
        if cheapPick(it) then
            if not byType[it.type] then byType[it.type] = {}; types[#types + 1] = it.type end
            table.insert(byType[it.type], it)
        end
    end
    local away = {}
    for _, t in ipairs(types) do
        local list = byType[t]
        local order = {}
        for i, it in ipairs(list) do order[i] = { it = it, i = i } end
        table.sort(order, function(a, b)
            local ca, cb = useCost(a.it), useCost(b.it)
            if ca ~= cb then return ca < cb end
            if a.it.uses ~= b.it.uses then return a.it.uses > b.it.uses end
            return a.i < b.i
        end)
        local kept = false
        for _, o in ipairs(order) do
            if kept then away[o.it] = true else kept = healthy(o.it) or false end
        end
    end
    return away
end

-- A skirmish's wall (docs/research 0010, GF-TRAINQA: strong units with their weapons put
-- away block and never counter, and the trainees take the kills). The fielded units that are
-- no trainee (`trainees`: a list of charIds) give every weapon but a staff to the convoy, all
-- but the strongest of them (M.keeper: the highest experience level holding a usable weapon),
-- which stays armed: with none armed no try at Ch12's band came back clean (run trs10: 4 and 2
-- trainees lost), with one it won clean and every trainee gained (run trs9). Every unit that
-- fights (that one and the trainees) fights with cheap weapons (ADR 0527, `costlier`): per
-- weapon type it holds, the cheapest that can hurt; the costlier ones of that type go to the
-- convoy (Silver, Killer and Brave weapons are for the story chapters), and M.rearm returns
-- them at the next prep. A type held only in a costly weapon keeps it: the shop (M.shop's
-- `cheap`) buys a cheap one before this, when it has one. That escort takes a spare: the
-- cheap weapon in the convoy with the most uses it can use (its `for`, api.convoy's read), when
-- it holds fewer than two usable weapons. Its kills are the band's, so its weapon breaks first:
-- Seth's lone Silver Sword broke on turns 2 to 5 and every try after it ended stuck, the spares
-- in the convoy (run tr764g). A staff stays: a heal is no kill, and is no spare. Stops where the
-- convoy is full. -> the give and take acts, in order (each { act, unit, item, uses, why }),
-- and a note when the convoy was full (the wall stops there) or the armed escort's bag had no room
-- for its spare. `answered(charId, away)`, when given, is the strike read: how many of the band's
-- enemy demands the unit's strike kills holding its bag less `away` (a list of { id, uses }); a
-- fighter whose cheap weapons kill fewer than its whole bag does keeps the whole bag. Pure.
function M.unarm(party, convoy, trainees, answered)
    local isTrainee = setOf(trainees)
    local keeper = M.keeper(party, trainees)
    local L = ledger(party, convoy)
    for _, u in ipairs(party) do
        if not isTrainee[u.charId] and u.charId ~= keeper then
            -- from the last slot down: a give packs the bag
            for k = #L.bags[u.charId], 1, -1 do
                local it = L.bags[u.charId][k]
                -- every weapon, a broken or unusable one too (wider than `fighting` on purpose:
                -- the wall's escorts hold none, and rearm gives each back)
                if it.kind == "weapon" and not it.staff then
                    if not L.give(u.charId, k, "the skirmish's wall: no counter") then
                        return L.acts, CONVOY_FULL
                    end
                end
            end
        elseif isTrainee[u.charId] or u.charId == keeper then
            -- a fighter's costly weapons (ADR 0527): the convoy keeps them for the story, after it
            -- takes the cheap copy the story prep stocked there for a type it holds only costly
            -- (ADR 0534): the picks are read as held, so the dearer weapon of their type goes
            local bag, picks = L.bags[u.charId], stockedFor(L, u.charId)
            local view = copyList(bag)
            local held, isPick = {}, {}
            for _, i in ipairs(picks) do
                held[i] = asHeld(L.pool[i], u.charId)
                isPick[held[i]] = true
                view[#view + 1] = held[i]
            end
            local away = costlier(view)
            -- every pick is healthy (stockedFor), so the dear weapon of its type goes beside it
            -- (`costlier`): the bag never holds more than it did, and a pick always has its slot
            -- ... unless the cheap ones answer fewer of the band's units than the whole bag does
            -- (`answered`: the strike read, api.needs: the enemy demands the unit's strike kills,
            -- holding the picks and without what goes)
            if answered and (next(away) or #picks > 0) then
                local gone, added = {}, {}
                for it in pairs(away) do
                    if not isPick[it] then gone[#gone + 1] = { id = it.id, uses = it.uses } end
                end
                for _, i in ipairs(picks) do added[#added + 1] = { id = L.pool[i].id, uses = L.pool[i].uses } end
                if answered(u.charId, gone, added) < answered(u.charId, {}) then away, picks = {}, {} end
            end
            for k = #bag, 1, -1 do
                if away[bag[k]] then
                    if not L.give(u.charId, k, "the skirmish's cheap weapons") then
                        return L.acts, CONVOY_FULL
                    end
                end
            end
            for _, i in ipairs(picks) do
                if not away[held[i]] then
                    L.take(u.charId, i, "the skirmish's cheap weapon, stocked in the convoy")
                end
            end
        end
    end
    -- its weapons that kill: a staff is no spare (a heal is no kill). The spare is a cheap one: a
    -- costly weapon the escort gave up is not taken back (ADR 0527).
    local function held() return countOf(L.bags[keeper] or {}, fighting) end
    local note
    if keeper and held() < 2 then
        local spare
        for i, it in ipairs(L.pool) do
            if cheapCopyFor(it, keeper)
                    and (not spare or it.uses > L.pool[spare].uses) then
                spare = i
            end
        end
        if spare and not L.take(keeper, spare, "the skirmish's armed escort: a spare") then
            note = string.format("0x%02X has no room for a spare", keeper)
        end
    end
    return L.acts, note
end

-- The weapons a skirmish's wall put away (`given`: M.unarm's acts), back to their holders: each
-- one the convoy still holds (the same item at the same uses), into its holder's bag while it
-- has room. A holder with a full bag (the shop bought it a cheap weapon) gives the cheaper
-- weapon of the returning one's type to the convoy first, so a costly weapon is never left
-- behind for good. `party`: the roster (benched too). -> the acts, and `left`, the weapons that
-- found no room and no cheaper one to swap (each { unit, item, uses }): the caller says so. Pure.
function M.rearm(given, party, convoy)
    local L = ledger(party, convoy)
    local left = {}
    for _, g in ipairs(given or {}) do
        -- the armed escort's spare (a take) stays with it: its uses are spent, so nothing in the
        -- convoy is its; the giver short of it is served by the next prep's supply
        local i = g.act == "give" and L.bags[g.unit] and indexOfCopy(L.pool, g.item, g.uses)
        if i then
            local it = L.pool[i]
            local bag = L.bags[g.unit]
            if #bag >= Board.ITEM_COUNT then
                local swap
                for k, held in ipairs(bag) do
                    if cheapPick(held) and held.type == it.type and useCost(held) < useCost(it)
                            and (not swap or useCost(held) > useCost(bag[swap])) then
                        swap = k
                    end
                end
                -- the pool grows at its end: the weapon returning is still at i
                if swap then L.give(g.unit, swap, "back after the skirmish: its cheap weapon out") end
            end
            if not L.take(g.unit, i, "back after the skirmish") then
                left[#left + 1] = { unit = g.unit, item = g.item, uses = g.uses }
            end
        end
    end
    return L.acts, left
end

-- What a skirmish cost in weapon uses: the bags of the fielded units before it (`before`) and
-- after it (`after`), each { [charId] = { { id, uses, usePrice }... } } (api.growth's `items`).
-- Per unit, an item that lost uses (a broken one is gone: all its uses), its gold at the weapon's
-- use price (`usePrice`; a weapon the game gives no price counts its uses, no gold).
-- -> { { unit, item, uses, gold }... }, the total gold, the uses of weapons with no price. Pure.
function M.weaponUse(before, after)
    local out, gold, unpriced = {}, 0, 0
    local ids = {}
    for charId in pairs(before) do ids[#ids + 1] = charId end
    table.sort(ids)
    for _, charId in ipairs(ids) do
        local now = copyList(after[charId] or {})
        for _, it in ipairs(before[charId]) do
            local k
            for i, n in ipairs(now) do
                if n.id == it.id and n.uses <= it.uses then k = i; break end
            end
            local left = k and table.remove(now, k).uses or 0
            local spent = it.uses - left
            if spent > 0 then
                local g = it.usePrice and spent * it.usePrice or nil
                out[#out + 1] = { unit = charId, item = it.id, uses = spent, gold = g }
                if g then gold = gold + g else unpriced = unpriced + spent end
            end
        end
    end
    return out, gold, unpriced
end

-- Bot.supply(party, convoy, benched) -> acts, before the shop: what the roster gives the convoy
-- and what the fielded units take from it (the party plan's PR 2; comment 6872948037's rules,
-- widened by comment 6896261936's rule A). party = the fielded units in roster order, benched =
-- the roster's other units, each item with the game's facts and its kind (api.convoy's read);
-- convoy = its items, each with `for` over every roster unit.
--   1. Every roster unit gives what it cannot use this chapter (cannotUseNow), and a key no
--      demand of the chapter names (unneededKey).
--   2. Weapons and staves from the convoy, the unarmed first (takeWeapons), so the shop buys
--      only what storage cannot give.
--   3. The key a chapter's chests or doors need when no fielded unit holds one (takeKeys;
--      `demands` = api.needs', nil without a prep screen; `most`, the campaign's most chest
--      tiles of any chapter so far, is the reserve takeKeys leaves to the shop).
-- A full bag gives first what Bot.fullBag would send. acts = { act = "give" | "take" | "use",
-- unit = charId, item = id, uses, seal = true (a use that promotes) | nil, why }. Second value:
-- `short` = { [kind] = the lock uses neither the bags nor the convoy open }, Bot.shop's keys.
function M.supply(party, convoy, benched, demands, most)
    local L = ledger(party, convoy, true, benched)
    local function giveBack(list, fielded)
        for _, u in ipairs(list or {}) do
            -- from the last slot down, so a give (which packs the bag) never moves an item not
            -- yet looked at
            for i = #L.bags[u.charId], 1, -1 do
                local it = L.bags[u.charId][i]
                local why = cannotUseNow(it, fielded) or unneededKey(it, u.charId, demands)
                if why then L.give(u.charId, i, why) end   -- false: the convoy is full
            end
        end
    end
    giveBack(party, true)
    giveBack(benched, false)
    takeReach(L, party)
    takeWeapons(L, party)
    takeSpares(L, party)
    local short = takeKeys(L, party, demands, most)
    return L.acts, short
end

-- Bot.uses(party, convoy, style) -> acts, after the shop (the same shapes as Bot.supply's): the
-- seals and boosters the fielded units use, each taken from the convoy first when not in the bag.
--   3. A seal for each fielded unit the game says one promotes, the highest level first (ties
--      by party order). One use a unit a chapter, since each costs the unit its first turn
--      (api.use is the Item command); what a promotion opens (a stat whose cap rose) is asked
--      of the game again at the next chapter's start, from the unit's new class. A unit below
--      style.sealAt (nil: none, so the game's own L10 floor) is skipped and its seal stays in
--      the bag or convoy (#639: the L10-or-L20 promotion comparison; cannotUseNow keeps a
--      seal the game says promotes the holder, so nothing sells or gives it away meanwhile).
--   4. A booster for each fielded unit left that the game says gains from one: the units the
--      game forces onto the map first (the lord), then the lowest level (ties by party order).
-- Its own first, else the convoy's (a full bag gives first what Bot.fullBag would send).
function M.uses(party, convoy, style)
    local L = ledger(party, convoy, true)
    local sealAt = style and style.sealAt or 0   -- 0: the game's own L10 floor decides
    local used = {}
    local function useOne(u, fact, why)
        if used[u.charId] then return end
        for _, it in ipairs(L.bags[u.charId]) do
            if it[fact] then
                used[u.charId] = true
                L.acts[#L.acts + 1] = { act = "use", unit = u.charId, item = it.id, uses = it.uses,
                                        seal = fact == "promotes" or nil, why = why }
                return
            end
        end
        for i, it in ipairs(L.pool) do
            if forUnit(it, u.charId)[fact] then
                if L.take(u.charId, i, why) then return useOne(u, fact, why) end
                return
            end
        end
    end
    for _, u in ipairs(byLevel(party)) do
        if u.level >= sealAt then useOne(u, "promotes", "promotes it") end
    end
    local order = {}
    for i, u in ipairs(party) do order[i] = { u = u, i = i } end
    table.sort(order, function(x, y)
        if (x.u.forced or false) ~= (y.u.forced or false) then return x.u.forced == true end
        if x.u.level ~= y.u.level then return x.u.level < y.u.level end
        return x.i < y.i
    end)
    for _, o in ipairs(order) do useOne(o.u, "gains", "raises a stat") end
    return L.acts
end

-- Bot.pickBranch(unit, options) -> index, reason: which class a promotion menu's rows the unit takes,
-- as players pick (docs/research 0009: mostly for movement; 0018: per unit, what the guides pick).
-- Pure over what the game's class data says; no unit or class is named. `unit` = { ranks = the
-- unit's 8 weapon-rank exps (struct Unit +28) }; `options` = the menu's rows in order, each
-- { class, mov (ClassData +12), caps = { pow, skl, spd, def, res } (+14..+18), gains = the six
-- promotion bonuses summed (+22..+27), attrs = ClassData +28, ranks = its 8 base-rank exps (+2C) }.
-- A row's value, in quarter points: 16 a point of movement; 1 a point of stat cap (a unit seldom
-- reaches it); 8 a point of promotion gain (paid at once); 12 a rank level (E 1 .. S 6) in a
-- weapon type the unit already holds a rank in, 2 in a type new to it, a staff's three times
-- either (a healer's rank buys range and the Warp staves); 12 for a crit bonus (CA_CRITBONUS),
-- 16 for Canto, 24 for Summon (CA_SUMMON). The highest value wins; a tie keeps the first row the
-- game lists. reason = the winner's biggest margin over the next row, for the record.
local RANK_AT = { 1, 31, 71, 121, 181, 251 }   -- the exp each rank, E to S, starts at (bmitem.h)
local function rankLevel(exp)
    local lv = 0
    for i, at in ipairs(RANK_AT) do if (exp or 0) >= at then lv = i end end
    return lv
end
local function branchValue(unit, o)
    local parts = {}
    parts.mov = 16 * (o.mov or 0)
    local caps = 0
    for _, c in ipairs(o.caps or {}) do caps = caps + c end
    parts.caps = caps
    parts.gains = 8 * (o.gains or 0)
    local attrs = o.attrs or 0
    parts.skill = (attrs & Board.CA_CRITBONUS ~= 0 and 12 or 0) + (attrs & Board.CA_CANTO ~= 0 and 16 or 0)
        + (attrs & Board.CA_SUMMON ~= 0 and 24 or 0)
    local w = 0
    for t = 1, Board.RANK_TYPES do
        local lv = rankLevel(o.ranks and o.ranks[t])
        if lv > 0 then
            local held = rankLevel(unit.ranks and unit.ranks[t]) > 0
            w = w + lv * (held and 12 or 2) * ((t - 1) == Board.STAFF_RANK and 3 or 1)
        end
    end
    parts.weapons = w
    return parts.mov + parts.caps + parts.gains + parts.skill + parts.weapons, parts
end
function M.pickBranch(unit, options)
    local best, bestV, bestParts
    local vals = {}
    for i, o in ipairs(options) do
        local v, parts = branchValue(unit, o)
        vals[i] = { v = v, parts = parts }
        if not bestV or v > bestV then best, bestV, bestParts = i, v, parts end
    end
    if not best then return nil, "no options" end
    if #options == 1 then return 1, "only option" end
    -- the part that most separates the winner from the best other row
    local other
    for i, x in ipairs(vals) do if i ~= best and (not other or x.v > other.v) then other = x end end
    local why, gap = "tie, first listed", 0
    for _, name in ipairs({ "mov", "gains", "skill", "weapons", "caps" }) do
        local d = bestParts[name] - other.parts[name]
        if d > gap then why, gap = name, d end
    end
    return best, why
end

-- Bot.arms(gold, stock, roster, convoy) -> { [charId] = { { id, uses }... } }, gives: every weapon or
-- staff that would arm each unit holding no weapon that fights (a staff holder too: the convoy's
-- tome arms a Sage, the shop buys him none), then every convoy key that opens
-- a lock for each unit (below). The weapons: the convoy's first (takeWeapons,
-- Bot.supply's own step, uses as stored), then the shop's (uses nil: as the shop makes it),
-- in the order they are taken and bought. It is those two loops run over the unarmed with the
-- one convoy, the one purse and each unit's bag room, so what it says is what the supply and
-- the shop do; none for a unit nothing in reach arms, a full bag, or a purse or a convoy the
-- units before it spent. Both serve the unarmed before the armed, and the fielded unarmed are
-- a subset of these in the same order (between() serves the fielded in roster order, as this
-- reads the roster). Fewer units before a unit take from a type and spend from the purse, so
-- what is left for it is never less: a unit `arms` arms is armed, though not always with the
-- same item (an earlier fielded unit may take the one `arms` gave it, leaving another of its
-- type). The real supply may arm one more: a full bag gives first there, which needs every
-- item's kind, not the roster's read. The pick asks the game how such a unit fights holding
-- those items. Second result, `gives` = { [charId] = { { id, uses }... } }: the spares a donor
-- hands over (takeSpares), so the pick reads the donor without them, and one weapon never
-- answers a demand for the unit it left and the one it arms.
function M.arms(gold, stock, roster, convoy)
    -- `unarmed` here holds no weapon that fights: a staff holder too (a Sage holding only a
    -- Restore staff answers no demand until a tome arms him, #764: Saleh was benched in Ch13 of
    -- s4003 with Thunder, Elfire and Lightning in the convoy). The shop still reads such a unit
    -- armed (M.shop's own test), so it buys him nothing.
    local unarmed, out = {}, {}
    for _, u in ipairs(roster) do
        if not holdsAny(u, fighting) then unarmed[#unarmed + 1] = u end
    end
    -- every other unit's bag is a donor's (takeSpares): the roster's items carry the game's
    -- per-unit `for` read (api.convoy's second result), as the supply's do
    local others = {}
    for _, u in ipairs(roster) do
        if holdsAny(u, fighting) then others[#others + 1] = u end
    end
    local L = ledger(unarmed, convoy or {}, false, others)
    takeWeapons(L, unarmed)
    takeSpares(L, unarmed)
    -- `gives`: what a donor hands over, { [charId] = { { id, uses }... } }, so the pick reads it
    -- without what it will no longer hold (api.needs)
    -- A spare a unit took from the convoy in this same plan (takeWeapons, then takeSpares hands
    -- it on) never sits in its board bag: it goes straight to the one it arms, so it leaves the
    -- taker's read instead of becoming a give (sight.holding finds gives in the board bag only:
    -- vanilla s4002 after Ch16, lap v347, crashed on "holds no item 0x3A at 23 uses").
    local gives = {}
    for _, a in ipairs(L.acts) do
        local took = out[a.unit]
        local at = a.act ~= "take" and indexOfCopy(took, a.item, a.uses)
        if at then
            table.remove(took, at)
            if #took == 0 then out[a.unit] = nil end
        else
            local into = a.act == "take" and out or gives
            into[a.unit] = into[a.unit] or {}
            table.insert(into[a.unit], { id = a.item, uses = a.uses })
        end
    end
    local after = {}
    for i, u in ipairs(unarmed) do
        after[i] = Board.copy(u)
        after[i].items = L.bags[u.charId]
    end
    for _, p in ipairs(M.shop(gold, stock, after)) do
        if not p.vulnerary then
            out[p.unit] = out[p.unit] or {}
            table.insert(out[p.unit], { id = p.item })
        end
    end
    -- The convoy's keys, for every unit, armed or not: each is read holding every convoy item
    -- the game says opens a lock for it (`for[charId].opens`, takeKeys' own read: a Lockpick
    -- only for a thief), as far as its bag has room. Bot.supply gives a key back in a chapter
    -- with no lock (unneededKey) and hands one out only to a fielded unit (takeKeys), so a
    -- thief read without its stored Lockpick answered no lock and was benched for good (#711,
    -- vanilla Ch8: Colm's Lockpick went to the convoy at Ch5; 96 of 96 attempts missed the three
    -- chests). Once it is fielded, takeKeys hands it the key it was read holding. A key every
    -- unit opens with (a Door Key, a Chest Key) is the party's: takeKeys hands it to whoever is
    -- fielded, so it makes no unit the one to field. Read for all, one stored Door Key answered
    -- the doors for every unit and benched the thief (vanilla Ch14 s4003, s4005: 24 of 24
    -- attempts missed a chest).
    local function opensFor(it, charId) return lockKinds(it, charId) > 0 end
    local own = {}   -- a convoy item -> it opens a lock for some unit and not for every unit
    for _, it in ipairs(convoy or {}) do
        local some, all = false, true
        for _, u in ipairs(roster) do
            if opensFor(it, u.charId) then some = true else all = false end
        end
        own[it] = some and not all
    end
    for _, u in ipairs(roster) do
        local mine = out[u.charId] or {}
        local room = Board.ITEM_COUNT - #(u.items or {}) - #mine
        for _, it in ipairs(convoy or {}) do
            if room <= 0 then break end
            if own[it] and opensFor(it, u.charId) then
                mine[#mine + 1] = { id = it.id, uses = it.uses }
                room = room - 1
            end
        end
        if #mine > 0 then out[u.charId] = mine end
    end
    return out, gives
end

-- A weapon's own reach and bonus damage, against the unit's other weapons of its type: what a
-- higher rank cannot replace (a Javelin's range, an Armorslayer's effectiveness).
local function special(w, others)
    local reach, kinds = 0, {}
    for _, o in ipairs(others) do
        if o ~= w then
            reach = math.max(reach, o.maxRange or 1)
            if o.effective then kinds[o.effective] = true end
        end
    end
    return (w.maxRange or 1) > reach or (w.effective ~= nil and not kinds[w.effective])
end

function M.fullBag(held, new, convoyFull)
    local function usableOfType(t)
        local out = {}
        for _, it in ipairs(held) do
            if canUseWeapon(it) and it.type == t then out[#out + 1] = it end
        end
        return out
    end
    local heals = {}
    for _, it in ipairs(held) do
        if it.kind == "heal" then heals[#heals + 1] = it end
    end
    -- is the new item wanted, and which carried weapon it beats (nil: it beats none)
    local wanted, beaten = false, nil
    if new.kind == "heal" then
        wanted = #heals == 0
    elseif new.kind == "key" then
        wanted = true
    elseif new.kind ~= "weapon" and (new.promotes or new.gains) then
        wanted = true   -- a seal or booster its holder can use: Bot.supply uses it
    elseif canUseWeapon(new) then
        local same = usableOfType(new.type)
        local with = { new }
        for _, w in ipairs(same) do with[#with + 1] = w end
        -- short of the type (the shop's and the convoy's own test, rule B), or it adds reach
        -- or bonus damage
        -- (a staff that heals nothing answers no healer's shortage: counts; a bag item's heal is
        -- its holder's read, so no charId)
        -- a convoy-shaped staff carries its heal only per unit (`for`): fullBag has no holder to
        -- read it for, so such an item would never count; its callers hand bag facts
        assert(not (new.staff and new.heal == nil and new["for"]), "fullBag: a staff with no holder's heal read")
        if (counts(new, new.type) and shortfall(held, new.type, fullUses(new)) > 0) or special(new, with) then
            wanted = true
        else
            for _, w in ipairs(same) do
                if not special(w, with) and (w.rank or 0) < (new.rank or 0)
                        and (not beaten or (w.rank or 0) < (beaten.rank or 0)) then
                    beaten = w
                end
            end
            wanted = beaten ~= nil
        end
    end
    if not wanted then return 0, "the new item is not needed in hand" end
    -- what may leave, in order
    local function first(test)
        for i, it in ipairs(held) do
            if test(it) then return i end
        end
        return nil
    end
    local spareHeal
    if #heals > 1 then
        for i, it in ipairs(held) do
            if it.kind == "heal" and (not spareHeal or (it.uses or 0) < (held[spareHeal].uses or 0)) then
                spareHeal = i
            end
        end
    end
    local unusable
    for i, it in ipairs(held) do
        if cannotUseWeapon(it)
                and (not unusable or (it.rank or 0) < (held[unusable].rank or 0)) then
            unusable = i
        end
    end
    local beatenAt = beaten and first(function(it) return it == beaten end)
    local order
    if convoyFull then
        -- a discard: duplicates and low tiers go; money, keys and the rest never do
        order = { { beatenAt, "a weapon it beats" }, { spareHeal, "a spare healing item" },
                  { unusable, "a weapon the unit cannot use" } }
    else
        order = { { first(function(it) return it.kind == "money" end), "money" },
                  { first(function(it)
                      return it.use ~= nil and not (it.promotes or it.gains)
                  end), "a seal or booster it cannot use" },
                  { unusable, "a weapon the unit cannot use" },
                  { spareHeal, "a spare healing item" }, { beatenAt, "a weapon it beats" } }
    end
    for _, o in ipairs(order) do
        if o[1] then return o[1], o[2] end
    end
    return 0, "everything carried is needed"
end

function M.route(options, style)
    local r = style.route
    if type(r) ~= "number" or r < 1 or r > #options or r % 1 ~= 0 then
        error("bot.lua: route " .. tostring(r) .. " is not an index into " .. #options
            .. " options")
    end
    return r
end

return M
