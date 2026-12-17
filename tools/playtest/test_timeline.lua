-- Tests for timeline.lua (#765, ADR 0467): an attempt's visible timeline read off its trace, and
-- what a retry reads from it. The recorded games under fixtures/ are three filed traces cut to
-- the events the timeline reads (jq, in the fixtures' README).
-- Run: lua tools/playtest/test_timeline.lua
local here = (arg[0]:match("(.*/)")) or "./"
local Timeline = dofile(here .. "timeline.lua")
local Fakeline = dofile(here .. "fakeline.lua")
local Json = dofile(here .. "json.lua")

local tests, fails = 0, 0
local function check(got, want, msg)
    tests = tests + 1
    if got ~= want then
        fails = fails + 1
        print(string.format("FAIL: %s\n  got  %s\n  want %s", msg, tostring(got), tostring(want)))
    end
end

local function recorded(name)
    local evs = {}
    for line in io.lines(here .. "fixtures/timeline-" .. name .. ".jsonl") do
        evs[#evs + 1] = Json.decode(line)
    end
    return Timeline.of(evs)
end

local function unitOf(tl, charId, classId)
    for _, u in ipairs(tl.units) do
        if u.charId == charId and (not classId or u.classId == classId) then return u end
    end
end

local function closingAt(tl, x, y)
    for _, c in ipairs(tl.closings) do
        if c.x == x and c.y == y then return c end
    end
end

-- ---- the recorder, on synthetic events ----

local function phase(turn, ph, units) return { t = "phase", turn = turn, phase = ph, units = units } end
local function u(id, charId, classId, faction, x, y, hp, fogged)
    return { id = id, charId = charId, classId = classId, faction = faction, x = x, y = y, hp = hp,
             fogged = fogged }
end

-- A recruit whose red slot empties as her own blue entry loads in another slot (vanilla Ch10's
-- Amelia: red 155, blue 19) is turned, not left; a red that leaves with the same charId nowhere
-- on our side still is left.
do
    local tl = Timeline.of({
        phase(7, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(155, 18, 4, "red", 2, 21, 1),
                             u(0x83, 0x52, 9, "red", 7, 7, 18) }),
        phase(8, "enemy", { u(1, 1, 2, "blue", 0, 0, 20), u(19, 18, 4, "blue", 3, 20, 1) }),
        phase(9, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(19, 18, 4, "blue", 3, 20, 1) }),
    })
    local amelia = unitOf(tl, 18)
    check(amelia and amelia.gone and amelia.gone.how, "turned", "a recruit's new slot is no departure")
    check(amelia and amelia.gone and amelia.gone.side, "blue", "and says its new side")
    local gone = unitOf(tl, 0x52)
    check(gone and gone.gone and gone.gone.how, "left", "a red with no one of its character on our side left")
end

-- A green recruit whose own blue entry loads in another slot (vanilla Ch10's Innes: green 65 to
-- blue 20) is turned too (ADR 0541): read as left, a retry dated his recruit goal to close on the
-- turn an earlier attempt Talked him over (Timeline.deadlines' gone, Goals.scriptedCloses).
do
    local tl = Timeline.of({
        phase(6, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(65, 11, 4, "green", 6, 22, 20) }),
        phase(6, "enemy", { u(1, 1, 2, "blue", 0, 0, 20), u(20, 11, 4, "blue", 6, 22, 20) }),
    })
    local innes = unitOf(tl, 11)
    check(innes and innes.gone and innes.gone.how, "turned", "a green recruit's new slot is no departure")
    check(next(Timeline.deadlines({ attempts = { tl } }).gone), nil,
          "and a retry remembers no departure for him")
end

-- But a green that truly walks off the frame another same-character unit joins in a slot of its
-- own side is still `left`: only a red's (any side) or a green's (to a blue slot) is a change of
-- side, so a green whose character joins as another green is no recruit.
do
    local tl = Timeline.of({
        phase(6, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(65, 11, 4, "green", 6, 22, 20) }),
        phase(6, "enemy", { u(1, 1, 2, "blue", 0, 0, 20), u(66, 11, 4, "green", 6, 22, 20) }),
    })
    local g = unitOf(tl, 11)
    check(g and g.gone and g.gone.how, "left", "a green that walks off as a same-character green joins is left")
end

-- An ally of the same character already on the field is no recruit: a red that leaves while a
-- blue of its character stood there the frame before is `left`, and one felled the same frame is
-- `killed` even with the blue slot newly loaded.
do
    local tl = Timeline.of({
        phase(7, "player", { u(19, 18, 4, "blue", 3, 20, 1), u(155, 18, 4, "red", 2, 21, 1) }),
        phase(8, "enemy", { u(19, 18, 4, "blue", 3, 20, 1) }),
    })
    local red
    for _, x in ipairs(tl.units) do if x.faction == "red" then red = x end end
    check(red and red.gone and red.gone.how, "left", "an ally already present does not make the red turned")
    local tk = Timeline.of({
        phase(7, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(155, 18, 4, "red", 2, 21, 1) }),
        { t = "fell", turn = 7, phase = "enemy",
          fell = { { id = 155, charId = 18, faction = "red", killer = 1, killerId = 1 } } },
        phase(8, "enemy", { u(1, 1, 2, "blue", 0, 0, 20), u(19, 18, 4, "blue", 3, 20, 1) }),
    })
    local dead
    for _, x in ipairs(tk.units) do if x.faction == "red" then dead = x end end
    check(dead and dead.gone and dead.gone.how, "killed", "a red felled the frame its character's blue slot loads is dead")
end

-- A red seen, one only in fog, a green recruited, a red that left, and our unit killed by a red
-- that moved to strike: what each became, and the killer's tile.
do
    local tl = Timeline.of({
        phase(1, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(0x81, 0x50, 9, "red", 5, 5, 18),
                             u(0x82, 0x51, 9, "red", 9, 9, 18, true),
                             u(0x40, 0x12, 4, "green", 3, 3, 15),
                             u(0x83, 0x52, 9, "red", 7, 7, 18) }),
        phase(1, "enemy", { u(1, 1, 2, "blue", 0, 0, 20), u(0x81, 0x50, 9, "red", 5, 5, 18),
                            u(0x82, 0x51, 9, "red", 9, 9, 18, true),
                            u(0x40, 0x12, 4, "blue", 3, 3, 15),
                            u(0x83, 0x52, 9, "red", 7, 8, 18) }),
        { t = "act", turn = 1, phase = "enemy", id = 0x81, to = { x = 1, y = 0 }, fell = {} },
        { t = "fell", turn = 1, phase = "enemy",
          fell = { { id = 1, charId = 1, faction = "blue", killer = 0x50, killerId = 0x81 } } },
        phase(2, "player", { u(0x81, 0x50, 9, "red", 1, 0, 18),
                             u(0x82, 0x51, 9, "red", 9, 9, 18, true),
                             u(0x40, 0x12, 4, "blue", 3, 3, 15) }),
        { t = "end", turn = 2, record = { deaths = { { id = 1, charId = 1, faction = "blue",
            killer = 0x50, killerId = 0x81, killerClass = 9, turn = 1, phase = "enemy",
            predicted = 0.1 } } } },
    })
    local seen = unitOf(tl, 0x50)
    check(seen and seen.key, "129:80:9", "a start unit keyed by slot, character and class")
    check(seen and #seen.track, 2, "its track: where it stood, and where it moved")
    check(unitOf(tl, 0x51), nil, "one only ever in fog is not kept")
    local green = unitOf(tl, 0x12)
    check(green and green.gone and green.gone.how, "turned", "a recruit is no departure")
    check(green and green.gone and green.gone.side, "blue", "and says its new side")
    local left = unitOf(tl, 0x52)
    check(left and left.gone and left.gone.how .. " t" .. left.gone.boardTurn .. " "
          .. left.gone.x .. "," .. left.gone.y, "left t2 7,8",
          "an unkilled red gone: left, from its last tile, the first player turn it was gone on")
    check(left and #left.track, 2, "a track point only where it moved")
    local d = tl.deaths[1]
    check(d and d.x .. "," .. d.y .. " by " .. d.killerKey, "0,0 by 129:80:9",
          "our death: its tile and its killer's key")
    check(d and d.killerTile and d.killerTile.x .. "," .. d.killerTile.y, "1,0",
          "the killer struck from where its act ended")
    check(d and d.predicted, 0.1, "and the read our plan gave it")
end

-- A killer seen only in a fight (fog) is kept: a fight is on screen.
do
    local tl = Timeline.of({
        phase(1, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(0x81, 0x50, 9, "red", 5, 5, 18, true) }),
        { t = "fell", turn = 1, phase = "enemy",
          fell = { { id = 1, charId = 1, faction = "blue", killer = 0x50, killerId = 0x81 } } },
        phase(2, "player", { u(0x81, 0x50, 9, "red", 1, 0, 18, true) }),
        { t = "end", record = { deaths = { { id = 1, charId = 1, faction = "blue", killer = 0x50,
            killerId = 0x81, killerClass = 9, turn = 1, phase = "enemy" } } } },
    })
    check(unitOf(tl, 0x50) ~= nil, true, "a fogged killer is remembered")
    check(#unitOf(tl, 0x50).track, 0, "with no track point from the fog")
end

-- ---- the recorded games ----

-- Ch14 s4003 attempt 1 (x741c): Rennac (charId 28) comes through the door our act opened on turn
-- 2, loots two chests, and is gone from turn 11, 9 turns after he appeared (#741, #764).
do
    local tl = recorded("ch14-x741c-a1")
    local r = unitOf(tl, 28)
    check(r and r.appeared and r.appeared.by and r.appeared.by.act, "door", "Rennac: our door brought him")
    check(r and r.appeared.boardTurn, 2, "Rennac: on turn 2")
    check(r and r.gone and r.gone.how, "left", "Rennac: he left the map")
    check(r and r.gone.boardTurn - r.appeared.boardTurn, 9, "Rennac: 9 turns after he appeared")
    check(closingAt(tl, 22, 5) and closingAt(tl, 22, 5).closerKey, r and r.key,
          "Rennac's chest: closed by him")
    -- a retry dates his departure from his appearance in its own attempt (ADR 0464 dropped it)
    local mem = { attempts = { tl } }
    check(Timeline.deadlines(mem, function(c) return c == 28 and 5 or nil end).gone[28], 14,
          "Rennac in a retry: gone 9 turns after he appears there")
    check(Timeline.deadlines(mem, function() return nil end).gone[28], nil,
          "Rennac not appeared yet: no date")
    -- the hold: the turns a turn event brought units on (2 has some beside the door's), never
    -- the door's own or the unit no turn event loads
    check(table.concat(Timeline.holdTurns(mem), ","), "2,5,6", "the hold: the timed arrivals' turns")
    check(#tl.deaths, 1, "the one death of the attempt")
    check(tl.deaths[1].killerKey ~= nil, true, "its killer is a unit the timeline kept")
    -- a timeline is what the record stores: it must encode, and stay small
    local size = #Json.encode(tl)
    check(size < 32 * 1024, true, "Ch14's timeline is under 32 KB (" .. size .. ")")
end

-- Ch10 s4002 attempt 1, two games (x741d, fx730a): each village's raze phase, from a unit there
-- at the start and from one that arrived on turn 2.
do
    local a = recorded("ch10-x741d-a1")
    local c = closingAt(a, 11, 15)
    check(c and c.phase, 5, "x741d: (11,15) razed in enemy phase 5")
    check(c and c.closerKey, "152:167:66", "by the unit there from the start")
    local b = recorded("ch10-fx730a-a1")
    c = closingAt(b, 1, 11)
    check(c and c.phase, 5, "fx730a: (1,11) razed in enemy phase 5")
    check(c and c.closerKey, "a:167:66:2", "by a turn-2 arrival")
    local dl = Timeline.deadlines({ attempts = { a, b } }, nil).tiles
    check(dl["11,15"] .. " " .. dl["1,11"], "5 5", "a retry of both knows both villages' dates")
end

-- ---- the readers ----

-- the hold: a turn's arrivals only, each turn once, sorted; never one the play brought
do
    local mem = Fakeline.memory(
        { arrivals = { { charId = 0x82, classId = 1, turn = 6 },
                       { charId = 0x1C, classId = 2, turn = 2, by = { act = "door", x = 1, y = 1 } },
                       { charId = 0x80, classId = 3, turn = 3, timed = false } } },
        { arrivals = { { charId = 0x83, classId = 1, turn = 4 }, { charId = 0x84, classId = 1, turn = 6 } } })
    check(table.concat(Timeline.holdTurns(mem), ","), "4,6", "hold: 4 and 6, not the door's or the room's")
    check(#Timeline.holdTurns(nil), 0, "no memory: no hold")
end

-- arrivals: each character's latest sighting, with how it came
do
    local mem = Fakeline.memory(
        { arrivals = { { charId = 0x82, classId = 1, x = 9, y = 9, turn = 4 } } },
        { arrivals = { { charId = 0x82, classId = 1, x = 7, y = 2, turn = 5 },
                       { charId = 0x1C, classId = 2, x = 22, y = 12, turn = 2,
                         by = { act = "door", x = 22, y = 18 } } } })
    local got = {}
    for _, a in ipairs(Timeline.arrivals(mem)) do
        got[#got + 1] = string.format("%X@%d,%d t%d%s", a.charId, a.x, a.y, a.turn, a.by and " " .. a.by.act or "")
    end
    check(table.concat(got, " "), "82@7,2 t5 1C@22,12 t2 door", "arrivals: the latest wins, the act kept")
end

-- enemies: the union, each key once, an arrival apart from the same slot's start unit; a red
-- whose class was not read is not kept (its key would match nothing)
do
    local mem = Fakeline.memory(
        { enemies = { { id = 0x81, charId = 0x50, classId = 1 }, { id = 0x82, charId = 0x51, classId = 1 },
                      { id = 0x83, charId = 0x53 } } },
        { enemies = { { id = 0x81, charId = 0x50, classId = 1 }, { id = 0x81, charId = 0x52, classId = 1 },
                      { id = 0x93, charId = 0x50, classId = 1, arrival = 7 } } })
    local ids = {}
    for _, e in ipairs(Timeline.enemies(mem)) do
        ids[#ids + 1] = string.format("%x:%x:%s", e.id, e.charId, tostring(e.arrival))
    end
    check(table.concat(ids, ","), "81:50:nil,82:51:nil,81:52:nil,93:50:7", "enemies: the union, once each")
end

-- deadlines: the earliest over the attempts; a loss by a unit the play brought is dated from its
-- appearance in this attempt; a unit killed is no departure
do
    local looter = "a:128:63:3"
    local mem = Fakeline.memory(
        { closings = { { x = 11, y = 15, phase = 9 } },
          arrivals = { { charId = 0x12, classId = 4, turn = 2, gone = { how = "left", boardTurn = 8 } },
                       { charId = 0x13, classId = 4, turn = 2, gone = { how = "killed", boardTurn = 5 } } } },
        { closings = { { x = 11, y = 15, phase = 4 }, { x = 22, y = 5, phase = 6, closerKey = looter } },
          arrivals = { { charId = 0x80, classId = 63, turn = 3, timed = false },
                       { charId = 0x12, classId = 4, turn = 2, gone = { how = "left", boardTurn = 6 } } } })
    local dl = Timeline.deadlines(mem, function(c, k) return c == 0x80 and k == 63 and 5 or nil end)
    check(dl.tiles["11,15"], 4, "the earliest closing over both")
    check(dl.tiles["22,5"], 8, "a brought looter's: 3 phases after its appearance, here on turn 5")
    check(dl.gone[0x12], 6, "the earliest departure")
    check(dl.gone[0x13], nil, "a unit killed is the play's, no departure")
    check(Timeline.deadlines(mem, nil).tiles["22,5"], nil, "a brought looter not seen yet dates nothing")
end

-- routes: counted from appearance; threats: every death with its attempt
do
    local tl = Fakeline.attempt({ arrivals = { { charId = 0x80, classId = 5, turn = 3 } },
                                  deaths = { { charId = 1, killerKey = "a:128:5:3" } } })
    tl.units[1].track = { { turn = 3, phase = "player", x = 1, y = 1, hp = 20 },
                          { turn = 4, phase = "enemy", x = 2, y = 1, hp = 20 } }
    local mem = { attempts = { tl } }
    local r = Timeline.routes(mem)[tl.units[1].key]
    check(r and #r.steps .. " " .. r.steps[1].after .. " " .. r.steps[2].after, "2 0 2",
          "a route counts the turns since it appeared")
    local t = Timeline.threats(mem)
    check(#t .. " " .. t[1].killerKey .. " a" .. t[1].attempt, "1 a:128:5:3 a1", "threats: the death and its attempt")
end

-- routeOf: a character's walk by its charId and class, the latest attempt that showed it (#766's
-- stage job reads where a recruit walks, not which slot he had)
do
    local a1 = Fakeline.attempt({ arrivals = { { charId = 0x80, classId = 5, turn = 3 } } })
    a1.units[1].track = { { turn = 3, phase = "player", x = 1, y = 1, hp = 20 } }
    local a2 = Fakeline.attempt({ arrivals = { { charId = 0x80, classId = 5, turn = 4 } } })
    a2.units[1].track = { { turn = 4, phase = "player", x = 2, y = 2, hp = 20 },
                          { turn = 5, phase = "enemy", x = 3, y = 2, hp = 20 } }
    local mem = { attempts = { a1, a2 } }
    local r = Timeline.routeOf(mem, 0x80, 5)
    check(r and #r .. " " .. r[2].after .. " " .. r[2].x, "2 2 3", "routeOf: the latest attempt's walk")
    check(Timeline.routeOf(mem, 0x80, 6), nil, "routeOf: another class is another unit")
    check(Timeline.routeOf(nil, 0x80, 5), nil, "routeOf: no memory, no route")
    -- two units of one character and class (vanilla Ch16's thieves): the key names one's walk
    local two = { attempts = { { units = {
        { key = "a", charId = 0x64, classId = 13, arrival = 1, track = { { turn = 1, phase = "player", x = 1, y = 1 } } },
        { key = "b", charId = 0x64, classId = 13, arrival = 2, track = { { turn = 2, phase = "player", x = 9, y = 9 } } } } } } }
    local ra, arrA = Timeline.routeOf(two, 0x64, 13, "a")
    check(ra and ra[1].x .. " " .. arrA, "1 1", "routeOf: by key, the first thief's walk")
    check((Timeline.routeOf(two, 0x64, 13)[1].x), 9, "routeOf: no key, the latest of its character")
    check(Timeline.routeOf(two, 0x64, 13, "zz"), nil, "routeOf: an unknown key is none")
end

-- releases: an act by our army that brought reds, its front (its own turn's reds, foes only) and what
-- the units it brought lost (#766: vanilla Ch14's (22,17) door brings four Fighters and Rennac,
-- who loots two chests and leaves)
do
    local door = { act = "door", x = 22, y = 17 }
    local mem = Fakeline.memory(
        { arrivals = { { charId = 0x80, classId = 9, x = 22, y = 16, turn = 4, by = door, timed = false },
                       { charId = 0x80, classId = 63, x = 21, y = 14, turn = 4, by = door, timed = false },
                       { charId = 0x1C, classId = 51, x = 22, y = 12, turn = 4, by = door, timed = false,
                         gone = { how = "left", boardTurn = 12 } },
                       { charId = 0x80, classId = 19, x = 22, y = 7, turn = 5, by = door, timed = false },
                       { charId = 0x80, classId = 5, x = 7, y = 18, turn = 5, timed = true } },
          closings = { { x = 22, y = 5, phase = 5, closerKey = "a:28:51:4" },
                       { x = 11, y = 15, phase = 6 } } })
    local r = Timeline.releases(mem)
    check(#r, 1, "releases: one act brought reds (a timed arrival is no release)")
    local fr = {}
    for _, u in ipairs(r[1] and r[1].front or {}) do fr[#fr + 1] = u.x .. "," .. u.y end
    table.sort(fr)
    check(r[1] and r[1].act .. " " .. r[1].x .. "," .. r[1].y, "door 22,17", "releases: the act and its tile")
    check(table.concat(fr, " "), "21,14 22,16", "releases: its own turn's foes; not the recruit who left, nor a later arrival")
    local g = r[1] and r[1].gone[0x1C]
    check(g and g.x .. "," .. g.y, "22,12", "releases: the unit it brought that left, at the tile he arrived on")
    check(r[1] and r[1].tiles["22,5"], true, "releases: the tile its unit closed")
    check(r[1] and r[1].tiles["11,15"], nil, "releases: not a tile someone else closed")
    check(#Timeline.releases(nil), 0, "releases: no memory, none")
end

-- calendar: each unit the game timed to a turn, by its key, never one our act brought (ADR 0483:
-- vanilla Ch16's two thieves share charId 100; the one the calendar brings to (21,13) on turn 12
-- is the one a retry stages strikers for, and Timeline.arrivals keeps only the character's latest)
do
    local door = { act = "door", x = 2, y = 2 }
    local mem = Fakeline.memory(
        { arrivals = { { charId = 100, classId = 13, x = 21, y = 13, turn = 12, timed = true },
                       { charId = 100, classId = 13, x = 1, y = 8, turn = 6, timed = false },
                       { charId = 0x80, classId = 9, x = 3, y = 2, turn = 4, by = door, timed = false } } },
        { arrivals = { { charId = 100, classId = 13, x = 21, y = 13, turn = 12, timed = true } } })
    local c = Timeline.calendar(mem)
    check(#c, 1, "calendar: one timed arrival, once over the attempts; not a walk-in nor a door's")
    check(c[1] and c[1].x .. "," .. c[1].y .. "@" .. c[1].boardTurn .. " " .. c[1].faction,
          "21,13@12 red", "calendar: its tile, board turn and side")
    local mixed = Fakeline.memory({ arrivals = {
        { charId = 100, classId = 13, x = 21, y = 13, turn = 12, timed = true },
        { charId = 100, classId = 13, x = 5, y = 5, turn = 14, timed = true } } })
    check(#Timeline.calendar(mixed), 2, "calendar: two units of one charId are two arrivals")
    check(#Timeline.calendar(nil), 0, "calendar: no memory, none")
end

-- closings: a record filed with `known` keeps what a player saw (ADR 0386). A chest seen gone
-- whose thief was seen taking it is dated by that phase and names the thief; one seen gone with
-- its thief unseen is dated by the player phase that showed it, no closer; one never seen gone is
-- no closing; a record with no `known` (filed before) is read as it stands.
do
    local tl = Timeline.of({
        phase(1, "player", { u(1, 1, 2, "blue", 0, 0, 20), u(0x81, 0x50, 9, "red", 5, 5, 18) }),
        { t = "end", turn = 3, record = { explore = {
            { x = 1, y = 1, status = "closed", known = true, closed_phase = 2, closed_by = 0x50,
              closer_class = 9, seen_phase = 2, seen_by = 0x50, seen_class = 9 },
            { x = 2, y = 2, status = "closed", known = true, closed_phase = 1, closed_by = 0x50,
              closer_class = 9, seen_phase = 2 },
            { x = 5, y = 5, status = "closed", known = true, closed_phase = 2, closed_by = 0x50,
              closer_class = 9, seen_phase = 2, seen_by = 0x50, seen_class = 9, seen_item = 0x6C },
            { x = 6, y = 6, status = "closed", known = true, closed_phase = 2, closed_by = 0x50,
              closer_class = 9, seen_phase = 2, seen_by = 0x50, seen_class = 9, seen_item = false },
            { x = 3, y = 3, status = "closed", known = false, closed_phase = 1, closed_by = 0x50,
              closer_class = 9 },
            { x = 4, y = 4, status = "closed", closed_phase = 2, closed_by = 0x50, closer_class = 9 },
        } } },
    })
    local c = function(x) return closingAt(tl, x, x) end
    check(c(1) and c(1).phase .. " " .. tostring(c(1).closerKey), "2 129:80:9", "closing seen with its thief")
    check(c(2) and c(2).phase .. " " .. tostring(c(2).closer), "2 nil", "closing seen gone, thief unseen: the phase it showed, no closer")
    check(c(3), nil, "closing never seen gone: none")
    check(c(5) and c(5).item, 0x6C, "closing seen with its thief: the item it took")
    check(c(1) and c(1).item, nil, "closing with no seen_item field: unknown")
    check(c(6) and c(6).item, false, "closing seen taking no item: false, not unknown")
    local mem = { attempts = { tl } }
    check(Timeline.deadlines(mem).closers["5,5"].item, 0x6C, "deadlines: the closer carries the item it took")
    check(c(4) and c(4).phase, 2, "a record filed before `known` is read as it stands")
end

-- ---- the job record (#849, R9 step 1) ----

-- a job's readings and ending, as the recorder keeps them, for M.jobWhy
local function job(ending, turns) return { key = "visit:1,1", turns = turns, ending = ending } end
do
    local why = Timeline.jobWhy
    check(why(job({ how = "taken", turn = 3 }, {})), nil, "jobWhy: a goal taken has no cause")
    check(why(job({ how = "closed", turn = 4 }, { { turn = 1 }, { turn = 2 } })), "unassigned",
          "jobWhy: no reading had a holder: unassigned")
    local held = { { turn = 1, charId = 34, turns = 3, admitted = true } }
    check(why(job({ how = "closed", turn = 4 }, held), { { charId = 34, faction = "blue", turn = 2 } }),
          "holder_died", "jobWhy: its holder fell before it was lost")
    check(why(job({ how = "closed", turn = 4 }, held), { { charId = 34, faction = "blue", turn = 6 } }),
          nil, "jobWhy: a holder that fell after the loss is no cause, and in time, under the cap, nothing else said")
    check(why(job({ how = "closed", turn = 2 }, held)), "late",
          "jobWhy: the holder's way ended after the last turn it could be had on: late")
    check(why(job({ how = "closed", turn = 2 }, { { turn = 1, charId = 34 } })), "late",
          "jobWhy: a holder with no way in time is late")
    check(why(job({ how = "closed", turn = 4 }, { { turn = 1, charId = 34, turns = 2, admitted = false } })),
          "forfeited", "jobWhy: in time, its best plan over the cap: forfeited")
    -- the Ch9 witness: held in time, then dropped in reach once hurt
    check(why(job({ how = "closed", turn = 5 }, {
        { turn = 3, charId = 34, turns = 2, admitted = true },
        { turn = 4, was = { charId = 34, turns = 1, admitted = false, hp = 2 } } })), "forfeited",
        "jobWhy: dropped by its holder while in reach: forfeited")
    check(why(job({ how = "closed", turn = 5 }, {
        { turn = 3, charId = 34, turns = 2, admitted = true },
        { turn = 4, was = { charId = 34, admitted = false } } })), "forfeited",
        "jobWhy: in time once, then its way over the cap with no way in time left: forfeited")
    check(why(job({ how = "closed", turn = 5 }, {
        { turn = 3, charId = 34, turns = 2, admitted = true },
        { turn = 4, was = { charId = 6, turns = 1, admitted = false } } })), nil,
        "jobWhy: another unit's dropped price is not the holder's")
    check(why(job({ how = "left_map", turn = 9 }, {
        { turn = 7, charId = 4, turns = 2, admitted = true, status = "closed" } })), "forfeited",
        "jobWhy: the decision's plan gave the goal up while its holder was in time: forfeited")
    check(why(job({ how = "stalled" }, { { turn = 1, charId = 4, turns = 9, admitted = true } })),
          "stalled", "jobWhy: the record's stall")
    check(why(job({ how = "closed", turn = 4 }, {
        { turn = 1, charId = 4, turns = 2, admitted = true, status = "stalled" } })),
          "stalled", "jobWhy: a ledger stall")
end

-- the recorder on synthetic events: holders from a chain or a sending, keys by character, the
-- setup, a death's job and the move that exposed it
do
    local function u(id, charId, faction, x, y, hp, items)
        return { id = id, charId = charId, classId = 1, faction = faction, x = x, y = y, hp = hp,
                 items = items }
    end
    local tl = Timeline.of({
        { t = "start", info = { team = { units = { { charId = 34, why = "forced", forced = true,
                                                     group = "flier" } } } },
          style = { aggression = "bold", claims = { "c#0" } } },
        { t = "phase", phase = "player", turn = 1,
          units = { u(1, 34, "blue", 19, 1, 20, { 1, 2 }), u(2, 4, "blue", 19, 3, 26, { 3 }),
                    u(154, 18, "red", 2, 23, 18) } },
        { t = "plan", turn = 1, goals = { { id = 1, x = 11, y = 15 } },
          ledger = { { id = "visit:11,15", kind = "visit", status = "feasible", closes_on = 4 },
                     { id = "recruit:154", kind = "recruit", status = "feasible" } },
          march = { { id = 1, best = { admitted = true, max_die = 0 } },
                    { id = 2, best = { admitted = false, max_die = 0.4 } } },
          jobs = { { id = 1, charId = 34, goal = "visit:11,15", kind = "visit", x = 11, y = 15,
                     turns = 4, chance = 0.6, loss = 0 },
                   { id = 2, charId = 4, goal = 154, kind = "recruit", x = 2, y = 23, turns = 5,
                     chance = 0.5, loss = 10, chosen = 1 } } },
        -- a second decision the same turn is not a reading
        { t = "plan", turn = 1, jobs = { { id = 2, charId = 4, goal = "visit:11,15", kind = "visit",
                                           x = 11, y = 15, turns = 2, chosen = 1 } } },
        { t = "act", phase = "player", turn = 1, id = 1, act = "wait", from = { x = 19, y = 1 },
          to = { x = 14, y = 10 } },
        { t = "phase", phase = "enemy", turn = 1,
          units = { u(1, 34, "blue", 14, 10, 20), u(2, 4, "blue", 19, 3, 26), u(154, 18, "red", 2, 23, 18) } },
        { t = "act", phase = "enemy", turn = 1, id = 154, to = { x = 13, y = 10 },
          fell = { { id = 1, charId = 34, faction = "blue", killer = 18, killerId = 154,
                     phase = "enemy", turn = 1 } } },
        { t = "phase", phase = "player", turn = 2,
          units = { u(2, 4, "blue", 19, 3, 26), u(154, 18, "red", 13, 10, 18) } },
        { t = "end", record = {
            deaths = { { id = 1, charId = 34, faction = "blue", turn = 1, phase = "enemy",
                         killer = 18, killerId = 154 } },
            explore = { { kind = "visit", x = 11, y = 15, status = "closed", known = true,
                          seen_phase = 3, seen_by = 167, seen_class = 66, closed_phase = 3 } },
            recruits = { owed = { 18 }, joined = {} },
            missed_recruits = { { charId = 18, reason = "left_map", boardTurn = 9 } },
            deployed = { 34, 4 }, trades = {}, bag = {} } },
    })
    local byKey = {}
    for _, j in ipairs(tl.jobs) do byKey[j.key] = j end
    local v, r = byKey["visit:11,15"], byKey["recruit:18"]
    check(v and #v.turns, 1, "one reading a turn: the turn's first decision")
    check(v and v.turns[1].charId, 34, "a goal's holder: the unit the decision sent to it, with no chain")
    check(v and v.turns[1].hp, 20, "with its HP at that player phase")
    check(v and v.turns[1].closes, 4, "and the ledger's closing")
    check(r and r.turns[1].charId, 4, "a recruit job keyed by its character, its holder the chain's")
    check(r and r.turns[1].admitted, false, "with the holder's march")
    check(r and r.turns[1].maxDie, 0.4, "and its worst death chance")
    check(r and r.ending.how .. " " .. r.ending.turn, "left_map 8", "a departure's last turn to have it")
    check(v and v.ending.how .. " " .. v.ending.turn .. " " .. v.ending.closer, "closed 3 167",
          "a closing as the player saw it")
    check(v and v.ending.why, "holder_died", "its holder fell before it closed")
    local d = tl.deaths[1]
    check(d and d.job, "visit:11,15", "a death keeps the job its unit held")
    check(d and d.exposed and d.exposed.turn .. " " .. d.exposed.to.x .. "," .. d.exposed.to.y,
          "1 14,10", "and the move that exposed it")
    local s = tl.setup
    check(s.aggression, "bold", "setup: the style played")
    check(s.team[1].charId .. " " .. s.team[1].why, "34 forced", "setup: the prep's pick")
    check(s.deployed[2], 4, "setup: the deploy order")
    check(s.units[1].x .. "," .. s.units[1].y .. " " .. #s.units[1].items, "19,1 2",
          "setup: each unit's start tile and bag")
    Timeline.withPrep(tl, { buys = { { item = 1 } }, supply = {}, shop = "x" })
    check(tl.setup.prep and #tl.setup.prep.buys, 1, "withPrep: campaign's buys on the setup")
    check(tl.setup.prep.shop, nil, "only the buys and the supply")
end

-- review of #850: a holder's price is its own whole; a recruit had then fallen stays taken; a
-- death's job is the first of its chain
do
    local function u(id, charId, faction, x, y) return { id = id, charId = charId, classId = 1,
        faction = faction, x = x, y = y, hp = 20 } end
    local tl = Timeline.of({
        { t = "phase", phase = "player", turn = 1,
          units = { u(1, 34, "blue", 1, 1), u(2, 4, "blue", 2, 2), u(154, 18, "red", 9, 9) } },
        { t = "plan", turn = 1, goals = { { id = 1, x = 5, y = 5 } },
          march = { { id = 1, best = { admitted = true, max_die = 0 } } },
          jobs = { { id = 1, charId = 34, goal = "visit:5,5", kind = "visit", x = 5, y = 5, turns = 2 },
                   { id = 2, charId = 4, goal = "visit:5,5", kind = "visit", x = 5, y = 5, chosen = 1 },
                   { id = 2, charId = 4, goal = "visit:7,7", kind = "visit", x = 7, y = 7, chosen = 2 } } },
        { t = "phase", phase = "enemy", turn = 1,
          units = { u(1, 34, "blue", 1, 1), u(2, 4, "blue", 2, 2), u(154, 18, "red", 9, 9) } },
        { t = "end", record = {
            deaths = { { id = 2, charId = 4, faction = "blue", turn = 1, phase = "enemy" } },
            explore = {}, recruits = { owed = { 18 }, joined = {} },
            talks = { { target = 18, unit = 1, turn = 1, joined = true } },
            missed_recruits = { { charId = 18, reason = "died_after_joining" } } } },
    })
    local byKey = {}
    for _, j in ipairs(tl.jobs) do byKey[j.key] = j end
    local v = byKey["visit:5,5"].turns[1]
    check(v.charId, 4, "a chained holder outranks a sending")
    check(v.turns, nil, "and its price is its own: no turns left from the unit sent")
    check(v.admitted, nil, "nor the unit sent's march")
    local r = byKey["recruit:18"].ending
    check(r.how .. " " .. tostring(r.died) .. " " .. tostring(r.why), "taken true nil",
          "a recruit had then fallen is a job taken, its death marked, no cause")
    check(tl.deaths[1].job, "visit:5,5", "a death's job: the first of its chain, whatever the key order")
end

-- R9 step 2 (#849): what a retry changes for each goal, and the helpers the record keeps
do
    local function att(...)
        local jobs = {}
        for _, j in ipairs({ ... }) do jobs[#jobs + 1] = { key = j[1], ending = { how = j[2], why = j[3] } } end
        return { jobs = jobs }
    end
    local L = Timeline.lessons({ attempts = {
        att({ "visit:1,1", "closed", "forfeited" }, { "visit:2,2", "closed", "late" },
            { "recruit:18", "killed_before_talk", nil }),
        att({ "visit:1,1", "closed", "holder_died" }, { "visit:3,3", "taken", nil }),
        att({ "visit:1,1", "closed", "forfeited" }) } })
    check(L["visit:1,1"] and L["visit:1,1"].help, 2, "lessons: one helper a loss, at most HELPERS")
    check(L["visit:2,2"], nil, "lessons: a late loss is the prep's")
    check(L["recruit:18"] and L["recruit:18"].help, 1, "lessons: a recruit killed before its Talk")
    check(L["visit:3,3"], nil, "lessons: a goal taken teaches nothing")
    check(next(Timeline.lessons(nil)) == nil, true, "lessons: no memory, none")
    local tl = Timeline.of({
        { t = "phase", phase = "player", turn = 1, units = {
            { id = 1, charId = 34, classId = 1, faction = "blue", x = 1, y = 1, hp = 20 },
            { id = 2, charId = 13, classId = 1, faction = "blue", x = 2, y = 2, hp = 20 } } },
        { t = "plan", turn = 1, goals = { { id = 1, x = 5, y = 5 },
                                          { id = 2, x = 1, y = 1, stage = true, helps = "visit:5,5" } },
          jobs = { { id = 1, charId = 34, goal = "visit:5,5", kind = "visit", x = 5, y = 5, turns = 2 } } },
        { t = "end", record = {} } })
    local h = tl.jobs[1] and tl.jobs[1].turns[1].helpers
    check(h and #h .. " " .. h[1], "1 13", "the record keeps a reading's helpers by character")
    -- a recruit's reading keeps where its holder was priced to meet him (Formation aims there)
    local rt = Timeline.of({
        { t = "phase", phase = "player", turn = 1, units = {
            { id = 1, charId = 4, classId = 1, faction = "blue", x = 1, y = 1, hp = 20 },
            { id = 7, charId = 18, classId = 1, faction = "green", x = 9, y = 9, hp = 20 } } },
        { t = "plan", turn = 1, goals = { { id = 1, x = 2, y = 3 } },
          jobs = { { id = 1, charId = 4, goal = 7, kind = "recruit", x = 9, y = 9,
                     at = { x = 2, y = 3 }, turns = 2, chosen = 1 } } },
        { t = "end", record = {} } })
    local ra = rt.jobs[1] and rt.jobs[1].turns[1].at
    check(ra and ra.x .. "," .. ra.y, "2,3", "a recruit's reading keeps its meeting tile")
end

-- R9 step 3 (#849): the goals the failed attempts lost, soonest deadline first, each with the
-- holder of its latest loss
do
    local function job(key, x, y, how, turn, holders, why)
        local turns = {}
        for i, c in ipairs(holders) do turns[i] = { turn = i, charId = c or nil } end
        return { key = key, x = x, y = y, turns = turns, ending = { how = how, turn = turn, why = why } }
    end
    local L = Timeline.lostGoals({ attempts = {
        { jobs = { job("visit:1,1", 1, 1, "closed", 7, { 2 }, "late"),
                   job("visit:3,3", 3, 3, "taken", 4, { 5 }),
                   job("recruit:18", 6, 6, "taken", 9, { 4 }) } },
        { jobs = { job("visit:1,1", 1, 1, "closed", 6, { 2, 9, false }, "forfeited"),
                   job("visit:5,5", 5, 5, "closed", 3, { 6 }, "holder_died"),
                   job("visit:8,8", nil, nil, "closed", 2, { 7 }) } } } })
    local said = {}
    for _, g in ipairs(L) do said[#said + 1] = g.key .. "@" .. g.turn .. ">" .. tostring(g.charId) end
    check(table.concat(said, " "), "visit:5,5@3>6 visit:1,1@6>9",
          "lostGoals: soonest first, the latest loss's last holder; taken and tileless goals left out")
    check(L[2].why, "forfeited", "lostGoals: the latest loss's cause")
    -- a recruit walks: its holder is aimed at the meeting it was priced at, not his old tile
    local walk = job("recruit:18", nil, nil, "left_map", 8, { 4 })
    walk.turns[1].at = { x = 3, y = 9 }
    local R = Timeline.lostGoals({ attempts = { { jobs = { walk } } } })
    check(R[1] and R[1].x .. "," .. R[1].y, "3,9", "lostGoals: a recruit (no tile of its own) is aimed at its holder's meeting")
end

-- the recorded Ch9 witness (v344 s4003 attempt 1, #849): Tana alone to the (11,15) village, cut to
-- 2 HP on the way and the village given up in reach; Franz to Amelia, cut to 1 HP, and she left
do
    local tl = recorded("ch9-v344-s4003-a1")
    local byKey = {}
    for _, j in ipairs(tl.jobs) do byKey[j.key] = j end
    local v, a, w = byKey["visit:11,15"], byKey["recruit:18"], byKey["visit:1,11"]
    check(v and v.turns[1].charId, 34, "Ch9: the village's holder is Tana")
    check(v and v.ending.how .. " " .. v.ending.turn, "closed 5", "Ch9: the village closed, seen on turn 5")
    check(v and v.ending.why, "forfeited", "Ch9: forfeited: Tana dropped it in reach on 2 HP")
    local drop
    for _, rd in ipairs(v and v.turns or {}) do
        if rd.turn == 4 then drop = rd.was end
    end
    check(drop and drop.hp .. " " .. drop.turns, "2 1", "Ch9: on turn 4, Tana one turn away on 2 HP")
    check(w and w.ending.how .. " " .. w.ending.by, "taken 2", "Ch9: the other village taken, by Seth")
    check(a and a.turns[2].charId, 4, "Ch9: Amelia's holder is Franz")
    check(a and a.ending.how .. " " .. a.ending.why, "left_map forfeited", "Ch9: Amelia left, forfeited")
    check(#tl.setup.deployed, 11, "Ch9: the deploy list")
    check(tl.setup.aggression, "even", "Ch9: the style")
end

-- ADR 0539: a healer whose staves ran dry is read off its bag at the opening and at the last
-- player phase it stood in; one that kept a staff, or fell, did not run dry. The trace's bags
-- are bare item ids, as BotRun.snapshot records them.
do
    local MEND, VULN = 0x4C, 0x6C
    local function bag(...) local out = {} for _, x in ipairs({ ... }) do out[#out + 1] = x end return out end
    local function with(x, items) x.items = items return x end
    local tl = Timeline.of({
        phase(1, "player", { with(u(1, 0x19, 0x2D, "blue", 0, 0, 30), bag(MEND)),
                             with(u(2, 0x05, 0x2D, "blue", 1, 0, 30), bag(MEND)),
                             with(u(3, 0x0D, 0x2D, "blue", 2, 0, 30), bag(MEND)) }),
        phase(5, "player", { with(u(1, 0x19, 0x2D, "blue", 0, 0, 30), bag(VULN)),
                             with(u(2, 0x05, 0x2D, "blue", 1, 0, 30), bag(MEND)),
                             with(u(3, 0x0D, 0x2D, "blue", 2, 0, 30), bag(MEND)) }),
        phase(6, "player", { with(u(1, 0x19, 0x2D, "blue", 0, 0, 30), bag(VULN)),
                             with(u(2, 0x05, 0x2D, "blue", 1, 0, 30), bag(MEND)) }),
    })
    check(#tl.setup.closing, 3, "the closing bags: one per blue unit seen")
    local heals = { [0x4B] = true, [MEND] = true, [0x4D] = true, [0x4E] = true }
    check(table.concat(Timeline.driedHealers({ attempts = { tl } }, heals), ","), tostring(0x19),
        "driedHealers: the Mend spent to none; a staff left, or a healer gone with it, is not dry")
    check(#Timeline.driedHealers({ attempts = {} }, heals), 0, "driedHealers: no attempt, no healer")
end

-- test_joins_are_the_blue_units_our_acts_loaded (#849): the record's joins_seen is the timeline's
-- `joins`; Timeline.joins keys each by its act and tile, the latest attempt that made the act
-- replacing an older one's; a memory with none, or no memory, reads {}.
do
    local tl = Timeline.of({ { t = "end", record = { joins_seen = {
        { turn = 3, boardTurn = 3, x = 5, y = 11, charId = 0x18, classId = 0x2B,
          by = { act = "visit", x = 5, y = 12 }, words = { 1, 2 } } } } } })
    check(#tl.joins, 1, "joins: the record's list is the timeline's")
    local old = Fakeline.attempt({ joins = { { charId = 0x18, x = 5, y = 11,
                                             by = { act = "visit", x = 5, y = 12 }, words = { 1 } },
                                           { charId = 0x30, x = 2, y = 2,
                                             by = { act = "chest", x = 2, y = 3 } } } })
    local new = Fakeline.attempt({ joins = { { charId = 0x18, x = 4, y = 11,
                                             by = { act = "visit", x = 5, y = 12 }, words = { 2 } } } })
    local j = Timeline.joins({ attempts = { old, new } })
    local v = j["visit:5,12"] or {}
    check(#v, 1, "joins: one per act's latest attempt")
    check(v[1] and (v[1].x .. "," .. v[1].y .. "/" .. v[1].words[1]), "4,11/2",
          "joins: the latest attempt's sighting")
    check(j["chest:2,3"] and j["chest:2,3"][1].charId, 0x30, "joins: an older attempt's other act is kept")
    check(next(Timeline.joins({ attempts = { tl.joins and Fakeline.attempt({}) } })), nil,
          "joins: a memory with none reads none")
    check(next(Timeline.joins(nil)), nil, "joins: no memory, none")
    check(Timeline.triggerKey(Timeline.triggerOf({ act = "visit", move = { x = 5, y = 12 } })),
          "visit:5,12", "triggerKey: an act's trigger, keyed")
end

print(string.format("%d tests, %d failures", tests, fails))
if fails > 0 then os.exit(1) end
