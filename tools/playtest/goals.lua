-- goals.lua -- what is still left to get in a chapter, what each thing is worth and the chance
-- of getting it from a board (#510 step 9; the design: #510 comment 6534885686). Its own chunk,
-- pure: no emu, SYM or harness global; the game is read through `sight`.
--
-- The planner scored one phase, so nothing in it knew a village three turns off was worth the
-- walk, or that a boss kill closes every goal still open (vanilla Ch5 attempt 8: Gilliam sent
-- to (5,1) on turn 1, held four turns of eight, and the boss died with him three turns short).
-- A plan is now also worth what it does to the goals' chances (planner.lua).
--
-- Goals.list(board, sight, style, ctx) -> { goal }, the goals still open:
--   visit / chest  each tile sight.explorable() still offers that this run has not taken;
--                  takers = our units the game lets use it (sight.canExplore), and for a
--                  chest the units with no key for it while an enemy whose fall gives them
--                  one stands (sight.locked, sight.keySources): its turns run by way of that
--                  enemy (Bot's turnsTo).
--   recruit        each unit ctx.recruitTalkers names (Bot.candidates: the player units that
--                  may Talk it over); its takers are those talkers. A recruit a retry saw
--                  arrive and that is not on the board yet (ctx.pendingRecruits, ADR 0436) is
--                  one too, at the tile it arrived on; one an act loaded (`by`, ADR 0464)
--                  stalls on a quiet count, as any goal (M.ledger).
--   objective      each unit's own way to the objective (ctx.objectiveTile: the Seize tile,
--                  the boss, or on Rout the nearest enemy -- where its march heads), the unit
--                  its one taker. None on Survive, whose way there is holding.
-- goal = { id, kind, tile = {x, y}, gold, takerUnits = { unit }, closes = enemy phase | nil }.
-- `gold` (Goals.worth makes it points):
--   a village or chest: the mean gift over every vanilla village (style.villageGifts: items
--     at sight.itemCost, the game's own GetItemCost; gold at face value) -- a new player does
--     not know what one holds; a House (sight.explorable's `house`) the mean over every vanilla
--     House (style.houseGifts: most only talk, worth 0), and no 'villages' reward needs one;
--   a recruit: its items' sight.itemCost;
--   a reward (style.rewards, a guide's claim): its item's itemCost shared evenly over the open
--     goals its `needs` names, none of it once one of them is lost (ctx.lost).
-- `closes`: sight.closings(k, style.waves) -- the enemy phase after which a looter has it (or a
-- retry remembers one did, Timeline.deadlines), or
-- the game's AI escapes with the recruit (Goals.closings), or a turn event removes it (Goals.scriptedCloses,
-- #724).
--
-- Goals.worth(goal, W) -> points: gold x W.gold, plus W.death for a recruit (a unit) and one
-- more for each owed unit his recruit unlocks (goal.unlocks, ADR 0541), and for
-- the objective's way there one W.death shared over the army (`share`): no style walks into a
-- death for it, and each unit is pulled forward as the old flat ground term pulled it (careful:
-- ~111 a unit of nine, a turn closer ~9 against the old 8). The win itself is the planner's W.win.
--
-- Goals.chance(goal, pos, gamma, turnsTo) -> 0..1, and the turn the likeliest taker arrives on
-- (nil: none can): pos[unit id] = { x, y, acted, alive (0..1), late (turns a chain of jobs spends
-- first, jobs.lua) },
-- the board a plan leaves. t = turnsTo(u, tile, pos, beside), its turns there (sight's: cost /
-- MOV, not rounded; `beside` = M.beside(goal.kind), the tile's lock left out); one that has
-- acted takes it a turn later. The chance is gamma ^ (max(t, 1) - 1 +
-- late): each turn further is another enemy phase where something can go wrong, and every
-- step beyond reach counts. Within reach it is 1 for a unit that has not acted and gamma for
-- one that has, standing on the goal too: taking it now is worth a turn over waiting there.
-- A goal closed before the phase the taker really arrives on (closes < ceil(t) + late, at
-- least phase 1) is 0 for it, and so is a take on a tile's closing turn that its closer would
-- strike (M.leads, ADR 0519). Over the takers, the expected best as each lives (alive), the
-- best first. A dated goal of M.list leaves out a taker the jobs refuse (`goal.refused`) unless
-- the plan leaves it fewer turns from the goal than it starts with (ADR 0521); `ungated` (the
-- fifth argument) reads every taker, the reach the ledger and the win's hold ask: whether the
-- goal can still be had, not whether a job would go for it.
--
-- Goals.ledger(goals, sight, style, ctx, chances) -> { row }, the completion ledger (FR-014):
-- at the decision, every goal of Goals.list's still to get (the objective's ways there are the
-- win's, not goals of their own), and each declared reward still to be had (style.rewards).
-- chances[goal id] is its chance from the decision's board (Goals.chance).
-- row = { id, kind (visit, chest, recruit, reward), status, closes_on, needs (a reward's: the
-- ids of the goals it needs) }. status: `feasible`; `unknown` for a village or chest when the
-- sight has no read of who may use it or when it closes (sight.canExplore, sight.closings);
-- `stalled` for a goal whose id is in ctx.quietGoals (no unit has neared it over GOAL_QUIET waiting player
-- phases, botrun's reading; #510 call 3, amending FR-015): a stalled ROW no longer holds the
-- win, since forfeited counts feasible rows only, but the goal stays a goal units may walk to,
-- and one new low makes its row feasible again. A reward is unknown when a goal it needs is,
-- else stalled when one is. (`stalled` also names a repeated board, ctx.stalled: not this.) A goal no unit can reach this turn (a unit in
-- the way) stays feasible: only a closure loses it. One with no chance at all is no goal of
-- the bot's: the game lets no player unit use it (a chest with no key in the army and none on
-- an enemy that drops it), none has a way
-- there (sight.turnsTo reads the terrain, through a breach), or a looter takes it first. Kept,
-- it would close with every win and so forbid the win for good. A reward needing a goal with
-- no chance can never be had, and is no row either. (A looter the bot knows, g.closer, is no
-- such bar: the planner reads `chances` for its goal as a plan that kills it would, and the
-- stall above bounds its hold on the win, ADR 0504.)
-- Goals.forfeited(ledger, goals, closes) -> the sorted ids of the feasible rows a plan loses
-- for good (FR-011's forfeits), "owed:<unit id>" for each owed recruit with no feasible row
-- whose death it risks or whose chain (a feasible row that unlocks it, ADR 0541) it ends, and
-- "stolen:<unit id>" for each unit a spoiling theft robs: what the
-- record's clean clear loses (ADR 0475). `closes` is what the plan does in the judged phase,
-- each a chance over its judged branches: { win (the chapter ends), took = { [goal id] = true },
-- lost = { [recruit unit id] = chance it dies }, owed = { [unit id] = true } (every owed recruit
-- on the field whose death is not the win), stolen = { [unit id] = true } (robbed of an item the
-- game ranks above the stat boosters in some branch), reach = { [goal id] = { before, after } },
-- gone, killed = { [unit id] = true } (the reds the plan kills in every branch: a goal whose
-- looter, g.closer, is one has no closing date, ADR 0504) }.
-- Counted conservatively (FR-014): a goal is lost when it is lost in any branch with p > 0, so
-- any chance at all is the whole goal. A win
-- closes every goal the plan does not take; a recruit's death closes its Talk; a looter's
-- closing after this phase (`closes` 1) closes a tile the plan does not take; a reward closes
-- with any goal it needs. So does a plan that leaves a DATED goal (g.closes set) out of reach by
-- its deadline: `reach[id]` is the goal's chance read from reaching it alone (Goals.chance on
-- the board before the plan, `before`, and the board it leaves, `after`: no survival or win
-- weight, which are the cap's and the win's own counts; a tile a known red closes, by the
-- window M.leads reads, ADR 0519), and the goal counts when `before` was at least `gone`
-- (the planner's M.GONE) and `after` is none. That 0.5 floor is a deliberate exception to
-- "any chance at all is the whole goal": this reading comes from the chance model, not the
-- game's rules, so a goal that was never likelier than not is not marked lost by it
-- (#714, ADR 0450). `reach` and `gone` come together. A unit whose death ends the game closes
-- nothing here: its risk is
-- admission's, within the style's cap, and counted again as a forfeit the plan whose lord is
-- at 0% would beat every plan that puts it in danger (Nicolas, 2026-11-02: ADR 0384).

local M = {}

-- timeline.lua, beside this file: what a retry remembers losing, and when (#765)
local Timeline = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/timeline.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "timeline.lua"))
-- board.lua, beside it: tileKey and the board's shapes
local Board = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/board.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "board.lua"))

-- What each turn further from a goal leaves of its chance: another enemy phase where something
-- can go wrong (Claude's starting value, #510 comment 6534885686; tuned on the runs).
M.GAMMA = 0.85

local key = Board.tileKey

local function mean(xs)
    if #xs == 0 then return 0 end
    local s = 0
    for _, x in ipairs(xs) do s = s + x end
    return s / #xs
end

-- the worth of a village or chest whose gift is unknown: the mean vanilla gift
local function prior(cost, gifts)
    if not gifts then return 0 end
    local xs = {}
    for _, id in ipairs(gifts.items or {}) do xs[#xs + 1] = cost(id) end
    for _, g in ipairs(gifts.gold or {}) do xs[#xs + 1] = g end
    return mean(xs)
end

-- a looter's goal (M.LOOT) stands for its chest: a reward needs it as it needed the chest
local function needs(reward, g)
    local kind, tile = g.kind, g.tile
    if kind == M.LOOT then kind, tile = "chest", g.chest end
    if reward.needs == "villages" then return kind == "visit" and not g.house end
    if reward.needs == "chests" then return kind == "chest" end
    for _, t in ipairs(reward.needs) do
        if t[1] == tile.x and t[2] == tile.y then return true end
    end
    return false
end

-- a lost tile (ctx.lost: "x,y" -> kind) that a reward needs voids it; a chest whose looter
-- still holds its item (`held`: loot goals) is not lost while it does: its kill gives it back
local function voided(reward, lost, held)
    local back = {}
    for _, g in ipairs(held or {}) do back[key(g.chest.x, g.chest.y)] = true end
    for k, kind in pairs(lost or {}) do
        local x, y = k:match("^(%-?%d+),(%-?%d+)$")
        if not back[k] and needs(reward, { kind = kind, tile = { x = tonumber(x), y = tonumber(y) } }) then
            return true
        end
    end
    return false
end

-- sight.closings for this board: when a looter has each open tile and, for each recruit on the
-- field (ctx.recruitTalkers), "unit:<id>" -> the enemy phase the game's own AI escapes with it
-- (#699); and the paths of those recruits, { [unit id] = { [enemy phase] = tile } }.
-- Then what a retry remembers (Timeline.deadlines' tiles, #765: the earliest enemy phase an
-- earlier attempt lost each tile in, a looter the play brought dated from its appearance in this
-- attempt, ctx.appeared) for a tile still open: the earlier of the two, as M.scriptedCloses
-- takes the earlier removal. ctx.turn is the board's turn; a remembered phase already past
-- closes nothing (this attempt's play kept the tile so far).
-- Third answer: { ["x,y"] = the unit id of the looter that closes it }, sight's for its own
-- closings, and for a remembered one the red unit on `board` (default ctx.board) of the
-- closer's memory key (Timeline.deadlines' closers; with no key, of its character and class,
-- and none when not exactly one stands there). A plan that kills it keeps the tile (planner's chanceOf, ADR 0483).
-- Whether unit `id` is a recruit to spare, never a foe to kill: one a blue may Talk over
-- (ctx.recruits, ctx.recruitTalkers) or one owed that no one may Talk yet (ctx.looseRecruits,
-- whose fall is a forfeit all the same). Bot.candidates sets all three, keyed by unit id. The
-- one test the sparing menus, the blocker and looter releases and Goals.looters read.
function M.isRecruit(ctx, id)
    return (ctx.recruits or {})[id] or (ctx.looseRecruits or {})[id]
        or (ctx.recruitTalkers or {})[id] and true or false
end

-- Where the player may place red unit `u` that emptied chest `l` (M.looters' `at`).
function M.seenAt(u, l, ctx)
    local sight = ctx.sight or {}
    local how, at = Board.placeOf(u, sight)
    if how == "known" then
        -- a retry's enemy plays where it stands (ADR 0399), but a goal steers by what it
        -- remembers of its walk, not by its true tile
        local t = { charId = u.charId, classId = u.classId, key = sight.keyOf and sight.keyOf(u) }
        local route, from = M.routeOf(t, ctx.style and ctx.style.memory, ctx)
        local st = route and M.stepAt(route, ctx.turn - from)
        if st then return { x = st.x, y = st.y } end
        return { x = l.x, y = l.y }
    end
    return at or { x = l.x, y = l.y }
end

-- The looters still holding what they took from a chest (#767, R6's Ch16 witnesses): for each
-- chest an enemy emptied (ctx.looted, botrun's exploreLog.looted: { x, y, charId, item }, none
-- won back yet), the red on `board` that holds it as the game will give it back: alive, the one
-- seen to take it (ctx.looted's unitId), and that item its last (UnitAddItem puts it last;
-- bmmind.c gives the last item to the blue unit that downs it) when its bag is in sight.
-- -> { { unit, chest = { x, y }, item, at = { x, y }, key } }, in ctx.looted's order, then the
-- retry's (below). A thief that has given the
-- item on (traded, used up) or escaped holds nothing and is none. One goal a unit: its fall gives
-- one item, so a second chest it emptied of the same item waits for the first's drop. Never a
-- recruit, owed or Talkable (ctx.recruits, ctx.looseRecruits, ctx.recruitTalkers: vanilla
-- Ch3's Colm, whose join is the chest's way back), nor a boss (Bot.blockersOf's reasons). Read
-- once per board (ctx.looterRead): Goals.closings, M.list and Bot.lootersOf all ask it.
-- A retry adds the looters it remembers (ADR 0376 decision 3, 0386): a chest this attempt has seen
-- gone (ctx.lost) that an earlier attempt saw a unit of memory key K close (Timeline.deadlines'
-- closers, named only when that attempt saw it) is looted by the red of key K on the board now,
-- though this attempt did not see it happen. Its item is the one the record saw taken (`item`,
-- nil when unseen), never read from the thief; a bag in sight without it holds nothing. A tile
-- this attempt saw closed by an act that took no item (ctx.noLoot), or the record saw close so
-- (`item` false: a gold chest), has no looter.
-- `at` is where the player may place it, never its true tile in fog (ADR 0389: only what the
-- player sees decides; ADR 0455: a fogged enemy plays from its last-seen tile; ADR 0376
-- decision 3 and ADR 0386: a retry knows only what an earlier attempt showed on screen): its
-- tile while in sight; else where a retry remembers it on this turn (M.routeOf, the earlier
-- attempt's own walk); else where this attempt last saw it (sight.ghostOf); else the
-- chest it emptied, the last place anyone saw it. `key` is its memory key, for M.routeOf.
function M.looters(board, ctx)
    local r = ctx.looterRead
    if r and r.board == board then return r.out end
    local out, taken = {}, {}
    local function spared(u) return M.isRecruit(ctx, u.id) or u.isBoss end
    local entries, noted = {}, {}
    for _, l in ipairs(ctx.looted or {}) do
        entries[#entries + 1] = l
        noted[key(l.x, l.y)] = true
    end
    local memory = ctx.style and ctx.style.memory
    if memory and next(ctx.lost or {}) then
        local closers = Timeline.deadlines(memory, ctx.appeared).closers
        for _, k in ipairs(Board.sortedKeys(ctx.lost)) do
            local c = closers[k]
            local x, y = k:match("^(%-?%d+),(%-?%d+)$")
            local thief = ctx.lost[k] == "chest" and not noted[k] and not (ctx.noLoot or {})[k]
                and c and c.key and c.item ~= false and M.redOf(board, ctx.sight, c)
            if thief then
                entries[#entries + 1] = { x = tonumber(x), y = tonumber(y), charId = c.charId,
                                          unitId = thief.id, item = c.item, remembered = true }
            end
        end
    end
    for _, l in ipairs(entries) do
        for _, u in ipairs(board and board.units or {}) do
            local last = u.items and u.items[#u.items]
            -- ADR 0389: the thief the player saw take the item (l.unitId, botrun's closedBy; the
            -- character alone from a record that names none) holds it until seen not to: an
            -- enemy in sight shows its bag, one in fog is taken to keep it. The game's drop flag
            -- is the referee's (popup.c sets it on the thief that looted): a player cannot see it
            local holds = u.fogged or (l.remembered and l.item == nil)
                or (last and last.id == l.item)
            if u.faction == "red" and not u.dead and not taken[u.id] and u.charId == l.charId
                    and (l.unitId == nil or l.unitId == u.id) and holds and not spared(u) then
                out[#out + 1] = { unit = u, chest = { x = l.x, y = l.y }, item = l.item,
                                  at = M.seenAt(u, l, ctx), key = ctx.sight and ctx.sight.keyOf
                                      and ctx.sight.keyOf(u) or nil }
                taken[u.id] = true
                break
            end
        end
    end
    ctx.looterRead = { board = board, out = out }
    return out
end

-- The red on `board` that is a remembered closer `c` ({ charId, classId, key }), or nil: the one
-- of its memory key (sight.keyOf, the key the record named it by), since vanilla Ch16's two
-- thieves share a character and class (ADR 0483); with no key to read, the one red of that
-- character and class, and none when two stand there.
function M.redOf(board, sight, c)
    local found
    for _, u in ipairs(c and board and board.units or {}) do
        if u.faction == "red" and not u.dead and u.charId == c.charId and u.classId == c.classId then
            if c.key and sight and sight.keyOf then
                if sight.keyOf(u) == c.key then return u end
            elseif found then
                return nil
            else
                found = u
            end
        end
    end
    return found
end

function M.closings(sight, style, ctx, board)
    board = board or ctx.board
    local out, paths, by = {}, {}, {}
    if sight.closings then
        local watch = {}
        for id in pairs(ctx.recruitTalkers or {}) do watch[id] = true end
        -- a looter that holds a chest's item (M.looters): when it escapes with it, and its way
        -- ADR 0399: a fogged enemy a retry remembers plays, so it is watched and sight.closings
        -- plays it where it stands. One only this attempt saw in fog is not: it would play from
        -- its true tile, which no player knows (ADR 0389, 0455); its goal's path is then only a
        -- retry's remembered walk (Goals.list's runOn)
        for _, l in ipairs(M.looters(board, ctx)) do
            if not l.unit.fogged or (sight.knows and sight.knows(l.unit)) then
                watch[l.unit.id] = true
            end
        end
        -- style.waves: no caller sets it since the guide's claims stopped playing (ADR 0464); it
        -- is the slot #569's remembered waves would fill
        out, paths, by = sight.closings(nil, style.waves, watch)
    end
    -- a sight with no simulated closings still has the remembered ones
    local dl = Timeline.deadlines(style.memory, ctx.appeared)
    local lost = dl.tiles
    if next(lost) then
        assert(ctx.turn, "Goals.closings: a remembered closing needs ctx.turn")
        local copy, byCopy = {}, {}   -- sight keeps its answers for the board
        for k, v in pairs(out) do copy[k] = v end
        for k, v in pairs(by or {}) do byCopy[k] = v end
        local function onBoard(c)
            local u = M.redOf(board, sight, c)
            return u and u.id
        end
        for k, phase in pairs(lost) do
            -- enemy phase 1 is this turn's
            local at = phase - ctx.turn + 1
            if at >= 1 and at < (copy[k] or math.huge) then
                copy[k], byCopy[k] = at, onBoard(dl.closers[k])
            end
        end
        out, by = copy, byCopy
    end
    return out, paths or {}, by or {}
end

-- The scripted removals (#724) folded into M.closings' answer for this board: a turn event's DISA
-- or KILL (sight.scriptedUnits) closes the recruit the enemy phase before its boardTurn, so
-- "unit:<id>" is boardTurn - board.turn when that is sooner than the AI's escape, and the
-- recruit's path (as long as its deadline less one, the closings contract) is cut to match. An
-- ESTIMATE: the script's guards (CHECK_ALIVE, CHECK_ALLEGIANCE) are not evaluated; for a recruit
-- not yet joined the removal holds, and a removal whose turn is past is none. `board` names each
-- recruit's charId (a pending one is ctx.pendingRecruits'); ctx.owedRecruits (a set of charIds)
-- names the ones owed, and empty or nil asks for no scan. Returns new tables: sight keeps its
-- answers for the board. A departure a retry remembers (Timeline.deadlines' `gone`, #765: the
-- first player turn the unit was off the map, one the play brought dated from its appearance in
-- this attempt, ctx.appeared) is a removal too, the earlier of the two.
function M.scriptedCloses(sight, ctx, board, out, paths, memory)
    assert(board.turn, "Goals.scriptedCloses: the board has no turn")
    -- only an owed recruit (ctx.owedRecruits, a set of charIds: botrun's) can be removed from a
    -- goal: recruitTalkers also holds any talk offered, and a scan for those would be asked again
    -- by every plan's sandbox
    local watch, owed = ctx.recruitTalkers or {}, ctx.owedRecruits or {}
    if not sight.scriptedUnits or next(watch) == nil or next(owed) == nil then return out, paths end
    local gone = sight.scriptedUnits().removals
    local left = Timeline.deadlines(memory, ctx.appeared).gone
    if next(left) then
        local merged = {}
        for c, t in pairs(gone) do merged[c] = t end
        for c, t in pairs(left) do merged[c] = math.min(merged[c] or t, t) end
        gone = merged
    end
    local byId = {}
    for _, u in ipairs(board.units) do byId[u.id] = u end
    local outCopy, pathCopy = nil, nil
    for id in pairs(watch) do
        local u = byId[id] or (ctx.pendingRecruits or {})[id]
        local at = u and owed[u.charId] and gone[u.charId] and gone[u.charId] - board.turn
        if at and at >= 1 and at < (out["unit:" .. id] or math.huge) then
            if not outCopy then
                outCopy, pathCopy = {}, {}
                for k, v in pairs(out) do outCopy[k] = v end
                for k, v in pairs(paths) do pathCopy[k] = v end
            end
            outCopy["unit:" .. id] = at
            if pathCopy[id] then
                local cut = {}
                for phase, tile in pairs(pathCopy[id]) do
                    if phase < at then cut[phase] = tile end
                end
                pathCopy[id] = cut
            end
        end
    end
    return outCopy or out, pathCopy or paths
end

-- The key teammate `m` could hand `u` by Trade for the chest at `tile` locked to `u` by `lock`
-- (sight.bagKey: the game's own key check, as `u`), or nil: the one test of a teammate's key,
-- for Bot's keyWay and Goals.list's takers alike (#688, ADR 0479). Only once `m` has been sent
-- to that chest and it stalled (`ctx.tried`, Bot's exploring: the units a stalled chest was
-- taken from): a holder opens its own chest itself and the job matcher already weighs it there,
-- so pricing its key as every teammate's way too priced each chest 2-5 turns nearer for the whole
-- army (replay t688b, vanilla Ch21 s4009: the two Chest Keys were Eirika's and Dozla's, the two
-- chest jobs' own takers). Never a door's: a holder opens the door itself, and its escort is
-- already every unit's way (Bot's doorMates).
function M.spareKey(sight, ctx, u, m, lock, tile)
    if not (sight.bagKey and sight.isChestLock and sight.isChestLock(lock)) then return nil end
    if m.id == u.id or m.dead then return nil end
    local tried = ctx and ctx.tried and ctx.tried["chest:" .. key(tile.x, tile.y)]
    if not (tried and tried[m.id]) then return nil end
    return sight.bagKey(u, m, lock)
end

-- Each of `units` that spares `u` the key for the chest at `tile` (M.spareKey), with that key:
-- { { unit, key } }, in `units`' order. The one list Bot's bagHolders and Goals.list's takers read.
function M.spareKeys(sight, ctx, u, lock, tile, units)
    local out = {}
    for _, m in ipairs(units or {}) do
        local k = M.spareKey(sight, ctx, u, m, lock, tile)
        if k then out[#out + 1] = { unit = m, key = k } end
    end
    return out
end

-- The villages and chests still open, each with its worth in gold and when it closes:
-- { { id, kind, x, y, tile, gold, closes, closer, leads } }: `closer` the unit id of the looter
-- that closes it (M.closings' third answer, nil when none is known); `leads` with a closer,
-- ctx.closerThreat (Bot's: whether a take on the tile in the closer's reach is over the cap).
-- Goals.list's, and Bot.candidates' exploring ranks who is sent where by it.
function M.openTiles(sight, style, ctx, closings, closers, held)
    local cost = sight.itemCost or function() return 0 end
    local explored = ctx.explored or {}
    if not closings then
        local _
        closings, _, closers = M.closings(sight, style, ctx)
    end
    closers = closers or {}
    local worth, house, out = prior(cost, style.villageGifts), prior(cost, style.houseGifts), {}
    for _, t in ipairs(sight.explorable and sight.explorable() or {}) do
        local k = key(t.x, t.y)
        if not explored[k] then
            out[#out + 1] = { id = t.kind .. ":" .. k, kind = t.kind, x = t.x, y = t.y,
                              tile = { x = t.x, y = t.y }, house = t.house,
                              gold = t.house and house or worth, closes = closings[k],
                              closer = closings[k] and closers[k] or nil,
                              leads = closings[k] and closers[k] and ctx.closerThreat or nil }
        end
    end
    -- a tile closed that no player has seen gone (ctx.hidden, botrun's exploreLog.hidden) is
    -- still open to one: ADR 0389, 0386 (the game's live list above is the referee's). Its
    -- takers are the units that could use it when it was last listed (`users`)
    for _, t in ipairs(ctx.hidden or {}) do
        local k = key(t.x, t.y)
        if not explored[k] then
            out[#out + 1] = { id = t.kind .. ":" .. k, kind = t.kind, x = t.x, y = t.y,
                              tile = { x = t.x, y = t.y }, gold = worth, closes = closings[k],
                              closer = closings[k] and closers[k] or nil,
                              leads = closings[k] and closers[k] and ctx.closerThreat or nil,
                              hidden = true, users = t.users }
        end
    end
    -- a looted chest still to be won back (`held`, Goals.list's loot goals) is worth what the
    -- chest was: the clean clear counts it as the chest (botrun's won_back), and its item was
    -- no more known to a new player before it was looted
    for _, g in ipairs(held or {}) do g.gold = worth end
    -- a reward's item, shared over the open goals it needs
    for _, r in ipairs(style.rewards or {}) do
        if not voided(r, ctx.lost, held) then
            local share = {}
            for _, g in ipairs(out) do
                if needs(r, g) then share[#share + 1] = g end
            end
            for _, g in ipairs(held or {}) do
                if needs(r, g) then share[#share + 1] = g end
            end
            for _, g in ipairs(share) do g.gold = g.gold + cost(r.item) / #share end
        end
    end
    return out
end

-- The route an earlier attempt saw unit `t` walk (Timeline.routeOf; by `t.key`, its memory key,
-- when it has one: vanilla Ch16's two thieves share a character and class) and the board turn
-- it came on in THIS attempt (ctx.appeared; 0 for one there at the start): nil when there is no
-- route or the unit has not come yet. The one owner of "what a retry remembers of its walk".
function M.routeOf(t, memory, ctx)
    local route, arrival
    if memory and t.charId then
        route, arrival = Timeline.routeOf(memory, t.charId, t.classId, t.key)
    end
    local from = route and (arrival == nil and 0 or ctx.appeared and ctx.appeared(t.charId, t.classId))
    if from and ctx.turn then return route, from end
    return nil
end

-- Where a route (M.routeOf) has the unit `rel` turns after it came: its latest step at or
-- before then, or nil when it was first seen later (a turn the fog hid reads the tile before).
function M.stepAt(route, rel)
    local at
    for _, st in ipairs(route) do
        if st.after <= rel then at = st end
    end
    return at
end

-- A recruit's path (sight.closings' second answer: where he stands after each enemy phase, as
-- far as the forecast plays) run on with where an earlier attempt saw him walk (Timeline.routeOf,
-- #766's stage job: Ch14's Rennac leaves 9 turns after he appears, past the forecast's 8
-- phases). Phase k is player turn ctx.turn + k, so it reads the route `ctx.turn + k - from`
-- turns after he came: `from` is his appearance in this attempt (ctx.appeared) for a unit that
-- arrived, turn 0 for one there at the start. Up to his removal (closes - 1, the path's own
-- contract), or with none known to the route's end. The forecast's phases stand: the board as
-- it is outranks another play's memory. A turn before the route's first step reads the tile
-- before it (a phase the fog hid). A unit that came in the earlier attempt but not yet in this
-- one, or that no attempt saw walk, keeps the forecast.
local function runOn(path, closes, t, memory, ctx)
    local route, from = M.routeOf(t, memory, ctx)
    if not route then return path end
    path = path or {}
    local last = closes and closes - 1 or route[#route].after - (ctx.turn - from)
    if last <= #path then return path end
    local out = {}
    for k, v in ipairs(path) do out[k] = v end
    for k = #path + 1, last do
        local at = out[k - 1] or { x = t.x, y = t.y }
        local st = M.stepAt(route, ctx.turn + k - from)
        if st then at = { x = st.x, y = st.y } end
        out[k] = at
    end
    return out
end

-- Each recruit a unit may Talk over (ctx.recruitTalkers, a pending one ctx.pendingRecruits'),
-- as a goal: worth the gold he carries, taken by his talkers, closing when he is removed, met on
-- his path (runOn), and `unlocks` the owed units no blue may Talk yet that his recruit opens the
-- way to (ctx.recruitUnlocks, Bot's recruitsOf; ADR 0541). `byId` holds the board's units by id.
local function recruitGoals(byId, closings, paths, cost, style, ctx)
    local out = {}
    for id, talkers in pairs(ctx.recruitTalkers or {}) do
        local t = byId[id] or (ctx.pendingRecruits or {})[id]
        if t then
            local gold = 0
            for _, it in ipairs(t.items or {}) do gold = gold + cost(it.id) end
            local us = {}
            for _, uid in ipairs(talkers) do
                if byId[uid] then us[#us + 1] = byId[uid] end
            end
            out[#out + 1] = { id = "recruit:" .. id, kind = "recruit", unitId = id,
                              charId = t.charId, unlocks = (ctx.recruitUnlocks or {})[id],
                              tile = { x = t.x, y = t.y }, gold = gold, takerUnits = us,
                              closes = closings["unit:" .. id],
                              path = runOn(paths[id], closings["unit:" .. id], t, style.memory, ctx) }
        end
    end
    return out
end

-- This board's closings and recruit paths (M.closings, then M.scriptedCloses), and its units by
-- id: the one read M.list and M.recruits share, kept on ctx for the board it was read on (the
-- Talk jobs read it once per exploring pass, and the planner's M.list again on the same board).
local function boardRead(board, sight, style, ctx)
    local r = ctx.goalRead
    if r and r.board == board then return r end
    local byId = {}
    for _, u in ipairs(board.units) do byId[u.id] = u end
    local open, walks, closers = M.closings(sight, style, ctx, board)
    local closings, paths = M.scriptedCloses(sight, ctx, board, open, walks, style.memory)
    r = { board = board, byId = byId, closings = closings, paths = paths, closers = closers }
    ctx.goalRead = r
    return r
end

-- a sight without a read (test_bot's fakes) has no goal that needs it
local function costOf(sight) return sight.itemCost or function() return 0 end end

-- The recruit goals alone (recruitGoals), by the recruit's unit id: the Talk jobs' read
-- (bot.lua's exploring, #766), the same goals M.list prices. New tables each call: a caller may
-- set its own takers on one.
function M.recruits(board, sight, style, ctx)
    local r = boardRead(board, sight, style, ctx)
    local out = {}
    for _, g in ipairs(recruitGoals(r.byId, r.closings, r.paths, costOf(sight), style, ctx)) do
        out[g.unitId] = g
    end
    return out
end

-- Whether unit `u` is a taker of open tile `g` (M.openTiles'), with `blues` our units on the
-- field: Goals.list's takers, and Bot's closersOf asks it of its actors. The one owner of who
-- may take a village or chest.
function M.takes(sight, ctx, g, u, blues)
    -- a hidden-closed tile is no use to the game now: its takers are those that could
    if g.hidden then return g.users ~= nil and g.users[u.id] == true end
    if sight.canExplore and sight.canExplore(u, g.tile.x, g.tile.y, g.kind) then
        return true
    end
    -- a chest whose key an enemy drops (sight.keySources): its turns run by way of
    -- that enemy (Bot's turnsTo), so its chance says whether that way is worth it
    local lock = g.kind == "chest" and sight.locked and sight.locked(u, g.tile.x, g.tile.y)
    if not lock then return false end
    if sight.keySources ~= nil and #sight.keySources(u, lock) > 0 then return true end
    -- or whose key a teammate spares (M.spareKey): the game's Trade hands it over
    -- (Bot's trades, #688; vanilla Ch21's Chest Key on Eirika, who held back, R4 #768)
    return #M.spareKeys(sight, ctx, u, lock, g.tile, blues) > 0
end

function M.list(board, sight, style, ctx)
    local goals, blues = {}, {}
    local r = boardRead(board, sight, style, ctx)
    for _, u in ipairs(board.units) do
        if u.faction == "blue" and u.onField and not u.dead then blues[#blues + 1] = u end
    end
    local function takers(ok)
        local out = {}
        for _, u in ipairs(blues) do
            if ok(u) then out[#out + 1] = u end
        end
        return out
    end
    -- each looter still holding a chest's item (M.looters): kill it before it escapes. Taken by
    -- its fall (the planner's st.gone), met beside it on its way (the escape the forecast
    -- plays, M.closings' watch), by any unit. Its worth is its chest's (M.openTiles)
    local held = {}
    for _, l in ipairs(M.looters(board, ctx)) do
        local u = l.unit
        -- met where it stands in sight, else where it was last seen; a retry's remembered walk
        -- runs the path on past the forecast (runOn: where the thief will be)
        local closes = r.closings["unit:" .. u.id]
        held[#held + 1] = { id = M.LOOT .. ":" .. key(l.chest.x, l.chest.y), kind = M.LOOT,
                            unitId = u.id, charId = u.charId, tile = { x = l.at.x, y = l.at.y },
                            chest = l.chest, gold = 0, takerUnits = takers(function() return true end),
                            closes = closes,
                            path = runOn(r.paths[u.id], closes, { charId = u.charId,
                                classId = u.classId, key = l.key, x = l.at.x, y = l.at.y },
                                style.memory, ctx) }
    end
    -- A dated village, chest or recruit reads in time only through the takers the jobs would play
    -- (ctx.jobRefuses, Bot's: its price of the pair is no job), so the planner's chance, worth and
    -- forfeit never see a taker the assignment would not send (ADR 0521). `refused` is read by
    -- M.chance only. Not the loot goals (`held`): their job is the stage job's release, which has
    -- no price per unit to reuse (bot.lua's sendStagers; ADR 0521).
    local function refuse(g)
        if g.closes == nil or not ctx.jobRefuses then return end
        for _, u in ipairs(g.takerUnits) do
            if ctx.jobRefuses(u, g) then
                g.refused = g.refused or {}
                g.refused[u.id] = true
            end
        end
    end
    for _, g in ipairs(M.openTiles(sight, style, ctx, r.closings, r.closers, held)) do
        g.takerUnits = takers(function(u) return M.takes(sight, ctx, g, u, blues) end)
        refuse(g)
        goals[#goals + 1] = g
    end
    for _, g in ipairs(recruitGoals(r.byId, r.closings, r.paths, costOf(sight), style, ctx)) do
        refuse(g)
        goals[#goals + 1] = g
    end
    for _, g in ipairs(held) do goals[#goals + 1] = g end
    for _, u in ipairs(ctx.objectiveTile and blues or {}) do
        -- a healer's goal is the ally it heads for (ctx.goalOf, ADR 0540), not the objective:
        -- the goal of a unit has one owner, so no objective goal stands for it
        local own = ctx.goalOf and ctx.goalOf(u)
        local t = not (own and own.heal) and ctx.objectiveTile(u)
        if t then
            goals[#goals + 1] = { id = "objective:" .. u.id, kind = "objective",
                                  tile = { x = t.x, y = t.y }, gold = 0, share = 1 / #blues,
                                  takerUnits = { u } }
        end
    end
    table.sort(goals, function(a, b) return a.id < b.id end)
    return goals
end

-- a chance this small is none: sums of branch products leave float dust (planner.lua's DUST)
M.DUST = 1e-9

-- The one reading of "a new low" in turns to a goal, which botrun's progress count and the
-- planner's idle rule both take (#698): `t` strictly below `low`, past float dust; no low yet
-- is no new low. `lowest` folds a reading into the low it is compared with.
function M.nearer(t, low) return low ~= nil and t < low - M.DUST end
function M.lowest(low, t) return low and math.min(low, t) or t end

function M.ledger(goals, sight, style, ctx, chances)
    local reads = sight.canExplore ~= nil and sight.closings ~= nil
    local rows, byId = {}, {}
    for _, g in ipairs(goals) do
        if g.kind ~= "objective" and (chances[g.id] or 0) > M.DUST then
            local known = g.kind == "recruit" or reads
            local status = known and "feasible" or "unknown"
            -- a pending recruit (ctx.pendingRecruits, ADR 0436) cannot close before its turn, so
            -- no quiet count of it is a stall: it holds the win until it is there or its turn is
            -- past. One an act loads (`by`, ADR 0464) has no turn to pass: if no unit nears it, it
            -- stalls as any goal does, or an act this attempt never makes would hold the win
            local pending = g.kind == "recruit" and (ctx.pendingRecruits or {})[g.unitId]
            local waits = pending and not pending.by
            if known and not waits and (ctx.quietGoals or {})[g.id] then status = "stalled" end
            local row = { id = g.id, kind = g.kind, status = status, closes_on = g.closes }
            rows[#rows + 1], byId[g.id] = row, row
        end
    end
    local held = {}
    for _, g in ipairs(goals) do
        if g.kind == M.LOOT then held[#held + 1] = g end
    end
    for i, r in ipairs(style.rewards or {}) do
        if not voided(r, ctx.lost, held) then
            local ids, status, lost = {}, "feasible", false
            local quiet = false
            for _, g in ipairs(goals) do
                if g.kind ~= "objective" and needs(r, g) then
                    ids[#ids + 1] = g.id
                    lost = lost or not byId[g.id]
                    if byId[g.id] and byId[g.id].status == "unknown" then status = "unknown" end
                    if byId[g.id] and byId[g.id].status == "stalled" then quiet = true end
                end
            end
            if quiet and status == "feasible" then status = "stalled" end
            -- none of what it needs left open: taken already, so the game gives it, nothing to get
            if #ids > 0 and not lost then
                rows[#rows + 1] = { id = "reward:" .. i, kind = "reward", status = status,
                                    needs = ids }
            end
        end
    end
    return rows
end

-- Whether goal `g` is one an unstaged release the plan makes loses (closes.released: the
-- stakes of the doors it opens before their strikers stand ready, Bot's releasesOf, #766): a
-- recruit memory saw that door's units walk off with (by character), or a tile they closed.
function M.released(g, stakes)
    for _, s in ipairs(stakes or {}) do
        if g.kind == "recruit" then
            if g.charId ~= nil and s.gone[g.charId] then return true end
        elseif g.tile and s.tiles[key(g.tile.x, g.tile.y)] then
            return true
        end
    end
    return false
end

-- The ledger's rows by id, built once and kept on the list (`byId`): what Goals.forfeited and the
-- planner's owed set and win pricing read a row's status and needs through.
function M.rowsById(ledger)
    if not ledger.byId then
        ledger.byId = {}
        for _, r in ipairs(ledger) do ledger.byId[r.id] = r end
    end
    return ledger.byId
end

function M.forfeited(ledger, goals, closes)
    local took, lost, shut = closes.took or {}, closes.lost or {}, {}
    local wins = (closes.win or 0) > M.DUST
    assert((closes.reach == nil) == (closes.gone == nil), "forfeited: reach and gone come together")
    local reach, killed = closes.reach or {}, closes.killed or {}
    for _, g in ipairs(goals) do
        if g.kind ~= "objective" and not took[g.id] then
            -- a plan that kills the looter that closes it leaves it no closing date (ADR 0483,
            -- 0504: the planner's chanceOf reads it so)
            local dated = g.closes ~= nil and not (g.closer and killed[g.closer])
            shut[g.id] = wins
                or (g.kind == "recruit" and (lost[g.unitId] or 0) > M.DUST)
                or (dated and g.closes <= 1)
                or (dated and reach[g.id] ~= nil and reach[g.id].before >= closes.gone
                    and reach[g.id].after <= M.DUST)
                or M.released(g, closes.released)
        end
    end
    -- a row is gone when the plan shuts its own goal or any goal it needs (a reward's): the one
    -- reading both loops here share, so a chain's unlocker row ends as its ledger row does
    local function rowGone(id, needs)
        local gone = shut[id]
        for _, n in ipairs(needs or {}) do gone = gone or shut[n] end
        return gone
    end
    local out = {}
    for _, r in ipairs(ledger) do
        if r.status == "feasible" and rowGone(r.id, r.needs) then out[#out + 1] = r.id end
    end
    -- What the record's clean clear loses whatever the ledger says (ADR 0475, #730, #711): an
    -- owed recruit's death (closes.owed, a set of unit ids: every owed recruit on the field, one
    -- no player unit may Talk yet included, less the ones whose death is the win itself: the
    -- Defeat-boss boss, a Rout's last red, which the planner leaves out). Its feasible row counts
    -- it above, once; one with no feasible row (none may Talk it yet, ADR 0452; its Talk has no
    -- chance this turn; its row stalled) is "owed:<unit id>". Its death only, unless a chain
    -- holds it (below): a win does not close it (an unrelated one, a Seize, does not release it
    -- either), or a row nobody can take would hold the Seize for good. And a theft the game
    -- ranks as spoiling (closes.stolen, a set of the robbed units' ids: sight.pilfer's `spoils`)
    -- is "stolen:<unit id>".
    local counted = {}
    for _, r in ipairs(ledger) do
        if r.kind == "recruit" and r.status == "feasible" then counted[r.id] = true end
    end
    local owed, owes = closes.owed or {}, {}
    for id in pairs(owed) do
        if not counted["recruit:" .. id] and (lost[id] or 0) > M.DUST then owes[id] = true end
    end
    -- A chain (ADR 0541, amending 0452 and 0475): an owed unit no blue may Talk yet that a
    -- feasible recruit row unlocks (its goal's `unlocks`) can still be had, so it is lost as a
    -- row's goal is: when the plan wins, or when it shuts every feasible row that unlocks it.
    -- ADR 0452's worry, a row nobody can take holding the Seize for good, is not this: the
    -- unlocking row can be taken, and it stalls as any row does (ctx.quietGoals), which ends the
    -- chain's hold too. With no feasible row unlocking it, only its death counts (above).
    local chained, open = {}, {}
    local rowOf = M.rowsById(ledger)
    for _, g in ipairs(goals) do
        if g.unlocks and counted[g.id] then
            for _, id in ipairs(g.unlocks) do
                chained[id] = true
                if not rowGone(g.id, rowOf[g.id].needs) then open[id] = true end
            end
        end
    end
    for id in pairs(chained) do
        if owed[id] and not counted["recruit:" .. id] and (wins or not open[id]) then
            owes[id] = true
        end
    end
    for id in pairs(owes) do out[#out + 1] = "owed:" .. id end
    for id in pairs(closes.stolen or {}) do out[#out + 1] = "stolen:" .. id end
    table.sort(out)
    return out
end

-- Whether a goal of this kind is met beside its tile, not on it (the one owner of the answer:
-- chance, the planner's nearest and advance reads, the march's talk assignment). A Talk is made
-- from a tile beside the recruit, so a lock on the tile he stands on (vanilla Ch14's Rennac walks
-- over two unopened chests) is no cost of meeting him (#710).
-- A stage job (#766, bot.lua sendStagers) is had beside the door it waits at: the door is shut,
-- and a striker that holds no key for it is not sent to fetch one.
M.STAGE = "stage"
-- A looter's goal (M.list) is had by striking it, from beside it as a Talk is (a bow's reach
-- is a tile more: the walk to it is what the chance prices)
M.LOOT = "loot"
local BESIDE = { recruit = true, [M.STAGE] = true, [M.LOOT] = true }
function M.beside(kind) return BESIDE[kind] or false end

function M.worth(goal, W)
    local v = goal.gold * W.gold
    -- a recruit is a unit, and so is each owed unit only his recruit lets us Talk over (his
    -- `unlocks`, ADR 0541): getting him is the way to them. Their items are not read, as a loose
    -- unit's are not (ADR 0452)
    if goal.kind == "recruit" then v = v + W.death * (1 + #(goal.unlocks or {})) end
    if goal.kind == "objective" then v = v + W.death * goal.share end
    return v
end

-- The turns a taker needs to meet a recruit the game's AI moves (goal.path, sight.closings'
-- second answer: the tile it stands on after each enemy phase, one fewer than goal.closes), or
-- nil: the earliest player phase f, up to the one it is removed after (goal.closes), in which
-- the taker can be at the tile the recruit stands on then (the current tile in phase 1,
-- path[f - 1] after) within f turns, by the same turnsTo the stationary price uses: to the
-- recruit's own tile. Past the path's last phase, with no removal, it stays where it ended.
-- `beside` (M.beside) asks turnsTo to leave the lock on his tile out: priced through the chests
-- Rennac walks over, every partial plan read his chance as 0 (#710).
-- Second and third answers: the tile he is met on and its phase.
-- `each(t, tile, f)` for each phase in turn whose meeting the taker makes, until it answers
-- true: meet's first, M.meetings' every one.
-- A trip of `t` turns (turnsTo's) begun `late` turns from now: the player phase it arrives in
-- (1: this one) and its chance, a gamma per turn on the way. The one clock every Talk and goal
-- price reads (meetEach, arrive, M.meetings, M.chance).
local function trip(t, late, gamma)
    return math.max(math.ceil(t), 1) + late, gamma and gamma ^ (math.max(t, 1) - 1 + late)
end

local function meetEach(goal, u, p, late, turnsTo, beside, each)
    local path = goal.path
    for f = 1, goal.closes or math.huge do
        local beyond = f - 1 > #path
        if beyond and goal.closes then return end
        local tile = f == 1 and goal.tile or path[math.min(f - 1, #path)] or goal.tile
        local t = turnsTo(u, tile, p, beside)
        if t and (beyond or trip(t, late) <= f) and each(t, tile, f) then return end
        if beyond then return end
    end
end

local function meet(goal, u, p, late, turnsTo, beside)
    local mt, mtile, mf
    meetEach(goal, u, p, late, turnsTo, beside, function(t, tile, f)
        mt, mtile, mf = t, tile, f
        return true
    end)
    return mt, mtile, mf
end

-- Whether taker `u`, arriving at dated tile `goal` in player phase `f`, is too late for it by
-- its closer (ADR 0519, 0520): a tile a known red closes (goal.closer, goal.leads set:
-- M.openTiles) is had in time only by a take that leads that red when the take inside its reach
-- would be refused. In its closing phase the closer's move ends on the tile, so a take in the
-- player phase just before (`f` equal to `closes`) is made inside its reach. goal.leads(u, goal)
-- says whether that take is over u's death cap (Bot's closerThreat: the closer's strike and the
-- rest of the phase on the tile, read against the planner's cap), so a take the cap would play
-- there, beside a closer that only wounds the taker or cannot hurt it, is in time to the last
-- phase. The phase it closes after (`closes` 1) is the take now,
-- the only one left: never too late here. One owner of the window: every chance read of a tile
-- goal (the planner's worth and forfeit, the jobs) reads it through `arrive`.
function M.leads(goal, u, f)
    return goal.leads ~= nil and goal.closer ~= nil and goal.closes ~= nil and goal.closes >= 2
        and f == goal.closes and goal.leads(u, goal) == true
end

-- When taker `u` (at `p`, M.chance's position, `late` turns spent first) gets to `goal`: its
-- turns (turnsTo's), the tile it gets the goal on and the player phase from now (1: this one),
-- or nil when it cannot before the goal closes. A recruit the game moves is met on his way
-- (meet); any other goal stands where it is. The one read M.chance and M.meetings share.
local function arrive(goal, u, p, late, turnsTo)
    local beside = M.beside(goal.kind)
    -- the deadline is in the meeting's phase (meet), so no closes test after it
    if goal.path and #goal.path > 0 then return meet(goal, u, p, late, turnsTo, beside) end
    local t = turnsTo(u, goal.tile, p, beside)
    local f = t and trip(t, late)
    if not f or goal.closes and goal.closes < f or M.leads(goal, u, f) then return nil end
    return t, goal.tile, f
end

-- Every meeting taker `u` (at `p`, M.chance's position) can make with a recruit on his way
-- (#766: the job is "get him", worth its best meeting, not its first: vanilla Ch14's Rennac is
-- met first in the corridor the enemy holds, and later, safely, at the map's edge):
-- { { tile, f (its player phase from now), c (its chance: M.chance's for a lone taker, one gamma
-- more for each turn it waits there for him), turns (the turn it gets there on) } }, soonest first.
-- A goal with no path is met where it is.
function M.meetings(goal, u, p, gamma, turnsTo)
    local late = (p.late or 0) + (p.acted and 1 or 0)
    local out = {}
    -- every turn until the Talk costs a gamma: the trip's (as M.chance), then the wait there
    -- for him, so a later meeting is never worth more for being nearer
    -- A meeting past the walk's end (meetEach's `beyond`, no removal) is made whenever the taker
    -- arrives, later than that phase too: it is met on its arrival, and no wait is negative (PR
    -- #777 review: a talker 8 turns off read a meeting at phase 4 at gamma^-4, above every
    -- nearer one)
    local function add(t, tile, f)
        local turns, c = trip(t, late, gamma)
        f = math.max(f, turns)
        out[#out + 1] = { tile = tile, f = f, turns = turns, c = c * gamma ^ (f - turns) }
    end
    if goal.path and #goal.path > 0 then
        meetEach(goal, u, p, late, turnsTo, M.beside(goal.kind), function(t, tile, f) add(t, tile, f) end)
    else
        local t, tile, f = arrive(goal, u, p, late, turnsTo)
        if t then add(t, tile, f) end
    end
    return out
end

-- Whether the plan's position `p` leaves taker `u` fewer turns to `goal` than its start (the
-- board's own position, M.list's `refused` takers): arrive's read, the one the chance takes, a
-- goal it is too late for at the start counting as farthest. A refused taker is read again only
-- where the plan brings it nearer (ADR 0521): not where it stays, steps aside or walks away.
local function nearerThanStart(goal, u, p, turnsTo)
    local t = arrive(goal, u, p, (p.late or 0) + (p.acted and 1 or 0), turnsTo)
    if not t then return false end
    local t0 = arrive(goal, u, { x = u.x, y = u.y, acted = u.acted }, u.acted and 1 or 0, turnsTo)
    return t0 == nil or M.nearer(t, t0)
end

function M.chance(goal, pos, gamma, turnsTo, ungated)
    local options = {}
    for _, u in ipairs(goal.takerUnits) do
        local p = pos[u.id]
        -- a chest's taker lives to open it AND keeps the key that opens it: p.opens is that one
        -- chance, read per way of the phase (planner.lua, #711: a thief's steal of its last
        -- opener), where p.alive x (1 - robbed) would count a way that kills the holder twice
        local alive = p and (goal.kind == "chest" and p.opens or p.alive or 1)
        local idle = p and not ungated and goal.refused and goal.refused[u.id]
            and not nearerThanStart(goal, u, p, turnsTo)
        if p and alive > 0 and not idle then
            -- p.late: the turns a chain of jobs already spends before this one (jobs.lua), so
            -- its deadline and GAMMA count from now, not from the chain's last tile
            local late = (p.late or 0) + (p.acted and 1 or 0)
            local t = arrive(goal, u, p, late, turnsTo)
            if t then
                local turns, c = trip(t, late, gamma)
                options[#options + 1] = { c = c, alive = alive, turns = turns }
            end
        end
    end
    table.sort(options, function(a, b) return a.c > b.c end)
    local out, none = 0, 1
    for _, o in ipairs(options) do
        out = out + none * o.alive * o.c
        none = none * (1 - o.alive)
    end
    -- and the turns the likeliest taker arrives on, counted from now (a chain's next job,
    -- jobs.lua, starts from there)
    return out, options[1] and options[1].turns
end

return M
