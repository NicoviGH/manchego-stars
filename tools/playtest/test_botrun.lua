-- Tests for botrun.lua -- the bot playing one chapter (#510 step 9 PR D), over a fake game:
-- a board table the fake api moves and strikes on, so no emulator.
-- Run: lua tools/playtest/test_botrun.lua
local here = (arg[0]:match("(.*/)")) or "./"
local Botrun = dofile(here .. "botrun.lua")
local Json = dofile(here .. "json.lua")
local Bot = dofile(here .. "bot.lua")
local Board = dofile(here .. "board.lua")
local Sight = dofile(here .. "sight.lua")
local Fakeline = dofile(here .. "fakeline.lua")

local tests, fails = 0, 0
local function check(got, want, msg)
    tests = tests + 1
    if got ~= want then
        fails = fails + 1
        print(string.format("FAIL: %s\n  got  %s\n  want %s", msg, tostring(got), tostring(want)))
    end
end

local function unit(id, slot, faction, x, y, hp)
    return { id = id, slot = slot, faction = faction, charId = id, x = x, y = y, hp = hp,
             maxhp = hp, onMap = true, onField = true, dead = false, acted = false,
             minRange = 1, maxRange = 1, isBoss = false }
end

-- A fake game. `units` is mutated in place; act moves the actor and, on an attack, takes
-- `hit` off the target. endPhase runs `enemy(game)` (the enemy phase's effect), clears
-- acted and advances the turn. Won when no red is left; lost when `game.over` is set.
local function fakeGame(o)
    local g = { turn = 1, units = o.units, emitted = {}, frame = 0, seeded = nil,
                turnsLeft = o.turnsLeft }
    local function find(id)
        for _, u in ipairs(g.units) do if u.id == id then return u end end
    end
    local function reds()
        local n = 0
        for _, u in ipairs(g.units) do if u.faction == "red" and not u.dead then n = n + 1 end end
        return n
    end
    local function copy()
        local units = {}
        for i, u in ipairs(g.units) do
            local c = {}
            for k, v in pairs(u) do c[k] = v end
            units[i] = c
        end
        return { turn = g.turn, phase = "blue", map = { w = 10, h = 10 }, units = units }
    end
    local function within(u, r)
        local out = {}
        for y = 0, 9 do
            for x = 0, 9 do
                if Board.distance(x, y, u.x, u.y) <= r then out[#out + 1] = { x = x, y = y } end
            end
        end
        return out
    end
    g.rnWords = { 0x1111, 0x2222, 0x3333 }
    g.api = {
        Bot = Bot, Json = Json,
        info = { game = "fake", rom_hash = "abc", chapter = 1, mode = "normal", seed = 7 },
        style = { aggression = o.aggression or "careful", deploy = {}, claims = {} },
        claims = o.claims,
        recruits = o.recruits and function() return o.recruits end,
        -- the game's party (IsUnitInCurrentRoster, through MakePrepUnitList): o.party(g) when
        -- a case decides it, else every blue unit not dead
        party = function()
            if o.party then return o.party(g) end
            local out = {}
            for _, u in ipairs(g.units) do
                if u.faction == "blue" and not u.dead then out[#out + 1] = u.charId end
            end
            return out
        end,
        seed = function(s) g.seeded = s end,
        -- the game's RNG words, read through the real Sight.dice over a fake memory (so the
        -- shape is the producer's); the enemy phase "rolls": endPhase moves them on
        dice = function()
            return Sight.dice({ SYM = { gRNSeeds = 0x100 },
                                mem = { u16 = function(a) return g.rnWords[(a - 0x100) // 2 + 1] end } })
        end,
        board = copy,
        sight = function()
            g.sights = (g.sights or 0) + 1
            local s = {
                cache = {},
                objective = { kind = o.kind or "rout" },
                danger = function() return 0 end,
                threat = function() return function() return 0 end end,
                terrainHeal = function() return 0 end,   -- no heal tile (sight.terrainHeal, #709)
                weapons = function(u) return { { slot = 0, min = u.minRange, max = u.maxRange } } end,
                canSeize = function() return true end,
                reach = function(u)
                    return within(u, u.faction == "blue" and (o.move or 3) or 0)
                end,
                -- one sure blow of o.hit and no counter, as the game would play it
                attack = function(u, e)
                    local dmg = o.hit or 5
                    return Sight.attackOf({ hit = 100, dmg = dmg, crit = 0, hits = 1,
                                            counter = { armed = false, hits = 0 },
                                            killsTarget = dmg >= e.hp,
                                            dealt = { [math.min(dmg, e.hp)] = 1 },
                                            back = { [0] = 1 }, exp = o.taught }, e.hp, u.hp)
                end,
                strike = function() return Sight.strikeOf(nil) end,
                odds = Sight.odds,
                splitFloor = Sight.SPLIT_FLOOR,
                -- the planner's kill ways read a lone blow's joint through it (#743, ADR 0460)
                jointAt = Sight.jointAt,
                counterAt = Sight.counterAt,
                likeliestLeft = Sight.likeliestLeft,
                nextTurnEvent = function(turn)
                    g.eventAsks = (g.eventAsks or 0) + 1
                    if o.eventEveryTurn then return turn end
                    return o.eventTurn and o.eventTurn > turn and o.eventTurn or nil
                end,
            }
            if o.explorable then
                s.explorable = function() return o.explorable end
                s.canExplore = function() return true end
            end
            -- o.talk: every blue may Talk to every green unit, from any wait tile
            if o.talk then
                s.canTalk = function(u, t) return t.faction == "green" end
                s.offers = function(_, tiles, kind) return kind == "talk" and tiles or {} end
            end
            s.refresh = function()
                g.refreshes = (g.refreshes or 0) + 1
                s.objective.turnsLeft = g.turnsLeft
            end
            s.newPhase = function()
                g.phases = (g.phases or 0) + 1
                s.refresh()
                s.cache = {}
            end
            return s
        end,
        act = function(a)
            local u = find(a.unitId)
            u.x, u.y, u.acted = a.move.x, a.move.y, true
            if a.act == "attack" then
                local e = find(a.targetId)
                e.hp = e.hp - (o.hit or 5)
                if e.hp <= 0 then e.hp, e.dead, e.onField = 0, true, false end
            end
            return true
        end,
        endPhase = function()
            g.rnWords[1] = g.rnWords[1] + 1
            local deaths, acts = {}, nil
            if o.enemy then deaths, acts = o.enemy(g, find) end
            deaths = deaths or {}
            for _, u in ipairs(g.units) do u.acted = false end
            g.turn = g.turn + 1
            if g.turnsLeft then g.turnsLeft = g.turnsLeft - 1 end
            if g.over then return "gameover", deaths, acts end
            return "player", deaths, acts
        end,
        won = function()
            if g.turnsLeft then return g.turnsLeft <= 0 end
            return reds() == 0
        end,
        lost = function() return g.over == true end,
        -- the game's kills: every unit the fake has marked dead since the last call (UnitKill
        -- marks the unit; a unit only taken off the field was unloaded, not killed)
        killed = function()
            local out = {}
            g.reported = g.reported or {}
            for _, u in ipairs(g.units) do
                if u.dead and not g.reported[u.id] then
                    g.reported[u.id] = true
                    out[#out + 1] = { id = u.id, charId = u.charId, faction = u.faction }
                end
            end
            return out
        end,
        frames = function() g.frame = g.frame + 100; return g.frame end,
        emit = function(line) g.emitted[#g.emitted + 1] = line end,
        log = function(l)
            g.logs = g.logs or {}
            g.logs[#g.logs + 1] = l
        end,
    }
    return g
end

-- The two-unit rout most cases play: A beside an enemy it kills in two blows.
local function rout()
    return { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 1, 0, 10) }
end

-- A and an enemy out of each other's reach for good: nothing either does changes the board.
local function standoff()
    return { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 9, 9, 10) }
end

local function recordOf(g)
    local line = g.emitted[#g.emitted]
    check(line and line:sub(1, #Botrun.PREFIX), Botrun.PREFIX, "one BOTRUN line is emitted")
    return Json.decode(line:sub(#Botrun.PREFIX + 1))
end

-- test_explore_log: what became of each village and chest the run saw open -- the player's, someone
-- else's (a pillage), offered and never played (with the lowest chance it was offered at),
-- never offered.
do
    local log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "visit" }, { x = 2, y = 2, kind = "visit" },
               { x = 3, y = 3, kind = "chest" }, { x = 4, y = 4, kind = "chest" } }, 1)
    log.offered({ { x = 1, y = 1, die = 0 }, { x = 3, y = 3, die = 0.4 } })
    log.offered({ { x = 3, y = 3, die = 0.1 } })
    log.visited({ unit = 0x01, move = { x = 1, y = 1 } }, 1)
    log.open({ { x = 3, y = 3, kind = "chest" }, { x = 4, y = 4, kind = "chest" } }, 2)
    local by = {}
    for _, e in ipairs(log.summary()) do by[e.x] = e end
    check(by[1].status, "visited", "explore log: ours")
    check(by[1].by, 0x01, "explore log: by whom")
    check(by[2].status, "closed", "explore log: gone, not by us")
    check(by[2].turn, 2, "explore log: when it was seen gone")
    check(by[3].status, "skipped", "explore log: offered, never played")
    check(by[3].offers, 2, "explore log: how often")
    check(by[3].die, 0.1, "explore log: the lowest chance it was offered at")
    check(by[4].status, "unreached", "explore log: never offered")
    local done = log.explored()
    check(done["1,1"], true, "explore log: ours is explored")
    check(done["3,3"], nil, "explore log: an offer alone is not")
    log.failed({ unit = 0x1C, move = { x = 4, y = 4 } }, 3)
    by = {}
    for _, e in ipairs(log.summary()) do by[e.x] = e end
    check(by[4].status, "failed", "explore log: tried, and the harness could not drive it")
    check(by[4].tried, 0x1C, "explore log: by whom")
end

-- test_explore_log_dates_a_closing (#741): a tile lost is dated by the enemy phase it went in,
-- what a retry remembers as its deadline: the closer's own phase and class when an enemy act
-- took it, else the phase before the first player phase that no longer listed it.
do
    local log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "visit" }, { x = 2, y = 2, kind = "chest" },
               { x = 3, y = 3, kind = "visit" } }, 1)
    log.closedBy(2, 2, 0x82, 0x6B, 4, 0x0D)
    log.open({ { x = 3, y = 3, kind = "visit" } }, 6)
    log.visited({ unit = 0x01, move = { x = 3, y = 3 } }, 6)
    local by = {}
    for _, e in ipairs(log.summary()) do by[e.x] = e end
    check(by[2].closed_phase, 4, "closing: the closer's enemy phase")
    check(by[2].closer_class, 0x0D, "closing: the closer's class")
    check(by[1].closed_phase, 5, "closing seen gone on turn 6: enemy phase 5")
    check(by[1].closer_class, nil, "closing: no closer seen, no class")
    check(by[3].closed_phase, nil, "ours: no closing")
end

-- test_explore_log_lists_the_looted (#767): a chest another side emptied and kept the item of
-- is listed with its closer's character and that item until a drop from that closer gives the
-- item back; a village's pillage (no item) and our own chest are not.
do
    local log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "chest" }, { x = 2, y = 2, kind = "chest" },
               { x = 3, y = 3, kind = "visit" }, { x = 4, y = 4, kind = "chest" } }, 1)
    log.closedBy(1, 1, 0x64, 0x6C, 3, 0x0D)
    log.closedBy(2, 2, 0x65, 0x6D, 3, 0x0D)
    log.closedBy(3, 3, 0x66, nil, 3, 0x0D)
    log.visited({ unit = 0x01, move = { x = 4, y = 4 } }, 2)
    log.open({}, 4)   -- the next player phase: the tiles gone are in sight
    local l = log.looted()
    check(#l, 2, "looted: both looted chests")
    check(l[1] and (l[1].x .. "," .. l[1].y .. " " .. l[1].charId .. " " .. l[1].item),
          "1,1 100 108", "looted: the chest, its closer and the item")
    log.dropped({ from = 0x65, to = 0x01, item = 0x6D })
    l = log.looted()
    check(#l == 1 and l[1].x, 1, "looted: a chest won back is no longer listed")
    -- one drop wins back one chest: a thief that emptied two chests of the same item gives
    -- back one of them per drop (#804 review)
    log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "chest" }, { x = 2, y = 2, kind = "chest" } }, 1)
    log.closedBy(1, 1, 0x64, 0x6C, 3, 0x0D)
    log.closedBy(2, 2, 0x64, 0x6C, 4, 0x0D)
    log.open({}, 5)
    log.dropped({ from = 0x64, to = 0x01, item = 0x6C })
    l = log.looted()
    check(#l == 1 and (l[1].x .. "," .. l[1].y), "2,2", "looted: one drop, one chest back")
    check(#log.missing(), 1, "looted: and the other is still missing from the clean clear")
end

-- test_explore_log_decisions_read_what_a_player_saw: a chest emptied in fog is no loss and no
-- looter to a decision (lost(), looted()) until its tile stands in sight, and its thief is known
-- only when seen taking it; summary() and missing() keep the game's truth for the grade.
do
    local function chest() return { { x = 1, y = 1, kind = "chest" } } end
    local log = Botrun.exploreLog()
    log.open(chest(), 1, nil, {})
    log.closedBy(1, 1, 0x64, 0x6C, 3, 0x0D, 0x83, false)
    log.open({}, 4, nil, { ["1,1"] = true })
    check(next(log.lost()), nil, "fog: a chest emptied unseen is no loss to a decision")
    check(#log.looted(), 0, "fog: nor a looter")
    check(log.summary()[1].status, "closed", "fog: the grade still has it closed")
    check(#log.missing(), 1, "fog: and missing")
    log.open({}, 5, nil, {})
    check(log.lost()["1,1"], "chest", "fog: the tile in sight is known lost")
    check(#log.looted(), 0, "fog: its thief was never seen")
    log = Botrun.exploreLog()
    log.open(chest(), 1, nil, {})
    log.closedBy(1, 1, 0x64, 0x6C, 3, 0x0D, 0x83, true)
    log.open({}, 4, nil, {})
    local l = log.looted()
    check(#l == 1 and l[1].unitId, 0x83, "fog: a thief seen taking it is a looter, by its unit")
end

-- test_closedBy_seen_is_known_at_once: an act a player watched is known from the next player
-- phase on, with no open() between; a gold chest it took no item from is noLoot()
do
    local log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "chest" }, { x = 2, y = 2, kind = "chest" } }, 1, nil, {})
    log.closedBy(1, 1, 0x64, 0x6C, 3, 0x0D, 0x83, true)
    log.closedBy(2, 2, 0x64, nil, 3, 0x0D, 0x83, true)
    check(log.lost()["1,1"], "chest", "closedBy seen: lost with no open() between")
    check(#log.looted() .. " " .. tostring(log.noLoot()["2,2"]) .. " " .. tostring(log.noLoot()["1,1"]),
          "1 true nil", "closedBy seen: the item chest is looted, the gold one noLoot")
end

-- test_hidden_tiles: a tile closed in fog is hidden() until its tile stands in sight
do
    local log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "chest" } }, 1, function() return { [7] = true } end, {})
    log.closedBy(1, 1, 0x64, 0x6C, 3, 0x0D, 0x83, false)
    log.open({}, 4, nil, { ["1,1"] = true })
    local h = log.hidden()
    check(#h == 1 and h[1].kind .. " " .. tostring(h[1].users[7]), "chest true", "hidden: closed in fog, takers kept")
    log.open({}, 5, nil, {})
    check(#log.hidden(), 0, "hidden: none once its tile is in sight")
end

-- test_explore_left_open: a tile still open at the last player phase that a unit could use
-- (the game's own check, read then) and that was never explored is a bot fault; one nobody
-- could use any more (a chest with no opener left, a village destroyed) is not.
do
    local log = Botrun.exploreLog()
    local tiles = { { x = 3, y = 3, kind = "chest" }, { x = 4, y = 4, kind = "chest" },
                    { x = 5, y = 5, kind = "visit" } }
    log.open(tiles, 1, function(t) return true end)
    log.offered({ { x = 3, y = 3, die = 0.4 } })
    log.visited({ unit = 0x01, move = { x = 5, y = 5 } }, 1)
    log.open(tiles, 2, function(t) return t.x == 3 end)
    local left = log.leftOpen()
    check(#left, 1, "left open: only the tile a unit could still use")
    check(left[1] and (left[1].x .. "," .. left[1].y), "3,3", "left open: which")
    check(left[1] and left[1].kind, "left_open", "left open: the fault's kind")
    check(left[1] and left[1].tile, "chest", "left open: the tile's kind")
    check(left[1] and left[1].offers, 1, "left open: how often it was offered")
end

-- test_a_won_run_records_left_open_tiles: the rout is won in two blows while a village the
-- unit could visit stands far off; the record's bot_faults names it.
do
    local g = fakeGame { units = rout(), explorable = { { x = 9, y = 9, kind = "visit" } } }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "won", "left open: the run is won")
    local f = r.bot_faults and r.bot_faults[1]
    check(f and f.kind, "left_open", "left open: a bot fault")
    check(f and (f.x .. "," .. f.y), "9,9", "left open: the village")
end

-- test_full_bag_answers_are_recorded: the harness's full-bag answers land in the record with
-- the turn they came on.
do
    local g = fakeGame { units = rout() }
    local given = { { charId = 1, item = 0x6C, sent = 0x6C, discard = false, why = "w" } }
    g.api.bag = function() local b = given; given = {}; return b end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(#r.bag, 1, "bag: one answer recorded")
    check(r.bag[1].sent, 0x6C, "bag: what went")
    check(r.bag[1].turn, 1, "bag: on its turn")
end

-- test_two_turn_rout_ends_won: A strikes E for 5 a turn; E has 10 HP.
do
    local g = fakeGame { units = rout() }
    local ok, why = Botrun.run(g.api)
    check(ok, true, "a won run is a finished run")
    local r = recordOf(g)
    check(r.outcome, "won", "the rout is won")
    check(r.turns, 2, "on turn 2")
    check(r.clean, nil, "with no owed list the clear is not judged")
    check(r.kills["1"], 1, "A's kill is counted")
    check(type(r.kills_enemy_phase), "table", "the enemy phase kills are tallied apart")
    check(next(r.kills_enemy_phase or {}), nil, "a player phase kill is no enemy phase kill")
    check(r.deployed[1], 1, "A was deployed")
    check(r.seed, 7, "the seed is recorded")
    check(g.seeded, 7, "and handed to the game")
    check(r.frames > 0, true, "frames are reported")
end

-- test_leader_death_ends_lost: the enemy phase kills A and the game-over screen comes up.
do
    local g = fakeGame {
        hit = 1,
        units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 30) },
        enemy = function(g, find)
            local a = find(0x01)
            a.hp, a.dead, a.onField = 0, true, false
            g.over = true
            return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81 } }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "lost", "game over is a loss")
    check(#r.deaths, 1, "the death is recorded")
    check(r.deaths[1].charId, 1, "it is A's")
    check(r.deaths[1].killer, 0x81, "with its killer")
    check(r.deaths[1].phase, "enemy", "in the enemy phase")
    check(r.deaths[1].turn, 1, "on turn 1")
    check(r.clean, false, "nobody calls that clean")
end

-- test_repeated_board_is_stuck: the enemy is out of every reach and the bot cannot move
-- (reach 0), so turn 2 begins on turn 1's board.
do
    local g = fakeGame { move = 0,
        units = standoff() }
    local ok = Botrun.run(g.api)
    check(ok, true, "stuck is a finished run, not a crash")
    local r = recordOf(g)
    check(r.outcome, "stuck", "a repeated board ends the run")
    check(r.turns, 2, "at the first repeat")
    local said = {}
    for _, l in ipairs(g.logs) do
        if l:find("^stuck: ") then said[#said + 1] = l end
    end
    check(#said > 0 and said[1]:find("objective rout", 1, true) ~= nil, true,
          "a stuck run logs why the bot held, objective first")
    local blue = false
    for _, l in ipairs(said) do
        if l:find("blue char", 1, true) and l:find("wait 1 allowed 1", 1, true) then blue = true end
    end
    check(blue, true, "each blue unit's wait tiles and what the gate allows")
end

-- test_survive_map_waiting_is_not_stuck: the same board, but the turns left fall each phase.
do
    local g = fakeGame { move = 0, kind = "survive", turnsLeft = 3,
        units = standoff() }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "won", "holding until the turns run out wins")
    check(r.turns, 3, "after three phases")
end

-- An action the harness cannot perform is a crash, never a hang.
do
    local g = fakeGame { units = rout() }
    g.api.act = function() return false end
    local ok = Botrun.run(g.api)
    check(ok, false, "a controller fault is not a finished run")
    check(recordOf(g).outcome, "crashed", "it is recorded as crashed")
end

-- A move the game halted on a unit the fog hid (FE8's ambush: api.act says "trapped") is no
-- crash: the unit's turn is over one step short, the trace says where it stopped, and the run
-- plays on.
do
    local g = fakeGame { units = rout() }
    local act, trapped = g.api.act, 0
    g.api.act = function(a)
        if trapped == 0 then
            trapped = trapped + 1
            for _, u in ipairs(g.units) do
                if u.id == a.unitId then u.acted = true end
            end
            return "trapped"
        end
        return act(a)
    end
    local events = {}
    g.api.trace = function(ev) events[#events + 1] = ev end
    Botrun.run(g.api)
    check(trapped, 1, "trapped: one move was halted")
    check(recordOf(g).outcome ~= "crashed", true, "trapped: the run is no crash")
    local said
    for _, e in ipairs(events) do
        if e.t == "act" and e.trapped then said = e end
    end
    check(said ~= nil, true, "trapped: the trace marks the act")
    check(said and said.to and said.from and said.to.x == said.from.x and said.to.y == said.from.y,
          true, "trapped: and says it ended where the unit stopped, not where it was sent")
end

-- An action that leaves its unit able to act would be asked for again forever.
do
    local g = fakeGame { units = rout() }
    g.api.act = function() return true end
    Botrun.run(g.api)
    check(recordOf(g).outcome, "crashed", "a no-op action ends the run")
end

-- An enemy phase that never hands control back is a crash.
do
    local g = fakeGame { move = 0,
        units = standoff() }
    g.api.endPhase = function() return nil, {} end
    Botrun.run(g.api)
    check(recordOf(g).outcome, "crashed", "a wedged enemy phase is recorded as crashed")
end

-- test_the_record_says_whether_its_environment_held (#510 step 9 plan, T008): `env_status` is
-- "clean", or the fault that makes the record unreadable and whether it came after play began
-- (outcome_dependent: dropping such a run could bias what the rest say); `instrument` is the
-- bot and suite version the harness ran it under.
do
    local g = fakeGame { units = rout() }
    g.api.info.instrument = "0123456789ab+v1"
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.env_status, "clean", "a won run on a sound harness: clean")
    check(r.instrument, "0123456789ab+v1", "the record names its instrument")
end
do
    local g = fakeGame { units = rout() }
    g.api.act = function() return false end
    Botrun.run(g.api)
    local e = recordOf(g).env_status
    check(type(e) == "table" and e.fault, "crash", "a controller fault: a crash")
    check(type(e) == "table" and e.outcome_dependent, true, "after play began: outcome-dependent")
end
do
    local g = fakeGame { units = rout() }
    g.api.sight = function() error("sight: the symbol table is stale") end
    Botrun.run(g.api)
    local e = recordOf(g).env_status
    check(type(e) == "table" and e.fault, "crash", "a crash before the first board: a crash")
    check(type(e) == "table" and e.outcome_dependent, false, "before play: not outcome-dependent")
end
do
    local g = fakeGame { move = 0, units = standoff() }
    g.api.endPhase = function() return nil, {} end
    Botrun.run(g.api)
    local e = recordOf(g).env_status
    check(type(e) == "table" and e.fault, "timeout", "an enemy phase that never returns: a timeout")
    check(type(e) == "table" and e.outcome_dependent, true, "a timeout in play: outcome-dependent")
end
-- A claim kind the bot has no behaviour for is reported, never dropped.
do
    local g = fakeGame { claims = { { id = "t1", kind = "threat" } }, units = rout() }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.claims_unplayed[1], "t1", "the unplayed claim is in the record")
    check(#r.claims_played, 0, "and not among the played")
end

-- One sight for the run, refreshed at every phase and after every action.
do
    local g = fakeGame { units = rout() }
    Botrun.run(g.api)
    check(g.sights, 1, "the sight is built once per run")
    check(g.phases, 2, "given a fresh phase (and cache) at each of the two player phases")
    check(g.refreshes >= 4, true, "and refreshed after each action too")
end

-- A Lua error anywhere in the run -- a sight call that never returned -- is a crash, and the
-- record is still emitted.
do
    local g = fakeGame { units = rout() }
    local sight = g.api.sight
    g.api.sight = function()
        local s = sight()
        s.attack = function() error("sight: call 0x08001000 did not return in 600 frames") end
        return s
    end
    local ok = Botrun.run(g.api)
    check(ok, false, "a Lua error is not a finished run")
    local r = recordOf(g)
    check(r.outcome, "crashed", "it is recorded as crashed")
end

-- A decision that runs past M.DECISION_FRAMES of game code ends the attempt `timeout`, with
-- the turn, the frames and the limit in its record (ADR 0411): vanilla Ch15 (Eirika)'s first
-- decision ran 8.4 million frames and was stopped by hand. The watch is asked before each
-- game call (sight.watch); a decision within the budget plays on and is the record's slowest.
do
    local watched   -- the last watch the bot set on the sight (nil once it unset it)
    local function run(perCall)
        local g = fakeGame { units = rout() }
        local sight = g.api.sight
        g.api.sight = function()
            local s = sight()
            local watch
            s.watch = function(fn) watch = fn; watched = fn end
            local attack = s.attack
            -- each attack read "runs" perCall frames of game code, the watch asked first
            s.attack = function(...)
                for _ = 1, 4 do
                    if watch then watch() end
                    g.frame = g.frame + perCall
                end
                return attack(...)
            end
            return s
        end
        local ok = Botrun.run(g.api)
        return ok, recordOf(g)
    end
    local ok, r = run(Botrun.DECISION_FRAMES)
    check(ok, false, "timeout: a decision over its budget is not a finished run")
    check(r.outcome, "timeout", "timeout: it is its own outcome")
    check(r.timeout and r.timeout.turn, 1, "timeout: the record names the turn")
    check(r.timeout and r.timeout.limit, Botrun.DECISION_FRAMES, "timeout: and the limit")
    check(r.timeout and r.timeout.frames > Botrun.DECISION_FRAMES, true,
          "timeout: and the frames the decision had run")
    check(type(r.env_status) == "table" and r.env_status.fault, "timeout",
          "timeout: no game result, so the environment is not clean")
    check(r.why:find("frames of game code", 1, true) ~= nil, true, "timeout: the why says so")
    check(watched, nil, "timeout: the watch is off the sight however the decision ended")
    ok, r = run(1000)
    check(r.outcome, "won", "timeout: a decision within the budget plays on")
    check(r.timeout, nil, "timeout: and records none")
    check(r.plans.slowest.frames >= 4000 and r.plans.slowest.turn ~= nil, true,
          "timeout: the record keeps the slowest decision's frames and turn")
end

-- #642 review (PR #643, findings 7, 8): PT_SHADOW's plan is a diagnostic, judged and never
-- played. Its frames are not the decision's: a shadow that alone runs past M.DECISION_FRAMES
-- never times the attempt out, and the decision's reported frames (plans.slowest, the
-- "decided" trace) leave it out. Before, the watch counted it while it ran, and the reports
-- never took it off.
do
    local Planner = dofile(here .. "planner.lua")
    local g = fakeGame { units = rout() }
    local watch
    local sight = g.api.sight
    g.api.sight = function()
        local s = sight()
        s.watch = function(fn) watch = fn end
        return s
    end
    -- `n` frames of game code, the watch asked before each thousand
    local function spend(n)
        for _ = 1, n // 1000 do
            if watch then watch() end
            g.frame = g.frame + 1000
        end
    end
    local decided = {}
    g.api.trace = function(ev) if ev.t == "decided" then decided[#decided + 1] = ev.frames end end
    g.api.shadow = "off"
    g.api.Planner = {
        surprise = Planner.surprise, key = Planner.key, keysOf = Planner.keysOf,
        WEIGHTS = Planner.WEIGHTS,
        plan = function(_, board, _, _, opts)
            spend(opts.usePrice == "off" and Botrun.DECISION_FRAMES + 1000 or 1000)
            for _, u in ipairs(board.units) do
                if u.id == 0x01 and u.onField and not u.acted then
                    local acts = { { unit = 0x01, unitId = 0x01, act = "attack", target = 0x81,
                                     targetId = 0x81, move = { x = 0, y = 0 } } }
                    return acts[1], { acts = acts, expect = { { hp = 20 } },
                                      enemies = { [0x81] = true } }, { phases = 1, averaged = 0 }
                end
            end
            return nil, nil, { phases = 0, averaged = 0 }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "won", "#642: a shadow plan over the frame budget never times the attempt out")
    check(r.plans.slowest.frames < 100000, true, "#642: the slowest decision leaves the shadow's frames out")
    local most = 0
    for _, f in ipairs(decided) do most = math.max(most, f) end
    check(#decided > 0 and most < 100000, true, "#642: and so does each decision's trace")
end

-- PT_LEAKGUARD: a run whose sandboxes leaked plays on to its game result, then fails with
-- every leak in its record and what the game ended as in its why; the log is asked once.
do
    local g = fakeGame { units = rout() }
    local asked = 0
    g.api.leaks = function()
        asked = asked + 1
        return { "sandbox leak: the unit struct at 0x02030200, word +0x40", "sandbox leak: the trap pool" }
    end
    local ok = Botrun.run(g.api)
    check(ok, false, "a run that leaked is not a finished run")
    local r = recordOf(g)
    check(r.outcome, "crashed", "it is recorded as crashed")
    check(r.leaks and #r.leaks, 2, "every leak is in the record")
    check(r.why:find("^2 sandbox leak%(s%) %(the record's leaks%); the game ended won") ~= nil,
          true, "its why says what the game ended as: " .. tostring(r.why))
    check(asked, 1, "the log is asked once, at the attempt's end")
    g = fakeGame { units = rout() }
    g.api.leaks = function() return {} end
    Botrun.run(g.api)
    check(recordOf(g).outcome, "won", "an empty log changes nothing")
    check(recordOf(g).leaks, nil, "and leaves no leaks in the record")

    -- PT_STRIKECHECK: a strike-memo mismatch is not a leak and not a crash: the game's result
    -- stays, the lines are the record's strikeChecks, the record is not clean and the run fails
    g = fakeGame { units = rout() }
    local askedChecks = 0
    g.api.strikeChecks = function()
        askedChecks = askedChecks + 1
        return { "strike memo: enemy 129 striking 1 at 0,0 (slot 0) read differently" }
    end
    g.api.leaks = function() return {} end
    ok = Botrun.run(g.api)
    check(ok, false, "a run with a strike-memo mismatch is not a finished run")
    r = recordOf(g)
    check(r.outcome, "won", "the game's result stands")
    check(r.strikeChecks and #r.strikeChecks, 1, "the lines are in the record's strikeChecks")
    check(r.leaks, nil, "and none is a leak")
    check(r.why:find("^1 strike%-memo mismatch%(es%) %(the record's strikeChecks%); the game ended won") ~= nil,
          true, "its why says what the game ended as: " .. tostring(r.why))
    check(type(r.env_status) == "table" and r.env_status.fault, "strike_memo", "the record is not clean")
    check(askedChecks, 1, "the log is asked once, at the attempt's end")
    g = fakeGame { units = rout() }
    g.api.strikeChecks = function() return {} end
    check(Botrun.run(g.api), true, "an empty log changes nothing")
    check(recordOf(g).strikeChecks, nil, "and leaves no strikeChecks in the record")

    -- a leak from finish's own reads (the party read at the end) is this attempt's, and a
    -- fault play() named (a wedged enemy phase: "timeout") is kept beside the leaks
    g = fakeGame { move = 0, units = standoff() }
    g.api.endPhase = function() return nil, {} end
    local order = {}
    g.api.party = function() order[#order + 1] = "party" return {} end
    g.api.leaks = function() order[#order + 1] = "leaks" return { "sandbox leak: at the end" } end
    Botrun.run(g.api)
    r = recordOf(g)
    check(order[#order], "leaks", "the log is taken after finish's own reads (the party's)")
    check(type(r.env_status) == "table" and r.env_status.fault, "timeout",
          "play()'s fault is kept with the leaks")
end

-- A repeated board with a turn event still to fire waits for it instead of ending stuck.
do
    local g = fakeGame { move = 0, eventTurn = 4,
        units = standoff() }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "stuck", "still stuck once the event's turn has passed with nothing changed")
    -- a turn event fires at the phase change, so turn 4's board already shows what it did
    check(r.turns, 4, "but only once turn 4's event has had its turn, not at the first repeat (2)")
    check(g.eventAsks, 2, "the game's turn-event check is asked at the repeat and after the event")
end

-- A skirmish fires no turn event (RunPhaseSwitchEvents returns at once), so the story map's list,
-- which offers an event on every turn, must not hold the stuck rules off: the try ends `stuck`
-- and the campaign stop reloads it. The same board in a chapter keeps waiting for the event.
do
    local g = fakeGame { move = 0, eventEveryTurn = true, units = standoff() }
    g.api.info.skirmish = true
    local _, _, r = Botrun.run(g.api)   -- a skirmish writes no BOTRUN line: campaign.lua's record
    check(r.outcome, "stuck", "a skirmish whose board repeats ends stuck, whatever the map's events list")
    check(r.turns, 2, "at the first repeat, not turn 999")
    check(g.eventAsks, nil, "no turn event is asked for in a skirmish")
end

-- A remembered reinforcement arrival is part of what decide reads: the turns to it change the
-- hash. Only a turn's arrival holds the march, never one the play brought (#741, #765).
do
    local function seen(turns, extra)
        local arrivals = {}
        for _, t in ipairs(turns) do arrivals[#arrivals + 1] = { charId = 0x80 + t, classId = 1, turn = t } end
        for _, a in ipairs(extra or {}) do arrivals[#arrivals + 1] = a end
        return { arrivals = arrivals }
    end
    check(Bot.nextArrival(Fakeline.memory(seen({ 3, 6 }), seen({ 5 })), 2), 1,
          "turn 3 is the next arrival after turn 2")
    check(Bot.nextArrival(Fakeline.memory(seen({ 3 })), 3), nil, "none left after the last")
    check(Bot.nextArrival(Fakeline.memory(seen({}, {
        { charId = 0x30, classId = 1, turn = 3, by = { act = "door", x = 1, y = 1 } },
        { charId = 0x31, classId = 1, turn = 4, timed = false } })), 2), nil,
          "an arrival the play brought holds nothing")
    local mem = Fakeline.memory(seen({ 5 }))
    local turn2 = Botrun.boardHash(Bot, { turn = 2, units = {} }, nil, mem)
    local turn3 = Botrun.boardHash(Bot, { turn = 3, units = {} }, nil, mem)
    check(turn2 ~= turn3, true, "the same board, a turn nearer an arrival, hashes differently")
end

-- An enemy phase that ends the game still carries the deaths the watcher missed.
do
    local g = fakeGame {
        hit = 1,
        units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 1, 1, 20),
                  unit(0x81, 0, "red", 5, 5, 30) },
        enemy = function(g, find)
            for _, id in ipairs({ 0x01, 0x02 }) do
                local a = find(id)
                a.hp, a.dead, a.onField = 0, true, false
            end
            g.over = true
            return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81 } }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "lost", "game over is a loss")
    check(#r.deaths, 2, "the watched death and the one it missed are both recorded")
end

-- test_a_kept_plan_is_played_without_replanning: the planner plans A's and C's waits at
-- once; A's goes as expected, so C's is played from the same plan, and only the played-out
-- plan asks for a new one (which finds no one left to act).
do
    local Planner = dofile(here .. "planner.lua")
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 5, 20),
                                   unit(0x81, 0, "red", 9, 9, 10) } }
    local asked = 0
    g.api.Planner = {
        surprise = Planner.surprise,
        plan = function(_, board, _, _, opts)
            asked = asked + 1
            if opts and opts.stalled then g.stalledAsk = asked end
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then
                    return nil, nil, { phases = 3, averaged = 0 }
                end
            end
            if board.turn > 1 then return nil, nil, { phases = 3, averaged = 1 } end
            local acts = { { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 1, y = 0 } },
                           { unit = 0x02, unitId = 0x02, act = "wait", move = { x = 1, y = 5 } } }
            return acts[1], { acts = acts, expect = { { hp = 20 }, { hp = 20 } },
                              enemies = { [0x81] = true } }, { phases = 3, averaged = 1 }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.plans.kept, 1, "C's wait is played from A's plan")
    check(r.plans.phases, 12, "the judged enemy phases of every call, a nil plan's too, summed")
    -- the stub's calls: turn 1's plan (1) and its played-out ask (0), turn 2's (1), turn 3's
    -- stalled ask (1)
    check(r.plans.averaged, 3, "the uncertain kills past the bound in every plan judged, "
          .. "a nil call's too, summed: never silent")
    check(asked, r.plans.made, "every plan asked for is counted")
    check(asked, 4, "turn 1: the plan and the played-out ask; turn 2: one ask; turn 3 repeats "
          .. "turn 2's board: one stalled ask; turn 4 repeats it again: stuck")
    check(r.board_repeats, 1, "the first repeat is a board repeat, not stuck (R-9)")
    check(r.stalls, nil, "the old name is gone")
    check(r.anomalies[1] and r.anomalies[1].kind, "stall_abort", "stuck is a stall abort")
    check(g.stalledAsk, 4, "the stalled ask is told it is stalled")
    check(r.outcome, "stuck", "a board that comes round again after a stall is stuck")
end

-- test_a_replan_is_handed_the_rest_of_the_plan: the planner plans A's, B's and C's waits; the
-- board is off after A's (a surprise), so the next ask carries B's and C's keys, in order, for
-- the planner to judge again (opts.rest). A fresh ask, one no plan was playing for, has none.
do
    local Planner = dofile(here .. "planner.lua")
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 5, 20),
                                   unit(0x03, 2, "blue", 0, 7, 20),
                                   unit(0x81, 0, "red", 9, 9, 10) } }
    local rests = {}
    g.api.Planner = {
        key = Planner.key,
        surprise = function(_, k) return k == 1 and "a blow missed" or nil end,
        plan = function(_, board, _, _, opts)
            rests[#rests + 1] = opts and opts.rest and table.concat(opts.rest, " ") or "none"
            if #rests > 1 or board.turn > 1 then return nil, nil, { phases = 0, averaged = 0 } end
            local acts = { { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 1, y = 0 } },
                           { unit = 0x02, unitId = 0x02, act = "wait", move = { x = 1, y = 5 } },
                           { unit = 0x03, unitId = 0x03, act = "wait", move = { x = 1, y = 7 } } }
            return acts[1], { acts = acts, expect = { { hp = 20 }, { hp = 20 }, { hp = 20 } },
                              enemies = { [0x81] = true } }, { phases = 0, averaged = 0 }
        end,
    }
    Botrun.run(g.api)
    check(rests[1], "none", "rest: a fresh plan is handed no plan in hand")
    check(rests[2], "2>wait@1,5>nil 3>wait@1,7>nil",
          "rest: the replan is handed the acts not yet played, in order")
end

-- test_trace_tells_the_run: every act with the game's battle record, both phases, an arrival,
-- and the BOTRUN record last.
do
    local g = fakeGame {
        units = rout(),
        enemy = function(g)
            if g.turn == 1 then
                g.units[#g.units + 1] = unit(0x82, 1, "red", 9, 9, 10)   -- arrives in its phase
            end
            return {}
        end,
    }
    local evs, battle = {}, { actor = { charId = 1 }, target = { charId = 0x81 },
                              hits = { { by = "actor", dmg = 5 } } }
    g.api.trace = function(ev) evs[#evs + 1] = Json.decode(Json.encode(ev)) end
    g.api.battle = function() return battle end
    local endPhase = g.api.endPhase
    g.api.endPhase = function()
        local phase, deaths = endPhase()
        return phase, deaths, { { id = 0x81, charId = 0x81, from = { x = 1, y = 0 },
                                  to = { x = 1, y = 0 }, hp = 5, battles = {} } }
    end
    Botrun.run(g.api)
    local kinds = {}
    for _, e in ipairs(evs) do kinds[#kinds + 1] = e.t end
    kinds = table.concat(kinds, ",")
    check(evs[1].t, "start", "the trace opens with the run's info")
    check(evs[1].info.seed, 7, "which names the seed")
    check(evs[#evs].t, "end", "and closes with the record")
    check(evs[#evs].record.outcome, "won", "the record, whole")
    local acts, strikes, enemyActs, arrive, phases = 0, 0, 0, nil, 0
    for _, e in ipairs(evs) do
        if e.t == "act" and e.phase == "player" then
            acts = acts + 1
            if acts == 1 then
                check(e.from.x .. "," .. e.from.y, "0,0", "an act names where it moved from")
            end
            if e.act == "attack" then
                strikes = strikes + 1
                check(e.battles[1] and e.battles[1].hits[1].dmg, 5, "a strike carries the game's battle")
            else
                check(#e.battles, 0, "a move carries none")
            end
        end
        if e.t == "act" and e.phase == "enemy" then enemyActs = enemyActs + 1 end
        if e.t == "event" and e.kind == "arrive" then arrive = e end
        if e.t == "phase" then phases = phases + 1 end
        check(e.turn ~= nil, true, "every event names its turn: " .. e.t)
    end
    check(strikes >= 2, true, "both strikes on the first enemy are traced")
    check(enemyActs >= 1, true, "the enemy phase's acts are traced")
    check(arrive and arrive.id, 0x82, "the arrival is an event")
    check(phases >= 3, true, "each phase opens with a snapshot")
    check(kinds:find("plan", 1, true) ~= nil, true, "decisions are traced")
end

-- test_arrivals_seen_lists_only_what_the_screen_showed (ADR 0386, T060): a reinforcement's
-- arrival turn and tile are in the record only when it came up on screen; one under fog is not.
do
    local g = fakeGame {
        units = rout(),
        enemy = function(g)
            if g.turn == 1 then
                g.units[#g.units + 1] = unit(0x82, 1, "red", 9, 9, 10)
                local hid = unit(0x83, 2, "red", 9, 8, 10)
                hid.fogged = true
                g.units[#g.units + 1] = hid
                g.units[#g.units + 1] = unit(0x84, 3, "red", 8, 8, 10)
            end
            return {}
        end,
    }
    -- 0x84 lands in enemy phase 1 and acts there
    local endPhase = g.api.endPhase
    g.api.endPhase = function()
        local phase, deaths = endPhase()
        local acts = {}
        if g.turn == 2 then acts = { { id = 0x84, charId = 0x84, battles = {} } } end
        return phase, deaths, acts
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(#r.arrivals_seen, 2, "two arrivals were on screen, the fogged one is not listed")
    local a, b = r.arrivals_seen[1] or {}, r.arrivals_seen[2] or {}
    if a.charId == 0x84 then a, b = b, a end
    check(a.charId, 0x82, "the seen arrival")
    check(a.turn, 2, "the player phase whose board first showed it")
    check(a.x .. "," .. a.y, "9,9", "and its tile")
    check(b.turn, 1, "one that acted in the enemy phase it landed in: that phase's turn")
end

-- test_an_arrival_our_act_loaded_names_the_act (#741): a unit that first stands on the board
-- right after our Visit is that act's effect (`by`: the act and its tile); one a turn event
-- loads at the phase's start is a turn's, with no `by`. A retry holds the march only for those.
-- The bot's first act is made a Visit where it ends (the fake prices no village): the record
-- reads the act the run made, whatever chose it.
do
    local g = fakeGame {
        units = standoff(),
        enemy = function(g)
            if g.turn == 1 then g.units[#g.units + 1] = unit(0x86, 4, "red", 9, 7, 10) end
            return {}
        end,
    }
    local act, first = g.api.act, true
    g.api.act = function(a)
        local visit = first
        first = false
        if visit then a.act = "visit" end
        local done = act(a)
        if visit then g.units[#g.units + 1] = unit(0x85, 3, "red", 8, 9, 10) end
        return done
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    local byChar = {}
    for _, a in ipairs(r.arrivals_seen) do byChar[a.charId] = a end
    local v = byChar[0x85] or {}
    check(v.by and v.by.act, "visit", "loaded by our visit: the act")
    check(v.by and (v.by.x .. "," .. v.by.y), "3,0", "and its tile")
    check(byChar[0x86] ~= nil, true, "the turn's arrival is seen")
    check((byChar[0x86] or {}).by, nil, "a turn event's arrival names no act")
end

-- test_a_blue_unit_our_act_loaded_is_remembered (#849): a blue unit that first stands on the
-- board right after our Visit is listed in joins_seen with the act, its tile and its struct as the
-- sight reads it (unitWords); a blue a turn event brings (no act of the army's) is not, nor is any red.
do
    local g = fakeGame {
        units = standoff(),
        enemy = function(g)
            if g.turn == 1 then g.units[#g.units + 1] = unit(0x07, 7, "blue", 0, 9, 10) end
            return {}
        end,
    }
    local sight = g.api.sight
    g.api.sight = function()
        local s = sight()
        s.unitWords = function(addr) return { addr, 7 } end
        return s
    end
    local act, first = g.api.act, true
    g.api.act = function(a)
        local visit = first
        first = false
        if visit then a.act = "visit" end
        local done = act(a)
        if visit then
            local e = unit(0x18, 6, "blue", 3, 1, 10)
            e.addr, e.classId = 0x0202BE4C, 0x2B
            g.units[#g.units + 1] = e
        end
        return done
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(#r.joins_seen, 1, "joins: only the blue our act loaded is listed")
    local j = r.joins_seen[1] or {}
    check(j.charId, 0x18, "joins: the unit")
    check(j.by and (j.by.act .. "@" .. j.by.x .. "," .. j.by.y), "visit@3,0", "joins: the act and its tile")
    check(j.x .. "," .. j.y, "3,1", "joins: where it stood")
    check(j.classId, 0x2B, "joins: its class")
    check(j.words and j.words[1], 0x0202BE4C, "joins: its struct, read off its own address")
end

-- test_a_blue_unit_back_or_scripted_is_no_join (#849, PR 858 review): right after our turn-2
-- Visit three blues stand: 0x18 the Visit loaded (listed), 0x19 a turn event loads on that board
-- turn (sight.scriptedUnits: a turn's, not the Visit's), and 0x1A, on the field at the start and
-- off it in enemy phase 1 (a unit that comes back is no arrival our act loaded).
do
    local back = unit(0x1A, 9, "blue", 0, 5, 10)
    local units = standoff()
    units[#units + 1] = back
    local g = fakeGame {
        units = units,
        enemy = function(g)
            if g.turn == 1 then back.onField = false end
            return {}
        end,
    }
    local sight = g.api.sight
    g.api.sight = function()
        local s = sight()
        s.scriptedUnits = function() return { arrivals = { { charId = 0x19, boardTurn = 2 } }, removals = {} } end
        return s
    end
    local act, done2 = g.api.act, false
    g.api.act = function(a)
        local visit = g.turn == 2 and not done2
        if visit then a.act, done2 = "visit", true end
        local done = act(a)
        if visit then
            g.units[#g.units + 1] = unit(0x18, 6, "blue", 3, 1, 10)
            g.units[#g.units + 1] = unit(0x19, 7, "blue", 4, 1, 10)
            back.onField = true
        end
        return done
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    local listed = {}
    for _, j in ipairs(r.joins_seen) do listed[#listed + 1] = string.format("%X", j.charId) end
    check(done2, true, "joins: the turn-2 Visit was made")
    check(table.concat(listed, ","), "18", "joins: neither a turn's arrival nor a returning unit is the Visit's")
end

-- M.timedArrival (#741, ADR 0464): an arrival is a turn's only when no act we made loaded it and
-- the chapter's turn events load that character on that board turn; a sight that cannot read
-- the scripts leaves it timed.
do
    local sight = { scriptedUnits = function()
        return { arrivals = { { charId = 0x80, boardTurn = 5 } }, removals = {} } end }
    check(Botrun.timedArrival(sight, nil, 0x80, 5), true, "timed: a turn event loads it then")
    check(Botrun.timedArrival(sight, nil, 0x80, 3), false, "untimed: no turn event then (a thief's door)")
    check(Botrun.timedArrival(sight, nil, 0x1C, 5), false, "untimed: no turn event loads him")
    check(Botrun.timedArrival(sight, { act = "door" }, 0x80, 5), false, "untimed: our act loaded it")
    check(Botrun.timedArrival({}, nil, 0x80, 3), true, "no script read: timed")
end

-- test_enemies_seen_lists_every_red_out_of_fog (ADR 0399): what a retry may remember of the
-- enemy -- every red unit a board showed out of fog, once, by slot and character; a fogged one
-- is not listed until a board shows it.
do
    local g = fakeGame {
        units = rout(),
        enemy = function(g)
            if g.turn == 1 then
                local hid = unit(0x83, 2, "red", 9, 8, 10)
                hid.fogged = true
                g.units[#g.units + 1] = hid
            end
            return {}
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    local seen, red = {}, 0
    for _, e in ipairs(r.enemies_seen) do seen[Bot.memoryKey(e.id, e.charId, e.classId)] = (seen[Bot.memoryKey(e.id, e.charId, e.classId)] or 0) + 1 end
    for _, u in ipairs(rout()) do
        if u.faction == "red" then
            red = red + 1
            check(seen[Bot.memoryKey(u.id, u.charId, u.classId)], 1, "a red in sight is listed once")
        end
    end
    check(red > 0, true, "the board has reds in sight")
    check(seen[Bot.memoryKey(0x83, 2)], nil, "one only ever fogged is not")
end

-- ADR 0449: an arrival is remembered by the turn it came on (the board turn arrivals_seen's
-- boardTurn names), not left as its slot; a red on the field at the start has none; and the
-- sight is told each arrival's turn as the board shows it, fogged or not.
do
    local g = fakeGame {
        units = rout(),
        enemy = function(g)
            if g.turn == 1 then
                g.units[#g.units + 1] = unit(0x82, 1, "red", 9, 9, 10)
                local hid = unit(0x83, 2, "red", 9, 8, 10)
                hid.fogged = true
                g.units[#g.units + 1] = hid
            end
            return {}
        end,
    }
    local told, tiles = {}, {}
    local make = g.api.sight
    g.api.sight = function()
        local s = make()
        s.arrived = function(list)
            for _, e in ipairs(list) do told[e.id], tiles[e.id] = e.turn, e.x and (e.x .. "," .. e.y) end
        end
        return s
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    local byChar = {}
    for _, e in ipairs(r.enemies_seen) do byChar[e.charId] = e end
    check(byChar[0x82].arrival, r.arrivals_seen[1].boardTurn, "an arrival in sight is kept with its turn")
    check(told[0x82], r.arrivals_seen[1].boardTurn, "the sight is told the arrival's turn")
    check(told[0x83], told[0x82], "a fogged arrival is told its turn too")
    check(tiles[0x82], nil, "an arrival is told no placement tile")
    for _, u in ipairs(rout()) do
        if u.faction == "red" then
            check(byChar[u.charId].arrival, nil, "a red on the field at the start has no arrival")
            check(told[u.id], 0, "and the sight is told turn 0")
            check(tiles[u.id], u.x .. "," .. u.y, "and the tile the chapter placed it on (ADR 0529)")
        end
    end
end

-- #713 fix 1 (ADR 0455): every board tells the sight the reds it shows out of the fog, where
-- each stands (its last-seen tile, a ghost's once the fog takes it); a fogged one never.
do
    local g = fakeGame {
        units = rout(),
        enemy = function(g)
            if g.turn == 1 then
                local hid = unit(0x83, 2, "red", 9, 8, 10)
                hid.fogged = true
                g.units[#g.units + 1] = hid
            end
            return {}
        end,
    }
    -- each shown red's arrival is stamped first (M.ghostOf keys the tile by it, s.arrivalOf)
    local shown, stamped, unstamped = {}, {}, 0
    local make = g.api.sight
    g.api.sight = function()
        local s = make()
        s.arrived = function(list) for _, e in ipairs(list) do stamped[e.id] = true end end
        s.sighted = function(list)
            for _, u in ipairs(list) do
                shown[u.id] = u.x .. "," .. u.y
                if not stamped[u.id] then unstamped = unstamped + 1 end
            end
        end
        return s
    end
    Botrun.run(g.api)
    check(unstamped, 0, "sighted: every shown red's arrival was stamped before")
    check(shown[0x83], nil, "sighted: a fogged red is never shown")
    for _, u in ipairs(rout()) do
        if u.faction == "red" then
            check(shown[u.id] ~= nil, true, "sighted: a red in sight is shown with its tile")
        end
    end
end

-- ADR 0449, review of #729. The arrival turn has ONE owner, arrivals_seen's detector (stamp):
-- a slot refilled by the same character and class gets its own turn; a killer that landed in
-- the phase is stored once, arrival-keyed; a board read mid enemy phase gives the same turn as
-- the player phase after it.
do
    local function arrivalGame(extra)
        local g = fakeGame { units = rout(), enemy = function(g, find) return extra(g, find) or {} end }
        local stamps = {}
        local make = g.api.sight
        g.api.sight = function()
            local s = make()
            s.arrived = function(list)
                for _, e in ipairs(list) do stamps[e.id] = stamps[e.id] or {}; table.insert(stamps[e.id], e.turn) end
            end
            return s
        end
        return g, stamps
    end
    -- a dead red's slot refilled by the same character and class between two boards
    local firstRed
    local g, stamps = arrivalGame(function(g)
        if g.turn == 1 then
            for _, u in ipairs(g.units) do
                if u.faction == "red" and not firstRed then firstRed = u end
            end
            local fresh = {}
            for k, v in pairs(firstRed) do fresh[k] = v end
            for i, u in ipairs(g.units) do if u == firstRed then g.units[i] = fresh end end
            g.refilled = { id = firstRed.id, charId = firstRed.charId, faction = "red" }
        end
    end)
    g.api.killed = function()
        if g.refilled and not g.told then g.told = true; return { g.refilled } end
        return {}
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(stamps[firstRed.id][1], 0, "refill: the unit there at the start is turn 0")
    check(stamps[firstRed.id][2], 2, "refill: the same character and class in a killed slot has its own turn")
    local arrivedChars = {}
    for _, a in ipairs(r.arrivals_seen) do arrivedChars[#arrivedChars + 1] = a.charId end
    check(arrivedChars[1], firstRed.charId, "refill: the one detector notes it in arrivals_seen")

    -- an arrival that kills on its landing turn is stored once, arrival-keyed (not slot-keyed first)
    g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 2, 20),
                             unit(0x81, 0, "red", 9, 9, 10) },
                   enemy = function(g, find)
                       if g.turn == 1 and not g.came then
                           g.came = true
                           local W = unit(0x85, 4, "red", 1, 0, 10)
                           W.classId = 0x22
                           g.units[#g.units + 1] = W
                           local u = find(0x01)
                           u.hp, u.dead, u.onField = 0, true, false
                       end
                       return {}
                   end }
    g.api.killed = function()
        if g.turn ~= 2 or g.told then return {} end
        g.told = true
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x85, killerId = 0x85,
                   phase = "enemy" } }
    end
    Botrun.run(g.api)
    r = recordOf(g)
    local n, arrival = 0, nil
    for _, e in ipairs(r.enemies_seen) do
        if e.id == 0x85 then n = n + 1; arrival = e.arrival end
    end
    check(n, 1, "killer arrival: stored once")
    check(arrival, 2, "killer arrival: arrival-keyed")
    local anomalies = 0
    for _, a in ipairs(r.anomalies) do if a.kind == "arrival_unstamped" then anomalies = anomalies + 1 end end
    check(anomalies, 0, "killer arrival: nothing had to be stamped late")

    -- a kill reported late for a slot the previous board already showed dead is no refill
    local deadRed
    g, stamps = arrivalGame(function(g)
        if g.turn == 1 then
            for _, u in ipairs(g.units) do
                if u.faction == "red" and not deadRed then
                    deadRed = u
                    u.hp, u.dead, u.onField = 0, true, false
                end
            end
        elseif g.turn == 2 then
            g.late = { id = deadRed.id, charId = deadRed.charId, faction = "red" }
        end
    end)
    g.api.killed = function()
        if g.late and not g.told then g.told = true; return { g.late } end
        return {}
    end
    Botrun.run(g.api)
    r = recordOf(g)
    check(#r.arrivals_seen, 0, "a late kill report: no arrival")
    check(#(stamps[deadRed.id] or {}), 1, "a late kill report: the slot is stamped once, at the start")
    -- a class read another way keeps its arrival turn, and is no anomaly
    local classy
    g, stamps = arrivalGame(function(g)
        if g.turn == 1 then
            for _, u in ipairs(g.units) do
                if u.faction == "red" and not classy then classy = u; u.classId = (u.classId or 0) + 1 end
            end
        end
    end)
    Botrun.run(g.api)
    r = recordOf(g)
    check(stamps[classy.id][2], 0, "a class change keeps the turn it arrived on")
    local unstamped = 0
    for _, a in ipairs(r.anomalies) do if a.kind == "arrival_unstamped" then unstamped = unstamped + 1 end end
    check(unstamped, 0, "a class change is no unstamped arrival")

    -- a board read in the enemy phase (old turn, phase red): the turn is the next player phase's
    local mid
    g, stamps = arrivalGame(function(g)
        if g.turn == 1 and not g.came then
            g.came = true
            g.units[#g.units + 1] = unit(0x86, 5, "red", 8, 8, 10)
            g.mid = 2
        end
    end)
    local board = g.api.board
    g.api.board = function()
        local b = board()
        if g.mid and g.mid > 0 then
            g.mid = g.mid - 1
            b.turn, b.phase = b.turn - 1, "red"
        end
        return b
    end
    Botrun.run(g.api)
    r = recordOf(g)
    check(stamps[0x86][1], 2, "mid-phase board: the next player turn, as a player-phase board gives")
    check(r.arrivals_seen[1].boardTurn, 2, "mid-phase board: arrivals_seen's boardTurn the same")
end

-- test_a_retry_starts_from_its_memory (ADR 0399): style.memory reaches the attempt's sight
-- (remember: what plays as seen); it is not handed back as seen this attempt (campaign.lua keeps
-- the union) nor given to the fog read's enemies seen; attempt 1 (no memory) tells nothing.
do
    local function played(memory)
        local g = fakeGame { units = rout() }
        g.api.style.memory = memory
        local told = "never"
        local make = g.api.sight
        g.api.sight = function()
            local s = make()
            s.remember = function(enemies) told = enemies end
            return s
        end
        Botrun.run(g.api)
        local r = recordOf(g)
        local keys = {}
        for _, e in ipairs(r.enemies_seen) do keys[Bot.memoryKey(e.id, e.charId, e.classId)] = true end
        return told, keys
    end
    local mem = Fakeline.memory({ enemies = { { id = 0x9A, charId = 0x77, classId = 3 } } })
    local told, keys = played(mem)
    check(told ~= "never" and #told == 1 and Bot.memoryKey(told[1].id, told[1].charId, told[1].classId),
          Bot.memoryKey(0x9A, 0x77, 3), "memory: the sight is told what plays as seen")
    check(keys[Bot.memoryKey(0x9A, 0x77, 3)], nil, "memory: a remembered red never shown is not seen")
    told, keys = played(nil)
    check(told ~= "never" and #told, 0, "attempt 1: the sight is told nothing")
    check(keys[Bot.memoryKey(0x9A, 0x77)], nil, "attempt 1: nothing remembered")
end

-- test_a_killer_that_arrived_in_the_phase_has_its_class (review of #599): a reinforcement loads
-- in the enemy phase, in fog, and kills A. The board before the phase does not hold it, so its
-- class is read from the board after the deaths, and it is among the enemies seen.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 2, 20),
                                   unit(0x81, 0, "red", 9, 9, 10) },
                         enemy = function(g, find)
                             if g.turn == 1 and not g.came then
                                 g.came = true
                                 local W = unit(0x85, 4, "red", 1, 0, 10)
                                 W.classId, W.fogged = 0x22, true
                                 g.units[#g.units + 1] = W
                                 local u = find(0x01)
                                 u.hp, u.dead, u.onField = 0, true, false
                             end
                             return {}
                         end }
    g.api.killed = function()
        if g.turn ~= 2 or g.told then return {} end
        g.told = true
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x85, killerId = 0x85,
                   phase = "enemy" } }
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    local d = r.deaths[1]
    check(d and d.killerClass, 0x22, "arrival: the killer's class, from the board after the phase")
    local shown = false
    for _, e in ipairs(r.enemies_seen) do
        if e.id == 0x85 and e.classId == 0x22 then shown = true end
    end
    check(shown, true, "arrival: the killer in fog is among the enemies seen (the fight showed it)")
end

-- test_enemies_seen_keep_a_reused_slot (ADR 0399): a red seen, then killed, and a reinforcement
-- later loaded into its slot: both are among the enemies seen (the first by slot, character and
-- class; the arrival by character, class and turn, ADR 0449), so a retry remembers the first, alive again at the start.
do
    local g = fakeGame {
        units = rout(),
        enemy = function(g, find)
            if g.turn == 1 then
                for _, u in ipairs(g.units) do
                    if u.faction == "red" then
                        g.slot, g.char = u.id, u.charId
                        u.hp, u.dead, u.onField = 0, true, false
                        break
                    end
                end
                local n = unit(g.slot, 9, "red", 9, 8, 10)
                n.charId, n.classId = g.char, 0x33
                g.units[#g.units + 1] = n
            end
            return {}
        end,
    }
    Botrun.run(g.api)
    local r, n = recordOf(g), 0
    for _, e in ipairs(r.enemies_seen) do
        if e.id == g.slot then n = n + 1 end
    end
    check(n, 2, "reused slot: the unit killed and the arrival are both seen")
end

-- Botrun.events: a recruit is a unit whose character was on another side; items are diffed.
do
    local b = { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x41, 0, "green", 3, 3, 15) } }
    b.units[1].items = { { id = 1 }, { id = 0x6C } }
    local a = { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 3, 3, 15) } }
    a.units[1].items = { { id = 1 }, { id = 5 } }
    a.units[2].charId = 0x41
    b.units[2].onField = true
    local ev = Botrun.events(b, a)
    local by = {}
    for _, e in ipairs(ev) do by[e.kind] = e end
    check(by.recruit and by.recruit.from, "green", "the green unit came over")
    check(by.items and by.items.gained[1], 5, "an item gained")
    check(by.items and by.items.lost[1], 0x6C, "an item gone")
end

-- test_a_talk_recruit_is_no_kill: the green unit Talked to leaves its slot for a blue one.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x41, 0, "green", 1, 0, 15),
                                   unit(0x81, 0, "red", 9, 9, 10) } }
    g.units[2].charId = 0x30
    -- the first act also recruits the green unit, as a Talk does: its slot empties, a blue one
    -- fills with the same character
    local act, talked = g.api.act, false
    g.api.act = function(a)
        if not talked then
            talked = true
            table.remove(g.units, 2)                  -- the game clears the green slot
            local r = unit(0x02, 1, "blue", 1, 0, 15)
            r.charId, r.acted = 0x30, true
            g.units[#g.units + 1] = r
        end
        return act(a)
    end
    local evs = {}
    g.api.trace = function(ev) evs[#evs + 1] = ev end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.kills["1"] == nil or r.kills["1"] == 1, true, "the recruit is not A's kill")
    local joined
    for _, e in ipairs(evs) do
        if e.t == "event" and e.kind == "recruit" then joined = e end
        if e.t == "act" then
            for _, f in ipairs(e.fell or {}) do
                check(f.charId ~= 0x30, true, "the recruit did not fall")
            end
        end
    end
    check(joined and joined.from, "green", "it joined from green")
end

-- The four-part clean clear (#510 step 9 design, part A): won, no blue unit lost (nor a green
-- the ending tests, #788), every owed recruit joined, every village and chest taken, each read
-- off the game.

-- the rout, judged: nothing owed, nothing to explore
local function judged(o)
    o.units = o.units or rout()
    o.recruits = o.recruits or {}
    local g = fakeGame(o)
    for k, v in pairs(o.api or {}) do g.api[k] = v end
    Botrun.run(g.api)
    return recordOf(g), g
end

-- test_a_theft_above_the_boosters_spoils_the_clear (ADR 0379): every theft is recorded; one
-- the game ranks above ITEM_BOOSTER_SKL (api.thefts: spoils) spoils it, one below does not.
do
    local function robbed(spoils)
        local told = false
        return judged { api = { thefts = function()
            if told then return {} end
            told = true
            return { { thief = 0x85, from = 0x01, item = spoils and 0x89 or 0x6C,
                       rank = spoils and 9 or 40, spoils = spoils } }
        end } }
    end
    local r = robbed(true)
    check(#r.thefts, 1, "theft: recorded")
    check(r.clear.stolen[1] and r.clear.stolen[1].item, 0x89, "theft: a Master Seal is stolen")
    check(r.clean, false, "theft: above the boosters, not clean")
    r = robbed(false)
    check(#r.thefts, 1, "theft: a Vulnerary recorded")
    check(#r.clear.stolen, 0, "theft: a Vulnerary spoils nothing")
    check(r.clean, true, "theft: below the boosters, still clean")
end

-- test_a_clean_rout_is_clean: the four parts hold.
do
    local r = judged {}
    check(r.clean, true, "clean: a won rout with nothing owed")
    check(r.clear.won, true, "clean: won")
    check(#r.clear.lost, 0, "clean: nobody lost")
    check(#r.clear.recruits_missing, 0, "clean: no recruit missing")
    check(#r.clear.rewards_missing, 0, "clean: no reward missing")
end

-- test_a_green_death_spoils_the_clear: a green ally falls in the enemy phase (design 11). The
-- harness here has no api.gated, so ADR 0376's rule holds: every green's death counts (#788).
do
    local units = rout()
    units[#units + 1] = unit(0x41, 0, "green", 5, 5, 10)
    local r = judged { units = units, enemy = function(g, find)
        local v = find(0x41)
        if v.dead then return {} end
        v.hp, v.dead, v.onField = 0, true, false
        return { { id = 0x41, charId = 0x41, faction = "green", killer = 0x81 } }
    end }
    check(r.outcome, "won", "green death: the chapter is still won")
    check(r.deaths[1] and r.deaths[1].faction, "green", "green death: recorded, with its side")
    check(r.clean, false, "green death: not clean")
end

-- test_a_green_death_spoils_the_clear_only_when_the_ending_tests_it (#788): a green whose life
-- the chapter's ending tests (api.gated) may gate a reward, so its death spoils the clear; any
-- other green's death is recorded and spoils nothing (vanilla Ch19's ten allied greens).
do
    local function fell(gated)
        local units = rout()
        units[#units + 1] = unit(0x41, 0, "green", 5, 5, 10)
        return judged { units = units, api = { gated = function() return gated end },
                        enemy = function(g, find)
            local v = find(0x41)
            if v.dead then return {} end
            v.hp, v.dead, v.onField = 0, true, false
            return { { id = 0x41, charId = 0x41, faction = "green", killer = 0x81 } }
        end }
    end
    local r = fell({})
    check(r.deaths[1] and r.deaths[1].charId, 0x41, "ungated green: its death recorded")
    check(r.greens.allied_deaths[1], 0x41, "ungated green: reported among the greens")
    check(#r.clear.lost, 0, "ungated green: no loss for the clear")
    check(r.clean, true, "ungated green: still clean")
    r = fell({ [0x41] = true })
    check(r.clear.lost[1] and r.clear.lost[1].charId, 0x41, "gated green: a loss for the clear")
    check(r.clean, false, "gated green: not clean")
    -- a read the harness could not finish (api.gated -> nil): every green counts
    r = fell(nil)
    check(r.clear.lost[1] and r.clear.lost[1].charId, 0x41, "unread gate: the green a loss")
    check(r.clean, false, "unread gate: not clean")
end

-- test_the_endings_green_count_gate_is_a_reward_of_the_clean_clear (#764): vanilla Ch19's ending
-- gives the Light Brand only while six greens live (CHECK_OTHERS, api.greenGate). No one green's
-- death spoils the clear, but ending with too few alive misses the gift, so it is not clean.
do
    local function ended(gate)
        local units = rout()
        units[#units + 1] = unit(0x41, 0, "green", 5, 5, 10)
        units[#units + 1] = unit(0x42, 0, "green", 6, 5, 10)
        return judged { units = units, api = { gated = function() return {} end,
                                               greenGate = function() return gate end },
                        enemy = function(g, find)
            local v = find(0x41)
            if v.dead then return {} end
            v.hp, v.dead, v.onField = 0, true, false
            return { { id = 0x41, charId = 0x41, faction = "green", killer = 0x81 } }
        end }
    end
    local r = ended({ min = 2, item = 0x10 })
    check(#r.clear.lost, 0, "count gate: no one green is a loss")
    check(r.clear.gates_missing[1] and r.clear.gates_missing[1].alive, 1,
          "count gate: one of two alive misses the gift")
    check(r.green_gate.gate.min .. " " .. r.green_gate.alive, "2 1", "count gate: recorded")
    check(r.clean, false, "count gate: too few alive, not clean")
    r = ended({ min = 1, item = 0x10 })
    check(#r.clear.gates_missing, 0, "count gate: enough alive")
    check(r.clean, true, "count gate: enough alive, clean")
    r = ended(false)
    check(r.clean, true, "count gate: no gate, clean")
end

-- test_a_green_unit_a_script_unloads_is_not_lost: the chapter's ending clears its green units
-- (vanilla Ch6's villagers, Ch2's Garcia): gone from the field, but the game killed nobody.
do
    local units = rout()
    units[#units + 1] = unit(0x41, 0, "green", 5, 5, 10)
    local r = judged { units = units, enemy = function(g)
        -- ClearUnit empties the slot: the board read no longer has the unit at all
        for i, u in ipairs(g.units) do
            if u.id == 0x41 then table.remove(g.units, i) break end
        end
        return {}
    end }
    check(r.outcome, "won", "unloaded green: the chapter is won")
    check(#r.deaths, 0, "unloaded green: no death recorded")
    check(r.clean, true, "unloaded green: still clean")
end

-- test_a_slot_the_death_watch_could_not_read_is_a_watch_fault: freed and reloaded within a
-- frame, the slot no longer says whether its unit died: a watch fault, never a guess.
do
    local base
    local r = judged { api = { killed = function()
        local out = base or { { fault = "replaced", id = 0x41, charId = 0x41, faction = "green" } }
        base = {}
        return out
    end } }
    check(#r.deaths, 0, "unread slot: no death guessed")
    check(r.watch_faults[1] and r.watch_faults[1].kind, "death_unread", "unread slot: a watch fault")
    -- T008: a record that misread the board is not a clean environment's
    local e = r.env_status
    check(type(e) == "table" and e.fault, "watch", "unread slot: env_status names the watch")
    check(type(e) == "table" and e.outcome_dependent, true, "unread slot: outcome-dependent")
end

-- test_a_failed_act_still_records_its_deaths: the act killed a player unit, then the harness
-- failed: the run crashes with the death recorded.
do
    local g = fakeGame { units = rout() }
    g.api.act = function(a)
        g.units[1].hp, g.units[1].dead, g.units[1].onField = 0, true, false
        return false, "a menu never opened"
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "crashed", "failed act: crashed")
    check(#r.deaths, 1, "failed act: the death it caused is recorded")
end

-- test_a_recruit_never_seen_is_missing: owed X, X never comes on the field.
do
    local r = judged { recruits = { 0x30 } }
    check(r.recruits.owed[1], 0x30, "never seen: owed")
    check(r.clear.recruits_missing[1], 0x30, "never seen: missing")
    check(r.clean, false, "never seen: not clean")
end

-- test_a_recruit_already_blue_is_not_owed: X is in the party at the start, even undeployed
-- (Amelia in Eirika's Ch13 when Ch9 recruited her).
do
    local units = rout()
    local x = unit(0x05, 4, "blue", -1, -1, 18)
    x.charId, x.onMap, x.onField = 0x30, false, false
    units[#units + 1] = x
    local r = judged { units = units, recruits = { 0x30 } }
    check(#r.recruits.owed, 0, "already blue: not owed")
    check(r.clean, true, "already blue: clean")
end

-- test_a_talk_that_recruits_no_one_is_not_made_again (#679): the game re-arms a paid recruit
-- the party cannot pay, and its Talk check knows no gold. The Talk leaves the owed green unit
-- green; the bot makes it once, not every turn, until the party's gold rises. A talk to a unit
-- that is not owed, or one whose party read fails, is not judged. The red unit steps each
-- phase, as a real enemy phase changes the board: an unchanged board would end the run `stuck`.
local function unpaidRun(o)
    local g = fakeGame { talk = true, move = 1, recruits = o.recruits,
        enemy = function(game)
            local r = game.units[3]
            if r.y > 5 then r.y = r.y - 1 end
            return {}, nil
        end,
        units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x41, 0, "green", 1, 0, 15),
                  unit(0x81, 0, "red", 9, 9, 10) } }
    g.units[2].charId = 0x30
    local talks, act, logged = 0, g.api.act, {}
    g.api.act = function(a)
        if a.act == "talk" then
            talks = talks + 1
            g.talks = talks
            logged[#logged + 1] = { turn = g.turn, unit = a.unit, target = a.target, asked = false, spent = 0 }
        end
        return act(a)
    end
    g.api.talks = function() local out = logged; logged = {} return out end
    if o.gold then g.api.gold = function() return o.gold(g) end end
    if o.party then
        local party = g.api.party
        g.api.party = function()
            if o.party(g) then return party() end
            error("party read failed")
        end
    end
    Botrun.run(g.api)
    return talks, recordOf(g).talks or {}
end
do
    local talks, rec = unpaidRun { recruits = { 0x30 } }
    check(talks, 1, "unpaid talk: made once, not every turn")
    check(#rec == 1 and rec[1].target == 0x30 and rec[1].joined, false,
          "unpaid talk: the record has it, and says the target did not join")
    check(#rec, 1, "unpaid talk: recorded once")
    -- the gold rises on turn 4: the party may pay now, and the talk is offered again
    talks = unpaidRun { recruits = { 0x30 }, gold = function(g) return g.turn >= 4 and 10000 or 100 end }
    check(talks, 2, "unpaid talk: offered again once the party's gold rises")
    -- not owed (a boss's talk, an item's): never judged unpaid, so not blocked
    talks = unpaidRun {}
    check(talks > 1, true, "a talk to a unit not owed is not blocked")
    -- the party read fails after the start: unknown, not a refusal
    talks, rec = unpaidRun { recruits = { 0x30 }, party = function(g) return (g.talks or 0) == 0 end }
    check(talks > 1, true, "a failed party read blocks no talk")
end

-- test_a_talked_recruit_joins: the green unit turns blue on the first act.
do
    local g = fakeGame { recruits = { 0x30 },
        units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x41, 0, "green", 1, 0, 15),
                  unit(0x81, 0, "red", 1, 1, 10) } }
    g.units[2].charId = 0x30
    local act, talked = g.api.act, false
    g.api.act = function(a)
        if not talked then
            talked = true
            table.remove(g.units, 2)
            local r = unit(0x02, 1, "blue", 1, 0, 15)
            r.charId, r.acted = 0x30, true
            g.units[#g.units + 1] = r
        end
        return act(a)
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.recruits.joined[1], 0x30, "talked: joined")
    check(r.clean, true, "talked: clean")
end

-- test_joined_is_the_games_party_not_the_unit_array: vanilla Ch5's ending runs
-- EventScr_StrictLoadUniqueAlly on an unrecruited Joshua, leaving a blue entry the game's own
-- roster test (IsUnitInCurrentRoster: US_DEAD, US_BIT16, a class attribute) keeps out of the
-- party. Here the entry is blue and not flagged dead, and the game's party still leaves it
-- out: the party decides, never the array.
do
    local g = fakeGame { recruits = { 0x30 },
        units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 1, 0, 10) },
        party = function(g) return { 0x01 } end }
    local act = g.api.act
    g.api.act = function(a)
        local ok = act(a)
        if a.act == "attack" then
            local j = unit(0x05, 4, "blue", -1, -1, 24)
            j.charId, j.onMap, j.onField = 0x30, false, false
            g.units[#g.units + 1] = j
        end
        return ok
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(#r.recruits.joined, 0, "out of the party: not joined")
    check(r.clear.recruits_missing[1], 0x30, "out of the party: missing")
    check(r.clean, false, "out of the party: not clean")
end

-- test_owed_is_read_from_the_games_party_at_the_start: a blue entry for X exists at the start
-- but the game's party leaves it out (a unit the game marked dead in an earlier chapter): X is
-- owed, and never joins.
do
    local units = rout()
    local x = unit(0x05, 4, "blue", -1, -1, 18)
    x.charId, x.onMap, x.onField = 0x30, false, false
    units[#units + 1] = x
    local r = judged { units = units, recruits = { 0x30 }, party = function() return { 0x01 } end }
    check(r.recruits.owed[1], 0x30, "not in the party at the start: owed")
    check(r.clean, false, "not in the party at the start: not clean")
end

-- test_a_razed_village_is_missing_at_once: a brigand's pillage act names the village's own
-- tile (the one the explore log keys, not the row above where the game runs the event), and
-- the game stops offering it.
do
    local tiles = { { x = 9, y = 8, kind = "visit" } }
    local r = judged { explorable = tiles, enemy = function(g, find)
        if #tiles == 0 then return {} end
        table.remove(tiles, 1)
        return {}, { { id = 0x81, charId = 0x81, act = "pillage", tile = { x = 9, y = 8 } } }
    end }
    local m = r.clear.rewards_missing[1]
    check(m and m.why, "closed", "razed: missing, closed")
    check(m and m.closed_by, 0x81, "razed: by the brigand")
    check(r.clean, false, "razed: not clean")
end

-- test_a_skipped_village_is_missing: still open at the end, never visited.
do
    local r = judged { explorable = { { x = 9, y = 9, kind = "visit" } } }
    local m = r.clear.rewards_missing[1]
    check(m and m.kind, "visit", "skipped: the village is missing")
    check(r.clean, false, "skipped: not clean")
end

-- A thief (0x82, far off) opens the chest at 9,8 in the first enemy phase and gains item 0x6C;
-- A meanwhile fights the red at 1,0. `killer` kills the thief in the second enemy phase and,
-- when blue, the game drops the chest's item to A (api.drops: its BATTLE_HandleItemDrop),
-- unless `missed` (the drop watch failing to catch it).
local function thiefGame(killer, missed, stays, joins, tileSeen)
    local units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 1, 0, 30),
                    unit(0x82, 1, "red", 9, 9, 10), unit(0x41, 0, "green", 8, 9, 10) }
    for _, u in ipairs(units) do u.items = {} end
    local tiles = { { x = 9, y = 8, kind = "chest" } }
    local phase, dropped = 0, false
    local g = fakeGame { units = units, recruits = {}, hit = 10, explorable = tiles,
        enemy = function(g, find)
            phase = phase + 1
            local t = find(0x82)
            if phase == 1 then
                if not stays then table.remove(tiles, 1) end
                t.items = { { id = 0x6C, uses = 1 } }
                return {}, { { id = 0x82, charId = 0x82, act = "pick", tile = { x = 9, y = 8 },
                               tileSeen = tileSeen } }
            elseif phase == 2 and joins then
                t.faction = "blue"   -- recruited, the chest's item in its bag
                return {}
            elseif phase == 2 then
                t.hp, t.dead, t.onField = 0, true, false
                dropped = killer == 0x01 and not missed
                return { { id = 0x82, charId = 0x82, faction = "red", killer = killer,
                           ours = killer == 0x01 } }
            end
            return {}
        end }
    g.api.drops = function()
        if dropped then
            dropped = false
            return { { from = 0x82, to = 0x01, item = 0x6C } }
        end
        return {}
    end
    Botrun.run(g.api)
    return recordOf(g)
end

-- test_a_chest_won_back_from_its_thief_is_taken
do
    local r = thiefGame(0x01)
    check(#r.clear.rewards_missing, 0, "won back: the chest is taken")
    check(r.explore[1] and r.explore[1].won_back, true, "won back: said so")
    check(r.clean, true, "won back: clean")
    check(#r.watch_faults, 0, "won back: the drop was caught")
end

-- test_a_thief_opened_chest_still_listed_is_closed: AiPillageAction empties the chest's terrain
-- and leaves its event flag, so the game's list still names it (vanilla Ch3, Colm, 2026-10-30)
do
    local r = thiefGame(0x41, false, true)
    check(r.explore[1] and r.explore[1].status, "closed", "still listed: closed by the thief")
    check(r.explore[1] and r.explore[1].closed_by, 0x82, "still listed: by the thief")
end

-- test_closing_seen_by_the_player: the grade keeps the game's truth (closed_by), the record's
-- seen_* what a player saw (ADR 0386): a thief that took the chest out of sight (the harness's
-- tileSeen false) is no seen closer, though the tile is seen gone at the next player phase.
do
    local r = thiefGame(0x41, false, false, nil, false)
    local e = r.explore[1]
    check(e.closed_by, 0x82, "unseen thief: the grade still names it")
    check(e.known, true, "unseen thief: the chest is seen gone")
    check(e.seen_by, nil, "unseen thief: the player never saw who")
    check(type(e.seen_phase), "number", "unseen thief: dated by what showed it")
    e = thiefGame(0x41, false, false, nil, true).explore[1]
    check(e.seen_by, 0x82, "seen thief: named")
    check(e.seen_item, 0x6C, "seen thief: the item it took")
    local log = Botrun.exploreLog()
    log.open({ { x = 1, y = 1, kind = "chest" } }, 1, nil, {})
    log.closedBy(1, 1, 0x64, nil, 3, 0x0D, 0x83, true)
    log.open({}, 4, nil, {})
    check(log.summary()[1].seen_item, false, "seen gold closing: seen taking no item, not unknown")
    check(e.seen_phase, e.closed_phase, "seen thief: the phase it took it in")
end


-- test_a_thief_felled_by_ours_with_no_drop_caught_is_a_watch_fault: the game gave the drop
-- (popup.c marks the thief US_DROP_ITEM), so a miss is the watch's
do
    local r = thiefGame(0x01, true)
    local f = r.watch_faults[1]
    check(f and f.kind, "drop_missed", "missed drop: a watch fault")
    check(f and f.thief, 0x82, "missed drop: the thief")
    check(f and f.item, 0x6C, "missed drop: the chest's item")
end

-- test_a_chest_thief_killed_by_green_is_lost
do
    local r = thiefGame(0x41)
    local m = r.clear.rewards_missing[1]
    check(m and m.closed_by, 0x82, "green kill: the chest is missing, closed by the thief")
    check(r.clean, false, "green kill: not clean")
    check(#r.watch_faults, 0, "green kill: no drop was owed to us")
end

-- test_a_chest_whose_thief_joins_us_is_taken (ADR 0376 amended, Nicolas 2026-10-30: vanilla
-- Ch3's Colm opens two chests and is recruited holding them)
do
    local r = thiefGame(nil, false, false, true)
    check(#r.clear.rewards_missing, 0, "joined: the chest is taken")
    check(r.explore[1] and r.explore[1].won_back, true, "joined: said so")
    check(r.clean, true, "joined: clean")
end

-- test_no_recruit_list_leaves_clean_unjudged
do
    local g = fakeGame { units = rout() }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.clear.recruits_missing, "unchecked", "no list: unchecked")
    check(r.clean, nil, "no list: not judged")
end

-- The graded record (#510 step 9, US1). A death graded against the plan that committed to
-- its board: M.grade, then the run-level outcomes.

-- a plan as botrun keeps it: made on a board (its snapshot), predicting each unit's phase
local function committed(o)
    return { ref = o.ref or 3, enemies = o.enemies or { [0x81] = true },
             snapshot = o.snapshot or { { id = 0x01, charId = 0x01, faction = "blue" },
                                        { id = 0x81, charId = 0x81, faction = "red" } },
             predict = o.predict or { { id = 0x01, die = 0.04, strikers = { 0x81 } } } }
end
local function death(o)
    local d = { id = 0x01, charId = 0x01, faction = "blue", turn = 2, killer = 0x81,
                killerId = 0x81, phase = "enemy" }
    for k, v in pairs(o or {}) do d[k] = v end
    return d
end

-- test_grade_takes_the_committing_plans_prediction (FR-003)
do
    local d = Botrun.grade(death(), committed {}, nil, nil, {})
    check(d.predicted, 0.04, "enemy phase: the last player-phase plan's predict")
    check(d.plan_ref, 3, "enemy phase: which plan")
    check(d.cause, "rng_tail", "a positive prediction under no cap is a tail")
    check(d.over_cap, nil, "no cap given: over_cap is null")
    local act = { unitId = 0x01, die = 0.3, f = { counters = true } }
    d = Botrun.grade(death { phase = "player" }, committed {}, act, nil, {})
    check(d.predicted, 0.3, "player phase: the attack's own counter chance")
    check(d.flags.player_phase, true, "player phase: flagged")
    local admits = dofile(here .. "planner.lua").admits
    d = Botrun.grade(death(), nil, nil, 0.05, {}, nil, nil, admits)
    check(d.predicted, nil, "no plan: no prediction")
    check(d.over_cap, nil, "no plan: over_cap is null, never false")
    check(d.flags.reinforcement, nil, "no plan: reinforcement unknown")
    check(d.cause .. "/" .. tostring(d.detail), "other/missing_prediction",
          "no plan: never counted as zero risk")
    check(d.family, "sandbox_fault", "missing prediction: a sandbox fault")
    d = Botrun.grade(death(), committed { predict = {} }, nil, nil, {})
    check(d.predicted, nil, "a plan with no read for the unit: null")
end

-- test_grade_flags_are_independent (FR-004)
do
    -- the killer was not on the board the plan was made on: an arrival
    local d = Botrun.grade(death { killer = 0x90, killerId = 0x90 }, committed {}, nil, nil, {})
    check(d.flags.reinforcement, true, "reinforcement: killer absent from the snapshot")
    check(d.flags.fog, false, "reinforcement: not fog")
    -- on the board but not among the enemies the plan saw
    d = Botrun.grade(death(), committed { enemies = {} }, nil, nil, {})
    check(d.flags.fog, true, "fog: killer absent from the plan's enemies")
    check(d.flags.reinforcement, false, "fog: not an arrival")
    -- the boss flag, as the board says
    local snap = { { id = 0x01, charId = 0x01, faction = "blue" },
                   { id = 0x81, charId = 0x81, faction = "red", isBoss = true } }
    d = Botrun.grade(death(), committed { snapshot = snap }, nil, nil, {})
    check(d.flags.boss, true, "boss: the killer's isBoss")
    check(d.flags.fog or d.flags.reinforcement, false, "boss alone")
    -- by charId, when the watch read no index: a generic shares its charId with others
    snap = { { id = 0x81, charId = 0x50, faction = "red" }, { id = 0x82, charId = 0x50, faction = "red" } }
    d = Botrun.grade(death { killer = 0x50, killerId = false }, committed { snapshot = snap,
        enemies = { [0x82] = true } }, nil, nil, {})
    check(d.flags.fog, false, "by charId: one of them was seen")
    check(d.flags.player_phase, false, "enemy phase")
end

-- test_grade_a_berserk_phase_death (#660): vanilla Ch14's Garcia (charId 0x0A, id 5),
-- berserked, killed Eirika in the berserk phase that ends our phase. The watch names him the
-- killer and the game counts the phase the player's; the record graded it a `reinforcement` (no red
-- killer) with no prediction. It is a berserk death, read off the plan's predict (sight's
-- playPhase judges the berserk phase with the enemy phase), whose striker he is.
do
    local snap = { { id = 0x01, charId = 0x01, faction = "blue" },
                   { id = 0x05, charId = 0x0A, faction = "blue" },
                   { id = 0x81, charId = 0x81, faction = "red" } }
    local d = Botrun.grade(death { killer = 0x0A, killerId = 0x05, phase = "player" },
        committed { snapshot = snap, predict = { { id = 0x01, die = 0.3, strikers = { 0x05 } } } },
        { unitId = 0x04, die = 0 }, nil, {})
    check(d.flags.berserk, true, "berserk: the killer is a player unit")
    check(d.flags.reinforcement or d.flags.fog or d.flags.player_phase, false,
          "berserk: no arrival, no fog, no counter to our act")
    check(d.predicted, 0.3, "berserk: the plan's predict, not the last act's counter")
    check(d.cause, "rng_tail", "berserk: a death the plan read, lost on the roll")
    d = Botrun.grade(death { killer = 0x0A, killerId = 0x05, phase = "player" },
        committed { snapshot = snap, predict = { { id = 0x01, die = 0, strikers = {} } } },
        { unitId = 0x04, die = 0 }, nil, {})
    check(d.cause .. "/" .. d.detail, "other/unrevealed_killer",
          "berserk: unread at 0%, a striker the judged phase never sent")
end

-- test_a_berserk_phase_death_through_the_record (#660): the watch reports Eirika (0x01) killed
-- by the player's own berserked 0x05 in the berserk phase, which the game counts the player's.
-- The record keeps it, read off the plan that judged the phase (its 30%, 0x05 its striker):
-- berserk, a lost roll, no arrival, and no enemy class remembered for its killer.
do
    local X = unit(0x81, 0, "red", 9, 9, 20)
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x05, 1, "blue", 0, 1, 20),
                                   unit(0x02, 2, "blue", 0, 2, 20), X },
                         enemy = function(g, find)
                             local u = find(0x01)
                             u.hp, u.dead, u.onField = 0, true, false
                             return {}
                         end }
    g.api.killed = function()
        if g.turn ~= 2 or g.told then return {} end
        g.told = true
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x05, killerId = 0x05,
                   phase = "player" } }
    end
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x02, unitId = 0x02, act = "wait", move = { x = 0, y = 2 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                        predict = { { id = 0x01, charId = 0x01, x = 0, y = 0, hp = 20, die = 0.3,
                                      taken = 20, strikes = 1, strikers = { 0x05 } } } }
        end,
    }
    Botrun.run(g.api)
    local d = recordOf(g).deaths[1]
    check(d and d.flags.berserk, true, "record berserk: the killer is a player unit")
    check(d and d.flags.reinforcement, false, "record berserk: no arrival")
    check(d and d.cause, "rng_tail", "record berserk: the judged phase's 30% was the roll")
    check(d and d.killerClass, nil, "record berserk: no enemy remembered for it")
end

-- test_cause_precedence (FR-005)
do
    local all = { over_cap = true, predicted = 0.3, killer = 0x81,
                  flags = { reinforcement = true, fog = true, boss = true, player_phase = true } }
    check(Botrun.cause(all, {}), "over_cap", "over_cap first")
    all.over_cap = false
    check(Botrun.cause(all, {}), "reinforcement", "then reinforcement")
    all.flags.reinforcement = false
    check(Botrun.cause(all, {}), "fog", "then fog")
    all.flags.fog = false
    check(Botrun.cause(all, {}), "rng_tail", "then a positive prediction under the cap")
    local zero = { predicted = 0, killer = 0x81, flags = {} }
    local c, detail = Botrun.cause(zero, { struck = true, strikers = 1 })
    check(c .. "/" .. detail, "other/forecast_desync", "zero, its lone judged striker killed it")
    check(Botrun.DETAILS[detail], "sandbox_fault", "a desync is a sandbox fault")
    c, detail = Botrun.cause(zero, { struck = true, strikers = 2 })
    check(detail, "zero_multi_attacker", "zero, among several judged strikers")
    check(Botrun.DETAILS[detail], "blindspot", "a blindspot")
    c, detail = Botrun.cause(zero, { struck = false, strikers = 1 })
    check(detail, "unrevealed_killer", "zero, a killer the judged phase never sent")
    c, detail = Botrun.cause({ predicted = 0, flags = {} }, {})
    check(detail, "noncombat", "zero, no fighter")
    c, detail = Botrun.cause({ predicted = 0, killer = 0x81, flags = { player_phase = true } },
                             { counters = false })
    check(detail, "player_phase_counter", "a counter the forecast did not expect")
    c, detail = Botrun.cause({ predicted = 0, killer = 0x81, flags = { player_phase = true } },
                             { counters = true })
    check(detail, "forecast_desync", "a counter expected at zero that killed")
    for _, name in ipairs(Botrun.CAUSES) do
        check(type(name), "string", "the cause list is names")
    end
end

-- test_graded_outcomes (FR-006, FR-008): two allied greens die; the owed
-- recruit 0x30 was killed, 0x31 never reached; a village was never offered; the run is won.
do
    local units = rout()
    units[#units + 1] = unit(0x41, 0, "green", 5, 5, 10)
    units[#units + 1] = unit(0x42, 1, "green", 6, 6, 10)
    units[#units + 1] = unit(0x30, 2, "red", 9, 0, 1)
    -- 0x32 is owed, and on our side and dead by the run's end: it joined and fell
    units[#units + 1] = unit(0x32, 3, "blue", 0, 9, 10)
    local g = fakeGame { units = units, recruits = { 0x30, 0x31, 0x32 },
                         party = function(g)
                             local out = {}
                             for _, u in ipairs(g.units) do
                                 if u.faction == "blue" and not u.dead and u.charId ~= 0x32
                                     or (u.charId == 0x32 and g.turn > 1 and not u.dead) then
                                     out[#out + 1] = u.charId
                                 end
                             end
                             return out
                         end,
                         explorable = { { x = 9, y = 9, kind = "visit" } },
                         enemy = function(g, find)
                             if g.turn ~= 1 then return {} end
                             for _, id in ipairs({ 0x41, 0x42, 0x30, 0x32 }) do
                                 local v = find(id)
                                 v.hp, v.dead, v.onField = 0, true, false
                             end
                             return {}
                         end }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "won", "graded: a win with misses stays won (AS 2)")
    check(r.clean, false, "graded: and not clean")
    check(r.turns_to_win, r.turns, "graded: turns to win")
    -- an escort (a green the game ends on) cannot fall in a won run: its death is the loss,
    -- test_a_protected_green_unit_felled_ends_the_run_lost
    check(r.greens.allied_deaths[1], 0x41, "graded: an allied green")
    check(r.greens.allied_deaths[2], 0x42, "graded: and the other")
    check(r.first_death_turn, 1, "graded: the joined recruit's death is a player death")
    local why = {}
    for _, m in ipairs(r.missed_recruits) do why[m.charId] = m.reason end
    check(why[0x30], "killed_before_talk", "graded: a recruit killed first")
    check(why[0x31], "unknown", "graded: greedy records no Talk offers, so it cannot say")
    check(why[0x32], "died_after_joining", "graded: one that joined and fell")
    local m = r.missed_rewards[1]
    check(m and m.kind, "visit", "graded: the missed reward's kind")
    check(m and m.reason, "unknown", "graded: greedy counts no offers, so it cannot say")
    local same = 0
    for _, a in ipairs(r.anomalies) do
        if a.kind == "same_turn_green" then same = same + 1 end
    end
    check(same, 2, "graded: greens lost on the turn first seen")
end

-- test_first_death_turn_and_a_lost_run_has_no_turns_to_win
do
    local g = fakeGame {
        hit = 1,
        units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 30) },
        enemy = function(g, find)
            if g.turn == 2 then
                local a = find(0x01)
                a.hp, a.dead, a.onField = 0, true, false
                g.over = true
            end
            return {}
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.first_death_turn, 2, "first death turn")
    check(r.turns_to_win, nil, "a loss has no turns to win")
    check(r.deaths[1].cause, "other", "greedy: no plan behind it")
    check(r.deaths[1].detail, "noncombat", "no fighter: noncombat, not a sandbox fault")
    check(r.deaths[1].over_cap, nil,
          "greedy has no cap: the over-cap check has not run (null, not false)")
end

-- test_seize_skips_and_stalls (FR-007, FR-015, plan T049): a planner offered the Seize keeps
-- waiting. With a goal of its ledger still feasible the skip is justified and no stall; with
-- nothing left and a Seize under the cap judged, each skip is a stall. Every Seize plan over
-- the cap justifies it; none judged at all does not. Three turns with no lord move, kill,
-- visit, talk or chest are an idle_3 stall.
do
    local function seizer(ledger, seize)
        seize = seize or { judged = true, admitted = true }
        local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 9, 9, 10) },
                             turnsLeft = 5 }
        g.api.info.trace = "trace.jsonl"
        local sight = g.api.sight
        g.api.sight = function()
            local s = sight()
            s.objective.gameOver = { 0x01 }
            return s
        end
        local n = 0
        g.api.Planner = {
            surprise = function() return "the plan is played out" end,
            plan = function(_, board)
                for _, u in ipairs(board.units) do
                    if u.faction == "blue" and u.acted then return nil end
                end
                n = n + 1
                local a = { unit = 0x01, unitId = 0x01, act = "wait",
                            move = { x = 0, y = n % 2 } }   -- back and forth: a lord moving
                return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                            seizable = true, ledger = ledger, seizeJudged = seize.judged,
                            seizeAdmitted = seize.admitted }
            end,
        }
        Botrun.run(g.api)
        return recordOf(g)
    end
    local r = seizer({ { id = "visit:3,3", kind = "visit", status = "feasible" },
                       { id = "chest:4,4", kind = "chest", status = "unknown" } })
    check(#r.seize_skips, 5, "seize skips: one a turn")
    check(r.seize_skips[1].turn, 1, "seize skips: the turn")
    check(table.concat(r.seize_skips[1].ledger, " "), "visit:3,3",
          "seize skips: the ledger's feasible goals (an unknown one justifies nothing)")
    check(r.seize_skips[1].justified, true, "seize skips: an open village justifies it")
    check(#r.stall_events, 0, "a justified skip alone is not a stall")
    check(r.turns_to_win, 5, "turns to win, on a winner")
    check(#r.anomalies, 0, "a win put off only for open goals is no seize delay")
    check(seizer({}, { judged = true, admitted = false }).seize_skips[1].justified, true,
          "seize skips: every Seize over the cap justifies it")
    local lost = seizer({}, { judged = false, admitted = false }).seize_skips[1]
    check(tostring(lost.justified) .. " " .. lost.reason, "false no plan with the Seize was judged",
          "seize skips: a Seize no plan judged is a fault")
    -- a stalled row (ADR 0403) holds nothing: the skip lists no goal and is unjustified, with the
    -- existing reason (the Seize was judged and admitted, and no feasible goal is left)
    r = seizer({ { id = "visit:3,3", kind = "visit", status = "stalled" } })
    check(tostring(r.seize_skips[1].justified) .. " " .. r.seize_skips[1].reason .. " " .. #r.seize_skips[1].ledger,
          "false nothing left the win would close 0", "seize skips: only stalled rows, unjustified")
    r = seizer({ { id = "visit:3,3", kind = "visit", status = "closed" } })
    check(r.seize_skips[1].justified, false, "nothing the win would close: unjustified")
    check(r.stall_events[1] and r.stall_events[1].kind, "unjustified_seize_skip",
          "an unjustified skip is a stall")
    check(r.anomalies[1] and r.anomalies[1].kind, "seize_delay", "an unjustified skip delays")
    check(r.anomalies[1] and r.anomalies[1].turn, 1, "from the first unjustified skip")
    check(r.anomalies[1] and r.anomalies[1].delay, 4, "by how many turns")

    -- idle: a lord holding still with nothing to do for three player phases
    local g = fakeGame { units = standoff(), turnsLeft = 4 }
    local sight = g.api.sight
    g.api.sight = function()
        local s = sight()
        s.objective.gameOver = { 0x01 }
        return s
    end
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } }
        end,
    }
    g.eventTurn = 99
    Botrun.run(g.api)
    local r2 = recordOf(g)
    local idle = {}
    for _, e in ipairs(r2.stall_events) do
        if e.kind == "idle_3" then idle[#idle + 1] = e.turn end
    end
    check(table.concat(idle, ","), "3", "idle_3: on the third idle turn (four turns played)")
end

-- test_review_fixes (PR #559's review): no fighter is noncombat even with a positive
-- prediction; a reloaded slot is an arrival; a green no phase saw is unseen_green, not
-- same-turn; an idle stretch is a stall every third phase; an enemy-phase kill is no progress.
do
    local d = Botrun.grade(death { killer = false, killerId = false }, committed {}, nil, nil, {})
    check(d.cause .. "/" .. tostring(d.detail), "other/noncombat",
          "no fighter: noncombat before the tail, though the plan predicted 4%")
    -- slot 0x81 held 0x81 when the plan was made; an arrival 0x90 reloaded it
    d = Botrun.grade(death { killer = 0x90, killerId = 0x81 }, committed {}, nil, nil, {})
    check(d.flags.reinforcement, true, "a reloaded slot: matched by index and charId")
    -- the same, with a generic of the same charId: the snapshot's 0x81 fell at decision 3 or
    -- later (diedAt), so the killer in its slot arrived after the plan
    d = Botrun.grade(death(), committed {}, nil, nil, {}, nil, { [0x81] = 3 })
    check(d.flags.reinforcement, true, "a reloaded slot, same charId: the snapshot's unit fell")
    d = Botrun.grade(death(), committed {}, nil, nil, {}, nil, { [0x81] = 2 })
    check(d.flags.reinforcement, false, "a slot freed before the plan: the snapshot's unit is the killer")

    -- a green that arrives in the enemy phase and dies on a later enemy phase before any
    -- player phase saw it; and an idle stretch of six turns where the enemy dies on a counter
    local g = fakeGame { units = standoff(), turnsLeft = 7, enemy = function(g, find)
        if g.turn == 2 then g.units[#g.units + 1] = unit(0x43, 5, "green", 5, 5, 10) end
        return {}
    end }
    local endPhase = g.api.endPhase
    g.api.endPhase = function()
        local phase, deaths, acts = endPhase()
        return phase, deaths, acts
    end
    local killed = g.api.killed
    g.api.killed = function()
        local out = killed()
        if g.turn == 3 and not g.greenDone then
            g.greenDone = true
            out[#out + 1] = { id = 0x43, charId = 0x43, faction = "green", turn = 2, phase = "enemy" }
        end
        if g.turn == 4 and not g.redDone then
            g.redDone = true
            out[#out + 1] = { id = 0x99, charId = 0x99, faction = "red", phase = "enemy" }
        end
        return out
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    local kinds, idle = {}, {}
    for _, a in ipairs(r.anomalies) do kinds[#kinds + 1] = a.kind end
    check(table.concat(kinds, ","):find("unseen_green") ~= nil, true, "a green never seen: unseen_green")
    check(table.concat(kinds, ","):find("same_turn_green"), nil, "and not same_turn_green")
    for _, e in ipairs(r.stall_events) do
        if e.kind == "idle_3" then idle[#idle + 1] = e.turn end
    end
    check(table.concat(idle, ","), "3,6", "idle_3: every third idle phase; an enemy-phase kill is no progress")
end

-- test_a_killer_that_dies_later_in_the_phase_is_still_the_killer: in one enemy phase X kills
-- A, then dies on B's counter. The game lists the deaths in that order, so A's grade still
-- finds X on the plan's board: no reinforcement.
do
    local X = unit(0x81, 0, "red", 0, 1, 10)
    X.classId = 0x0E
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 2, 20), X },
                         enemy = function(g, find)
                             for _, id in ipairs({ 0x01, 0x81 }) do
                                 local u = find(id)
                                 u.hp, u.dead, u.onField = 0, true, false
                             end
                             return {}
                         end }
    g.api.killed = function()
        if g.turn ~= 2 or g.told then return {} end
        g.told = true
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81, killerId = 0x81,
                   phase = "enemy" },
                 { id = 0x81, charId = 0x81, faction = "red", killer = 0x02, killerId = 0x02,
                   phase = "enemy" } }
    end
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x02, unitId = 0x02, act = "wait", move = { x = 0, y = 2 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                        predict = { { id = 0x01, charId = 0x01, x = 0, y = 0, hp = 20, die = 0.3,
                                      taken = 6, strikes = 1, strikers = { 0x81 } } } }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    local d = r.deaths[1]
    check(d and d.flags.reinforcement, false, "same phase: the killer fell after its kill")
    check(d and d.cause, "rng_tail", "same phase: the plan's 30% was the roll")
    -- the killer's class, read from the board before the death (it fell on the counter, so the
    -- board after has none): what a retry keys it by, ADR 0399; and the fight showed it
    check(d and d.killerClass, 0x0E, "same phase: the killer's class is recorded")
    local shown = false
    for _, e in ipairs(r.enemies_seen) do
        if e.id == 0x81 and e.classId == 0x0E then shown = true end
    end
    check(shown, true, "same phase: the killer is among the enemies seen")
end

-- test_the_planner_is_told_every_enemy_seen (#510 PR A, the fog rule): opts.seen holds every
-- red a board showed out of fog this attempt, slot -> charId, and never one only ever fogged.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10),
                                   unit(0x82, 1, "red", 9, 9, 10) } }
    for _, u in ipairs(g.units) do
        if u.id == 0x82 then u.fogged = true end
    end
    local got
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board, _, _, opts)
            got = got or opts.seen
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } }
        end,
    }
    Botrun.run(g.api)
    check(got and got[0x81], 0x81, "seen: a red in sight, by slot, its charId")
    check(got and got[0x82], nil, "seen: not one only ever fogged")
    -- nor one a retry remembers (ADR 0399): the fog read's enemies seen are this attempt's alone,
    -- so a remembered unit is not also its stand-in for what the fog may hide
    local g2 = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x82, 1, "red", 9, 9, 10) } }
    g2.units[2].fogged = true
    g2.api.style.memory = Fakeline.memory({ enemies = { { id = 0x82, charId = 0x82, classId = 1 } } })
    got = nil
    g2.api.Planner = g.api.Planner
    Botrun.run(g2.api)
    check(got and got[0x82], nil, "seen: not one only remembered")
end

-- test_the_planner_is_told_the_owed_recruits_a_retry_saw_arrive (#683, ADR 0436): opts.pending
-- holds the remembered arrivals (Timeline.arrivals) of units the game owes us, and no other.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10) },
                         recruits = { 0x30 } }
    g.api.style.memory = Fakeline.memory({ arrivals = { { charId = 0x30, x = 9, y = 9, turn = 5 },
                                                       { charId = 0x82, x = 8, y = 8, turn = 3 } } })
    local got
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board, _, _, opts)
            got = got or opts.pending
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } }
        end,
    }
    Botrun.run(g.api)
    check(got and #got, 1, "pending: only the owed one of the remembered arrivals")
    check(got and got[1].charId .. "@" .. got[1].x .. "," .. got[1].y .. " t" .. got[1].turn,
          "48@9,9 t5", "pending: its tile and turn")
end

-- #741: an owed recruit a retry saw our act load (`by`) has no turn to end its goal, so once it
-- has come this attempt it is never pending again, gone or not.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10) },
                         recruits = { 0x30 },
                         enemy = function(g)
                             if g.turn == 1 then g.units[#g.units + 1] = unit(0x30, 2, "red", 9, 9, 10) end
                             if g.turn == 2 then table.remove(g.units, #g.units) end
                             return {}
                         end }
    g.api.style.memory = Fakeline.memory({ arrivals = {
        { charId = 0x30, x = 9, y = 9, turn = 4, by = { act = "door", x = 7, y = 7 } } } })
    local pending = {}
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board, _, _, opts)
            if pending[board.turn] == nil then pending[board.turn] = #(opts.pending or {}) end
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } }
        end,
    }
    g.turnsLeft = 4
    Botrun.run(g.api)
    check(pending[1], 1, "before it comes: pending")
    check(pending[2], 0, "on the board: no longer pending")
    check(pending[3], 0, "gone again: never pending again")
end

-- #713 fix 3 (review of PR #740): the arrivals are built at the phase start of a fog chapter
-- even when the fog hides nothing then; a plan that moves a unit away hides tiles, and its fog
-- read would build them inside the plan's sandbox (sight.arrivalUnits refuses that).
do
    local built = 0
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10) } }
    local mk = g.api.sight
    g.api.sight = function()
        local s = mk()
        s.fogChapter = function() return true end
        s.unseen = function() return {} end
        s.arrivalUnits = function() built = built + 1; return {} end
        return s
    end
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } }
        end,
    }
    Botrun.run(g.api)
    check(built > 0, true, "arrivals: built at a fog chapter's phase start, nothing hidden yet")
end

-- #764: the planner is told the tiles every player phase so far began with in fog (neverSeen,
-- narrowed each phase), and a remembered loss's lookahead calls spend their own attempt budget
-- (budget.remembered), the triggers' theirs (budget.attempt)
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10) },
                         turnsLeft = 3 }
    local mk = g.api.sight
    local unseenOn = { { ["1,1"] = true, ["2,2"] = true, ["3,3"] = true },
                       { ["2,2"] = true, ["3,3"] = true, ["4,4"] = true },
                       { ["3,3"] = true, ["4,4"] = true } }
    g.api.sight = function()
        local s = mk()
        s.fogChapter = function() return true end
        s.unseen = function() return {} end
        s.unseenSet = function() return unseenOn[math.min(g.turn, 3)] end
        return s
    end
    local seen, budgets = {}, {}
    g.api.Planner = {
        LOOK_ATTEMPT = 100,
        surprise = function() return "the plan is played out" end,
        plan = function(_, board, _, _, opts)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local keys = {}
            for k in pairs(opts.neverSeen or {}) do keys[#keys + 1] = k end
            table.sort(keys)
            seen[board.turn] = table.concat(keys, " ")
            budgets[board.turn] = opts.budget.attempt .. "/" .. opts.budget.remembered
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            -- turn 1: a remembered loss's read (3 calls); turn 2: a trigger's (2 calls)
            local look = board.turn == 1 and { calls = 3, remembered_calls = 3 }
                or { calls = 2 }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } },
                { look = look }
        end,
    }
    Botrun.run(g.api)
    check(seen[1], "1,1 2,2 3,3", "never seen: the first phase's hidden tiles")
    check(seen[3], "3,3", "never seen: narrowed by every phase, not the last one's alone")
    check(budgets[1], "100/100", "budget: none spent yet")
    check(budgets[2], "100/97", "budget: a remembered loss's read spends its own")
    check(budgets[3], "98/97", "budget: a trigger's read spends the attempt's")
end

-- #724: attempt 1 (no memory) is told the arrival a turn event's script makes (sight.scriptedUnits);
-- one a retry saw (memory) wins over the scripted one; an unowed one is not told.
do
    local asked, owedSeen = false, nil
    local function told(memory, owes)
        local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10) },
                             recruits = owes or { 0x30 } }
        g.api.style.memory = memory
        local mk = g.api.sight
        g.api.sight = function()
            local s = mk()
            s.scriptedUnits = function()
                asked = true
                return { removals = {}, arrivals = { { charId = 0x30, x = 7, y = 7, turn = 5, boardTurn = 5 },
                                                     { charId = 0x82, x = 8, y = 8, turn = 3, boardTurn = 3 } } }
            end
            return s
        end
        local got
        g.api.Planner = {
            surprise = function() return "the plan is played out" end,
            plan = function(_, board, _, _, opts)
                got = got or opts.pending
                owedSeen = owedSeen or opts.owedRecruits
                for _, u in ipairs(board.units) do
                    if u.faction == "blue" and u.acted then return nil end
                end
                local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
                return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true } }
            end,
        }
        Botrun.run(g.api)
        return got
    end
    local got = told(nil)
    check(got and #got, 1, "scripted: attempt 1 is told the owed arrival, not the unowed")
    check(got and got[1] and got[1].x .. "," .. got[1].y, "7,7", "scripted: at the script's tile")
    check(owedSeen and owedSeen[0x30], true, "scripted: the planner is told the owed set (opts.owedRecruits)")
    asked = false
    local none = told(nil, {})
    -- the scan runs once at the first phase all the same: it dates every arrival (#741,
    -- M.timedArrival); with nothing owed it gives the planner no pending recruit
    check(asked, true, "scripted: nothing owed, the scripts are still read once")
    check(none == nil or #none == 0, true, "scripted: nothing owed, nothing pending")
    got = told(Fakeline.memory({ arrivals = { { charId = 0x30, x = 9, y = 9, turn = 6 } } }))
    check(got and #got == 1 and got[1].x, 9, "scripted: a remembered arrival wins")
end

-- A memory of arrivals given to a run whose api cannot say who is owed (no recruits()) is a fault,
-- not "no pending recruits" (ADR 0436).
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 5, 5, 10) } }
    g.api.style.memory = Fakeline.memory({ arrivals = { { charId = 0x30, x = 9, y = 9, turn = 5 } } })
    g.api.Planner = { surprise = function() return "the plan is played out" end,
                      plan = function() return nil end }
    local ok = Botrun.run(g.api)
    check(ok, false, "arrivals without recruits(): not a finished run")
    check(recordOf(g).outcome, "crashed", "arrivals without recruits(): recorded as crashed")
end

-- test_enemy_phase_death_graded_by_the_committed_plan (#717, reverses #510 PR A): a unit's
-- enemy-phase death is graded by the phase's last plan, the one the enemy phase was played
-- against; the plan that moved it is kept beside it (mover_predicted, mover_ref), never graded.
do
    local function run(moveFirst)
        local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 2, 20),
                                       unit(0x03, 2, "blue", 0, 3, 20), unit(0x81, 0, "red", 0, 1, 10) },
                             enemy = function(g, find)
                                 local u = find(0x01)
                                 u.hp, u.dead, u.onField = 0, true, false
                                 g.killNow = true
                                 return {}
                             end }
        g.api.killed = function()
            if not g.killNow or g.told then return {} end
            g.told = true
            return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81, killerId = 0x81,
                       phase = "enemy" } }
        end
        g.api.Planner = {
            surprise = function() return "the plan is played out" end,
            plan = function(_, board)
                local left, n = {}, 0
                for _, u in ipairs(board.units) do
                    if u.faction == "blue" and u.onField and not u.acted then left[u.id], n = u, n + 1 end
                end
                local id = (moveFirst and left[0x01]) and 0x01 or (left[0x02] and 0x02)
                    or (left[0x03] and 0x03) or nil
                if not id then return nil end
                -- the first plan read 0x01 at 30%; every replan after it, at 90%
                local die = n == 3 and 0.3 or 0.9
                local a = { unit = id, unitId = id, act = "wait", move = { x = left[id].x, y = left[id].y } }
                return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                            predict = { { id = 0x01, charId = 0x01, x = 0, y = 0, hp = 20, die = die,
                                          taken = 6, strikes = 1, strikers = { 0x81 } } } }
            end,
        }
        Botrun.run(g.api)
        return recordOf(g).deaths[1]
    end
    local d = run(true)
    check(d and d.predicted, 0.9, "moved by the first plan: graded by the replan's 90%")
    check(d and d.plan_ref, 3, "and its plan_ref is the committed plan (the third), not the mover")
    check(d and d.mover_predicted, 0.3, "the mover's 30% kept beside it")
    check(d and d.mover_ref, 1, "and the mover's ref (the first plan made)")
    d = run(false)
    check(d and d.predicted, 0.9, "moved by no plan: the phase's last plan")
    check(d and d.mover_predicted, nil, "and no mover read")
end

-- test_enemy_phase_death_graded_by_the_weighted_read (#717): a death is graded by the chance
-- the plan's admission read (`protected[].die`, every way), not by the likeliest way's
-- `predict.die`. vanilla Ch15 b640e-cs-s4005 a1 t25: Cormag (0x0E) read 0 on the likeliest
-- way and 0.041 weighted, and was graded a 0% blindspot. A unit the plan does not protect (an
-- allied green) is still read from its predict.
do
    local plan = committed { predict = { { id = 0x01, die = 0, strikers = { 0x81 } } } }
    plan.protected = { { id = 0x01, charId = 0x01, die = 0.041 } }
    local d = Botrun.grade(death(), plan, nil, nil, {})
    check(d.predicted, 0.041, "the weighted read, not the likeliest way's 0")
    check(d.cause, "rng_tail", "a weighted chance above 0 is a tail, not a blindspot")
    local admits = dofile(here .. "planner.lua").admits
    d = Botrun.grade(death(), plan, nil, 0.01, {}, nil, nil, admits)
    check(d.over_cap, true, "and graded against the cap by it")
    local green = death { faction = "green", charId = 0x41, id = 0x41 }
    d = Botrun.grade(green, committed { predict = { { id = 0x41, die = 0.3,
                                                      strikers = { 0x81 } } } }, nil, nil, {})
    check(d.predicted, 0.3, "an unprotected green: its predict")
    -- a green whose death ends the game is protected: its weighted read
    local vip = committed { predict = { { id = 0x41, die = 0, strikers = { 0x81 } } } }
    vip.protected = { { id = 0x41, charId = 0x41, die = 0.2 } }
    d = Botrun.grade(death { faction = "green", charId = 0x41, id = 0x41 }, vip, nil, 0.01,
                     { [0x41] = true }, nil, nil, admits)
    check(d.predicted, 0.2, "a game-over green: its protected read")
    check(d.over_cap, true, "and its cap")
    -- the lookahead's second phase is in the read (Nicolas's call on #717: first plus second)
    plan.protected = { { id = 0x01, charId = 0x01, die = 0.5, first = 0, second = 0.5 } }
    d = Botrun.grade(death(), plan, nil, nil, {})
    check(d.predicted, 0.5, "the two-phase read, not the next phase's alone")
    -- the plan's own counters were resolved before the enemy phase: a unit that died in it
    -- lived through them, so its read is given that (#737's review). All of a 30% read in its
    -- counter is a 0 read of the enemy phase; 0.6 with 0.2 of it a counter is 0.5
    plan.protected = { { id = 0x01, charId = 0x01, die = 0.3, counter = 0.3 } }
    d = Botrun.grade(death(), plan, nil, 0.01, {}, nil, nil, admits)
    check(d.predicted, 0, "a counter-only risk, resolved: 0")
    check(d.over_cap, false, "and under the cap, not over it")
    plan.protected = { { id = 0x01, charId = 0x01, die = 0.6, counter = 0.2 } }
    d = Botrun.grade(death(), plan, nil, nil, {})
    check(math.abs(d.predicted - 0.5) < 1e-12, true, "(0.6 - 0.2) / (1 - 0.2)")
    -- a berserk-phase death (the player phase's, judged with the enemy phase) reads it too
    plan.protected = { { id = 0x01, charId = 0x01, die = 0.041 } }
    plan.snapshot = { { id = 0x01, charId = 0x01, faction = "blue" },
                      { id = 0x05, charId = 0x0A, faction = "blue" } }
    d = Botrun.grade(death { killer = 0x0A, killerId = 0x05, phase = "player" }, plan,
                     { unitId = 0x04, die = 0 }, nil, {})
    check(d.predicted, 0.041, "berserk phase: the weighted read")
    -- the mover is read the same way, and kept apart; the same plan twice is the same read
    d = Botrun.grade(death(), plan, nil, nil, {}, nil, nil, nil, plan)
    check(d.mover_predicted, d.predicted, "mover = the committed plan: the same read")
    check(d.mover_ref, d.plan_ref, "and the same ref")
    -- no plan: no read, never zero
    check(Botrun.deathRead(nil, 0x01), nil, "no plan: nil")
    -- an unchanged guard (ADR 0470): a record whose `die` the later phases raised is graded on
    -- its `capDie`. That the planner's record carries the next phase alone there (ADR 0515) is
    -- test_bot's wear test, which grades a played plan through M.deathRead
    check(Botrun.deathRead({ protected = { { id = 0x01, die = 0.9, capDie = 0.02 } } }, 0x01), 0.02,
          "extended plan: the cap's own reading")
    -- the fallback anomaly's `max_die` (ADR 0515): the largest death admission read, capDie
    -- where the record has one, not the rank's wear- and lookahead-raised max_die
    check(Botrun.capMax and Botrun.capMax({ protected = { { id = 1, die = 0.9, capDie = 0.1 },
                                                         { id = 2, die = 0.2 } } }), 0.2,
          "capMax: the admission's largest death")
    check(Botrun.capMax and Botrun.capMax(nil), 0, "capMax: no plan, 0")
    -- stage 1 reads the wear (`capWear`), stage 2 the next phase (ADR 0517)
    local entry = { protected = { { id = 1, die = 0.9, capDie = 0.1, capWear = 0.6 } } }
    check(Botrun.capMax(entry, 1) .. " " .. Botrun.capMax(entry, 2) .. " " .. Botrun.capMax(entry),
          "0.6 0.1 0.1", "capMax: stage 1 the wear's read, stage 2 and the default the next phase's")
    -- stage 3 the next phase's with the fog read taken out (ADR 0529): 0.6 = 1 - 0.8 * 0.5
    local fogged = { protected = { { id = 1, die = 0.6, capDie = 0.6, fog = 0.5, bare = 0.2 } } }
    check(string.format("%.2f %.2f", Botrun.capMax(fogged, 3), Botrun.capMax(fogged, 2)), "0.20 0.60",
          "capMax: stage 3 reads the death without its fog")
end

-- test_only_a_protected_death_has_a_cap (FR-009): the cap is on blue units and on units whose
-- death ends the game; an allied green's death is graded with no cap, so never over it.
do
    local green = death { faction = "green", charId = 0x41, id = 0x41 }
    local admits = dofile(here .. "planner.lua").admits
    local d = Botrun.grade(green, committed { predict = { { id = 0x41, die = 0.3,
                                                            strikers = { 0x81 } } } },
                           nil, 0.01, { [0x01] = true }, nil, nil, admits)
    check(d.cap, nil, "an allied green has no cap")
    check(d.over_cap, nil, "and so no over-cap verdict")
    local vip = death { faction = "green", charId = 0x41, id = 0x41 }
    d = Botrun.grade(vip, committed {}, nil, 0.01, { [0x41] = true }, nil, nil, admits)
    check(d.cap, 0.01, "a game-over green has its style's cap")
    d = Botrun.grade(death(), committed {}, nil, 0.01, {}, nil, nil, admits)
    check(d.cap, 0.01, "a blue has its style's cap")
    -- a cap with no test to apply it is a fault, never a death left ungraded (FR-010)
    local ok, err = pcall(Botrun.grade, death(), committed {}, nil, 0.01, {})
    check(ok, false, "a cap without admits raises")
    check(tostring(err):find("admits", 1, true) ~= nil, true, "and says why")
    -- graded by the planner's own admission: a sum a few ulps over the cap is at it
    local Planner = dofile(here .. "planner.lua")
    d = Botrun.grade(death(), committed { predict = { { id = 0x01, die = 0.05 + 1e-15,
                                                        strikers = { 0x81 } } } },
                     nil, 0.05, {}, nil, nil, Planner.admits)
    check(d.over_cap, false, "dust: graded as the planner admitted it")
end

-- test_a_fallback_plan_and_its_death_are_graded_against_the_cap (#510 step 9 PR-C, FR-011):
-- the planner's careful cap (1%) reaches the death's grade, a 30% prediction is over it, and
-- a committed FALLBACK_SACRIFICE plan is an anomaly on its turn.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 5, 20),
                                   unit(0x81, 0, "red", 0, 1, 10) },
                         enemy = function(g, find)
                             local u = find(0x01)
                             u.hp, u.dead, u.onField = 0, true, false
                             g.over = true
                             return {}
                         end }
    g.api.killed = function()
        if g.told then return {} end
        g.told = true
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81, killerId = 0x81,
                   phase = "enemy" } }
    end
    g.api.Planner = {
        styleCap = dofile(here .. "planner.lua").styleCap,   -- careful: 0.01
        admits = dofile(here .. "planner.lua").admits,
        surprise = function() return "the plan is played out" end,
        plan = function(_, board)
            -- each blue yet to act gets its own plan: two plans over the cap on turn 1
            local u
            for _, x in ipairs(board.units) do
                if x.faction == "blue" and not x.acted and not u then u = x end
            end
            if not u then return nil end
            local a = { unit = u.id, unitId = u.id, act = "wait", move = { x = u.x, y = u.y } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                        fallback = "FALLBACK_SACRIFICE",
                        -- unit 1's die the wear raised to 0.9; admission read its 0.3
                        rank = { admitted = false, max_die = u.id == 0x01 and 0.9 or 0.2,
                                 max_exceed = 0.29 },
                        protected = { { id = u.id, die = u.id == 0x01 and 0.9 or 0.2,
                                        capDie = u.id == 0x01 and 0.3 or 0.2 } },
                        predict = { { id = 0x01, charId = 0x01, x = 0, y = 0, hp = 20, die = 0.3,
                                      taken = 20, strikes = 1, strikers = { 0x81 } } } }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    local d = r.deaths[1]
    check(d and d.cap, 0.01, "cap: the style's cap reaches the grade")
    check(d and d.over_cap, true, "cap: 30% is over careful's 1%")
    check(d and d.cause, "over_cap", "cap: so the cause is over_cap")
    local fb
    for _, x in ipairs(r.anomalies) do
        if x.kind == "fallback_sacrifice" then fb = x end
    end
    check(fb and fb.turn, 1, "fallback: an anomaly on the turn it was committed")
    check(fb and fb.max_die, 0.3, "fallback: with the largest death chance admission accepted")
    check(fb and fb.max_die_all, 0.9, "fallback: and the rank's, the wear in it, apart (ADR 0515)")
    local n = 0
    for _, x in ipairs(r.anomalies) do
        if x.kind == "fallback_sacrifice" then n = n + 1 end
    end
    check(n, 1, "fallback: one anomaly a turn, however often it replans")
    check(fb and fb.plans, 2, "fallback: counting the plans made over the cap that turn")
end

-- test_stage2_admits_are_counted (ADR 0517): a committed plan the planner's stage 2 admitted (its
-- rank's admit_stage) is counted in the attempt's `stage2_admits`; a stage 1 plan is not.
do
    local function count(stage)
        local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 0, 1, 10) },
                             enemy = function(g) g.over = true return {} end }
        g.api.Planner = {
            styleCap = dofile(here .. "planner.lua").styleCap,   -- careful: 0.01
            admits = dofile(here .. "planner.lua").admits,
            surprise = function() return "the plan is played out" end,
            plan = function(_, board)
                local u
                for _, x in ipairs(board.units) do
                    if x.faction == "blue" and not x.acted and not u then u = x end
                end
                if not u then return nil end
                local a = { unit = u.id, unitId = u.id, act = "wait", move = { x = u.x, y = u.y } }
                return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                            rank = { admitted = true, admit_stage = stage }, protected = {},
                            predict = {} }
            end,
        }
        Botrun.run(g.api)
        local r = recordOf(g)
        return r.stage2_admits, r.stage3_admits
    end
    check(count(2), 1, "stage 2: the plan it admitted is counted")
    check(count(1), 0, "stage 2: a stage 1 plan is not")
    check(select(2, count(3)), 1, "stage 3: the plan it admitted is counted (ADR 0529)")
    check(count(3), 0, "stage 3: and not as stage 2's")
end

-- test_fallback_anomaly_names_its_stage (ADR 0517): the playout judge can play a plan over the cap
-- while stage 1 still holds (a plan passes it), so the plan was refused on the wear read; the
-- anomaly says the stage and reads `max_die` as that stage does.
do
    local function anomalyOf(stage)
        local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 0, 1, 10) },
                             enemy = function(g) g.over = true return {} end }
        g.api.Planner = {
            styleCap = dofile(here .. "planner.lua").styleCap,   -- careful: 0.01
            admits = dofile(here .. "planner.lua").admits,
            surprise = function() return "the plan is played out" end,
            plan = function(_, board)
                local u
                for _, x in ipairs(board.units) do
                    if x.faction == "blue" and not x.acted and not u then u = x end
                end
                if not u then return nil end
                local a = { unit = u.id, unitId = u.id, act = "wait", move = { x = u.x, y = u.y } }
                return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                            fallback = "FALLBACK_SACRIFICE",
                            rank = { admitted = false, stage = stage, max_die = 0.9, max_exceed = 0.5 },
                            protected = { { id = u.id, die = 0.9, capDie = 0.3, capWear = 0.6 } },
                            predict = {} }
            end,
        }
        Botrun.run(g.api)
        for _, x in ipairs(recordOf(g).anomalies) do
            if x.kind == "fallback_sacrifice" then return x end
        end
    end
    local one, two = anomalyOf(1), anomalyOf(2)
    check(one and one.stage .. " " .. one.max_die, "1 0.6", "fallback stage 1: the wear's read, named")
    check(two and two.stage .. " " .. two.max_die, "2 0.3", "fallback stage 2: the next phase's read")
end

-- test_missed_reasons_under_the_planner: offered and never taken is skipped; closed by another
-- side before any offer is closed; never offered is never_offered; a Talk never offered is
-- not_reached.
do
    local tiles = { { x = 9, y = 0, kind = "visit" }, { x = 0, y = 9, kind = "visit" },
                    { x = 5, y = 5, kind = "chest" } }
    local open = { tiles[1], tiles[2], tiles[3] }
    local g = fakeGame { units = standoff(), turnsLeft = 3, recruits = { 0x31 },
                         explorable = open,
                         enemy = function(g)
                             if g.turn == 1 then table.remove(open, 3) end   -- pillaged
                             return {}
                         end }
    g.api.Planner = {
        surprise = function() return "the plan is played out" end,
        plan = function(_, board)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local a = { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } }
            return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                        explore = { { x = 9, y = 0, die = 0 } } }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    local why = {}
    for _, m in ipairs(r.missed_rewards) do why[m.x .. "," .. m.y] = m.reason end
    check(why["9,0"], "skipped", "reasons: offered, never taken")
    check(why["5,5"], "closed", "reasons: closed by another side before any offer")
    check(why["0,9"], "never_offered", "reasons: never offered")
    check(r.missed_recruits[1] and r.missed_recruits[1].reason, "not_reached",
          "reasons: a Talk never offered")
end

-- test_a_bait_loop: an enemy drawn between two tiles for four turns is an anomaly, once.
do
    local g = fakeGame { units = standoff(), turnsLeft = 7, enemy = function(g, find)
        local e = find(0x81)
        e.x = e.x == 9 and 8 or 9
        return {}
    end }
    Botrun.run(g.api)
    local r = recordOf(g)
    local n = 0
    for _, a in ipairs(r.anomalies) do
        if a.kind == "bait_loop" then n = n + 1; check(a.turn, 4, "bait loop: on the fourth turn") end
    end
    check(n, 1, "bait loop: once")
end

-- ADR 0525: each turn-event guard the scan could not read is in the record, once an attempt, as a
-- guard_unread anomaly naming the event and the condition.
do
    local g = fakeGame { units = standoff(), turnsLeft = 4 }
    local mk = g.api.sight
    g.api.sight = function()
        local s = mk()
        s.scriptedUnits = function()
            return { arrivals = {}, removals = {}, unread = {
                { script = 0x08007400, at = 0x08007404, eventTurn = 3, phase = "blue",
                  cond = "BEQ slot C (CHECKVARIOUS sub 4), slot 0 = 0" } } }
        end
        return s
    end
    Botrun.run(g.api)
    local got = {}
    for _, a in ipairs(recordOf(g).anomalies) do
        if a.kind == "guard_unread" then got[#got + 1] = string.format("%d %X %s", a.turn, a.script, a.cond) end
    end
    check(table.concat(got, "|"), "3 8007400 BEQ slot C (CHECKVARIOUS sub 4), slot 0 = 0",
          "guard_unread: each unread guard in the record, once an attempt")
end

-- test_the_record_sums_the_lookahead (T064, FR-018): each decision's lookahead cost is summed
-- into rec.lookahead, and the planner is told the attempt's calls left (Planner.LOOK_ATTEMPT
-- less those spent).
do
    local Planner = dofile(here .. "planner.lua")
    local g = fakeGame { units = rout() }
    local left = {}
    g.api.Planner = {
        surprise = Planner.surprise, LOOK_ATTEMPT = Planner.LOOK_ATTEMPT,
        plan = function(_, board, _, _, opts)
            left[#left + 1] = opts.budget.attempt
            local look = { decisions = 1, triggered = 1, extended = 1, skipped_budget = 0,
                           calls = 3, cpu_s = 0.5 }
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil, nil, { look = look } end
            end
            local acts = { { unit = 0x01, unitId = 0x01, act = "attack", target = 0x81,
                             targetId = 0x81, move = { x = 0, y = 0 } } }
            return acts[1], { acts = acts, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                              lookahead = { trigger = { "boss" }, extended = true, calls = 3 } },
                { look = look }
        end,
    }
    local traced
    g.api.trace = function(ev)
        if ev.t == "plan" and ev.lookahead then traced = ev.lookahead end
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(traced and traced.trigger[1], "boss", "the plan's trace says what triggered it")
    local n = #left
    check(n >= 2, true, "more than one decision")
    check(r.lookahead.decisions, n, "every decision counted")
    check(r.lookahead.calls, 3 * n, "their calls summed")
    check(r.lookahead.cpu_s, 0.5 * n, "and their CPU")
    check(left[1], Planner.LOOK_ATTEMPT, "the first is told the whole attempt budget")
    check(left[2], Planner.LOOK_ATTEMPT - 3, "the next what the first left")
end

-- test_the_trace_names_the_gentle_acts_offered (#730, ADR 0453): the plan's trace record carries
-- the recruit-sparing acts the menus kept, so a replay shows whether one was offered and which
-- was played.
do
    local g = fakeGame { units = rout() }
    local gentle = { { unit = 0x01, act = "attack", slot = 2, x = 0, y = 0, target = 0x81 } }
    g.api.Planner = {
        surprise = function() return 0 end,
        plan = function(_, board)
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil end
            end
            local acts = { { unit = 0x01, unitId = 0x01, act = "attack", target = 0x81,
                             targetId = 0x81, move = { x = 0, y = 0 } } }
            return acts[1], { acts = acts, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                              gentle = gentle }
        end,
    }
    local traced
    g.api.trace = function(ev)
        if ev.t == "plan" and ev.gentle then traced = ev.gentle end
    end
    Botrun.run(g.api)
    check(traced and traced[1].act .. "#" .. traced[1].slot, "attack#2",
          "the plan's trace carries the gentle acts offered")
end

-- test_an_exhausted_lookahead_is_an_anomaly (#570): a decision the attempt's budget left one
-- phase deep is visible in the record -- one lookahead_budget anomaly an attempt, on the first
-- such turn, counting every decision skipped -- not only as a sum in rec.lookahead. The wear's
-- budget the same (ADR 0421): one wear_budget anomaly counting every plan it left unread.
do
    local Planner = dofile(here .. "planner.lua")
    local g = fakeGame { units = rout() }
    g.api.Planner = {
        surprise = Planner.surprise, LOOK_ATTEMPT = 0,
        plan = function(_, board)
            local look = { decisions = 1, triggered = 1, extended = 0, skipped_budget = 1,
                           calls = 0, cpu_s = 0, wear = 0, wear_cpu_s = 0, wear_skipped = 2 }
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and u.acted then return nil, nil, { look = look } end
            end
            local acts = { { unit = 0x01, unitId = 0x01, act = "attack", target = 0x81,
                             targetId = 0x81, move = { x = 0, y = 0 } } }
            return acts[1], { acts = acts, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                              lookahead = { trigger = { "boss" }, skipped = true, calls = 0 } },
                { look = look }
        end,
    }
    Botrun.run(g.api)
    local r = recordOf(g)
    local seen = { lookahead_budget = {}, wear_budget = {} }
    for _, a in ipairs(r.anomalies) do
        if seen[a.kind] then table.insert(seen[a.kind], a) end
    end
    check(r.lookahead.skipped_budget > 1, true, "more than one decision skipped")
    for kind, sum in pairs({ lookahead_budget = r.lookahead.skipped_budget,
                             wear_budget = r.lookahead.wear_skipped }) do
        local s = seen[kind]
        check(#s, 1, "one " .. kind .. " anomaly an attempt")
        check(s[1] and s[1].skipped, sum, kind .. " counting every skip")
        check(s[1] and s[1].turn ~= nil and s[1].turn > 0, true, kind .. " on the turn it first ran out")
    end
end

-- The diagnostic replay (#510 step 9 PR F, T072/T074, FR-019): the attempt played again from
-- the same start, matched against its original trace up to the pinned decision `ref`, then
-- the diagnostic's plan played there. A in the rout attacks from (0,0) and the enemy phase
-- kills a unit standing on (0,0) on turn 1; the forced wait on (0,1) avoids that.
local Planner = dofile(here .. "planner.lua")
local function deadly(g, find)
    local a = find(0x01)
    if g.turn == 1 and a and not a.dead and a.x == 0 and a.y == 0 then
        a.hp, a.dead, a.onField = 0, true, false
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81 } }
    end
    return {}
end
-- the planner the original run played: A attacks from where it stands; nothing once A acted
local function attacker(seen)
    return {
        surprise = Planner.surprise, key = Planner.key, keysOf = Planner.keysOf,
        unkey = Planner.unkey, offeredByKey = Planner.offeredByKey,
        plan = function(_, board, _, _, opts)
            if seen then seen[#seen + 1] = opts and opts.diag or "baseline" end
            for _, u in ipairs(board.units) do
                if u.id == 0x01 and u.onField and not u.acted then
                    local acts = { { unit = 0x01, unitId = 0x01, act = "attack", target = 0x81,
                                     targetId = 0x81, move = { x = 0, y = 0 } } }
                    return acts[1], { acts = acts, expect = { { hp = 20 } },
                                      enemies = { [0x81] = true } }, { phases = 1, averaged = 0 }
                end
            end
            return nil, nil, { phases = 0, averaged = 0 }
        end,
    }
end
local function original()
    local g = fakeGame { units = rout(), enemy = deadly }
    local evs = {}
    g.api.Planner = attacker()
    g.api.trace = function(ev) evs[#evs + 1] = Json.decode(Json.encode(ev)) end
    Botrun.run(g.api)
    return evs
end
local function replay(diag, seen, tweak)
    local g = fakeGame { units = rout(), enemy = deadly }
    g.api.Planner = attacker(seen)
    g.api.diag = diag
    if tweak then tweak(g) end
    local ok, why, rec = Botrun.run(g.api)
    local diags, botruns = {}, 0
    for _, l in ipairs(g.emitted) do
        if l:sub(1, #Botrun.DIAG_PREFIX) == Botrun.DIAG_PREFIX then
            diags[#diags + 1] = Json.decode(l:sub(#Botrun.DIAG_PREFIX + 1))
        elseif l:sub(1, #Botrun.PREFIX) == Botrun.PREFIX then
            botruns = botruns + 1
        end
    end
    return diags, botruns, rec, g, ok, why
end
local failure = { charId = 0x01, turn = 1 }
local run = { game = "fake", chapter = 1, seed = 7, attempt = 1 }

-- test_a_diagnostic_writes_only_its_DIAG_line: no BOTRUN record, no record handed back (the
-- retry memory and the campaign's endpoint read it), one DIAG line
do
    local evs = original()
    local diags, botruns, rec = replay({ ref = 1, mode = "force", force = { "1>wait@0,1>nil" },
                                        failure = failure, run = run, original = evs })
    check(botruns, 0, "a diagnostic emits no BOTRUN record")
    check(rec, nil, "and hands no record back: no retry memory, no endpoint, no label")
    check(#diags, 1, "one DIAG line")
    local d = diags[1] or {}
    check(d.matched, true, "the replay matched the original trace up to the pinned decision")
    check(d.mode, "force", "the mode is named")
    check(d.ref, 1, "and the pinned decision")
    check(d.run and d.run.seed, 7, "and the original attempt's identity")
    check(d.baseline and d.baseline[1], "1>attack@0,0>129", "the baseline is the planner's plan")
    check(d.chosen and d.chosen[1], "1>wait@0,1>nil", "the forced plan was played")
    check(d.differs, true, "and it differs from the baseline")
    check(d.avoided, true, "standing off (0,0) avoids the turn-1 death")
    check(d.failure and d.failure.turn, 1, "the failure tested is named")
end

-- test_a_replay_that_leaves_its_original_is_unmatched: the original's turn-1 snapshot says A
-- had other HP, so the replay is not the same attempt: matched is false, said, never a witness
do
    local evs = original()
    for _, e in ipairs(evs) do
        if e.t == "phase" then e.units[1].hp = 19; break end
    end
    local seen = {}
    local diags, botruns = replay({ ref = 1, mode = "force", force = { "1>wait@0,1>nil" },
                                    failure = failure, run = run, original = evs }, seen)
    check(botruns, 0, "an unmatched diagnostic writes no record either")
    check(diags[1] and diags[1].matched, false, "a replay off its original is unmatched")
    check(diags[1] and diags[1].avoided, false, "and witnesses nothing")
    -- it stops at the first difference: the turn-1 snapshot, before any decision is asked for
    check(#seen, 0, "a replay that left its original plays on no further")
    check(diags[1] and diags[1].why:match("^unmatched") ~= nil, true, "and says why it stopped")
end

-- test_chosen_is_what_was_played: a forced plan whose second key has no unit to play it
-- (unit 3 is not on the field) is broken there; `chosen` holds only the act played
do
    local diags = replay({ ref = 1, mode = "force", force = { "1>wait@0,1>nil", "3>wait@4,4>nil" },
                           failure = failure, run = run, original = original() })
    local d = diags[1] or {}
    check(d.chosen and #d.chosen, 1, "chosen holds the acts played, not the forced list")
    check(d.chosen and d.chosen[1], "1>wait@0,1>nil", "the first forced act was played")
    check(d.broken, "3>wait@4,4>nil", "the key that could not be played is named")
end

-- #642 review (PR #643, finding 1): a decision that played a strike's spare names it by its key,
-- the weapon's slot last ("#1"); a forced replay of that key plays the strike with that weapon.
-- It raised before ("not an act key": unkey read no slot), and the slot would have been lost.
do
    local played
    local diags = replay({ ref = 1, mode = "force", force = { "1>attack@0,0>129#1" },
                           failure = failure, run = run, original = original() }, nil,
                         function(g)
                             local act = g.api.act
                             g.api.act = function(a, ...)
                                 played = played or a
                                 return act(a, ...)
                             end
                         end)
    local d = diags[1] or {}
    check(d.chosen and d.chosen[1], "1>attack@0,0>129#1", "#642: a spare's forced key is played")
    check(played and played.slot, 1, "#642: with the weapon its key names")
end

-- #770 review (finding 9): a forced Talk no candidate offered is built from its key, which carries
-- no price; a paid hire's (Bot.hirePrice) is set on it, so the planner charges it as it charges
-- the offered Talk
do
    local played
    replay({ ref = 1, mode = "force", force = { "1>talk@0,1>129" },
             failure = failure, run = run, original = original() }, nil,
           function(g)
               local sight = g.api.sight
               g.api.sight = function()
                   local s = sight()
                   s.talkPrice = function(_, t) return t.id == 0x81 and 5000 or 0 end
                   return s
               end
               local act = g.api.act
               g.api.act = function(a, ...)
                   played = played or a
                   return act(a, ...)
               end
           end)
    check(played and played.act, "talk", "forced talk: played")
    check(played and played.hirePrice, 5000, "forced talk: carries its hire")
end

-- test_a_forced_act_with_no_unit_witnesses_nothing: the replay stops at the pin, nothing was
-- played, so nothing was avoided
do
    local diags = replay({ ref = 1, mode = "force", force = { "3>wait@4,4>nil" },
                           failure = failure, run = run, original = original() })
    local d = diags[1] or {}
    check(d.avoided, false, "a forced plan never played avoids nothing")
    check(d.chosen and #d.chosen, 0, "and played nothing")
    check(d.broken, "3>wait@4,4>nil", "its key is named")
end

-- #699 review: a forced Take that finds no key in the convoy for the unit raises, naming the key,
-- instead of being dropped as an act no unit can play (the replay would go on from the wrong
-- board). A chest's Take is told from a door's by its key ("lock33"), so it is read as a chest's.
do
    local _, _, _, _, ok, why = replay({ ref = 1, mode = "force",
                                         force = { "1>supply@0,1>lock33" },
                                         failure = failure, run = run, original = original() })
    check(ok, false, "a forced Take with no convoy key fails the run")
    check(tostring(why):find("forced Take 1>supply@0,1>lock33 finds no key", 1, true) ~= nil, true,
          "and names the key: " .. tostring(why))
end

-- test_a_kept_act_builds_no_planner_memory: the memory a plan call reads (the lookahead budget
-- left: Planner.LOOK_ATTEMPT) is read only when the planner is asked, never for a kept act
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 5, 20),
                                   unit(0x81, 0, "red", 9, 9, 10) } }
    local reads, asked = 0, 0
    local P = { surprise = Planner.surprise, key = Planner.key, keysOf = Planner.keysOf }
    P.plan = function(_, board)
        asked = asked + 1
        for _, u in ipairs(board.units) do
            if u.faction == "blue" and u.acted then return nil, nil, {} end
        end
        if board.turn > 1 then return nil, nil, {} end
        local acts = { { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 1, y = 0 } },
                       { unit = 0x02, unitId = 0x02, act = "wait", move = { x = 1, y = 5 } } }
        return acts[1], { acts = acts, expect = { { hp = 20 }, { hp = 20 } },
                          enemies = { [0x81] = true } }, {}
    end
    g.api.Planner = setmetatable(P, { __index = function(_, k)
        if k == "LOOK_ATTEMPT" then reads = reads + 1; return 0 end
    end })
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.plans.kept, 1, "one act was kept")
    check(reads, asked, "the planner's memory is built once per plan asked for, never for a kept act")
end

-- test_a_pinned_decision_never_reached_is_unmatched
do
    local diags = replay({ ref = 99, mode = "deep", failure = failure, run = run,
                           original = original() })
    check(#diags, 1, "a replay that never reaches its decision still says so")
    check(diags[1] and diags[1].matched, false, "unmatched")
end

-- test_deep_and_full_info_plan_from_the_same_decision: deep asks the planner with opts.diag;
-- full_info asks it inside sight.fullInfo, never inside a batch; each beside the baseline
do
    local seen = {}
    local diags = replay({ ref = 1, mode = "deep", failure = failure, run = run,
                           original = original() }, seen)
    check(table.concat(seen, ","):match("^baseline,deep") ~= nil, true,
          "the baseline, then the deep plan, at the same decision")
    check(diags[1] and diags[1].differs, false, "the same plan both ways does not differ")
    -- the pinned plan, played out, is no plan cut short (vanilla Ch6's live full_info replay
    -- crashed here, 2026-11-07)
    check(diags[1] and diags[1].outcome, "diag", "a played-out pinned plan replans cleanly")
    check(diags[1] and diags[1].broken, nil, "and is not broken")
    check(diags[1] and diags[1].avoided, false, "and does not avoid the death")
    local full, inBatch = 0, false
    local offeredOn, fullOffer
    seen = {}
    replay({ ref = 1, mode = "full_info", failure = failure, run = run, original = original() },
        seen, function(g)
            local sight = g.api.sight
            g.api.sight = function()
                local s = sight()
                local batching = false
                s.batch = function(fn)
                    batching = true
                    local out = table.pack(fn())
                    batching = false
                    return table.unpack(out, 1, out.n)
                end
                s.fullInfo = function(fn)
                    full = full + 1
                    inBatch = inBatch or batching
                    local b = g.api.board()
                    b.revealed = true   -- the fog-off board
                    return fn(b)
                end
                return s
            end
            -- which board the acts were offered on, and what the full_info plan was given
            local Bot0 = g.api.Bot
            g.api.Bot = setmetatable({ candidates = function(board, ...)
                offeredOn = offeredOn or {}
                offeredOn[#offeredOn + 1] = board.revealed and "revealed" or "fogged"
                return Bot0.candidates(board, ...)
            end }, { __index = Bot0 })
            local plan = g.api.Planner.plan
            g.api.Planner.plan = function(B, board, sgt, st, opts)
                if board.revealed then fullOffer = opts and opts.offer end
                return plan(B, board, sgt, st, opts)
            end
        end)
    check(full, 1, "full_info plans once inside sight.fullInfo")
    -- knowledge, not powers: the acts are the ones the fogged game allows; only the judging
    -- sees every enemy
    check(fullOffer ~= nil and fullOffer.cands ~= nil, true,
          "the full_info plan is given the acts offered on the fogged board")
    check(offeredOn and table.concat(offeredOn, ","), "fogged", "offered on the fogged board only")
    check(inBatch, false, "never inside a batch")
end

-- test_a_diagnostic_names_the_relisted_acts_of_the_plan_it_replays (#661 review): a re-listed
-- act (Planner.menusFor, its `map`) is read on the board a plan leaves, which an offered
-- full-information replay (opts.offer: the fogged board's acts) cannot re-propose, so the
-- DIAG line says which acts of the played plan those were, and the audit reads no verdict off it
do
    local function relisting(g)
        local plan = g.api.Planner.plan
        g.api.Planner.plan = function(B, board, sgt, st, opts)
            local a, p, c = plan(B, board, sgt, st, opts)
            if p and not (opts and opts.offer) then
                for _, x in ipairs(p.acts) do x.map = "2,0|" end
            end
            return a, p, c
        end
    end
    local diags = replay({ ref = 1, mode = "full_info", failure = failure, run = run,
                           original = original() }, nil, relisting)
    check(diags[1] and diags[1].relisted and diags[1].relisted[1], "1>attack@0,0>129",
          "the DIAG line names the played plan's re-listed acts")
    diags = replay({ ref = 1, mode = "full_info", failure = failure, run = run,
                     original = original() })
    check(diags[1] and #(diags[1].relisted or { 1 }), 0, "a plan with none names none")
end

-- test_a_death_moved_onto_another_unit_is_not_avoided: the forced wait saves A, but the enemy
-- phase kills B instead; the failure's unit lives, yet nothing was avoided (ours-ch03 seed
-- 1002's force replay, 2026-11-07: unit 3 lived and unit 5 fell to the same boss)
do
    local function trade(g, find)
        local a, b = find(0x01), find(0x02)
        if g.turn ~= 1 then return {} end
        local v = (a.x == 0 and a.y == 0) and a or b
        v.hp, v.dead, v.onField = 0, true, false
        return { { id = v.id, charId = v.charId, faction = "blue", killer = 0x81 } }
    end
    local function units()
        local u = rout()
        u[#u + 1] = unit(0x02, 1, "blue", 5, 5, 20)
        return u
    end
    local g0 = fakeGame { units = units(), enemy = trade }
    local evs = {}
    g0.api.Planner = attacker()
    g0.api.trace = function(ev) evs[#evs + 1] = Json.decode(Json.encode(ev)) end
    Botrun.run(g0.api)
    local g = fakeGame { units = units(), enemy = trade }
    g.api.Planner = attacker()
    g.api.diag = { ref = 1, mode = "force", force = { "1>wait@0,1>nil" }, failure = failure,
                   run = run, original = evs }
    Botrun.run(g.api)
    local d = Json.decode(g.emitted[#g.emitted]:sub(#Botrun.DIAG_PREFIX + 1))
    check(d.matched, true, "the trade replay matched")
    check(d.traded and d.traded[1], 0x02, "B, lost in A's place, is named")
    check(d.avoided, false, "a death moved onto another unit is not avoided")
end

-- test_the_pinned_state_is_checked_by_loading_it_back: the state kept at the pinned decision,
-- loaded back, holds the board that decision read; one that does not is said
do
    local kept
    local function keeper(g, wrong)
        g.api.pinned = function(ref)
            kept = g.api.board()
            return "pinned-r" .. ref .. ".ss"
        end
        g.api.reload = function(file)
            check(file, "pinned-r1.ss", "the file the pin kept is the one loaded back")
            if wrong then kept.units[1].hp = 1 end
            return kept
        end
    end
    local diags = replay({ ref = 1, mode = "deep", failure = failure, run = run,
                           original = original() }, nil, function(g) keeper(g) end)
    check(diags[1] and diags[1].pinned_board, true, "the kept state holds the pinned board")
    diags = replay({ ref = 1, mode = "deep", failure = failure, run = run,
                     original = original() }, nil, function(g) keeper(g, true) end)
    check(diags[1] and diags[1].pinned_board, false, "a kept state off the pinned board is said")
end

-- test_a_pinned_check_reports_the_board_and_plays_nothing (PR-G T084): a suite snapshot's state,
-- loaded in a fresh emulator, reports the board it holds -- and the pin keeps the board its
-- decision read beside the state, for the check to be compared with
do
    local pinnedWith
    local diags = replay({ ref = 1, mode = "deep", failure = failure, run = run,
                           original = original() }, nil, function(g)
        g.api.pinned = function(ref, board) pinnedWith = board; return "pinned-r1.ss" end
    end)
    check(#diags, 1, "the replay still emits its DIAG line")
    check(pinnedWith and #pinnedWith > 0, true, "the pin is handed the decision's board")
    local g = fakeGame { units = rout() }
    local loaded
    g.api.check_pinned = "snap.ss"
    g.api.reload = function(file) loaded = file; return g.api.board() end
    local ok, why, rec = Botrun.run(g.api)
    check(loaded, "snap.ss", "the snapshot's own state is the one loaded")
    check(ok, false, "a pinned check is no run")
    check(rec, nil, "and hands no record back")
    check(#g.emitted, 1, "one line only: no BOTRUN record, no DIAG line")
    local line = g.emitted[1] or ""
    check(line:sub(1, #Botrun.PINNED_PREFIX), Botrun.PINNED_PREFIX, "the line is a PINNED line")
    local p = Json.decode(line:sub(#Botrun.PINNED_PREFIX + 1))
    check(p.file, "snap.ss", "naming the state")
    check(Json.encode(p.board), Json.encode(Botrun.snapshot(g.api.board())),
          "and carrying the board it holds, as the pin kept it")
    check(why ~= nil, true, "with why")
end

-- test_a_plan_event_carries_the_plans_audit (FR-020): what the planner offered, saw and spent
-- is in the trace, for `montecarlo.py audit` to read
do
    local g = fakeGame { units = rout() }
    local evs = {}
    local P = attacker()
    local plan = P.plan
    P.plan = function(...)
        local a, p, c = plan(...)
        if p then p.audit = { offered_n = 1, budget = { exhausted = false } } end
        return a, p, c
    end
    g.api.Planner = P
    g.api.trace = function(ev) evs[#evs + 1] = Json.decode(Json.encode(ev)) end
    Botrun.run(g.api)
    local audit
    for _, e in ipairs(evs) do
        if e.t == "plan" and e.ref == 1 then audit = e.audit end
    end
    check(audit and audit.offered_n, 1, "the plan event carries plan.audit")
end

-- test_a_lord_felled_by_our_own_act_is_a_loss (fwd1 A): the game runs its game-over event only
-- after the death quote, so the screen is not up when the act returns; the lord's death is the
-- game's word already.
do
    local function lordDies(done)
        local g = fakeGame { hit = 1, units = { unit(0x01, 0, "blue", 0, 0, 20),
                                                unit(0x81, 0, "red", 5, 5, 30) } }
        local sight = g.api.sight
        g.api.sight = function()
            local s = sight()
            s.objective.gameOver = { 0x01 }
            return s
        end
        local act, calls = g.api.act, 0
        g.api.act = function(a)
            calls = calls + 1
            if calls > 3 then error("the run played on after its lord fell") end
            act(a)
            local l = g.units[1]
            l.hp, l.dead, l.onField = 0, true, false
            return done
        end
        g.api.endPhase = function() error("the run ended its phase after its lord fell") end
        Botrun.run(g.api)
        return recordOf(g)
    end
    local r = lordDies(true)
    check(r.outcome, "lost", "a lord felled in the player phase: lost")
    check(r.why, "game over in the player phase", "a lord felled in the player phase: why")
    check(r.deaths[1] and r.deaths[1].phase, "player", "a lord felled in the player phase: the death")
    r = lordDies(false)
    check(r.outcome, "lost", "a lord felled by an act the harness lost track of: still lost")
end

-- test_a_recruit_a_script_removed_left_the_map (fwd1 A): the game's kills are api.killed()'s; a
-- red unit gone from the field without one was unloaded or escaped, and did not fall.
do
    local units = rout()
    units[#units + 1] = unit(0x30, 2, "red", 9, 0, 1)
    units[#units + 1] = unit(0x33, 3, "red", 9, 1, 1)
    local r = judged { units = units, recruits = { 0x30, 0x33 },
                       enemy = function(g, find)
                           if g.turn ~= 1 then return {} end
                           for i, u in ipairs(g.units) do             -- a script took it away
                               if u.id == 0x30 then table.remove(g.units, i); break end
                           end
                           local k = find(0x33)                       -- the game killed this one     
                           k.hp, k.dead, k.onField = 0, true, false
                           return {}
                       end }
    local why = {}
    for _, m in ipairs(r.missed_recruits) do why[m.charId] = m.reason end
    check(why[0x30], "left_map", "a recruit a script removed: left the map")
    check(why[0x33], "killed_before_talk", "a recruit the game killed: killed before the Talk")
    -- what a retry remembers of the departure (#741): gone in enemy phase 1, so from turn 2
    local left = {}
    for _, m in ipairs(r.missed_recruits) do left[m.charId] = m end
    check(left[0x30].boardTurn, 2, "left the map: the first player turn it is gone on")
    check(left[0x33].boardTurn, nil, "killed: no departure turn")
    check(r.clean, false, "a recruit that left: the clear is not clean")
    -- a slot the watch could not read neither fell nor left
    units = rout()
    units[#units + 1] = unit(0x30, 2, "red", 9, 0, 1)
    local gone, told = false, false
    r = judged { units = units, recruits = { 0x30 },
                 enemy = function(g)
                     if g.turn ~= 1 then return {} end
                     table.remove(g.units, 3)
                     gone = true
                     return {}
                 end,
                 api = { killed = function()
                     if not gone or told then return {} end
                     told = true
                     return { { fault = "replaced", id = 0x30, charId = 0x30, faction = "red" } }
                 end } }
    check(r.missed_recruits[1].reason, "unknown", "a recruit the watch could not read: no guess")
    check(r.watch_faults[1] and r.watch_faults[1].why, "replaced", "and the fault is recorded")
end

-- test_a_recruit_on_the_field_when_the_chapter_ends_did_not_leave (ADR 0541; vanilla Ch10's
-- Marisa, alive and unTalked at the Seize, read as left_map on the turn it ended): the ending
-- unloads every unit still on the field, so the owed red gone from the last board is
-- `ended_unrecruited`, with no departure turn for a retry to remember. Both endings: our act's
-- (the player phase) and the enemy phase's ("ended"). And the unload a frame BEFORE api.won()
-- flips (the Seize event unloads, the chapter index moves on later): still the ending's, since
-- the label is decided where the run ends, on the phase the departure was seen in. A red that truly
-- escaped on an earlier turn stays `left_map`.
do
    local function ends(inEnemyPhase, lag, early, mid)
        local units = rout()
        units[#units + 1] = unit(0x30, 2, "red", 9, 9, 10)
        -- lag: a second blue acts after the unload, in the phase won() has yet to flip in
        if lag then units[#units + 1] = unit(0x02, 1, "blue", 0, 2, 20) end
        local g = fakeGame({ units = units, recruits = { 0x30 }, hit = (mid and 0) or (lag and 10) or nil })
        local lagging, escaped, unloaded, actsSeen
        local function unload()
            -- lag: the chapter index moves on only when the game next runs (the next act or
            -- phase end), so won() reads false until then
            if lag then lagging = true else g.ended = true end
            for i, u in ipairs(g.units) do
                if u.id == 0x30 then table.remove(g.units, i); break end
            end
        end
        local act, endPhase = g.api.act, g.api.endPhase
        g.api.act = function(a)
            if lagging then g.ended, lagging = true, nil end
            local ok = act(a)
            if mid then
                -- the first act sees 0x30 leave (no kill); the second act's end wins the chapter
                actsSeen = (actsSeen or 0) + 1
                if actsSeen == 1 then
                    for i, u in ipairs(g.units) do
                        if u.id == 0x30 then table.remove(g.units, i); break end
                    end
                elseif actsSeen == 2 then
                    g.ended = true
                end
                return ok
            end
            local e = g.units[2]
            if not inEnemyPhase and not unloaded and e.id == 0x81 and e.dead then
                unloaded = true
                unload()
            end
            return ok
        end
        g.api.endPhase = function()
            local phase, deaths, acts = endPhase()
            if early and not escaped then
                escaped = true   -- it escaped in the first enemy phase, long before the end
                for i, u in ipairs(g.units) do
                    if u.id == 0x30 then table.remove(g.units, i); break end
                end
            end
            if inEnemyPhase and g.turn > 2 then
                unload()
                return "ended", deaths, acts
            end
            return phase, deaths, acts
        end
        g.api.won = function() return g.ended == true end
        Botrun.run(g.api)
        return recordOf(g)
    end
    for _, enemy in ipairs({ false, true }) do
        local r = ends(enemy)
        local where = enemy and "enemy phase" or "player phase"
        check(r.outcome, "won", "ended unrecruited (" .. where .. "): the chapter is won")
        local m = r.missed_recruits and r.missed_recruits[1]
        check(m and m.charId, 0x30, "ended unrecruited (" .. where .. "): the owed recruit is missed")
        check(m and m.reason, "ended_unrecruited",
              "ended unrecruited (" .. where .. "): on the field at the end, not left_map")
        check(m and m.boardTurn, nil,
              "ended unrecruited (" .. where .. "): no departure turn for a retry to remember")
    end
    -- the unload one step before won() flips: the same ending
    local r = ends(false, true)
    local m = r.missed_recruits and r.missed_recruits[1]
    check(r.outcome, "won", "unloaded before won() flips: the chapter is won")
    check(m and m.reason, "ended_unrecruited", "unloaded before won() flips: still ended unrecruited")
    check(m and m.boardTurn, nil, "unloaded before won() flips: no departure turn to remember")
    -- a red that escaped mid-phase (an act that ends nothing) before a later act wins the same
    -- phase left the map: the ending did not unload it
    local mid = ends(false, true, false, true)
    local mm = mid.missed_recruits and mid.missed_recruits[1]
    check(mm and mm.reason, "left_map", "a red that left mid-phase before the winning act: left_map")
    check(mm and mm.boardTurn ~= nil, true, "and its departure turn is remembered (mid-phase)")
    -- a red that escaped on an earlier turn left the map, whatever the ending
    local e = ends(true, false, true)
    local m2 = e.missed_recruits and e.missed_recruits[1]
    check(m2 and m2.reason, "left_map", "a red that escaped turns before the end: left_map")
    check(m2 and m2.boardTurn ~= nil, true, "and its departure turn is remembered")
end

-- test_a_slot_freed_without_a_kill_is_free_for_an_arrival (re-review of fwd1 A): a red unit
-- leaves the field unkilled after a plan's snapshot, an arrival loads into its slot under the
-- same generic charId and kills the unit that plan moved. The killer is no unit the plan saw.
do
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 2, 20),
                                   unit(0x81, 0, "red", 9, 9, 10) },
                         turnsLeft = 2,
                         enemy = function(g, find)
                             if g.turn == 1 then
                                 g.units[#g.units + 1] = unit(0x81, 4, "red", 1, 0, 10)
                                 local u = find(0x01)
                                 u.hp, u.dead, u.onField = 0, true, false
                             end
                             return {}
                         end }
    g.api.Planner = {
        -- one plan a player phase: kept until every blue unit has acted
        surprise = function()
            for _, u in ipairs(g.units) do
                if u.faction == "blue" and not u.acted and not u.dead then return nil end
            end
            return "the plan is played out"
        end,
        plan = function(_, board)
            local acts = {}
            for _, u in ipairs(board.units) do
                if u.faction == "blue" and not u.acted and not u.dead then
                    acts[#acts + 1] = { unit = u.charId, unitId = u.id, act = "wait",
                                        move = { x = u.x, y = u.y } }
                end
            end
            if not acts[1] then return nil end
            return acts[1], { acts = acts, expect = { { hp = 20 }, { hp = 20 } },
                              enemies = { [0x81] = true } }
        end,
    }
    local act = g.api.act
    g.api.act = function(a)
        if a.unitId == 0x02 then   -- while our second unit acts, a script takes the red away
            for i, u in ipairs(g.units) do
                if u.id == 0x81 then table.remove(g.units, i); break end
            end
        end
        return act(a)
    end
    g.api.killed = function()
        if g.turn ~= 2 or g.told then return {} end
        g.told = true
        return { { id = 0x01, charId = 0x01, faction = "blue", killer = 0x81, killerId = 0x81,
                   phase = "enemy" } }
    end
    Botrun.run(g.api)
    local d = recordOf(g).deaths[1]
    check(d and d.flags.reinforcement, true, "a freed slot: its arrival is no unit the plan saw")
end

-- test_a_protected_green_unit_felled_ends_the_run_lost (fwd1 A): the game's set of units it
-- ends on (Bot.gameOver) holds units of any side, and an enemy-phase kill of one is a loss even if
-- the phase came back to the player before the game-over screen.
do
    local units = standoff()
    units[#units + 1] = unit(0x41, 0, "green", 5, 5, 10)
    local g = fakeGame { units = units, turnsLeft = 5,
                         enemy = function(g, find)
                             local v = find(0x41)
                             v.hp, v.dead, v.onField = 0, true, false
                             return { { id = 0x41, charId = 0x41, faction = "green", killer = 0x81 } }
                         end }
    local sight = g.api.sight
    g.api.sight = function()
        local s = sight()
        s.objective.gameOver = { 0x41 }
        return s
    end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.outcome, "lost", "a protected green felled: lost")
    check(r.why, "game over in the enemy phase", "a protected green felled: in the enemy phase")
    check(r.turns, 1, "a protected green felled: on the turn it fell")
    check(r.greens.escort_deaths[1], 0x41, "a protected green felled: the escort, as the game says")
end

-- test_the_record_counts_player_phases_and_hashes_the_acts (fwd1 A): two attempts that played
-- the same acts in the same order carry the same acts_hash, so a replay shows in the record.
do
    local function play(hit)
        local g = fakeGame { hit = hit, units = rout() }
        Botrun.run(g.api)
        return recordOf(g)
    end
    local a, b, c = play(5), play(5), play(10)
    check(a.team, nil, "the team pick: none without a campaign's prep screen")
    local g = fakeGame { units = rout() }
    g.api.info.team = { cap = 2, units = { { charId = 1, why = "forced" } } }
    Botrun.run(g.api)
    check(recordOf(g).team.units[1].why, "forced", "the team pick: the record carries it")
    -- ADR 0404: the record proves the dice switch reached botrun (a campaign builds a bot per attempt)
    check(a.dice_advanced, nil, "dice advanced: none outside a campaign")
    local gd = fakeGame { units = rout() }
    gd.api.info.dice_advanced = 2
    Botrun.run(gd.api)
    check(recordOf(gd).dice_advanced, 2, "dice advanced: the record carries what the attempt burned")
    check(a.player_phases, 2, "player phases: one per player phase played")
    check(c.player_phases, 1, "player phases: a one-phase win")
    check(type(a.acts_hash), "string", "acts hash: recorded")
    check(a.acts_hash, b.acts_hash, "acts hash: the same acts, the same hash")
    check(a.acts_hash ~= c.acts_hash, true, "acts hash: fewer acts, another hash")
    check(Botrun.actsHash(nil, { unit = 1, act = "wait", move = { x = 1, y = 2 } })
          ~= Botrun.actsHash(nil, { unit = 1, act = "wait", move = { x = 2, y = 1 } }), true,
          "acts hash: the tile counts")
    local function strike(id)
        return Botrun.actsHash(nil, { unit = 1, act = "attack", move = { x = 1, y = 2 },
                                      target = 0x81, targetId = id })
    end
    check(strike(0x90) ~= strike(0x91), true, "acts hash: two enemies of one charId are two targets")
end

-- test_the_progress_record (#510 fwd1 item C): per player phase, an event or a new low in the
-- planner's `nearest` is progress; a first reading, a lord's move and a Rescue are not. The
-- helper is still called `shadow` (it began as a record-only signal); two rules read the
-- signal now (ADR 0403). `steps[t]` = { act = kind, nearest = { {id, turns} } } for player
-- phase t; the run is won once `turns` enemy phases have passed.
do
    -- `o` (optional): hideTurns (the objective shows no turns left: not a Survive chapter),
    -- eventTurn (the game's next turn event), moving (the enemy walks a new tile each phase, so
    -- no board repeats and the repeat rule stays out of the way), ledger[t] (the ledger plan t
    -- reports), explorable (open tiles). `g.quietAt[t]` = the sorted quietGoals the first plan
    -- call of player phase t was given; `recruits` (owed charIds) and `diag` (a diagnostic
    -- replay's api.diag: no BOTRUN record, so the result is g.result = { ok, why }).
    local function shadow(turns, steps, units, o)
        o = o or {}
        local g = fakeGame { units = units or standoff(), turnsLeft = turns, hit = 10,
                             eventTurn = o.eventTurn, explorable = o.explorable,
                             recruits = o.recruits,
                             enemy = o.moving and function(g, find)
                                 local e = find(0x81)
                                 if e then e.x, e.y = g.turn % 10, 5 + g.turn // 10 end
                                 return {}
                             end or nil }
        local evs = {}
        g.api.trace = function(ev) evs[#evs + 1] = Json.decode(Json.encode(ev)) end
        local sight = g.api.sight
        g.api.sight = function()
            local s = sight()
            s.objective.gameOver = { 0x01 }
            if o.hideTurns then
                local refresh = s.refresh
                s.refresh = function() refresh(); s.objective.turnsLeft = nil end
                s.objective.turnsLeft = nil
            end
            return s
        end
        g.quietAt = {}
        g.triedAt = {}   -- the opts.tried the first plan call of phase t was given (o.triedOut[t]: what plan t reports)
        g.api.Planner = {
            surprise = function() return "the plan is played out" end,
            plan = function(_, board, _, _, opts)
                if o.onPlan then o.onPlan(board.turn) end
                for _, u in ipairs(board.units) do
                    if u.faction == "blue" and u.acted then return nil end
                end
                g.idleAt = g.idleAt or {}
                if g.idleAt[board.turn] == nil then g.idleAt[board.turn] = opts.idle == true end
                if not g.quietAt[board.turn] then
                    local ids = {}
                    for id in pairs(opts.quietGoals or {}) do ids[#ids + 1] = id end
                    table.sort(ids)
                    g.quietAt[board.turn] = table.concat(ids, " ")
                end
                if g.triedAt[board.turn] == nil then g.triedAt[board.turn] = opts.tried or false end
                g.flatAt = g.flatAt or {}
                if g.flatAt[board.turn] == nil then g.flatAt[board.turn] = (opts.marchFlat or {})[0x01] or 0 end
                g.lowsAt = g.lowsAt or {}
                if g.lowsAt[board.turn] == nil then
                    local ids = {}
                    for id, t in pairs(opts.lows or {}) do ids[#ids + 1] = id .. "=" .. t end
                    table.sort(ids)
                    g.lowsAt[board.turn] = table.concat(ids, " ")
                end
                local st = steps[board.turn] or {}
                local a = { unit = 0x01, unitId = 0x01, act = st.act or "wait",
                            move = st.move or { x = 0, y = 0 }, target = st.target,
                            targetId = st.target, obstacle = st.obstacle }
                return a, { acts = { a }, expect = { { hp = 20 } }, enemies = { [0x81] = true },
                            nearest = st.nearest or { { id = "objective", turns = 4 } },
                            march = { { id = 0x01, turns = 4, played = 0 } },
                            ledger = o.ledger and o.ledger[board.turn],
                            explore = o.explore,
                            tried = o.triedOut and o.triedOut[board.turn] }
            end,
        }
        local act = g.api.act
        g.api.act = function(a)   -- a wall is struck by tile: no target for the fake to hit
            if a.obstacle then a = { unitId = a.unitId, move = a.move, act = "wait" } end
            return act(a)
        end
        g.api.diag = o.diag
        g.result = { Botrun.run(g.api) }
        local lines = {}
        for _, e in ipairs(evs) do
            if e.t == "progress" then lines[#lines + 1] = e end
        end
        return not o.diag and recordOf(g) or nil, lines, evs, g
    end
    local function line(l)
        return string.format("%d:%s|%s|%d", l.turn, table.concat(l.events, ","),
                             table.concat(l.near, ","), l.quiet)
    end
    local function lines(ls)
        local out = {}
        for i, l in ipairs(ls) do out[i] = line(l) end
        return table.concat(out, " ")
    end

    -- (a) waits and a constant reading: every phase quiet, the count runs up
    local r, ls, evs = shadow(3, {})
    check(r.progress.quiet_max, 3, "progress: three quiet phases")
    -- the planner is told how many phases a unit's march row has been flat (its tile scan's gate)
    local _, _, _, fg = shadow(3, {})
    check(fg.flatAt[1] .. "," .. fg.flatAt[2] .. "," .. fg.flatAt[3], "0,1,2",
          "march: the flat run a unit's row has had, a phase at a time")
    -- the dice (#510 fwd1 call 1): the record's words at play start, and each phase's words at its start
    check(table.concat(r.dice_start, ","), "4369,8738,13107", "dice: the record keeps the words at play start")
    check(#ls >= 2, true, "dice: two phases closed")
    check(table.concat(ls[1].rn, ","), "4369,8738,13107", "dice: phase 1 starts on the words the play started on")
    check(ls[2].rn[1], ls[1].rn[1] + 1, "dice: phase 2 starts on the words the enemy phase moved on")
    check(#ls[1].rn, 3, "dice: three words")
    check(r.progress.quiet_last, 3, "progress: the quiet run at the end")
    check(r.progress.events_quiet_max, 3, "progress: no events either")
    check(r.progress.phases, 3, "progress: every player phase closed, the last in finish")
    check(lines(ls), "1:||1 2:||2 3:||3", "progress: a trace line a phase, empty events and near")
    check(evs[#evs].t, "end", "progress: the last phase is closed before the record")
    check(evs[#evs].record.progress.phases, 3, "progress: the trace's record carries it")
    local planAt
    for _, e in ipairs(evs) do if e.t == "plan" and not planAt then planAt = e end end
    check(planAt.nearest[1].id, "objective", "progress: the fresh plan's trace line names `nearest`")
    check(planAt.march and planAt.march[1].id, 0x01, "progress: the trace's plan line carries the march record")

    -- (b) a new low resets and is named; a first reading of an id is not progress
    local near = function(o, v) return { nearest = { { id = "objective", turns = o },
                                                      v and { id = "visit:3,3", turns = v } or nil } } end
    local g
    r, ls, _, g = shadow(4, { near(4), near(4), near(3), near(3, 2.5) })
    check(lines(ls), "1:||1 2:|objective|0 3:||1 4:||2", "progress: a new low resets; a first reading does not")
    -- the planner is given the lows read before its call: the idle rule's march exemption
    -- counts a march only below them (#698)
    check(g.lowsAt[1] .. "|" .. g.lowsAt[3] .. "|" .. g.lowsAt[4], "|objective=4|objective=3",
          "progress: each plan call is given the army's best so far (opts.lows, #698)")
    check(r.progress.quiet_max, 2, "progress: the longest run")
    check(r.progress.events_quiet_max, 4, "progress: events alone never reset it")
    -- a reading that is no lower, or a higher one, is no new low
    r, ls = shadow(3, { near(4), near(5), near(4.5) })
    check(lines(ls), "1:||1 2:||2 3:||3", "progress: a worse reading is no low")

    -- (c) a Visit resets the run; a lord's move and a Rescue do not
    r, ls = shadow(4, { {}, { act = "visit" }, { act = "rescue", move = { x = 1, y = 0 } }, {} })
    check(lines(ls), "1:||1 2:visit||0 3:||1 4:||2",
          "progress: a Visit is an event; a lord's move and a Rescue are not")
    check(r.progress.events_quiet_max, 2, "progress: the events-only run")
    -- (d) a kill made in the player phase is an event; the near half is ignored by events_quiet_max
    r, ls = shadow(3, { {}, { act = "attack", target = 0x81, move = { x = 0, y = 0 } },
                        near(3) },
                    { unit(0x01, 0, "blue", 0, 0, 20), unit(0x81, 0, "red", 1, 0, 10),
                      unit(0x82, 1, "red", 9, 9, 10) })
    check(lines(ls), "1:||1 2:kill|objective|0 3:||1", "progress: a kill in the player phase")
    check(r.progress.events_quiet_max, 1, "progress: events_quiet_max ignores the near half")
    check(r.progress.quiet_last, 1, "progress: the last phase, read by nothing, is quiet")
    -- a door, a wall the forecasts break (two blows of 6 on HP 10) and the Seize are events too
    local function wall(dealt) return { act = "attack", obstacle = { x = 1, y = 0, hp = 10,
                                                                      blow = { dealt = dealt } } } end
    r, ls = shadow(5, { { act = "door" }, wall(6), wall(6), {}, { act = "seize" } })
    check(lines(ls), "1:door||0 2:||1 3:wall||0 4:||1 5:seize||0",
          "progress: a door, the blow that breaks a wall, the Seize")
    -- (e) a greedy style plays no plan: no progress record, no progress line
    local g = fakeGame { units = rout(), aggression = "greedy" }
    local seen = 0
    g.api.trace = function(ev) if ev.t == "progress" then seen = seen + 1 end end
    Botrun.run(g.api)
    check(recordOf(g).progress, nil, "progress: none without a plan")
    check(seen, 0, "progress: no trace line without a plan")

    -- (rule 1) a ledger goal no unit has neared for GOAL_QUIET readings is in the plan's
    -- opts.quietGoals: the first reading is 0, so the fifth plan's call is the first to carry it
    -- (the plan before it has seen three readings, two without a new low); a new low removes it;
    -- an id missing from a reading is dropped and starts fresh when it returns; "objective" is
    -- no ledger goal and never listed
    local v = function(t) return { nearest = { { id = "objective", turns = 4 },
                                               { id = "visit:3,3", turns = t } } } end
    local gone = { nearest = { { id = "objective", turns = 4 } } }
    local _, _, _, ga = shadow(9, { v(5), v(5), v(5), v(5), v(5), v(4), gone, v(4), v(4) })
    local got = {}
    for t = 1, 9 do got[t] = ga.quietAt[t] == "" and "-" or ga.quietAt[t] end
    check(table.concat(got, " "), "- - - - visit:3,3 visit:3,3 - - -",
          "quiet goals: three readings without a new low; a new low, a gap and a return clear it")

    -- the units a stalled goal was given to ride from a plan to the next one's opts.tried, as
    -- `sent` does (#719): plan 1 reports them, plan 2 is given them, plan 3 (after a plan that
    -- reported none) is not
    do
        local tr = { ["chest:4,0"] = { [1] = true, [2] = true } }
        local _, _, _, gt = shadow(5, {}, nil, { triedOut = { [1] = tr } })
        check(gt.triedAt[1], false, "tried: none before a plan reported any")
        check(gt.triedAt[2] and gt.triedAt[2]["chest:4,0"] and gt.triedAt[2]["chest:4,0"][2], true,
              "tried: the plan's record is the next plan's opts.tried")
        check(gt.triedAt[3], false, "tried: a plan that reports none clears it")
    end

    -- a goal's run is against its last GOAL_QUIET readings, not its all-time low: a taker that
    -- walked away and is walking back is quiet while it rises, and is out again once a reading
    -- beats its previous three
    local function listed(readings)
        local steps = {}
        for i, t in ipairs(readings) do steps[i] = v(t) end
        local _, _, _, gb = shadow(#readings + 1, steps)
        local out = {}
        for t = 1, #readings + 1 do out[t] = gb.quietAt[t] == "" and "-" or "q" end
        return table.concat(out, " ")
    end
    check(listed({ 3, 4, 5, 6, 5, 4 }), "- - - - q q -",
          "quiet goals: rising readings stall the row; one that beats the previous three clears it")
    check(listed({ 5, 6, 5, 6, 5, 6, 5 }), "- - - - q q q q",
          "quiet goals: a shuffle between two tiles becomes quiet and stays so")
    -- a goal's run grows only over waits: with a Visit made every phase (elsewhere) the same
    -- flat readings never stall the row, and the run starts counting once the visits stop
    local busy = {}
    for t = 1, 9 do busy[t] = { act = t <= 5 and "visit" or nil, nearest = v(5).nearest } end
    local _, _, _, gw = shadow(10, busy)
    local outw = {}
    for t = 1, 10 do outw[t] = gw.quietAt[t] == "" and "-" or "q" end
    check(table.concat(outw, " "), "- - - - - - - - - q",
          "quiet goals: phases that made progress do not count against a goal")

    -- (idle, ADR 0439) the plan is told the army is idle once `quiet`, the count rule 2 reads,
    -- has reached GOAL_QUIET: the same three phases that stall a goal's row, no new weight
    do
        local _, _, _, gi = shadow(9, {}, nil, { hideTurns = true, moving = true })
        local got = {}
        for t = 1, 9 do got[t] = gi.idleAt[t] and "idle" or "-" end
        check(table.concat(got, " "), "- - - - idle idle idle idle idle",
              "idle: the plan is told once quiet reaches GOAL_QUIET")
        -- a Survive or Defend chapter's wait is the play, and so is one a turn event is due
        -- to change: the abort's two guards, shared with it
        local function never(o)
            local _, _, _, gk = shadow(9, {}, nil, o)
            local out = {}
            for t = 1, 9 do out[t] = gk.idleAt[t] and "idle" or "-" end
            return table.concat(out, " ")
        end
        check(never({ moving = true }), "- - - - - - - - -",
              "idle: never in a chapter that counts turns down")
        check(never({ hideTurns = true, moving = true, eventTurn = 20 }), "- - - - - - - - -",
              "idle: never while a turn event is due")
        local _, _, _, gj = shadow(9, { [3] = { act = "visit" } }, nil,
                                   { hideTurns = true, moving = true })
        got = {}
        for t = 1, 9 do got[t] = gj.idleAt[t] and "idle" or "-" end
        check(table.concat(got, " "), "- - - - - - - idle idle",
              "idle: a phase with progress resets the count")
    end

    -- (rule 2) player phases in a row with no progress end the attempt `stuck`. The count lags
    -- a phase, so the run ends at the top of phase 18 with 16 closed quiet phases; one
    -- phase fewer is won
    local hide = { hideTurns = true, moving = true }
    r = shadow(17, {}, nil, hide)
    check(r.outcome, "won", "quiet bound: 15 closed quiet phases do not end the attempt")
    r = shadow(18, {}, nil, hide)
    check(r.outcome .. " | " .. r.why, "stuck | no progress in 16 player phases in a row, and no "
        .. "turn event is left to change that", "quiet bound: 16 do")
    check(r.progress.quiet_last, 17, "quiet bound: the record keeps the plain count (the 17th phase, played, closes in finish)")
    -- a phase with progress in it resets the run
    r = shadow(18, { [9] = { act = "visit" } }, nil, hide)
    check(r.outcome, "won", "quiet bound: a progress phase restarts the count")
    -- the guards: a turn event still to fire, a Survive chapter's countdown
    r = shadow(30, {}, nil, { hideTurns = true, moving = true, eventTurn = 99 })
    check(r.outcome, "won", "quiet bound: not while a turn event is still to fire")
    r = shadow(30, {}, nil, { moving = true })
    check(r.outcome, "won", "quiet bound: not while the objective counts turns down")
    check(r.progress.quiet_last, 30, "quiet bound: the guarded phases still count, unreset")
    -- a diagnostic replay is never ended by the bound: it must reach its pinned decision. The
    -- original (a run that the bound ended) is the trace the replay is held to; ref 99 is never
    -- reached, so the replay plays on past the 16th quiet phase
    local _, _, origEvs = shadow(18, {}, nil, hide)
    local _, _, _, gd = shadow(18, {}, nil, { hideTurns = true, moving = true,
        diag = { ref = 99, mode = "force", force = {}, failure = { charId = 0x01, turn = 99 },
                 run = { game = "fake", chapter = 1, seed = 7, attempt = 1 },
                 original = origEvs } })
    local dline = gd.emitted[#gd.emitted]
    local dj = dline and dline:sub(1, #Botrun.DIAG_PREFIX) == Botrun.DIAG_PREFIX
        and Json.decode(dline:sub(#Botrun.DIAG_PREFIX + 1)) or {}
    check(tostring(dj.why):find("no progress", 1, true), nil,
          "quiet bound: not in a diagnostic replay (" .. tostring(dj.why) .. ")")
    -- greedy plays no plan and has no progress count: it is never ended by the bound
    g = fakeGame { units = standoff(), turnsLeft = 30,
                   enemy = function(g, find)
                       local e = find(0x81)
                       e.x, e.y = g.turn % 10, 5 + g.turn // 10
                       return {}
                   end, aggression = "greedy" }
    local gs = g.api.sight
    g.api.sight = function()
        local s = gs()
        local refresh = s.refresh
        s.refresh = function() refresh(); s.objective.turnsLeft = nil end
        s.objective.turnsLeft = nil
        return s
    end
    Botrun.run(g.api)
    check(tostring(recordOf(g).why):find("no progress", 1, true), nil,
          "quiet bound: greedy is not bound")

    -- a won run's missing reward whose goal row was stalled in the last plan: `stalled`
    local open = { { x = 9, y = 0, kind = "visit" }, { x = 0, y = 9, kind = "visit" } }
    r = shadow(3, {}, nil, { explorable = open, explore = { { x = 9, y = 0, die = 0 } },
                              ledger = { [3] = { { id = "visit:9,0", kind = "visit", status = "stalled" },
                                                 { id = "reward:1", kind = "reward", status = "stalled" } } } })
    local why = {}
    for _, m in ipairs(r.missed_rewards) do why[m.x .. "," .. m.y] = m.reason end
    check(why["9,0"] .. " " .. why["0,9"], "stalled never_offered",
          "missed reward: a stalled row's tile says so, another keeps its log reason")
    r = shadow(3, {}, nil, { explorable = open, explore = { { x = 9, y = 0, die = 0 } } })
    check(r.missed_rewards[1].reason, "skipped", "missed reward: with no stalled row it is skipped")
    -- a tile the game closed keeps its own reason though its goal row stalled (a chest emptied in
    -- fog stays a goal a decision marches on)
    local live = { { x = 9, y = 0, kind = "visit" }, { x = 0, y = 9, kind = "visit" } }
    r = shadow(3, {}, nil, { explorable = live, explore = { { x = 9, y = 0, die = 0 } },
                              onPlan = function(t) if t == 2 then table.remove(live, 1) end end,
                              ledger = { [3] = { { id = "visit:9,0", kind = "visit", status = "stalled" } } } })
    why = {}
    for _, m in ipairs(r.missed_rewards) do why[m.x .. "," .. m.y] = m.reason end
    check(why["9,0"], Botrun.REWARD_REASONS.closed, "missed reward: a closed tile's stalled row keeps the referee's reason")

    -- a won run's missed recruit whose row was stalled in the last plan: `stalled` (the row's id
    -- carries the unit id, the record the charId); with no stalled row it is not_reached
    local function withRecruit()
        local us = standoff()
        local gu = unit(0x50, 2, "green", 8, 8, 10)
        gu.charId = 0x31
        us[#us + 1] = gu
        return us
    end
    local row = { { id = "recruit:80", kind = "recruit", status = "stalled" } }
    r = shadow(3, {}, withRecruit(), { recruits = { 0x31 }, ledger = { [3] = row } })
    check(r.missed_recruits[1] and r.missed_recruits[1].reason, "stalled",
          "missed recruit: a stalled recruit row says so")
    r = shadow(3, {}, withRecruit(), { recruits = { 0x31 } })
    check(r.missed_recruits[1] and r.missed_recruits[1].reason, "not_reached",
          "missed recruit: with no stalled row it is not_reached")

    -- a wall's blow with no `dealt` is no event and no error
    r, ls = shadow(2, { { act = "attack", obstacle = { x = 1, y = 0, hp = 10, blow = {} } } })
    check(lines(ls), "1:||1 2:||2", "wall: a blow with no `dealt` marks no event")
end

-- taughtMiss (ADR 0414): the plan's experience read against the real battle's, case by case.
-- Seth's prologue kill read none 1 / hit 4 / kill 4 and the battle gave 4 (tag exp1).
do
    local x = { none = 1, hit = 10, kill = 34 }
    local function fight(actorHp, targetHp, exp, hits)
        return { actor = { hp = actorHp, exp = exp }, target = { hp = targetHp }, hits = hits or {} }
    end
    local landed = { { by = "actor", miss = false, dmg = 7 } }
    check(Botrun.taughtMiss(x, fight(20, 0, 34, landed)), nil, "taughtMiss: a kill read right")
    check(Botrun.taughtMiss(x, fight(20, 5, 10, landed)), nil, "taughtMiss: a hit read right")
    check(Botrun.taughtMiss(x, fight(20, 12, 1, { { by = "actor", miss = true, dmg = 0 },
                                                  { by = "target", miss = false, dmg = 5 } })),
          nil, "taughtMiss: blows that dealt nothing read right, the counter's not ours")
    check(Botrun.taughtMiss(x, fight(0, 12, 0, landed)), nil, "taughtMiss: a dead actor gains 0")
    local m = Botrun.taughtMiss(x, fight(20, 0, 40, landed))
    check(m and (m.case .. " " .. m.read .. " " .. m.gave), "kill 34 40", "taughtMiss: a wrong read is named")
    local blues = fight(20, 0, 0, landed)
    blues.actor.id, blues.target.id = 0x01, 0x02
    check(Botrun.taughtMiss(x, blues), nil, "taughtMiss: two player units' battle awards none")
    -- our unit struck (side "target"): its own HP, the striker's, and its counter's blows
    local struck = function(myHp, theirHp, exp, hits)
        return { actor = { id = 0x81, hp = theirHp }, target = { id = 0x01, hp = myHp, exp = exp },
                 hits = hits }
    end
    local counter = { { by = "actor", miss = false, dmg = 4 }, { by = "target", miss = false, dmg = 6 } }
    check(Botrun.taughtMiss(x, struck(16, 0, 34, counter), "target"), nil, "taughtMiss: a counter kill")
    check(Botrun.taughtMiss(x, struck(16, 4, 10, counter), "target"), nil, "taughtMiss: a counter hit")
    check(Botrun.taughtMiss(x, struck(16, 10, 1, { { by = "actor", miss = false, dmg = 4 } }), "target"),
          nil, "taughtMiss: struck with no counter landed: none, the striker's blow not ours")
    check(Botrun.taughtMiss(x, struck(0, 10, 0, counter), "target"), nil, "taughtMiss: killed, 0")
    m = Botrun.taughtMiss(x, struck(16, 4, 34, counter), "target")
    check(m and (m.case .. " " .. m.read .. " " .. m.gave), "hit 10 34", "taughtMiss: struck, named")
end

-- test_a_wrong_heal_or_counter_read_is_an_anomaly (ADR 0414): a heal whose staff count the game
-- did not award, and a counter whose plan read (the committed plan's strike) the battle did not,
-- each land on the record; a counter fought at another level than the read is not checked.
local function healAndCounter(staffGave, counterGave, level, healer, unplanned)
    local g = fakeGame { units = { unit(0x01, 0, "blue", 0, 0, 20), unit(0x02, 1, "blue", 0, 1, 20),
                                   unit(0x81, 0, "red", 9, 9, 10) },
                         enemy = function(g)
                             if g.turn > 1 then g.over = true return {}, {} end
                             return {}, { { id = 0x81, charId = 0x81, from = { x = 9, y = 9 },
                                            to = { x = 1, y = 0 }, hp = 10, battles = { {
                                    actor = { id = 0x81, charId = 0x81, hp = 6 },
                                    target = { id = 0x01, charId = 1, hp = 15, exp = counterGave,
                                               levelBefore = level },
                                    hits = { { by = "actor", miss = false, dmg = 5 },
                                             { by = "target", miss = false, dmg = 4 } } } } } }
                         end }
    g.api.itemUser = function()
        if healer == false then return nil end
        return { id = healer or 0x02, charId = 2, exp = staffGave }
    end
    local asks = 0
    g.api.Planner = {
        key = function(a) return a.unitId .. a.act end,
        -- the plan played out, the stub's next ask is the end of the phase
        surprise = function(p, k) return k >= #p.acts and "played out" or nil end,
        plan = function(_, board)
            asks = asks + 1
            if asks > 1 or board.turn > 1 then return nil, nil, { phases = 0, averaged = 0 } end
            local acts = { { unit = 0x01, unitId = 0x01, act = "wait", move = { x = 0, y = 0 } },
                           { unit = 0x02, unitId = 0x02, act = "staff", move = { x = 0, y = 1 },
                             targetId = 0x01, exp = 11 } }
            return acts[1], { acts = acts, expect = { { hp = 20 }, { hp = 20 } }, enemies = {},
                              strikes = unplanned and {} or
                                  { { enemy = 0x81, target = 0x01, targetLevel = 5,
                                      taught = { none = 1, hit = 10, kill = 30 } } } },
                   { phases = 0, averaged = 0 }
        end,
    }
    Botrun.run(g.api)
    local out = {}
    for _, a in ipairs(recordOf(g).anomalies) do
        if a.kind == "taught_miss" then out[#out + 1] = a.case .. " " .. a.read .. " " .. a.gave end
    end
    local n, u = recordOf(g).taught_checked, recordOf(g).taught_unchecked
    return table.concat(out, "; "), n.staff .. " " .. n.counter,
           u.staff .. " " .. u.counter_level .. " " .. u.counter_unplanned
end
check(healAndCounter(11, 10, 5), "", "taught_miss: a right heal and counter raise nothing")
check(select(2, healAndCounter(11, 10, 5)), "1 1", "taught_checked: the heal and the counter counted")
check(select(2, healAndCounter(11, 30, 6)), "1 0", "taught_checked: a counter not checked is not counted")
check(select(3, healAndCounter(11, 30, 6)), "0 1 0", "taught_unchecked: the counter at another level is")
-- the Staff command's battle unit is another unit's: nothing to check, counted unchecked
local missed, checked, unchecked = healAndCounter(5, 10, 5, 0x01)
check(missed .. " | " .. checked .. " | " .. unchecked, " | 0 1 | 1 0 0",
      "taught_unchecked: a heal read off another unit's battle unit is not compared")
-- no battle unit to read at all (itemUser nil): the heal is unchecked, not silent
missed, checked, unchecked = healAndCounter(5, 10, 5, false)
check(checked .. " | " .. unchecked, "0 1 | 1 0 0", "taught_unchecked: a heal with no battle unit")
-- a counter the committed plan has no strike for: unplanned, apart from one at another level
missed, checked, unchecked = healAndCounter(11, 30, 5, nil, true)
check(missed .. " | " .. checked .. " | " .. unchecked, " | 1 0 | 0 0 1",
      "taught_unchecked: a counter the plan never read is unplanned")

-- an attack read with no battle record (the battle read failed): unchecked, not silent
do
    local g = fakeGame { units = rout(), hit = 20, taught = { none = 1, hit = 10, kill = 30 } }
    g.api.Planner = dofile(here .. "planner.lua")
    g.api.battle = function() return nil end
    Botrun.run(g.api)
    local r = recordOf(g)
    check(r.taught_checked.attack .. " " .. r.taught_unchecked.attack, "0 1",
          "taught_unchecked: an attack with no battle to check against")
end
check(healAndCounter(5, 30, 5), "staff 11 5; counter hit 10 30", "taught_miss: both wrong reads named")
check(healAndCounter(11, 30, 6), "", "taught_miss: a counter at another level is not checked")

-- test_a_wrong_experience_read_is_an_anomaly (ADR 0414): the run checks every attack's read
-- against its battle; the fake's attack reads kill 30 and its battle gives 7.
for _, gave in ipairs({ 30, 7 }) do
    local g = fakeGame { units = rout(), hit = 20, taught = { none = 1, hit = 10, kill = 30 } }
    g.api.battle = function()
        return { actor = { id = 0x01, charId = 1, hp = 20, exp = gave },
                 target = { id = 0x81, charId = 0x81, hp = 0 }, hits = { { by = "actor", dmg = 10 } } }
    end
    g.api.Planner = dofile(here .. "planner.lua")   -- the plan's attack carries the read
    Botrun.run(g.api)
    local miss
    for _, a in ipairs(recordOf(g).anomalies) do
        if a.kind == "taught_miss" then miss = a end
    end
    if gave == 30 then
        check(miss, nil, "taught_miss: a right read raises nothing")
    else
        check(miss and (miss.case .. " " .. miss.read .. " " .. miss.gave), "kill 30 7",
              "taught_miss: a wrong read is on the record, named")
    end
end

-- A clean clear is the end state (ADR 0475): a spoiling theft whose item a later drop from the
-- same thief gave back spoils nothing; a drop of another item, from another thief, or before the
-- theft recovers none, and one drop recovers one theft
do
    local function thefts()
        return { { thief = 100, item = 0x65, spoils = true, turn = 13 },
                 { thief = 100, item = 0x65, spoils = true, turn = 14 },
                 { thief = 100, item = 0x6C, spoils = false, turn = 14 } }
    end
    check(#Botrun.unrecovered(thefts(), {}), 2, "unrecovered: no drop, both spoiling thefts stay lost")
    local t = thefts()
    local lost = Botrun.unrecovered(t, { { from = 100, item = 0x65, turn = 16 } })
    check(#lost, 1, "unrecovered: one drop gives one Knight Crest back")
    check(t[1].recovered, true, "unrecovered: the first theft is marked recovered")
    check(#Botrun.unrecovered(thefts(), { { from = 141, item = 0x65, turn = 16 },
                                          { from = 100, item = 0x29, turn = 16 },
                                          { from = 100, item = 0x65, turn = 12 } }), 2,
          "unrecovered: another thief's, another item's or an earlier drop recovers nothing")
    -- two thieves share a charId (vanilla Ch16's): the drop must come from the thief itself
    local twin = { { thief = 100, thiefId = 129, item = 0x65, spoils = true, turn = 13 } }
    check(#Botrun.unrecovered(twin, { { from = 100, fromId = 152, item = 0x65, turn = 16 } }), 1,
          "unrecovered: a drop from another thief with the same charId recovers nothing")
    check(#Botrun.unrecovered(twin, { { from = 100, fromId = 129, item = 0x65, turn = 16 } }), 0,
          "unrecovered: the thief's own drop gives the item back")
end

-- #764: the ending's count gate is a reward of the clean clear (vanilla Ch19's Light Brand: six
-- greens alive). Too few living greens miss it; at the count, or with no gate or no count read,
-- nothing is missing. greensAlive counts what CountGreenUnits does: every green not dead, a
-- carried one too.
do
    local board = { units = { { faction = "green", onField = true }, { faction = "green", dead = true },
                              { faction = "green", onField = false }, { faction = "blue" } } }
    check(Botrun.greensAlive(board), 2, "greensAlive: a dead green is out, a carried one in")
    check(Botrun.greensAlive(nil), nil, "greensAlive: no board, no count")
    -- an enemy phase that ends the chapter: the board before it, less the greens it killed
    board.units[1].id = 0x41
    check(Botrun.greensAlive(board, { { id = 0x41, faction = "green" }, { faction = "blue" } }), 1,
          "greensAlive: less the greens that fell after the board")
    -- a green that arrived and fell within that phase was never on the board: not subtracted
    check(Botrun.greensAlive(board, { { id = 0x4F, faction = "green" } }), 2,
          "greensAlive: a green the board never held is not subtracted")
    check(#Botrun.gatesMissing({ min = 6, item = 0x10 }, 5), 1, "gatesMissing: 5 of 6 misses it")
    check(Botrun.gatesMissing({ min = 6, item = 0x10 }, 5)[1].alive, 5, "gatesMissing: the count")
    check(#Botrun.gatesMissing({ min = 6, item = 0x10 }, 6), 0, "gatesMissing: 6 of 6 gets it")
    check(#Botrun.gatesMissing(false, 0), 0, "gatesMissing: no gate")
    check(#Botrun.gatesMissing({ min = 6 }, nil), 0, "gatesMissing: no count read")
end

-- The Dance record (army-growth): a Dance is kept with the refreshed unit's next act, so the
-- BOTRUN record shows who danced for whom and what the second act did.
do
    local dances, pending = {}, {}
    local d = Botrun.noteDance(dances, pending, 4, { act = "dance", unit = 0x15, target = 0x01 },
                               {}, {})
    check(#dances, 1, "dance record: the Dance is written")
    check(d.dancer .. ">" .. d.refreshed .. "@" .. d.turn, "21>1@4", "dance record: who, for whom, when")
    check(d.second_act, nil, "dance record: no second act yet")
    -- another unit's act is no second act of the refreshed one
    check(Botrun.noteDance(dances, pending, 4, { act = "wait", unit = 0x02 }, {}, {}), nil,
          "dance record: another unit's act is not recorded")
    local boss = { id = 0x81, isBoss = true }
    local e = Botrun.noteDance(dances, pending, 4,
        { act = "attack", unit = 0x01, targetId = 0x81 }, { { faction = "red", id = 0x81 } },
        { [0x81] = boss })
    check(e == d and e.second_act .. tostring(e.killed) .. tostring(e.boss), "striketruetrue",
          "dance record: the refreshed strike that killed the boss")
    check(Botrun.noteDance(dances, pending, 4, { act = "wait", unit = 0x01 }, {}, {}), nil,
          "dance record: only the first act after the Dance is its second")
    -- a refreshed unit that waits
    Botrun.noteDance(dances, pending, 5, { act = "dance", unit = 0x15, target = 0x02 }, {}, {})
    e = Botrun.noteDance(dances, pending, 5, { act = "wait", unit = 0x02 }, {}, {})
    check(e.second_act .. tostring(e.killed) .. tostring(e.boss), "waitfalsefalse",
          "dance record: a refreshed wait")
    check(Botrun.dancerFielded({ units = { { charId = 0x15, refresher = true, why = "dance" } } }),
          0x15, "dancer fielded: the pick fielded one")
    check(Botrun.dancerFielded({ units = { { charId = 0x15, refresher = true, why = "benched" } } }),
          false, "dancer fielded: benched is not fielded")
    check(Botrun.dancerFielded(nil), false, "dancer fielded: no pick, none")
end


-- The Summon record (army growth): the act is kept with what the enemy phase did to the Phantom.
do
    local summons = {}
    local act = { act = "summon", unit = 0x3E, summonAt = { x = 3, y = 2 } }
    check(Botrun.noteSummon(summons, 4, { act = "wait", unit = 1 }, {}), nil, "summon record: only a Summon")
    local after = { units = { { id = 0x07, x = 3, y = 2, onField = true, faction = "blue", charId = 0x7E },
                              { id = 0x01, x = 2, y = 2, onField = true, faction = "blue", charId = 0x3E } } }
    local e = Botrun.noteSummon(summons, 4, act, after)
    check(#summons .. ":" .. e.summoner .. ":" .. e.tile.x .. "," .. e.tile.y .. ":" .. e.phantom_id,
          "1:62:3,2:7", "summon record: who, where, the Phantom's id")
    check(e.phantom_survived_phase, nil, "summon record: the phase has not played")
    -- two enemies strike it (one twice) and a third strikes a unit of the party; it is gone after
    local acts = {
        { id = 0x81, battles = { { actor = { id = 0x81 }, target = { id = 0x07 } },
                                 { actor = { id = 0x81 }, target = { id = 0x07 } } } },
        { id = 0x82, battles = { { actor = { id = 0x82 }, target = { id = 0x07 } } } },
        { id = 0x83, battles = { { actor = { id = 0x83 }, target = { id = 0x01 } } } },
    }
    local settled = Botrun.noteSummonPhase(summons, 4, acts, { units = { after.units[2] } })
    check(#settled .. ":" .. e.enemies_that_attacked_it .. ":" .. tostring(e.phantom_survived_phase),
          "1:2:false", "summon record: two enemies struck it, it fell")
    -- another turn's Summon is not settled by this phase; one the Phantom outlived reads true
    Botrun.noteSummon(summons, 5, act, after)
    check(#Botrun.noteSummonPhase(summons, 4, {}, after), 0, "summon record: settled once")
    Botrun.noteSummonPhase(summons, 5, {}, after)
    check(tostring(summons[2].phantom_survived_phase) .. ":" .. summons[2].enemies_that_attacked_it,
          "true:0", "summon record: unstruck and standing")
end

print(string.format("%d tests, %d failures", tests, fails))
if fails > 0 then os.exit(1) end
