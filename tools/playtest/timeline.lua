-- timeline.lua: what a failed attempt showed on screen, and everything a retry reads from it
-- (#765, R1 of the bot redesign #764; ADR 0467). Pure: no emulator, no game read.
--
-- A person on their second try remembers what they saw: who came, when and after what; where each
-- enemy walked; who killed whom from where; which village went when; who left the map. This module
-- is the one owner of that memory. It reads it off an attempt's TRACE (botrun.lua's header: the
-- `phase` snapshots, `act`s, `fell`s, `event`s, `drop`s, `theft`s and the `end` record), so a
-- recorded game reads exactly as a live one: botrun feeds its own trace() into a recorder, and a
-- test feeds a filed trace.
--
-- Fog is respected (ADR 0386): a unit is kept only once a snapshot showed it out of fog, a fight
-- showed it (it killed one of our units) or the record says the screen showed it arrive; a track
-- point is kept only where it stood in sight. A snapshot with no `fogged` field (traces filed
-- before #765) reads as all in sight.
--
-- The timeline (Timeline.of(events), or recorder().result()), lists only, since the record is
-- JSON:
--   units     every red or green unit seen: { key (Board.memoryKey), id, charId, classId,
--             faction, arrival (its first board turn, nil for one there at the start),
--             appeared = { turn, boardTurn, x, y, by, timed } (an arrival the screen showed:
--             botrun's arrivals_seen), track = { { turn, phase, x, y, hp } } (each in-sight
--             snapshot where its tile or HP changed), gone = { how = "killed"|"left"|"turned", boardTurn
--             (the first player turn it was gone on), x, y, killer, side (a recruit's new side) } }
--   deaths    each blue or green death: { charId, faction, classId, hp (its last HP seen), x, y,
--             turn, phase, killer, killerClass, killerKey, killerTile, predicted (the read our
--             plan gave it, botrun's grade) }
--   closings  each village or chest another side closed: { x, y, phase (the enemy phase's turn),
--             closer, closerClass, closerKey, item (what its closer took, when seen; false: seen taking none) }
--   items     what the screen showed change hands: { kind = "theft"|"drop", turn, ... }
--   setup     what the attempt was played with (#849, R9 step 1): { team = { { charId, why,
--             group, forced } } (the prep's pick, the start's info.team), deployed (charIds, the
--             deploy order), units = { { charId, x, y, items } } (each blue unit's start tile and
--             bag, the first player phase), closing = { { charId, items } } (each blue unit's bag
--             at the last player phase it stood in; bags are bare item ids), aggression, claims, trades, bag (botrun's records),
--             prep (campaign.lua's buys, supply and Formation placements, M.withPrep; nil in a
--             botrun-only record) }
--   jobs      each goal the attempt had (#849): { key (M.goalKey: stable between attempts),
--             kind, x, y, charId (a recruit's), turns = { { turn, charId (its holder: the unit
--             whose chain took it, the first in a chain first), id, chain, turns (its player
--             phases there, from that turn), chance, loss, hp (the holder's at that player
--             phase), admitted, maxDie (the holder's march: whether its best plan was under the
--             cap, and that plan's worst death chance), at (a recruit's meeting tile, its price's),
--             status, closes (the ledger's), helpers
--             (the charIds Bot.sendHelpers sent with it, #849 step 2) } } (one
--             reading a turn: its first decision's), ending = { how = "taken" | "closed" |
--             "left_map" | "killed_before_talk" | ... (the record's reason), turn (the last
--             player turn it could be had on, or the turn it was taken), by (who took it),
--             closer, closerClass, killer, died (a recruit had, then fallen: still taken),
--             why (a loss's cause, M.jobWhy: "unassigned",
--             "holder_died", "late", "forfeited", "stalled", nil when the record does not say) } }
--             A deaths entry gains `job` (the key of the job its unit held at its last reading)
--             and `exposed` (its last player-phase act before it fell: { turn, act, from, to }).
--   joins     each blue unit the army's own act loaded, as the screen showed it arrive (botrun's
--             joins_seen, #849): { turn, boardTurn, x, y, charId, classId, by = { act, x, y }
--             (M.triggerOf), words (its struct's halfwords as the board read it, sight's
--             M.wordsAt: what its stat screen shows) }. A blue arrival no act of the army's loaded is
--             not listed.
--
-- A retry's memory is the failed attempts' timelines, oldest first: style.memory = { attempts }.
-- Its readers are below (M.enemies, M.arrivals, M.joins, M.calendar, M.holdTurns, M.deadlines, M.routes, M.routeOf,
-- M.threats, M.lossesFrom, M.lessons, M.lostGoals);
-- nothing else keeps a copy of what an earlier attempt saw.

local Board = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/board.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "board.lua"))

local M = {}

-- The first player turn a unit stands (or is gone) on, from the phase that first shows it: a
-- player phase is that turn; an enemy phase, the next. The one owner of the rule for a phase
-- named by its turn: botrun's leftMap reads it too (its boardTurnOf reads a board, whose arrival
-- may have acted in the phase: the same rule, with that case first).
function M.boardTurnOf(turn, phase)
    return phase == "player" and turn or turn + 1
end
local boardTurnOf = M.boardTurnOf

local tileKey = Board.tileKey

-- A goal's key between attempts (#849): a recruit by its character (its slot is not the same on a
-- retry, and an arrival not yet on the board has none), a tile goal by its kind and tile.
function M.goalKey(kind, x, y, charId)
    if kind == "recruit" then return "recruit:" .. tostring(charId) end
    return tostring(kind) .. ":" .. tostring(x) .. "," .. tostring(y)
end

-- The player acts a chapter's script can answer by loading units (#741): `act` -> the tile the
-- script is keyed on. A door's is the door itself (bot.lua's openAct sets `door`), a chest's or
-- a village's the tile the unit stands on. The one owner: botrun remembers an arrival by it, and
-- the planner reads which of a plan's acts loads a remembered one (M.joins, #849).
M.TRIGGER_ACTS = {
    door = function(a) return a.door end,
    chest = function(a) return a.move end,
    visit = function(a) return a.move end,
}

-- `a`: an act (nil: none) -> { act, x, y }, the trigger an arrival on the board read right after
-- it is remembered by; nil for an act no script answers.
function M.triggerOf(a)
    local at = a and M.TRIGGER_ACTS[a.act] and M.TRIGGER_ACTS[a.act](a)
    if not at then return nil end
    return { act = a.act, x = at.x, y = at.y }
end

-- A trigger's key ("visit:5,12"): M.releases' and M.joins' index.
function M.triggerKey(by) return by.act .. ":" .. tileKey(by.x, by.y) end

-- A job row's or a ledger row's goal key, at the reading's time (`charOf`: slot id -> charId): a
-- planner's recruit goal is its slot ("154") or a pending arrival ("arrival:18"); a ledger's is
-- "recruit:" before either; a tile goal's ledger id is its kind and tile already ("visit:1,11").
-- nil for a reward row (its goals are rows of their own) or a slot no snapshot named.
local function keyOfGoal(id, kind, x, y, charOf)
    id = tostring(id)
    if kind == "reward" then return nil end
    if kind == "recruit" then
        id = id:gsub("^recruit:", "")
        local c = id:match("^arrival:(%d+)$")
        c = c and tonumber(c) or charOf[tonumber(id)]
        return c and M.goalKey("recruit", nil, nil, c) or nil
    end
    if x and y then return M.goalKey(kind, x, y) end
    return id
end

-- Why a goal that was not taken was lost (#849), from its readings and its ending: the cause a
-- retry changes the setup for. "unassigned": no unit held it at any reading; "holder_died": its
-- last holder fell before it was lost. Then the last holder's reads up to the loss (each reading
-- it held the goal on, and its own price on each reading that dropped it, `was`): a read is in
-- time when its way there ends by the last turn the goal could be had on (no `turns`: the
-- planner saw no way in time). "forfeited": once it had been in time, a read had its best plan
-- over the cap (the march not `admitted`), dropped the job though in time, or had the decision's
-- plan give the goal up (the ledger's `closed`); "late": no read was ever in time; "stalled":
-- the ledger read it stalled; nil: none of these.
function M.jobWhy(job, deaths)
    local e = job.ending
    if not e or e.how == "taken" then return nil end
    local held
    for _, r in ipairs(job.turns) do
        if r.charId and (not e.turn or r.turn <= e.turn) then held = r end
    end
    if not held then return "unassigned" end
    for _, d in ipairs(deaths or {}) do
        if d.charId == held.charId and d.faction == "blue" and (not e.turn or d.turn <= e.turn) then
            return "holder_died"
        end
    end
    local was = false
    for _, r in ipairs(job.turns) do
        if not e.turn or r.turn <= e.turn then
            local p = r.charId == held.charId and r
                or (not r.charId and r.was and r.was.charId == held.charId and r.was) or nil
            if p then
                local ok = p.turns ~= nil and (not e.turn or r.turn + p.turns - 1 <= e.turn)
                local dropped = p ~= r
                if (ok or was) and (p.admitted == false or (dropped and ok)
                                    or r.status == "closed") then
                    return "forfeited"
                end
                was = was or ok
            end
        end
    end
    if e.turn and not was then return "late" end
    if e.how == "stalled" then return "stalled" end
    for _, r in ipairs(job.turns) do
        if r.status == "stalled" then return "stalled" end
    end
    return nil
end

-- The jobs of an attempt (#849): each goal's readings, in the order first read, and its ending
-- off the end record (`rec`): a tile by botrun's explore summary, a recruit by its Talk or its
-- missed_recruits reason (`redFell`: charId -> the kill that took a red, for a recruit killed
-- before its Talk). A goal the record names that no decision read is a job too, with no readings.
local function jobRecord(readings, rec, redFell)
    local jobs, byKey = {}, {}
    local function jobOf(k, kind, x, y, charId)
        local j = byKey[k]
        if not j then
            j = { key = k, kind = kind, x = x, y = y, charId = charId, turns = {} }
            jobs[#jobs + 1], byKey[k] = j, j
        end
        return j
    end
    for _, rd in ipairs(readings) do
        local keys = {}
        for k in pairs(rd.rows) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local row = rd.rows[k]
            local j = jobOf(k, row.kind, row.x, row.y, row.charId)
            j.turns[#j.turns + 1] = row.reading
        end
    end
    for _, e in ipairs(rec.explore or {}) do
        local j = jobOf(M.goalKey(e.kind, e.x, e.y), e.kind, e.x, e.y)
        if e.status == "visited" or e.status == "opened" then
            j.ending = { how = "taken", turn = e.turn, by = e.by }
        elseif e.status == "closed" then
            -- what a player saw (ADR 0386), as the closings above read it
            local phase, by, class = e.closed_phase, e.closed_by, e.closer_class
            if e.known ~= nil then phase, by, class = e.seen_phase, e.seen_by, e.seen_class end
            j.ending = { how = "closed", turn = phase, closer = by, closerClass = class }
        else
            j.ending = { how = e.status }
        end
    end
    local function recruit(c)
        return jobOf(M.goalKey("recruit", nil, nil, c), "recruit", nil, nil, c)
    end
    for _, c in ipairs(rec.recruits and rec.recruits.owed or {}) do recruit(c) end
    for _, t in ipairs(rec.talks or {}) do
        if t.joined ~= false and t.target then
            recruit(t.target).ending = { how = "taken", turn = t.turn, by = t.unit }
        end
    end
    for _, c in ipairs(rec.recruits and rec.recruits.joined or {}) do
        local j = recruit(c)
        j.ending = j.ending or { how = "taken" }
    end
    for _, m in ipairs(rec.missed_recruits or {}) do
        local e = { how = m.reason }
        -- one that joined and then fell was had: the job was done, its death is the deaths' own
        if m.reason == "died_after_joining" then
            e = recruit(m.charId).ending or { how = "taken" }
            e.died = true
        end
        if m.reason == "left_map" and m.boardTurn then
            e.turn = m.boardTurn - 1
        elseif m.reason == "killed_before_talk" and redFell[m.charId] then
            e.turn, e.killer = redFell[m.charId].turn, redFell[m.charId].killer
        end
        recruit(m.charId).ending = e
    end
    return jobs
end

-- A recorder: feed(ev) takes each trace event in order, result() returns the timeline.
function M.recorder()
    local open = {}        -- slot id -> the segment of the unit in it now
    local segs = {}        -- every segment, in the order it opened
    local killed = {}      -- slot id -> { killer, killerId, turn, phase }, since the last snapshot
    local lastTile = {}    -- slot id -> { x, y, hp, classId }: blue or green, for a death's tile
    local killerAt = {}    -- victim slot id -> the killer's tile, from the act that felled it
    local items = {}
    local arrivedAt = {}   -- slot id -> the tile its latest `arrive` event named
    local record
    local first = true
    local prevSlots = {}   -- the slots the last frame held
    -- the job record's inputs (#849)
    local start            -- the `start` event: the prep's team pick and the style played
    local opening          -- the first player phase's blue units: start tiles and bags
    local closing = {}     -- charId -> its bag at the latest player phase it stood in
    local hpAt = {}        -- turn -> { [slot id] = hp }, each player phase's
    local charOf = {}      -- slot id -> charId, as the latest snapshot showed it
    local readings = {}    -- each turn's first decision with jobs: { turn, rows }
    local lastMove = {}    -- slot id -> its latest player-phase act { turn, act, from, to }
    local exposed = {}     -- blue or green slot id -> its lastMove when it fell
    local redFell = {}     -- charId -> { killer, turn }: a red a kill took (a recruit's end)

    local function segOf(u, turn, phase)
        local at = arrivedAt[u.id]
        local s = { id = u.id, charId = u.charId, classId = u.classId, faction = u.faction,
                    start = first and 0 or boardTurnOf(turn, phase), track = {}, seen = false,
                    at = at and at.charId == u.charId and at or nil }
        arrivedAt[u.id] = nil
        segs[#segs + 1] = s
        open[u.id] = s
        return s
    end

    local actedTo = {}     -- slot id -> where its act this phase ended (reset each snapshot)

    -- the units a kill or a departure took off the field. A blue or green victim's killer struck
    -- from where its act this phase ended, or, when it did not act (it countered our attack),
    -- from where the last snapshot had it
    local function fell(list)
        for _, d in ipairs(list or {}) do
            killed[d.id] = { killer = d.killer, killerId = d.killerId, turn = d.turn,
                             phase = d.phase }
            if d.faction == "blue" or d.faction == "green" then
                exposed[d.id] = exposed[d.id] or lastMove[d.id]
            elseif d.charId then
                redFell[d.charId] = redFell[d.charId] or { killer = d.killer, turn = d.turn }
            end
            if (d.faction == "blue" or d.faction == "green") and d.killerId then
                local s = open[d.killerId]
                killerAt[d.id] = actedTo[d.killerId]
                    or (s and s.last and { x = s.last.x, y = s.last.y }) or nil
            end
        end
    end

    local function snapshot(ev)
        local now = {}
        if ev.phase == "player" then
            local hp = {}
            hpAt[ev.turn] = hpAt[ev.turn] or hp
            if not opening then
                opening = {}
                for _, u in ipairs(ev.units or {}) do
                    if u.faction == "blue" then
                        opening[#opening + 1] = { charId = u.charId, x = u.x, y = u.y, items = u.items }
                    end
                end
            end
            for _, u in ipairs(ev.units or {}) do
                hp[u.id] = u.hp
                if u.faction == "blue" then closing[u.charId] = u.items end
            end
        end
        for _, u in ipairs(ev.units or {}) do
            now[u.id] = u
            charOf[u.id] = u.charId
            if u.faction == "blue" or u.faction == "green" then
                lastTile[u.id] = { x = u.x, y = u.y, hp = u.hp, classId = u.classId }
            end
        end
        -- a character on our side in a slot that loaded this frame: a Talk that loads the
        -- recruit's own blue entry empties the red slot (vanilla Ch10's Amelia, red 155 to blue
        -- 19), so the slot alone reads it as a departure and a retry dates her gone from the turn
        -- she joined. Only a slot the last frame did not hold: an ally of the same character
        -- already on the field makes no recruit of a red that left, and a kill still reads dead
        local joined = {}
        for _, u in ipairs(ev.units or {}) do
            if (u.faction == "blue" or u.faction == "green") and not prevSlots[u.id] then
                joined[u.charId] = u
            end
        end
        -- a slot gone, or holding another unit: its segment ends here
        for id, s in pairs(open) do
            local u = now[id]
            if not u or u.charId ~= s.charId or u.faction ~= s.faction then
                local k = killed[id]
                local last = s.last or {}
                -- the same character on another side: a recruit (or a turncoat), not a loss. A
                -- green's too (vanilla Ch10's Innes, green 65 to blue 20): read as left, a retry
                -- dated his recruit goal to close on the turn an earlier attempt Talked him over
                -- (ADR 0541)
                -- only a red's (to any side we hold) or a green's (to a blue slot): a green that
                -- walks off the frame another same-character unit joins is still `left`
                local j = joined[s.charId]
                if not (u and u.charId == s.charId) and not k and j
                    and (s.faction == "red" or (s.faction == "green" and j.faction == "blue")) then
                    u = j
                end
                local how = (u and u.charId == s.charId and "turned") or (k and "killed") or "left"
                s.gone = { how = how, boardTurn = boardTurnOf(ev.turn, ev.phase),
                           x = last.x, y = last.y, killer = k and k.killer or nil,
                           side = how == "turned" and u.faction or nil }
                open[id] = nil
            end
        end
        for _, u in ipairs(ev.units or {}) do
            if u.faction ~= "blue" then
                local s = open[u.id] or segOf(u, ev.turn, ev.phase)
                -- the same unit read as another class (a promotion) keeps its segment
                s.classId = u.classId
                local last = s.last
                s.last = { x = u.x, y = u.y, hp = u.hp }
                if not u.fogged then
                    s.seen = true
                    local t = s.track[#s.track]
                    if not t or t.x ~= u.x or t.y ~= u.y or t.hp ~= u.hp or not last then
                        s.track[#s.track + 1] = { turn = ev.turn, phase = ev.phase, x = u.x,
                                                  y = u.y, hp = u.hp }
                    end
                end
            end
        end
        killed, actedTo = {}, {}
        prevSlots = {}
        for id in pairs(now) do prevSlots[id] = true end
        first = false
    end

    local function act(ev)
        if ev.id and ev.to then actedTo[ev.id] = { x = ev.to.x, y = ev.to.y } end
        if ev.phase == "player" and ev.id then
            lastMove[ev.id] = { turn = ev.turn, act = ev.act, from = ev.from, to = ev.to }
        end
        fell(ev.fell)
    end

    -- a decision's jobs (#849), the turn's first decision that priced them. A goal's holder is
    -- the unit whose chain took it (`chosen`, the first in a chain first), else the unit the
    -- decision sent to it (`goals`, Bot.candidates' exploring: a chain is not every sending), read
    -- with its march and the ledger. A goal with no holder this reading keeps its last holder's
    -- own price (`was`): a job dropped in reach, its way over the cap, is a forfeit, not a late
    -- arrival. Keys are read now, while the slots still hold who they held
    local holderOf = {}    -- goal key -> the slot id of its latest holder
    local PRICE = { "charId", "id", "chain", "turns", "chance", "loss", "hp", "admitted", "maxDie",
                    "at" }
    local function plan(ev)
        if not ev.jobs or not ev.turn then return end
        local last = readings[#readings]
        if last and last.turn == ev.turn then return end
        local march, ledger, rows, sent = {}, {}, {}, {}
        for _, m in ipairs(ev.march or {}) do march[m.id] = m.best end
        for _, r in ipairs(ev.ledger or {}) do
            local k = keyOfGoal(r.id, r.kind, nil, nil, charOf)
            if k then ledger[k] = r end
        end
        local helpers = {}   -- goal key -> the charIds sent to help it (Bot.sendHelpers)
        for _, g in ipairs(ev.goals or {}) do
            if not g.stage then sent[g.id] = tileKey(g.x, g.y) end
            if g.helps and charOf[g.id] then
                helpers[g.helps] = helpers[g.helps] or {}
                table.insert(helpers[g.helps], charOf[g.id])
            end
        end
        local hp = hpAt[ev.turn] or {}
        local function price(j)
            local m = march[j.id]
            return { charId = j.charId, id = j.id, chain = j.chosen, turns = j.turns,
                     chance = j.chance, loss = j.loss, hp = hp[j.id],
                     admitted = m and m.admitted, maxDie = m and m.max_die,
                     at = j.at and { x = j.at.x, y = j.at.y } or nil }
        end
        local own = {}       -- goal key -> { [slot id] = that unit's price row }
        for _, j in ipairs(ev.jobs) do
            local tile = j.kind ~= "recruit"
            local k = keyOfGoal(j.goal, j.kind, tile and j.x or nil, tile and j.y or nil, charOf)
            if k then
                local row = rows[k]
                if not row then
                    local l = ledger[k] or {}
                    local c = not tile and tonumber(k:match("^recruit:(%d+)$")) or nil
                    row = { key = k, kind = j.kind, x = tile and j.x or nil,
                            y = tile and j.y or nil, charId = c,
                            reading = { turn = ev.turn, status = l.status, closes = l.closes_on } }
                    rows[k] = row
                end
                own[k] = own[k] or {}
                own[k][j.id] = j
                local r = row.reading
                local at = j.at or { x = j.x, y = j.y }
                local goes = sent[j.id] ~= nil and at.x and sent[j.id] == tileKey(at.x, at.y)
                local rank = j.chosen or (goes and math.huge) or nil
                if rank and (not r.rank or rank < r.rank) then
                    -- the new holder's price whole: a field it lacks is not the old holder's
                    for _, f in ipairs(PRICE) do r[f] = nil end
                    for f, v in pairs(price(j)) do r[f] = v end
                    r.rank = rank
                end
            end
        end
        for k, row in pairs(rows) do
            local r = row.reading
            r.rank = nil
            r.helpers = helpers[k]
            if r.charId then
                holderOf[k] = r.id
            elseif holderOf[k] and own[k][holderOf[k]] then
                r.was = price(own[k][holderOf[k]])
            end
        end
        -- a ledger goal no unit priced this decision is a reading too: it had no holder
        for k, l in pairs(ledger) do
            if not rows[k] then
                local x, y = k:match(":(%-?%d+),(%-?%d+)$")
                local c = l.kind == "recruit" and tonumber(k:match("^recruit:(%d+)$")) or nil
                rows[k] = { key = k, kind = l.kind, x = tonumber(x), y = tonumber(y), charId = c,
                            reading = { turn = ev.turn, status = l.status, closes = l.closes_on } }
            end
        end
        readings[#readings + 1] = { turn = ev.turn, rows = rows }
    end

    local self = {}
    function self.feed(ev)
        local t = ev.t
        if t == "phase" then snapshot(ev)
        elseif t == "act" then act(ev)
        elseif t == "plan" then plan(ev)
        elseif t == "start" then start = ev
        elseif t == "fell" then fell(ev.fell)
        elseif t == "event" and ev.kind == "arrive" then
            arrivedAt[ev.id] = { charId = ev.charId, x = ev.x, y = ev.y }
        elseif t == "theft" then
            items[#items + 1] = { kind = "theft", turn = ev.turn, thief = ev.thief, from = ev.from,
                                  item = ev.item }
        elseif t == "drop" then
            items[#items + 1] = { kind = "drop", turn = ev.turn, from = ev.from, to = ev.to,
                                  item = ev.item }
        elseif t == "end" then record = ev.record
        end
    end

    function self.result()
        local rec = record or {}
        -- what the screen showed arrive (botrun's arrivals_seen), by character and tile
        local shown = {}
        for _, a in ipairs(rec.arrivals_seen or {}) do
            shown[#shown + 1] = a
        end
        -- the slot stamps botrun remembered each red by (enemies_seen): the key a retry's
        -- sight.knows matches. A trace filed before #765 has none; its arrival is the snapshot's
        local stamps = {}
        for _, e in ipairs(rec.enemies_seen or {}) do
            local k = e.id .. ":" .. tostring(e.charId) .. ":" .. tostring(e.classId)
            stamps[k] = stamps[k] or {}
            table.insert(stamps[k], e.arrival or 0)
        end
        local killers = {}
        for _, d in ipairs(rec.deaths or {}) do
            if d.killerId then killers[d.killerId .. ":" .. tostring(d.killer)] = true end
        end
        local units, byKey, bySlot = {}, {}, {}
        for _, s in ipairs(segs) do
            local appeared
            if s.start > 0 then
                -- the record's sighting of this arrival: on the tile its `arrive` event named
                -- when the trace has one, else the same character and class that turn
                local pick
                for i, a in ipairs(shown) do
                    local same = a.charId == s.charId and (a.classId == nil or a.classId == s.classId)
                        and math.abs((a.boardTurn or a.turn) - s.start) <= 1
                    if same and s.at and a.x == s.at.x and a.y == s.at.y then pick = i; break end
                    if same and not pick then pick = i end
                end
                local a = pick and table.remove(shown, pick)
                if a then
                    appeared = { turn = a.turn, boardTurn = a.boardTurn, x = a.x, y = a.y,
                                 by = a.by, timed = a.timed }
                end
            end
            local arrival = s.start > 0 and (appeared and appeared.boardTurn or s.start) or nil
            local st = stamps[s.id .. ":" .. tostring(s.charId) .. ":" .. tostring(s.classId)]
            if st and s.faction == "red" then
                -- the stamp nearest the segment's start: a slot refilled by the same character
                -- and class holds one stamp per arrival
                local best
                for _, a in ipairs(st) do
                    if not best or math.abs(a - s.start) < math.abs(best - s.start) then best = a end
                end
                arrival = best > 0 and best or nil
            end
            local seen = s.seen or appeared ~= nil or killers[s.id .. ":" .. tostring(s.charId)]
            if seen then
                local u = { key = Board.memoryKey(s.id, s.charId, s.classId, arrival), id = s.id,
                            charId = s.charId, classId = s.classId, faction = s.faction,
                            arrival = arrival, appeared = appeared, track = s.track,
                            gone = s.gone }
                units[#units + 1] = u
                byKey[u.key] = u
                bySlot[s.id] = bySlot[s.id] or {}
                table.insert(bySlot[s.id], u)
            end
        end
        -- the unit in slot `id` that was `charId` at board turn `turn`
        local function unitAt(id, charId, turn)
            local best
            for _, u in ipairs(bySlot[id] or {}) do
                if u.charId == charId and (u.arrival or 0) <= turn then best = u end
            end
            return best
        end
        local deaths = {}
        for _, d in ipairs(rec.deaths or {}) do
            if d.faction == "blue" or d.faction == "green" then
                local at = lastTile[d.id] or {}
                local k = d.killerId and unitAt(d.killerId, d.killer, boardTurnOf(d.turn, d.phase))
                deaths[#deaths + 1] = { charId = d.charId, faction = d.faction, classId = at.classId,
                                        hp = at.hp, x = at.x, y = at.y, turn = d.turn,
                                        phase = d.phase, killer = d.killer,
                                        killerClass = d.killerClass, killerKey = k and k.key or nil,
                                        killerTile = killerAt[d.id], predicted = d.predicted,
                                        exposed = exposed[d.id] }
            end
        end
        local closings = {}
        for _, e in ipairs(rec.explore or {}) do
            -- a record filed with `known` says what a player saw (ADR 0386): a closing only when
            -- seen gone, its closer only when seen closing it; an older one is read as it is
            local phase, by, class = e.closed_phase, e.closed_by, e.closer_class
            local item
            if e.known ~= nil then
                phase, by, class, item = e.seen_phase, e.seen_by, e.seen_class, e.seen_item
            end
            if e.status == "closed" and phase then
                local closer
                for _, u in ipairs(by and units or {}) do
                    if u.charId == by and (not class or u.classId == class)
                        and (u.arrival or 0) <= phase + 1
                        and (not u.gone or u.gone.boardTurn > phase) then
                        closer = u
                    end
                end
                closings[#closings + 1] = { x = e.x, y = e.y, phase = phase,
                                            closer = by, closerClass = class,
                                            closerKey = closer and closer.key or nil, item = item }
            end
        end
        local jobs = jobRecord(readings, rec, redFell)
        -- each death's job: the one its unit held at its last reading up to its death
        for _, d in ipairs(deaths) do
            local held, at, chain
            for _, j in ipairs(jobs) do
                for _, r in ipairs(j.turns) do
                    -- the latest reading first, then the first job of its chain
                    if r.charId == d.charId and r.turn <= d.turn and (not at or r.turn > at
                            or (r.turn == at and (r.chain or math.huge) < (chain or math.huge))) then
                        held, at, chain = j.key, r.turn, r.chain
                    end
                end
            end
            d.job = held
        end
        for _, j in ipairs(jobs) do
            if j.ending then j.ending.why = M.jobWhy(j, deaths) end
        end
        local info, style = start and start.info or {}, start and start.style or {}
        local team = {}
        for _, u in ipairs(info.team and info.team.units or {}) do
            team[#team + 1] = { charId = u.charId, why = u.why, group = u.group, forced = u.forced }
        end
        -- a list: the record's objects take string keys only
        local bags = {}
        for charId, its in pairs(closing) do bags[#bags + 1] = { charId = charId, items = its } end
        table.sort(bags, function(a, b) return a.charId < b.charId end)
        local setup = { team = team, deployed = rec.deployed, units = opening or {}, closing = bags,
                        aggression = style.aggression or (rec.style or {}).aggression,
                        claims = style.claims or (rec.style or {}).claims,
                        trades = rec.trades, bag = rec.bag }
        local joins = {}
        for _, j in ipairs(rec.joins_seen or {}) do joins[#joins + 1] = j end
        return { units = units, deaths = deaths, closings = closings, items = items,
                 setup = setup, jobs = jobs, joins = joins }
    end
    return self
end

-- campaign.lua's prep for an attempt (its buys and supply) onto that attempt's timeline's setup:
-- botrun never sees the prep, campaign.lua never reads a trace, and the record has one owner.
function M.withPrep(timeline, prep)
    if timeline and timeline.setup and prep then
        timeline.setup.prep = { buys = prep.buys, supply = prep.supply, formation = prep.formation }
    end
    return timeline
end

-- The timeline of a whole list of trace events.
function M.of(events)
    local r = M.recorder()
    for _, ev in ipairs(events) do r.feed(ev) end
    return r.result()
end

-- ---- readers: what a retry knows, from style.memory = { attempts = { timeline, ... } } ----

local function attempts(memory)
    return memory and memory.attempts or {}
end

-- A reader's answer, kept per memory table: a retry's memory never changes during its attempt,
-- and the hold is read at every decision (weak keys: a finished attempt's memory is dropped).
-- Every caller gets the same tables: a reader's answer is READ-ONLY (no caller edits one; a
-- caller that must, copies it first).
local cache = setmetatable({}, { __mode = "k" })
local compute = {}   -- each cached reader's own work, by name
local function memo(name, memory, fn)
    if not memory then return fn(memory) end
    local c = cache[memory]
    if not c then c = {}; cache[memory] = c end
    if c[name] == nil then c[name] = fn(memory) end
    return c[name]
end

-- Whether unit `u`'s arrival was brought by the play (our door, chest or visit: `by`; or a unit
-- the game did not time to a turn: timed == false), so it is dated from its appearance, never
-- by the calendar (ADR 0464's distinction, kept).
local function brought(u)
    local a = u and u.appeared
    return a ~= nil and (a.by ~= nil or a.timed == false)
end

-- Every red unit the earlier attempts showed, once each by its key: sight.remember's list
-- { id, charId, classId, arrival } (ADR 0399, 0449).
function M.enemies(memory) return memo("enemies", memory, compute.enemies) end
function compute.enemies(memory)
    local out, had = {}, {}
    for _, tl in ipairs(attempts(memory)) do
        for _, u in ipairs(tl.units or {}) do
            if u.faction == "red" and u.classId ~= nil and not had[u.key] then
                had[u.key] = true
                out[#out + 1] = { id = u.id, charId = u.charId, classId = u.classId,
                                  arrival = u.arrival }
            end
        end
    end
    return out
end

-- Each character the screen showed arrive, its latest attempt's sighting (ADR 0436): botrun's
-- pending recruits. { turn, boardTurn, x, y, charId, classId, by, timed }.
function M.arrivals(memory) return memo("arrivals", memory, compute.arrivals) end
-- Each unit the screen showed arrive, over the attempts oldest first: fn(u, u.appeared). The one
-- walk M.arrivals and M.calendar both key their own way.
local function sightings(memory, fn)
    for _, tl in ipairs(attempts(memory)) do
        for _, u in ipairs(tl.units or {}) do
            if u.appeared then fn(u, u.appeared) end
        end
    end
end
function compute.arrivals(memory)
    local out, at = {}, {}
    sightings(memory, function(u, a)
        local e = { turn = a.turn, boardTurn = a.boardTurn, x = a.x, y = a.y,
                    charId = u.charId, classId = u.classId, by = a.by, timed = a.timed }
        if at[u.charId] then out[at[u.charId]] = e
        else out[#out + 1] = e; at[u.charId] = #out end
    end)
    return out
end

-- The blue units our own acts loaded (#849): what a person who visited that village before knows
-- comes out of it. { [M.triggerKey(by)] = { { charId, classId, x, y, words } } }, each act's
-- from the latest attempt that made it (attempts run oldest first; its own arrivals replace an
-- older attempt's), in the order it showed them. A memory with none is {}.
function M.joins(memory) return memo("joins", memory, compute.joins) end
function compute.joins(memory)
    local out = {}
    for _, tl in ipairs(attempts(memory)) do
        local mine = {}
        for _, j in ipairs(tl.joins or {}) do
            if j.by then
                local k = M.triggerKey(j.by)
                if not mine[k] then mine[k] = {}; out[k] = mine[k] end
                table.insert(mine[k], { charId = j.charId, classId = j.classId, x = j.x, y = j.y,
                                        words = j.words })
            end
        end
    end
    return out
end

-- The turns the earlier attempts saw a turn's reinforcement arrive (the march's hold, ADR 0386),
-- sorted, once each; never one the play brought (#741).
function M.holdTurns(memory) return memo("holdTurns", memory, compute.holdTurns) end
function compute.holdTurns(memory)
    local out, had = {}, {}
    for _, tl in ipairs(attempts(memory)) do
        for _, u in ipairs(tl.units or {}) do
            local a = u.appeared
            if a and not brought(u) and not had[a.turn] then
                had[a.turn] = true
                out[#out + 1] = a.turn
            end
        end
    end
    table.sort(out)
    return out
end

-- When this attempt loses what earlier ones lost, as early as any lost it:
--   tiles = { ["x,y"] = the enemy phase's turn a looter or an event closed it }
--   gone  = { [charId] = the first player turn that unit was off the map, unkilled }
-- A loss by a unit the game timed is dated by the calendar. One by a unit the play brought
-- (Ch14's Rennac, whom our door loads, loots and leaves) is dated by the turns after it appeared,
-- and counts once it has appeared in this attempt: `appeared(charId, classId)` -> this attempt's
-- first board turn for that unit, or nil (botrun's stamps). A death is the play's, never kept.
-- Every loss the attempts remember, once per memory: { kind = "tile"|"gone", k ("x,y" or a
-- charId), t (its turn), from (the unit's own appearance when the play brought it: { charId,
-- classId, boardTurn }), by (a tile's closer, { charId, classId, key }, when the record names it) }.
local function losses(memory)
    local out = {}
    for _, tl in ipairs(attempts(memory)) do
        local byKey = {}
        for _, u in ipairs(tl.units or {}) do byKey[u.key] = u end
        local function from(u)
            if not brought(u) then return nil end
            return { charId = u.charId, classId = u.classId, boardTurn = u.appeared.boardTurn }
        end
        for _, c in ipairs(tl.closings or {}) do
            local u = byKey[c.closerKey]
            out[#out + 1] = { kind = "tile", k = tileKey(c.x, c.y), t = c.phase,
                              from = from(u),
                              by = u and { charId = u.charId, classId = u.classId, key = u.key,
                                           item = c.item } or nil }
        end
        for _, u in ipairs(tl.units or {}) do
            if u.gone and u.gone.how == "left" then
                out[#out + 1] = { kind = "gone", k = u.charId, t = u.gone.boardTurn, from = from(u) }
            end
        end
    end
    return out
end

-- `closers` = { ["x,y"] = { charId, classId, key } }: who closed each tile at its earliest date,
-- when the record names it, `key` its Board.memoryKey (a retry's planner credits a kill of that
-- unit, Goals.closings).
function M.deadlines(memory, appeared)
    local out, closers = { tile = {}, gone = {} }, {}
    for _, l in ipairs(memo("losses", memory, losses)) do
        local t = l.t
        if l.from then
            local now = appeared and appeared(l.from.charId, l.from.classId)
            t = now and now + (t - l.from.boardTurn) or nil
        end
        local into = out[l.kind]
        if t and (not into[l.k] or t < into[l.k]) then
            into[l.k] = t
            if l.kind == "tile" then closers[l.k] = l.by end
        end
    end
    return { tiles = out.tile, gone = out.gone, closers = closers }
end

-- Where each unit walked, counted from its appearance (0 = its first board turn), from the latest
-- attempt that showed it: { [key] = { charId, classId, steps = { { after, phase, x, y } } } }.
function M.routes(memory) return memo("routes", memory, compute.routes) end
function compute.routes(memory)
    local out = {}
    for _, tl in ipairs(attempts(memory)) do
        for _, u in ipairs(tl.units or {}) do
            local from = u.arrival or 0
            local steps = {}
            for _, p in ipairs(u.track or {}) do
                steps[#steps + 1] = { after = boardTurnOf(p.turn, p.phase) - from, phase = p.phase,
                                      x = p.x, y = p.y }
            end
            out[u.key] = { charId = u.charId, classId = u.classId, steps = steps }
        end
    end
    return out
end
-- Each unit the calendar brought (an arrival the game timed to a turn, not one our act brought:
-- `brought`), once by its key (charId, class and first board turn, the same in every attempt),
-- the latest attempt's sighting: { charId, classId, faction, x, y, boardTurn }, in key order.
-- Not M.arrivals: that one keeps a character's latest arrival, and many units share a generic
-- charId (vanilla Ch16's two thieves are both charId 100: one walks in at (1,8) on turn 6, the
-- calendar brings the other to (21,13) on turn 12). Bot's releasesOf stages strikers at a red
-- thief's (ADR 0483).
function M.calendar(memory) return memo("calendar", memory, compute.calendar) end
function compute.calendar(memory)
    local byKey, keys = {}, {}
    sightings(memory, function(u, a)
        if brought(u) then return end
        if not byKey[u.key] then keys[#keys + 1] = u.key end
        byKey[u.key] = { charId = u.charId, classId = u.classId, faction = u.faction,
                         x = a.x, y = a.y, boardTurn = a.boardTurn }
    end)
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = byKey[k] end
    return out
end

-- A character's walk (M.routes' steps) by its charId and class, from the latest attempt that
-- showed it walk, or nil: a unit's slot id is not the same over attempts, its character is
-- (#766's stage job: where a recruit walks after he appears). `key` (a Board.memoryKey) narrows it
-- to that one unit when given: two thieves of one character and class walk different routes (ADR
-- 0483). Second answer: the first board turn it arrived on that attempt, the one its steps count
-- from; nil for a unit there at the start (its steps count from turn 0).
function M.routeOf(memory, charId, classId, key)
    local out, arrival
    for _, tl in ipairs(attempts(memory)) do
        for _, u in ipairs(tl.units or {}) do
            local r = u.charId == charId and u.classId == classId and (key == nil or u.key == key)
                and M.routes(memory)[u.key]
            if r and #r.steps > 0 then out, arrival = r.steps, u.arrival end
        end
    end
    return out, arrival
end

-- Each act by our army that brought reds, by the act and its tile (an arrival's `by`, botrun's
-- triggerOf): what a person who opened that door before knows. Vanilla Ch14's (22,17) door
-- brings four Fighters and Rennac into the corridor he leaves by (#766); the one try that got
-- him had three strikers at the door when it opened.
--   { act, x, y,
--     front = { { charId, classId, x, y } }: the foes it brought on the first board turn it
--             brought any (the act's own), a foe being a red that neither left the map nor
--             turned (a recruit is a goal, not a foe), from the latest attempt that made the act
--     tiles = { ["x,y"] = true }: tiles a unit it brought closed (looted, opened) in any attempt
--     gone  = { [charId] = { x, y } }: units it brought that left the map, unkilled, in any
--             attempt, at the tile each arrived on (the latest attempt's, as the front is) }
-- In act-tile order. A death is the play's (as deadlines' reads it): no loss.
function M.releases(memory) return memo("releases", memory, compute.releases) end
function compute.releases(memory)
    local byAct, order = {}, {}
    for _, tl in ipairs(attempts(memory)) do
        local byKey, mine = {}, {}
        for _, u in ipairs(tl.units or {}) do
            byKey[u.key] = u
            local by = u.appeared and u.appeared.by
            if by and u.faction == "red" then
                local k = M.triggerKey(by)
                local r = byAct[k]
                if not r then
                    r = { act = by.act, x = by.x, y = by.y, front = {}, tiles = {}, gone = {} }
                    byAct[k], order[#order + 1] = r, k
                end
                mine[k] = mine[k] or { r = r, units = {} }
                table.insert(mine[k].units, u)
                -- a recruit it brought who left: the tile he arrived on, the latest attempt's (attempts run
                -- oldest first), his talker's mark (Bot's releasesOf); `by` came from u.appeared
                if u.gone and u.gone.how == "left" then
                    r.gone[u.charId] = { x = u.appeared.x, y = u.appeared.y }
                end
            end
        end
        for _, c in ipairs(tl.closings or {}) do
            local u = c.closerKey and byKey[c.closerKey]
            local by = u and u.appeared and u.appeared.by
            local r = by and byAct[M.triggerKey(by)]
            if r then r.tiles[tileKey(c.x, c.y)] = true end
        end
        -- this attempt made the act: its own turn's reds are the front (the latest attempt's)
        for _, m in pairs(mine) do
            local function foe(u)
                return not (u.gone and (u.gone.how == "left" or u.gone.how == "turned"))
            end
            local first
            for _, u in ipairs(m.units) do
                local t = u.appeared.boardTurn
                if foe(u) and (not first or t < first) then first = t end
            end
            local front = {}
            for _, u in ipairs(m.units) do
                if u.appeared.boardTurn == first and foe(u) then
                    front[#front + 1] = { charId = u.charId, classId = u.classId,
                                          x = u.appeared.x, y = u.appeared.y }
                end
            end
            m.r.front = front
        end
    end
    table.sort(order)
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = byAct[k] end
    return out
end

-- The units an earlier attempt lost on `turn` or later: { [charId] = true } for each blue or
-- green death M.threats lists (its `turn`, the enemy phase's), nil for none; `turn` nil reads
-- every death as ahead. The planner reads a unit lost before further ahead on the retry, until
-- the turn it died (#764). Not memoised: `turn` moves; M.threats is.
function M.lossesFrom(memory, turn)
    local out
    for _, d in ipairs(M.threats(memory)) do
        if (d.faction == "blue" or d.faction == "green") and d.charId
                and (turn == nil or (d.turn or 0) >= turn) then
            out = out or {}
            out[d.charId] = true
        end
    end
    return out
end

-- The most helpers a goal is sent (#849, R9 step 2): the plan's escalation, as a player does it.
-- The first loss a helper could have saved sends one (a healer when one is free); the same loss
-- again, with that helper sent, sends a second. Past two the army is no longer fighting.
M.HELPERS = 2

-- What a retry changes for each goal its earlier attempts lost (#849, R9 step 2), by goal key
-- (M.goalKey): { help (helpers to send with it: one for each attempt that lost it to its
-- holder's way, M.jobWhy's "forfeited" or "holder_died", or a recruit killed before its Talk;
-- at most M.HELPERS), why (the latest such loss's cause) }. A loss to a late arrival changes the
-- prep's setup (step 3), not the jobs. "unassigned" and "stalled" change nothing yet: no lap
-- attempt read has lost a goal so (#849). Counts never fall: an attempt that took it with its
-- helpers and lost elsewhere keeps them (what worked is kept), and memory holds failed attempts
-- only.
function M.lessons(memory) return memo("lessons", memory, compute.lessons) end
function compute.lessons(memory)
    local out = {}
    for _, tl in ipairs(attempts(memory)) do
        for _, j in ipairs(tl.jobs or {}) do
            local e = j.ending or {}
            if e.why == "forfeited" or e.why == "holder_died" or e.how == "killed_before_talk" then
                local l = out[j.key] or { help = 0 }
                l.help = math.min(M.HELPERS, l.help + 1)
                l.why = e.why or e.how
                out[j.key] = l
            end
        end
    end
    return out
end

-- The goals the earlier attempts lost and who held each (#849, R9 step 3: the prep's reading),
-- soonest deadline first (then by key): { { key, x, y, turn (the earliest last turn any attempt
-- could have it on), charId (its holder at the last reading of the latest attempt that lost it
-- with one), why (that loss's, M.jobWhy) } }; x, y are the goal's, or, for a recruit, where
-- that holder was priced to meet him (its reading's `at`). A goal taken, even by a unit that fell after
-- (`died`), is no loss of the goal's; one with no tile is left out (no start tile is nearer it).
function M.lostGoals(memory) return memo("lostGoals", memory, compute.lostGoals) end
function compute.lostGoals(memory)
    local by, out = {}, {}
    for _, tl in ipairs(attempts(memory)) do
        for _, j in ipairs(tl.jobs or {}) do
            local e = j.ending or {}
            local last
            for i = #(j.turns or {}), 1, -1 do
                if j.turns[i].charId then last = j.turns[i] break end
            end
            -- a recruit walks: aim at where its holder was priced to meet him (a recruit's job
            -- has no tile of its own); anything else at its own tile
            local at = last and last.at or (j.x and j.y and { x = j.x, y = j.y })
            if e.how ~= "taken" and at then
                local g = by[j.key]
                if not g then
                    g = { key = j.key }
                    by[j.key] = g
                    out[#out + 1] = g
                end
                g.x, g.y = at.x, at.y
                if e.turn and (not g.turn or e.turn < g.turn) then g.turn = e.turn end
                if last then g.charId, g.why = last.charId, e.why end
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.turn or math.huge) ~= (b.turn or math.huge) then
            return (a.turn or math.huge) < (b.turn or math.huge)
        end
        return a.key < b.key
    end)
    return out
end

-- The healers whose staves ran dry in an earlier attempt, as charIds in order: a unit that
-- started the map holding a staff `heals` names and, at the last player phase it stood in, held
-- none. The bags are bare item ids (BotRun.snapshot): a staff spent to nothing breaks and leaves
-- the bag. ADR 0539: a retry seats a second healer for it. A healer that fell with its staff in
-- hand did not run dry. The read is the player phases' alone: a staff spent to nothing in the
-- last player phase (or the enemy phase after it) is not seen dry, and one traded or given away
-- reads as dry; both are rare, and the cost of either is one seat on one retry.
function M.driedHealers(memory, heals)
    local out, seen = {}, {}
    local function holds(items)
        for _, id in ipairs(items or {}) do
            if heals[id] then return true end
        end
        return false
    end
    for _, tl in ipairs(attempts(memory)) do
        local last = {}
        for _, b in ipairs((tl.setup or {}).closing or {}) do last[b.charId] = b.items end
        for _, u in ipairs((tl.setup or {}).units or {}) do
            if holds(u.items) and last[u.charId] and not holds(last[u.charId]) and not seen[u.charId] then
                seen[u.charId] = true
                out[#out + 1] = u.charId
            end
        end
    end
    table.sort(out)
    return out
end

-- Who killed whom, from where, on which turn, over every earlier attempt, oldest first: each
-- death as M.recorder's `deaths` has it, with its `attempt`.
function M.threats(memory) return memo("threats", memory, compute.threats) end
function compute.threats(memory)
    local out = {}
    for i, tl in ipairs(attempts(memory)) do
        for _, d in ipairs(tl.deaths or {}) do
            local e = {}
            for k, v in pairs(d) do e[k] = v end
            e.attempt = i
            out[#out + 1] = e
        end
    end
    return out
end

return M
