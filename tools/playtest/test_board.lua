-- Tests for board.lua -- the one board reader (#510 step 9), over a table-backed fake
-- memory, so no emulator. Run: lua tools/playtest/test_board.lua
local here = (arg[0]:match("(.*/)")) or "./"
local Board = dofile(here .. "board.lua")

local tests, fails = 0, 0
local function check(got, want, msg)
    tests = tests + 1
    if got ~= want then
        fails = fails + 1
        print(string.format("FAIL: %s\n  got  %s\n  want %s", msg, tostring(got), tostring(want)))
    end
end

-- The real layout: the three unit arrays are contiguous (blue[62] then red[50] then
-- green[20]), which is what makes a wrong bound read the NEXT faction's units.
local SYM = {
    gPlaySt = 0x0202BCF0,
    gUnitArrayBlue = 0x0202BE4C,
    gUnitArrayRed = 0x0202BE4C + 62 * 0x48,
    gUnitArrayGreen = 0x0202BE4C + (62 + 50) * 0x48,
    gItemData = 0x08840B20,
    gBmMapSize = 0x0202E4D4,
    gActiveUnit = 0x03004E50,
    gBattleActor = 0x0203A4EC,
    gBattleTarget = 0x0203A56C,
    gAiDecision = 0x0203AA96,
    gConvoyItemArray = 0x0203A81C,
}

local fakeMem = dofile(here .. "fakemem.lua")

local CHAR_BASE, CLASS_BASE = 0x08800000, 0x08810000
local IA_WEAPON = 0x1
-- item ids used below: 1 = iron sword (1-1), 2 = bow (2-2), 3 = heal staff (no IA_WEAPON)
local function defineItems(m)
    local function item(id, attrs, minR, maxR)
        local d = SYM.gItemData + id * 0x24
        m.w32(d + 0x08, attrs)
        m.w8(d + 0x19, (minR << 4) | maxR)
    end
    item(1, IA_WEAPON, 1, 1)
    item(2, IA_WEAPON, 2, 2)
    item(3, 0x4, 1, 1)
    item(4, 0x4, 1, 0)    -- Physic's reach: 0, its holder's Mag/2
    item(5, 0, 0, 0)      -- a Vulnerary: neither weapon nor staff
    item(6, IA_WEAPON | 0x8, 1, 1)   -- IA_UNBREAKABLE (include/bmitem.h)
end

-- Put a unit in `faction`'s array at `slot`. o: charId, classId, x, y, hp, maxhp, level,
-- state, items = {{id,uses}...}, charAttrs.
local function putUnit(m, base, slot, o)
    local a = base + slot * 0x48
    local ch = CHAR_BASE + (o.charId or 1) * 0x34
    local cl = CLASS_BASE + (o.classId or 1) * 0x54
    m.w8(ch + 0x04, o.charId or 1)
    m.w32(ch + 0x28, o.charAttrs or 0)
    m.w8(cl + 0x04, o.classId or 1)
    m.w32(a + 0x00, ch)
    m.w32(a + 0x04, cl)
    m.w8(a + 0x08, o.level or 1)
    m.w8(a + 0x0B, o.index or 0)
    m.w32(a + 0x0C, o.state or 0)
    m.w8(a + 0x10, o.x or 0)
    m.w8(a + 0x11, o.y or 0)
    m.w8(a + 0x12, o.maxhp or 20)
    m.w8(a + 0x13, o.hp or 20)
    for k, it in ipairs(o.items or {}) do m.w16(a + 0x1E + (k - 1) * 2, it[1] | (it[2] << 8)) end
end

local function board(setup)
    local m = fakeMem()
    defineItems(m)
    m.w8(SYM.gPlaySt + 0x0F, 0x80)
    m.w16(SYM.gPlaySt + 0x10, 3)
    m.w16(SYM.gBmMapSize, 25)
    m.w16(SYM.gBmMapSize + 2, 16)
    setup(m)
    return Board.read({ u8 = m.u8, s8 = m.s8, u16 = m.u16, u32 = m.u32 }, SYM)
end

-- A blue unit parked off the map (FE8 writes x = -1) reads onMap = false, x = -1.
do
    local b = board(function(m)
        putUnit(m, SYM.gUnitArrayBlue, 0, { charId = 5, x = -1, y = -1, items = { { 1, 40 } } })
    end)
    local u = Board.unit(b, "blue", 5)
    check(u ~= nil, true, "off-map blue unit is still on the board")
    check(u and u.onMap, false, "x = -1 reads onMap = false")
    check(u and u.x, -1, "x reads signed")
end

-- A red unit whose character carries CA_BOSS reads isBoss = true; a generic does not.
do
    local b = board(function(m)
        putUnit(m, SYM.gUnitArrayRed, 0, { charId = 0x6A, charAttrs = 0x8000, x = 4, y = 4 })
        putUnit(m, SYM.gUnitArrayRed, 1, { charId = 0x80, x = 5, y = 4 })
    end)
    check(Board.unit(b, "red", 0x6A).isBoss, true, "CA_BOSS character reads isBoss")
    check(Board.unit(b, "red", 0x80).isBoss, false, "generic reads not isBoss")
    check(Board.unit(b, "red", 0x6A).faction, "red", "faction from the array")
    check(Board.unit(b, "red", 0x80).slot, 1, "slot is the 0-based array index")
end

-- Board.growth: exp (+09), promoted from the class's CA_PROMOTED or the character's, and the
-- game's GetUnitExpLevel (level + 20 when promoted)
do
    local m = fakeMem()
    putUnit(m, SYM.gUnitArrayBlue, 0, { charId = 2, classId = 3, level = 7 })
    m.w8(SYM.gUnitArrayBlue + 0x09, 42)
    putUnit(m, SYM.gUnitArrayBlue, 1, { charId = 3, classId = 4, level = 2 })
    m.w32(CLASS_BASE + 4 * 0x54 + 0x28, Board.CA_PROMOTED)
    m.w8(SYM.gUnitArrayBlue + 0x48 + 0x09, 0xFF)
    local mem = { u8 = m.u8, s8 = m.s8, u16 = m.u16, u32 = m.u32 }
    local g = Board.growth(mem, SYM.gUnitArrayBlue)
    check(g.exp, 42, "growth reads exp at +09")
    check(g.promoted, false, "no CA_PROMOTED: unpromoted")
    check(g.expLevel, 7, "an unpromoted unit's exp level is its level")
    local p = Board.growth(mem, SYM.gUnitArrayBlue + 0x48)
    check(p.promoted, true, "the class's CA_PROMOTED: promoted")
    check(p.expLevel, 22, "a promoted unit's exp level is its level + 20 (GetUnitExpLevel)")
    check(p.exp, Board.EXP_NONE, "a capped unit reads 0xFF")
    -- growths: the character's HP, Pow, Skl, Spd, Def (+1C..+20) summed; Res and Lck left out
    local ch = CHAR_BASE + 2 * 0x34
    for k, v in ipairs({ 80, 40, 50, 60, 20, 99, 99 }) do m.w8(ch + 0x1C + k - 1, v) end
    m.w8(SYM.gUnitArrayBlue + 0x28 + 0, 31)   -- a sword rank
    m.w8(SYM.gUnitArrayBlue + 0x48 + 0x28 + 4, 1)   -- the second unit: a staff rank only
    g, p = Board.growth(mem, SYM.gUnitArrayBlue), Board.growth(mem, SYM.gUnitArrayBlue + 0x48)
    check(g.combatGrowth, 250, "growth: the combat growths summed")
    check(g.fights and not g.heals, true, "a sword rank fights")
    check(p.heals and not p.fights, true, "a staff rank alone heals and does not fight")
end

-- Board.itemRange: a staff has no attack reach; a bow reads 2-2; a sword 1-1. Which item a unit
-- attacks with is the game's answer (sight.lua), so the board read carries no reach.
do
    local b = board(function(m)
        putUnit(m, SYM.gUnitArrayBlue, 0, { charId = 1, items = { { 3, 30 } } })
        putUnit(m, SYM.gUnitArrayBlue, 1, { charId = 2, items = { { 2, 45 }, { 3, 1 } } })
        putUnit(m, SYM.gUnitArrayBlue, 2, { charId = 3, items = { { 1, 46 } } })
    end)
    local m = fakeMem()
    defineItems(m)
    local mem = { u8 = m.u8, s8 = m.s8, u16 = m.u16, u32 = m.u32 }
    check(Board.itemRange(mem, SYM, 3), nil, "a staff has no attack reach")
    local mn, mx = Board.itemRange(mem, SYM, 2)
    check(mn .. "-" .. mx, "2-2", "a bow reads 2-2")
    mn, mx = Board.itemRange(mem, SYM, 1 | (46 << 8))
    check(mn .. "-" .. mx, "1-1", "a sword reads 1-1, the uses byte ignored")
    check(Board.itemRange(mem, SYM, 0), nil, "no item, no reach")
    -- Board.staffRange (ADR 0421): a staff's reach, 0 for Mag/2; nil for anything else
    check(Board.staffRange(mem, SYM, 3 | (30 << 8)), 1, "a Heal staff reaches 1")
    check(Board.staffRange(mem, SYM, 4), 0, "Physic reads 0, its holder's Mag/2")
    check(Board.staffRange(mem, SYM, 5), nil, "a Vulnerary is no staff")
    check(Board.staffRange(mem, SYM, 2), nil, "a bow is no staff")
    check(Board.staffRange(mem, SYM, 0), nil, "no item, no staff")
    -- Board.itemAfterUse (bmitem.c GetItemAfterUse, #644): one use less, 0 at the last, an
    -- unbreakable item as it was
    check(Board.itemAfterUse(mem, SYM, 1 | (46 << 8)), 1 | (45 << 8), "a use spent")
    check(Board.itemAfterUse(mem, SYM, 1 | (1 << 8)), 0, "the last use leaves no item")
    check(Board.itemAfterUse(mem, SYM, 6 | (0 << 8)), 6, "an unbreakable item keeps its uses")
    check(Board.unit(b, "blue", 2).minRange, nil, "the board read carries no reach")
    local items = Board.unit(b, "blue", 2).items
    check(#items, 2, "items lists only the held slots")
    check(items[1].id, 2, "item id")
    check(items[1].uses, 45, "item uses")
    check(items[2].id, 3, "second item id")
end

-- A dead unit (US_DEAD) is on the board but excluded by Board.live; acted reads state bit 1,
-- fogged bit 9 (US_BIT9, the game's "hidden by fog").
do
    local b = board(function(m)
        putUnit(m, SYM.gUnitArrayRed, 0, { charId = 0x80, state = 0x4, hp = 0 })
        putUnit(m, SYM.gUnitArrayRed, 1, { charId = 0x81, x = 2, y = 2 })
        putUnit(m, SYM.gUnitArrayRed, 2, { charId = 0x82, x = 3, y = 2, state = 0x200 })
        putUnit(m, SYM.gUnitArrayBlue, 0, { charId = 1, state = 0x2 })
    end)
    check(Board.unit(b, "red", 0x80).dead, true, "US_DEAD reads dead")
    local live = Board.live(b, "red")
    check(#live, 2, "Board.live drops the dead unit")
    check(live[1].charId, 0x81, "Board.live keeps the living one")
    check(Board.unit(b, "blue", 1).acted, true, "US_UNSELECTABLE reads acted")
    check(Board.unit(b, "red", 0x81).acted, false, "fresh unit has not acted")
    check(Board.unit(b, "red", 0x82).fogged, true, "US_BIT9 reads fogged")
    check(Board.unit(b, "red", 0x81).fogged, false, "a unit in sight is not fogged")
    check(Board.unit(b, "red", 0x82).onField, true, "a unit in fog is still on the field")
end

-- Bounds are the decomp's: blue slot 61 is blue; what sits past it is red slot 0, read once,
-- as red. Green is read too.
do
    local b = board(function(m)
        putUnit(m, SYM.gUnitArrayBlue, 61, { charId = 9 })
        putUnit(m, SYM.gUnitArrayRed, 0, { charId = 0x90 })
        putUnit(m, SYM.gUnitArrayRed, 49, { charId = 0x91 })
        putUnit(m, SYM.gUnitArrayGreen, 19, { charId = 0x30, classId = 7, level = 4 })
    end)
    check(Board.unit(b, "blue", 9).slot, 61, "blue[61] is read")
    check(Board.unit(b, "blue", 0x90), nil, "red[0] is not blue[62]")
    check(Board.unit(b, "red", 0x91).slot, 49, "red[49] is read")
    check(Board.unit(b, "green", 0x30).classId, 7, "green[19] read with its class id")
    check(Board.unit(b, "green", 0x30).level, 4, "level")
    check(#b.units, 4, "each unit appears once")
end

-- Board.occupied sees every slot the decomp has (#531: red 24-49 were invisible), and a
-- dead unit's tile is free.
do
    local m = fakeMem()
    putUnit(m, SYM.gUnitArrayRed, 30, { charId = 0x80, x = 7, y = 3 })
    putUnit(m, SYM.gUnitArrayBlue, 40, { charId = 2, x = 1, y = 1 })
    putUnit(m, SYM.gUnitArrayGreen, 2, { charId = 0x40, x = 4, y = 4, state = 0x4 })
    local mem = { u8 = m.u8, s8 = m.s8, u16 = m.u16, u32 = m.u32 }
    check(Board.occupied(mem, SYM, 7, 3), true, "red slot 30 occupies its tile")
    check(Board.occupied(mem, SYM, 1, 1), true, "blue slot 40 occupies its tile")
    check(Board.occupied(mem, SYM, 4, 4), false, "a dead unit's tile is free")
    check(Board.occupied(mem, SYM, 7, 4), false, "an empty tile is free")
end

-- onField: on a tile AND not hidden, rescued, undeployed or dead -- each excluded on its own.
do
    local b = board(function(m)
        putUnit(m, SYM.gUnitArrayBlue, 0, { charId = 1, x = 2, y = 2 })
        putUnit(m, SYM.gUnitArrayBlue, 1, { charId = 2, x = 2, y = 3, state = 0x20 })  -- rescued
        putUnit(m, SYM.gUnitArrayBlue, 2, { charId = 3, x = 2, y = 4, state = 0x01 })  -- hidden
        putUnit(m, SYM.gUnitArrayBlue, 3, { charId = 4, x = 2, y = 5, state = 0x08 })  -- undeployed
        putUnit(m, SYM.gUnitArrayBlue, 4, { charId = 5, x = -1, y = -1 })              -- off map
        putUnit(m, SYM.gUnitArrayBlue, 5, { charId = 6, x = 2, y = 6, state = 0x02 })  -- acted
    end)
    check(Board.unit(b, "blue", 1).onField, true, "a plain unit on a tile is on the field")
    check(Board.unit(b, "blue", 2).onField, false, "US_RESCUED is off the field")
    check(Board.unit(b, "blue", 3).onField, false, "US_HIDDEN is off the field")
    check(Board.unit(b, "blue", 4).onField, false, "US_NOT_DEPLOYED is off the field")
    check(Board.unit(b, "blue", 5).onField, false, "x = -1 is off the field")
    check(Board.unit(b, "blue", 6).onField, true, "having acted does not leave the field")
end

-- The Rescue pair (bmunit.c UnitRescue): the carrier has US_RESCUING, the carried US_RESCUED,
-- each +1B the other's index. The full read names both ends.
do
    local m = fakeMem()
    defineItems(m)
    putUnit(m, SYM.gUnitArrayBlue, 4, { charId = 6, x = 9, y = 5, state = 0x10 })
    putUnit(m, SYM.gUnitArrayGreen, 0, { charId = 7, x = 9, y = 5, state = 0x21 })
    m.w8(SYM.gUnitArrayBlue + 4 * 0x48 + 0x0B, 0x05)
    m.w8(SYM.gUnitArrayBlue + 4 * 0x48 + 0x1B, 0x41)
    m.w8(SYM.gUnitArrayGreen + 0x0B, 0x41)
    m.w8(SYM.gUnitArrayGreen + 0x1B, 0x05)
    local carrier = Board.unitAt(m, SYM, SYM.gUnitArrayBlue, 4)
    local carried = Board.unitAt(m, SYM, SYM.gUnitArrayGreen, 0)
    check(carrier.carrying, 0x41, "a carrier names the unit it carries")
    check(carrier.carriedBy, nil, "and is carried by no one")
    check(carried.carriedBy, 0x05, "a carried unit names its carrier")
    check(carried.onField, false, "and is off the field")
    check(carried.dead, false, "but alive")
    local plain = Board.unitAt(m, SYM, SYM.gUnitArrayBlue, 0)
    check(plain == nil or (plain.carrying == nil and plain.carriedBy == nil), true,
          "an empty slot or a plain unit is neither")
end

-- the status the game refuses the cursor for (playerphase.c: BERSERK 4, SLEEP 2) holds a unit;
-- POISON (1) and the rest do not; the low nibble only
do
    local m = fakeMem()
    defineItems(m)
    for slot, status in ipairs({ 0, 1, 2, 4, 0x14 }) do
        putUnit(m, SYM.gUnitArrayBlue, slot, { charId = slot + 1, x = slot, y = 1 })
        m.w8(SYM.gUnitArrayBlue + slot * 0x48 + Board.UNIT_STATUS, status)
    end
    local got = {}
    for slot = 1, 5 do got[slot] = tostring(Board.unitAt(m, SYM, SYM.gUnitArrayBlue, slot).held) end
    check(table.concat(got, " "), "nil nil true true true", "held: sleep and berserk, by the low nibble")
end

-- petrified (UNIT_STATUS_PETRIFY 11, UNIT_STATUS_13) marks a unit stone, never held; the low
-- nibble only (a duration in the high one keeps it)
do
    local m = fakeMem()
    defineItems(m)
    for slot, status in ipairs({ 0, 2, 11, 13, 0x3B }) do
        putUnit(m, SYM.gUnitArrayBlue, slot, { charId = slot + 1, x = slot, y = 1 })
        m.w8(SYM.gUnitArrayBlue + slot * 0x48 + Board.UNIT_STATUS, status)
    end
    local got = {}
    for slot = 1, 5 do
        local u = Board.unitAt(m, SYM, SYM.gUnitArrayBlue, slot)
        got[slot] = tostring(u.stone) .. "/" .. tostring(u.held)
    end
    check(table.concat(got, " "), "nil/nil nil/true true/nil true/nil true/nil",
          "stone: petrify and its twin, by the low nibble, and never held")
end

-- The lean read: position/hp/state, and NOT the item/boss reads (which it must never touch).
do
    local m = fakeMem()
    defineItems(m)
    putUnit(m, SYM.gUnitArrayRed, 3, { charId = 0x6A, charAttrs = 0x8000, x = 4, y = 5,
        hp = 7, maxhp = 18, items = { { 1, 40 } } })
    local reads = 0
    local function counted(f) return function(a) reads = reads + 1; return f(a) end end
    local mem = { u8 = counted(m.u8), s8 = counted(m.s8), u16 = counted(m.u16), u32 = counted(m.u32) }
    local u = Board.leanAt(mem, SYM, SYM.gUnitArrayRed, 3)
    check(u.charId, 0x6A, "lean charId")
    check(u.x, 4, "lean x")
    check(u.hp, 7, "lean hp")
    check(u.maxhp, 18, "lean maxhp")
    check(u.faction, "red", "lean faction")
    check(u.slot, 3, "lean slot")
    check(u.onField, true, "lean onField")
    check(u.isBoss, nil, "lean does not read the boss attribute")
    check(reads, 10, "lean read is ten memory reads")
    reads = 0
    local full = Board.unitAt(mem, SYM, SYM.gUnitArrayRed, 3)
    check(full.isBoss, true, "full read has the boss attribute")
    check(reads > 10, true, "the full read costs more than the lean one")
end

-- Lean scans over the decomp bounds: findIn, liveCount, liveBoss, leanList.
do
    local m = fakeMem()
    putUnit(m, SYM.gUnitArrayRed, 0, { charId = 0x80, x = 1, y = 1 })
    putUnit(m, SYM.gUnitArrayRed, 30, { charId = 0x81, x = 2, y = 1 })
    putUnit(m, SYM.gUnitArrayRed, 31, { charId = 0x82, x = 3, y = 1, state = 0x4 })  -- dead
    putUnit(m, SYM.gUnitArrayRed, 32, { charId = 0x83, x = 4, y = 1, state = 0x20 }) -- rescued
    putUnit(m, SYM.gUnitArrayRed, 40, { charId = 0x6A, charAttrs = 0x8000, x = 9, y = 9 })
    putUnit(m, SYM.gUnitArrayRed, 41, { charId = 0x6B, charAttrs = 0x8000, x = -1, y = -1 })
    local mem = { u8 = m.u8, s8 = m.s8, u16 = m.u16, u32 = m.u32 }
    check(Board.liveCount(mem, SYM, "red"), 3, "liveCount: on-field reds at any slot")
    check(Board.liveCount(mem, SYM, "blue"), 0, "liveCount: no blues")
    local boss = Board.liveBoss(mem, SYM)
    check(boss and boss.slot, 40, "liveBoss: the on-field CA_BOSS unit, past slot 23")
    check(Board.findIn(mem, SYM, SYM.gUnitArrayRed, 50, 0x81).slot, 30, "findIn finds slot 30")
    check(Board.findIn(mem, SYM, SYM.gUnitArrayRed, 24, 0x81), nil, "findIn honours its count")
    check(Board.find(mem, SYM, "red", 0x81).slot, 30, "find scans the faction's whole array")
    check(Board.find(mem, SYM, "blue", 0x81), nil, "find reads only the faction it names")
    check(#Board.leanList(mem, SYM, "red"), 6, "leanList returns every occupied slot")
    local seen, last = 0, nil
    for slot, u in Board.each(mem, SYM, "red") do
        seen = seen + 1; last = slot
        check(u.slot, slot, "each yields (slot, unit)")
    end
    check(seen, 6, "each visits every occupied slot, past slot 23")
    check(last, 41, "each runs to the decomp bound")
    local visited = 0
    for slot in Board.each(mem, SYM, "red") do
        visited = visited + 1
        if slot == 0 then putUnit(m, SYM.gUnitArrayRed, 5, { charId = 0x90, x = 6, y = 6 }) end
    end
    check(visited, 7, "each reads lazily: a unit placed mid-loop is seen")
    check(Board.occupied(mem, SYM, 4, 1), false, "a rescued unit does not occupy its old tile")
end

-- inPhase: the player phase of the recorded turn only -- not another faction's phase, and not
-- a LATER player phase (the guard that stops the clear loop ending a fresh turn unacted).
do
    check(Board.inPhase({ phase = "blue", turn = 3 }, 3), true, "same turn, player phase")
    check(Board.inPhase({ phase = "red", turn = 3 }, 3), false, "enemy phase of the same turn")
    check(Board.inPhase({ phase = "blue", turn = 4 }, 3), false, "the NEXT player phase")
    local b = board(function(m) putUnit(m, SYM.gUnitArrayBlue, 7, { charId = 9 }) end)
    check(Board.inPhase(b, 3), false, "a board read in the red phase is not our phase")
    check(Board.at(b, "blue", 7).charId, 9, "Board.at looks up by slot")
end

-- Board.distance is FE8's RECT_DISTANCE.
check(Board.distance(1, 2, 4, 0), 5, "|dx| + |dy|")
check(Board.distance(3, 3, 3, 3), 0, "a tile is 0 from itself")

-- Board.weaponFor: the first weapon (item order) whose min..max covers the distance, or the
-- named slot's alone.
do
    local bag = { { slot = 0, min = 1, max = 1 }, { slot = 2, min = 2, max = 2 } }
    check(Board.weaponFor(bag, 0, 0, 0, 1).slot, 0, "adjacent: the sword, first in the bag")
    check(Board.weaponFor(bag, 0, 0, 1, 1).slot, 2, "two tiles: the bow")
    check(Board.weaponFor(bag, 0, 0, 0, 3), nil, "three tiles: nothing reaches")
    check(Board.weaponFor(bag, 0, 0, 0, 1, 2), nil, "the bow alone cannot strike adjacent")
    check(Board.weaponFor({}, 0, 0, 0, 1), nil, "no weapon, no strike")
end

-- Header: turn, phase, map size.
do
    local b = board(function() end)
    check(b.turn, 3, "turn")
    check(b.phase, "red", "phase from PlaySt faction 0x80")
    check(b.map.w, 25, "map width")
    check(b.map.h, 16, "map height")
    check(#b.units, 0, "empty arrays read no units")
end

-- Placing a unit (#531 audit 4): bounds come from the map size passed in, and an off-map tile is
-- refused with nothing touched. 17x16 is ch03's map, where the old literal 24/15 accepted x=20.
do
    local mem2, grid = {}, {}
    local io = {
        rs8 = function(a) local v = mem2[a] or 0; return v >= 0x80 and v - 0x100 or v end,
        write8 = function(a, v) mem2[a] = v end,
        grid = function(x, y) return grid[y * 100 + x] or 0 end,
        setGrid = function(x, y, v) grid[y * 100 + x] = v end,
    }
    local A = 0x1000
    mem2[A + 0x10], mem2[A + 0x11] = 3, 4
    grid[4 * 100 + 3] = 0x41
    local ok, why = Board.place(io, A, 20, 5, 17, 16)
    check(ok, false, "place on x=20 of a 17-wide map is refused")
    check(why ~= nil and why:find("(20,5)", 1, true) ~= nil, true, "the refusal names the tile")
    check(mem2[A + 0x10], 3, "a refused place leaves the position")
    check(grid[4 * 100 + 3], 0x41, "a refused place leaves the old tile occupied")
    check(Board.place(io, A, 5, 16, 17, 16), false, "y == height is off the map")
    check(Board.place(io, A, -1, 0, 17, 16), false, "negative x is off the map")
    check(Board.place(io, A, 16, 15, 17, 16), true, "the far corner is on the map")
    check(mem2[A + 0x10], 16, "x written")
    check(grid[15 * 100 + 16], 0x41, "the old tile's id moved to the new tile")
    check(grid[4 * 100 + 3], 0, "the old tile was vacated")
    check(Board.place(io, A, 2, 2, 17, 16, { grid = 7, vacate = false }), true, "explicit grid id")
    check(grid[2 * 100 + 2], 7, "o.grid is what the new tile holds")
    check(grid[15 * 100 + 16], 0x41, "o.vacate == false leaves the old tile")
    -- A unit parked off the map (-1,-1) has no old tile to vacate.
    mem2[A + 0x10], mem2[A + 0x11] = 0xFF, 0xFF
    check(Board.place(io, A, 1, 1, 17, 16), true, "an off-map unit can be placed")
    check(grid[1 * 100 + 1], 0, "an off-map unit carries no grid id")
    -- o.tracked: the teleports' refusal. A unit whose old tile reads 0 (or that is off the map)
    -- is refused with nothing touched, instead of writing 0 under it and reporting success.
    mem2[A + 0x10], mem2[A + 0x11] = 0xFF, 0xFF
    local tok, twhy = Board.place(io, A, 6, 6, 17, 16, { tracked = true })
    check(tok, false, "tracked: an off-map unit has no grid id to carry, so it is refused")
    check(twhy ~= nil and twhy:find("not tracked", 1, true) ~= nil, true, "tracked: the refusal says why")
    check(mem2[A + 0x10], 0xFF, "tracked: a refused place leaves the position")
    mem2[A + 0x10], mem2[A + 0x11] = 1, 1          -- on the map, but its tile reads 0
    check(Board.place(io, A, 6, 6, 17, 16, { tracked = true }), false, "tracked: an untracked tile is refused")
    check(mem2[A + 0x10], 1, "tracked: nothing written on refusal")
    grid[1 * 100 + 1] = 0x42
    check(Board.place(io, A, 6, 6, 17, 16, { tracked = true }), true, "tracked: a tracked unit moves")
    check(grid[6 * 100 + 6], 0x42, "tracked: its id moved with it")
    check(grid[1 * 100 + 1], 0, "tracked: the old tile was vacated")
    -- freeBeside honours the bounds and the occupancy grid, in order.
    grid[0 * 100 + 1] = 5
    local fx, fy = Board.freeBeside(io, 0, 0, { { -1, 0 }, { 1, 0 }, { 0, 1 } }, 17, 16)
    check(fx .. "," .. fy, "0,1", "off-map and occupied neighbours are skipped")
    check(Board.freeBeside(io, 16, 0, { { 1, 0 } }, 17, 16), nil, "a neighbour past the width is none")
end

-- Board.battle: the last real battle from the game's own records (bmbattle.h layouts).
do
    local m = fakeMem()
    local S = { gBattleStats = 0x0203A4D4, gBattleActor = 0x0203A4EC, gBattleTarget = 0x0203A56C,
                gBattleHitArray = 0x0203A5EC }
    local CH_A, CH_T = 0x08803000, 0x08803100
    m.w32(S.gBattleActor, CH_A); m.w8(CH_A + 4, 0x03)
    m.w32(S.gBattleTarget, CH_T); m.w8(CH_T + 4, 0x51)
    m.w8(S.gBattleActor + 0x0B, 0x02); m.w8(S.gBattleTarget + 0x0B, 0x83)
    m.w8(S.gBattleActor + 0x72, 20); m.w8(S.gBattleActor + 0x13, 13)      -- HP 20 -> 13
    m.w8(S.gBattleTarget + 0x72, 18); m.w8(S.gBattleTarget + 0x13, 0)     -- killed
    m.w16(S.gBattleActor + 0x48, 0x2E01)                                  -- item 1, 46 uses
    m.w16(S.gBattleActor + 0x64, 85); m.w16(S.gBattleActor + 0x6A, 0xFFFF) -- crit -1 (s16)
    m.w8(S.gBattleActor + 0x6E, 30); m.w8(S.gBattleActor + 0x08, 6); m.w8(S.gBattleActor + 0x70, 5)
    local function hit(attr, info, dmg) return attr | (info << 19) | ((dmg & 0xFF) << 24) end
    m.w32(S.gBattleHitArray + 0, hit(Board.HIT_CRIT, 0, 12))                          -- actor crits
    m.w32(S.gBattleHitArray + 4, hit(0, Board.HIT_RETALIATION, 7))                    -- counter
    m.w32(S.gBattleHitArray + 8, hit(Board.HIT_MISS, 0, 0))
    m.w32(S.gBattleHitArray + 12, hit(0, Board.HIT_FINISHES, 6))
    m.w32(S.gBattleHitArray + 16, hit(0, Board.HIT_END, 0))
    m.w32(S.gBattleHitArray + 20, hit(0, 0, 99))                                      -- past END
    check(Board.battle(m, S), nil, "a simulation (config without REAL) is no battle")
    m.w16(S.gBattleStats, Board.BATTLE_REAL)
    local b = Board.battle(m, S)
    check(b.actor.charId .. ">" .. b.target.charId, "3>81", "who fought (CharacterData +04)")
    check(b.actor.hpBefore .. ">" .. b.actor.hp, "20>13", "the actor's HP before and after")
    check(b.target.hp, 0, "the target's HP after")
    check(b.actor.weapon, 1, "the weapon's item id, uses masked off")
    check(b.actor.hit .. "," .. b.actor.crit, "85,-1", "the forecast's effective hit and crit")
    check(b.actor.levelUp, true, "a level gained")
    check(b.actor.exp, 30, "exp gained")
    check(#b.hits, 4, "blows stop at END")
    check(b.hits[1].crit and b.hits[1].by == "actor" and b.hits[1].dmg == 12, true, "a crit by the actor")
    check(b.hits[2].by .. b.hits[2].dmg, "target7", "RETALIATION is the target's blow")
    check(b.hits[3].miss, true, "a miss")
    check(b.hits[4].finishes, true, "the blow that finishes the fight")
    m.w8(S.gBattleTarget + 0x0B, 0); m.w8(S.gBattleTarget + 0x08, 0); m.w8(S.gBattleTarget + 0x70, 7)
    check(Board.battle(m, S).target.levelUp, false, "a wall (index 0) never levels, whatever +70 holds")
end

-- Board.fate: what the game wrote to a watched unit's slot. Each case is the decomp's own write:
-- UnitKill (bmunit.c), AiEscapeAction (cp_perform.c), ClearUnit, a reload into a freed slot.
do
    local function at(slot) return SYM.gUnitArrayGreen + slot * 0x48 end
    local m = fakeMem()
    putUnit(m, SYM.gUnitArrayGreen, 0, { charId = 0x41 })
    putUnit(m, SYM.gUnitArrayBlue, 0, { charId = 0x01 })
    local green, blue = { charId = 0x41, faction = "green" }, { charId = 0x01, faction = "blue" }
    check(Board.fate(m, SYM, at(0), green), nil, "fate: a unit still there")
    m.w32(SYM.gUnitArrayBlue + 0x0C, Board.US_DEAD | Board.US_HIDDEN)
    check(Board.fate(m, SYM, SYM.gUnitArrayBlue, blue), "killed", "fate: a blue UnitKill sets US_DEAD")
    m.w32(SYM.gUnitArrayBlue + 0x0C, 0)
    m.w32(SYM.gUnitArrayBlue, 0)
    check(Board.fate(m, SYM, SYM.gUnitArrayBlue, blue), "phantom", "fate: a blue summon's UnitKill")
    m.w32(at(0), 0)
    check(Board.fate(m, SYM, at(0), green), "killed", "fate: UnitKill clears only the character")
    m.w32(SYM.gActiveUnit, at(0))
    m.w8(SYM.gAiDecision, Board.AI_ACTION_ESCAPE)
    check(Board.fate(m, SYM, at(0), green), "escaped", "fate: AiEscapeAction is no death")
    m.w8(SYM.gAiDecision, Board.AI_ACTION_COMBAT)
    check(Board.fate(m, SYM, at(0), green), "killed", "fate: the active unit, not escaping, died")
    m.w32(at(0) + 0x04, 0)
    check(Board.fate(m, SYM, at(0), green), "unloaded", "fate: ClearUnit zeroes the class too")
    putUnit(m, SYM.gUnitArrayGreen, 0, { charId = 0x42 })
    check(Board.fate(m, SYM, at(0), green), "replaced", "fate: another unit in the slot")
end

-- Board.killer: the other fighter, only while a fight resolves. The battle structs keep the
-- last fight's units after it, so outside one (a poison tick, an event's kill) nobody is credited.
do
    local m = fakeMem()
    local ch = CHAR_BASE + 0x8E * 0x34
    m.w8(ch + 0x04, 0x8E)
    m.w8(SYM.gBattleActor + 0x0B, 0x81)       -- the enemy 0x8E attacked
    m.w32(SYM.gBattleActor, ch)
    m.w8(SYM.gBattleTarget + 0x0B, 0x45)      -- the green unit it fought
    local killer, ours = Board.killer(m, SYM, 0x45, true)
    check(killer, 0x8E, "killer: in a fight, the other fighter")
    check(ours, false, "killer: an enemy index is not ours")
    check(Board.killer(m, SYM, 0x45, false), nil, "killer: no fight, no killer (stale structs)")
    check(Board.killer(m, SYM, 0x46, true), nil, "killer: a unit not in the fight")
    -- the other side: the enemy that attacked dies to the blue unit it fought
    local blueCh = CHAR_BASE + 0x01 * 0x34
    m.w8(blueCh + 0x04, 0x01)
    m.w8(SYM.gBattleTarget + 0x0B, 0x01)
    m.w32(SYM.gBattleTarget, blueCh)
    killer, ours = Board.killer(m, SYM, 0x81, true)
    check(killer, 0x01, "killer: the actor fell, the target killed it")
    check(ours, true, "killer: a blue index is ours")
end

-- test_bind_exposes_every_action_constant (review of #598): the harness reads Board through
-- bind, so a constant board.lua adds and bind leaves out is nil there (every scout-ch6 run
-- crashed on ACTION_KIND so)
do
    local bound = Board.bind({}, {})
    for k, v in pairs(Board) do
        if type(k) == "string" and (k:match("^ACTION_") or k:match("^AI_ACTION_"))
                and type(v) == "number" then
            check(bound[k], v, "bind: " .. k)
        end
    end
end

-- test_can_act (PR #805): a unit acts while it has not acted and is not asleep or berserked;
-- the harness reads it through bind (its LLM board export offers only such units)
do
    local bound = Board.bind({}, {})
    check(Board.canAct({}), true, "canAct: a fresh unit acts")
    check(Board.canAct({ acted = true }), false, "canAct: an acted unit does not")
    check(Board.canAct({ held = true }), false, "canAct: an asleep or berserked unit does not")
    check(bound.canAct and bound.canAct({ held = true }), false, "bind: canAct")
end

-- test_convoy_fault (#617): a give or take refuses a convoy the game would not make. A packed
-- convoy of real items passes; a gap before an item, an item with no id, and an id past the
-- item table (what RemoveItemFromConvoy's scratch-buffer copy left: about 40 garbage items)
-- each name the slot. The read keeps every non-empty slot, gaps included.
do
    local m = fakeMem()
    local function row(id) m.w8(SYM.gItemData + id * 0x24 + 0x06, id) end
    row(0x01); row(0x14); row(0xCD)
    local function slot(i, v) m.w16(SYM.gConvoyItemArray + i * 2, v) end
    slot(0, 0x2E01); slot(1, 0x1414); slot(2, 0x01CD)
    check(Board.convoyFault(m, SYM), nil, "convoyFault: a packed convoy of real items")
    local items = Board.convoyItems(m, SYM)
    check(#items, 3, "convoyItems: three items")
    check(items[2].id .. "/" .. items[2].uses .. "@" .. items[2].index, "20/20@1", "convoyItems: id, uses, slot")
    slot(5, 0x1E01)
    check(Board.convoyFault(m, SYM), "an item after an empty slot (slot 5)", "convoyFault: a gap")
    check(#Board.convoyItems(m, SYM), 4, "convoyItems: a gap hides nothing")
    slot(5, 0); slot(3, 0x1E00)
    check(Board.convoyFault(m, SYM), "an item with no id (slot 3)", "convoyFault: no id")
    slot(3, 0x01CE)
    check(Board.convoyFault(m, SYM), "item 0xCE has no row in the item table (slot 3)",
          "convoyFault: an id past the table")
    slot(3, 0x0130)
    check(Board.convoyFault(m, SYM), "item 0x30 has no row in the item table (slot 3)",
          "convoyFault: a row whose number is not its id")
    local bound = Board.bind(m, SYM)
    check(bound.convoyFault(), "item 0x30 has no row in the item table (slot 3)", "bind: convoyFault")
    check(#bound.convoyItems(), 4, "bind: convoyItems")
end

-- terrainHealSkips (bmtarget.c:587-608): dead, undeployed, rescued and US_BIT16 units are not healed
check(Board.terrainHealSkips({ state = 0 }), false, "terrainHealSkips: a plain unit is healed")
check(Board.terrainHealSkips({ state = Board.US_RESCUED }), true, "terrainHealSkips: a rescued unit")
check(Board.terrainHealSkips({ state = Board.US_DEAD }), true, "terrainHealSkips: a dead unit")
check(Board.terrainHealSkips({ state = Board.US_NOT_DEPLOYED }), true, "terrainHealSkips: an undeployed unit")
check(Board.terrainHealSkips({ state = Board.US_BIT16 }), true, "terrainHealSkips: US_BIT16")
check(Board.terrainHealSkips({ state = Board.US_HAS_MOVED }), false, "terrainHealSkips: a unit that moved is healed")

-- A Canto move planned before the act goes only to a tile still free after it (vanilla Ch12
-- s4003: a village's recruit stood on the planned tile, and A on it was an illegal input).
do
    local m = fakeMem()
    putUnit(m, SYM.gUnitArrayBlue, 27, { charId = 2, x = 5, y = 11 })
    local mem = { u8 = m.u8, s8 = m.s8, u16 = m.u16, u32 = m.u32 }
    local free = { x = 5, y = 10 }
    check(Board.cantoTile(mem, SYM, free), free, "cantoTile: a free tile is kept")
    check(Board.cantoTile(mem, SYM, { x = 5, y = 11 }), nil, "cantoTile: a tile a unit now stands on is dropped")
    check(Board.cantoTile(mem, SYM, nil), nil, "cantoTile: no plan, no move")
end

-- Every `Board.<name>` sight.lua reads (api.Board: the table Board.bind returns, which the
-- emulator hands it) must exist on that table. A name board.lua defines but bind() leaves out
-- crashes only in the emulator (#709: terrainHealSkips), never in a test that passes the
-- unbound Board.
do
    local f = assert(io.open(here .. "sight.lua"))
    local missing, seen = {}, {}
    local bound = Board.bind({ u8 = function() return 0 end, s8 = function() return 0 end,
                               u16 = function() return 0 end, u32 = function() return 0 end }, SYM)
    for raw in f:lines() do
        local line = raw:gsub("%-%-.*$", "")   -- code only: a comment may name a pattern ("US_*")
        for name in line:gmatch("Board%.([%w_]+)") do
            -- `traced` is read off the module (sight's top-level `traced`), never the bound reader
            if not seen[name] and name ~= "bind" and name ~= "traced" then
                seen[name] = true
                if bound[name] == nil then missing[#missing + 1] = name end
            end
        end
    end
    f:close()
    table.sort(missing)
    check(table.concat(missing, ","), "", "sight.lua reads only what Board.bind exports")
end

-- Board.placeOf (ADR 0399, 0455): in sight its tile; in fog the last-seen tile; a retry-remembered one
-- its own tile; none with neither.
do
    local u = { x = 9, y = 9, fogged = true }
    local function how(sight)
        local k, at = Board.placeOf(u, sight)
        return tostring(k) .. (at and (" " .. at.x .. "," .. at.y) or "")
    end
    check(how({}), "nil", "placeOf: in fog, never seen, not remembered: nowhere")
    check(how({ ghostOf = function() return { x = 2, y = 3 } end }), "ghost 2,3", "placeOf: the last-seen tile")
    check(how({ knows = function() return true end }), "known 9,9", "placeOf: a remembered one stands where it is")
    check(how({ ghostOf = function() return { x = 2, y = 3 } end, knows = function() return true end }),
          "ghost 2,3", "placeOf: the sighting outranks (ghostOf is nil for a remembered unit in play)")
    u.fogged = false
    check(how({}), "seen 9,9", "placeOf: in sight, its tile")
end

-- Board.intersect: the tiles never seen narrow by each phase's unseen ones (botrun's neverSeen)
do
    local first = { ["1,1"] = true, ["2,2"] = true }
    local set = Board.intersect(nil, first)
    first["9,9"] = true
    check(set["1,1"] and set["2,2"] and not set["9,9"], true, "intersect: none yet, a copy of the first")
    local same = Board.intersect(set, { ["2,2"] = true, ["3,3"] = true })
    check(same == set and not set["1,1"] and set["2,2"] and not set["3,3"], true,
          "intersect: narrowed in place, only the keys both hold")
end

-- Board.traced (#849): an error raised from C (ipairs over nil) names its line through a caught
-- and rethrown xpcall, with one traceback, not one per layer; a table passes through as it is.
do
    local _, e = xpcall(function()
        local _, inner = xpcall(function() for _ in ipairs(nil) do end end, Board.traced)
        error(inner, 0)
    end, Board.traced)
    local _, n = e:gsub("stack traceback:", "")
    check(e:find("test_board.lua:%d+") ~= nil and n, 1, "traced: the raise's line, one traceback")
    local t = { timeout = true }
    check(select(2, xpcall(error, Board.traced, t)), t, "traced: a table error passes through")
end

-- Board.berserksNext (ADR 0544): a blue unit on the field whose +30 byte is BERSERK moves in the
-- berserk phase after this player phase, however few turns it has left (no start ticks it
-- first); asleep, off the field, dead or red, it does not. Board.castLands: even odds or better.
do
    local function u(o)
        local x = { faction = "blue", onField = true, dead = false,
                    status = Board.STATUS_BERSERK | (1 << 4) }
        for k, v in pairs(o or {}) do x[k] = v end
        return x
    end
    check(Board.berserksNext(u()), true, "berserksNext: one turn left still berserks this phase")
    check(Board.berserksNext(u({ status = Board.STATUS_SLEEP | (3 << 4) })), false,
          "berserksNext: asleep is no berserker")
    local none = u()
    none.status = nil
    check(Board.berserksNext(none), false, "berserksNext: no status read")
    check(Board.berserksNext(u({ onField = false })), false, "berserksNext: off the field")
    check(Board.berserksNext(u({ dead = true })), false, "berserksNext: dead")
    check(Board.berserksNext(u({ faction = "red" })), false, "berserksNext: a red is the danger map's")
    check(Board.castLands(0.5) and not Board.castLands(0.49), true, "castLands: even odds or better")
end

print(string.format("%d tests, %d failures", tests, fails))
if fails > 0 then os.exit(1) end
