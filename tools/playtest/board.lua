-- board.lua -- the ONE reader of FE8's board state (#510 step 9).
--
-- Before this file the board had three shapes: harness.lua's unitAt, the clear scenario's
-- enemy tables (fed to the greedy core, now in bot.lua) and llmExportBoard (fed to
-- llm_player.py), each with its own scan bounds and its own copy of the item/boss reads. The
-- bots built on top of it need one answer to "what is on the map", so it is read here, once,
-- into plain tables.
--
-- Pure: memory comes in as `mem = { u8, s8, u16, u32 }` (address -> value), so
-- test_board.lua runs it over a table-backed fake with no emulator. Addresses come from SYM.
--
-- Board.read(mem, SYM) -> {
--   turn, phase = "blue"|"green"|"red", map = { w, h },
--   units = { { id, slot, faction, charId, classId, x, y, onMap, onField, hp, maxhp, level,
--               state, dead, acted, items = { {id, uses}... }, isBoss,
--               addr, pow, def }... } }
-- `slot` is the 0-based index into the faction's array; `id` is the unit's own index byte
-- (struct Unit +0x0B: blue 0x01.., green 0x41.., red 0x81..), unique across factions.
-- `onMap` = a real tile (FE8 parks an off-map unit at -1); `onField` = onMap AND not hidden,
-- rescued or undeployed AND not dead -- a body that stands on its tile and can be fought.
--
-- Two read widths, on purpose. Board.read / Board.unitAt are the FULL read (items, boss
-- attribute): a snapshot a decision is made from. Board.leanAt and the scans built
-- on it read only position/hp/state, because harness.lua calls them from per-frame waits and
-- per-tile loops, where the full read multiplied by every frame is what made tooling slow.
--
-- Offsets, from the decomp headers:
--   include/bmunit.h struct Unit (0x48 bytes): +00 pCharacterData, +04 pClassData,
--     +08 s8 level, +0B s8 index, +0C u32 state, +10/+11 s8 xPos/yPos, +12 maxHP, +13 curHP,
--     +14 pow, +17 def, +1B u8 rescue (the Rescue partner's index), +1E u16 items[5] (low byte id, high byte uses)
--   CharacterData +04 number, +28 attributes; ClassData +04 number
--   include/bmitem.h struct ItemData (stride 0x24): +08 attributes, +19 encodedRange
--   include/types.h struct PlaySt: +0F faction (0x00/0x40/0x80), +10 u16 turn
--   include/bmmap.h gBmMapSize: struct Vec2 { s16 x, y }

local Board = {}

Board.UNIT_SIZE = 0x48
-- A unit the player cannot select for its status (playerphase.c: BERSERK and SLEEP are refused
-- the cursor; the game moves a berserked unit itself). Its +30 low nibble is the status.
Board.UNIT_STATUS = 0x30
Board.STATUS_SLEEP, Board.STATUS_SILENCED, Board.STATUS_BERSERK = 2, 3, 4   -- include/bmunit.h UNIT_STATUS_*
function Board.statusHeld(status)
    return status == Board.STATUS_SLEEP or status == Board.STATUS_BERSERK
end
-- Petrified (include/bmunit.h UNIT_STATUS_PETRIFY, and UNIT_STATUS_13, its twin): the statuses a
-- blow sets that end the battle like a death (BattleGenerateHit). A stone unit is never a Dance
-- target (bmtarget.c TryAddUnitToRefreshTargetList drops both): vanilla Ch20 s4002, lap v349 a5,
-- a Dance planned on a petrified ally crashed the run ("could not perform dance").
Board.STATUS_PETRIFY, Board.STATUS_13 = 11, 13
function Board.statusStone(status)
    return status == Board.STATUS_PETRIFY or status == Board.STATUS_13
end
-- Whether blue unit `u` may still act this phase: not acted, and not asleep or berserked
-- (`held`, Board.statusHeld). The one test for every act a plan gives a unit, or
-- counts on a unit making: one that cannot act cannot be moved (the harness's move fails:
-- vanilla Ch16 s4005, R7 a3, "could not perform trade").
function Board.canAct(u) return not u.acted and not u.held end
-- The +30 byte split as the struct's bitfields: statusIndex (low nibble), statusDuration (high)
function Board.statusOf(byte) return byte & 0xF, byte >> 4 end
-- The status the +30 `byte` leaves once `after` more of its faction's phase starts tick it
-- (bmunit.c TickActiveFactionTurn: each start takes one off a duration that is not 0 and clears
-- the status at 0; a duration of 0 is never ticked) -> the status, or 0 when it has cleared
function Board.statusAfter(byte, after)
    local status, left = Board.statusOf(byte)
    if left ~= 0 and left <= (after or 0) then return 0 end
    return status
end
-- The ONE owner of whether a blue unit moves in the berserk phase that follows a player phase
-- (cp_order.c CpOrderBerserkInit): its +30 byte `status` is BERSERK once `after` more player
-- phases have started (Board.statusAfter), and its `state` has none of the bits the order skips
-- (hidden, has acted, dead, carried, already moved by the AI). A caller checks the faction and
-- the field. Read off the struct by sight.berserkers (the judged phase) and off the board's
-- unit by the bot's menus (Bot's exposure, ADR 0544, with `after` 0).
function Board.berserks(status, state, after)
    local skips = Board.US_HIDDEN | Board.US_UNSELECTABLE | Board.US_DEAD | Board.US_RESCUED
        | Board.US_HAS_MOVED_AI
    return Board.statusAfter(status, after) == Board.STATUS_BERSERK and (state & skips) == 0
end
-- The status staves and what a hit sets (bmusemind.c ExecStatusStaff, on one roll of
-- GetOffensiveStaffAccuracy), for SetUnitStatus's turns (bmunit.c). Item ids:
-- include/constants/items.h ITEM_STAFF_SILENCE, _SLEEP, _BERSERK.
Board.STATUS_STAVES = { [0x51] = Board.STATUS_SILENCED, [0x52] = Board.STATUS_SLEEP,
                        [0x53] = Board.STATUS_BERSERK }
Board.STATUS_TURNS = 5
-- Whether a status staff's hit at chance `q` lands on a phase's expected way: even odds or
-- better, as a counter kill is taken there (ADR 0433 rule 4). The one owner: the lookahead's
-- first phase lands it by this (sight's nextPhase), and the planner reads the cast it lands as
-- a trigger to read the phase after (Planner.statusLands, ADR 0544).
function Board.castLands(q) return q >= 0.5 end
-- Unit state bits, include/bmunit.h.
Board.US_HIDDEN = 1 << 0
Board.US_UNSELECTABLE = 1 << 1  -- "has acted this phase"
Board.US_DEAD = 1 << 2
Board.US_NOT_DEPLOYED = 1 << 3
Board.US_RESCUING = 1 << 4    -- it carries the unit its +1B `rescue` names (bmunit.c UnitRescue)
Board.US_RESCUED = 1 << 5     -- it is carried by the unit its +1B names: hidden, off the map
Board.UNIT_RESCUE = 0x1B
Board.US_HAS_MOVED = 1 << 6   -- Canto: Visit and Chest are not shown (bmmenu.c)
Board.US_UNDER_A_ROOF = 1 << 7  -- the danger zone's loop skips it (bmidoten.c)
-- "hidden by fog?": RefreshUnitsOnBmMap sets it on a red or purple unit on a fogged tile, in
-- the same refresh that rebuilds gBmMapFog (bmmap.c), so it is the game's own word on which
-- enemies the player sees. Never set without fog.
Board.US_BIT9 = 1 << 9
Board.US_BIT8 = 1 << 8   -- "seen": RefreshUnitsOnBmMap clears US_BIT9 for it (bmmap.c)
Board.FOG_BITS = Board.US_BIT9 | Board.US_BIT8
Board.US_BIT16 = 1 << 16   -- include/bmunit.h; with US_DEAD and US_NOT_DEPLOYED, US_UNAVAILABLE
Board.US_HAS_MOVED_AI = 1 << 10   -- the AI has moved it this phase (cp_order.c skips it)
Board.US_DROP_ITEM = 1 << 12   -- it gives its last item to the blue unit that downs it (bmmind.c)
-- "On the field" has no one test in FE8, so this is the union of the two the game uses.
-- RefreshUnitsOnBmMap places every unit without US_HIDDEN (bmmap.c), and the phase's can-act
-- test skips US_DEAD, US_NOT_DEPLOYED and US_RESCUED (bmphase.c). Neither covers the other:
-- the prep screen un-deploys a unit with US_NOT_DEPLOYED alone (prep_unitselect.c), and an
-- event kills one with US_DEAD alone (eventscr.c).
local OFF_FIELD = Board.US_HIDDEN | Board.US_NOT_DEPLOYED | Board.US_RESCUED | Board.US_DEAD
-- `hp` after a heal of `gain`, held to `maxhp` as AddUnitHp holds it (bmunit.c): the one owner of
-- that clamp. A planned staff heal, the plan's heal of a unit that lives and the terrain heal
-- all go through it, each with its own max (nil: no max to fill to, so no cap).
function Board.addHp(hp, gain, maxhp)
    return math.min(maxhp or math.huge, hp + gain)
end

-- Whether the terrain heal skips `u` (MakeTerrainHealTargetList, bmtarget.c:587-608): a unit
-- dead, not deployed, rescued or with US_BIT16 is never healed.
function Board.terrainHealSkips(u)
    return (u.state & (Board.US_DEAD | Board.US_NOT_DEPLOYED | Board.US_RESCUED | Board.US_BIT16)) ~= 0
end
Board.CA_BOSS = 1 << 15         -- include/bmunit.h, a CHARACTER attribute here
Board.ITEMDATA_STRIDE = 0x24
Board.ITEMDATA_NUMBER = 0x06    -- bmitem.h ItemData +06 number: the row's own id (data_items.c)
local IA_WEAPON = 1 << 0
local IA_STAFF = 1 << 2    -- include/bmitem.h
local IA_UNBREAKABLE = 1 << 3
-- include/bmunit.h: struct Unit +0x1E u16 items[UNIT_ITEM_COUNT] (id | uses << 8)
Board.UNIT_ITEMS, Board.ITEM_COUNT = 0x1E, 5
Board.CONVOY_ITEM_COUNT = 100                   -- bmcontainer.h: the convoy's slots

-- A shallow copy of a table: the one owner (bot.lua, planner.lua and harness.lua copy a unit,
-- an item, a style or a goal before changing a field of it).
function Board.copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

-- Array bounds are the DECOMP's (bmunit.h: blue[62] / red[50] / green[20]), never the
-- roster of the day: `blue` once searched 8 for as long as the cast WAS 8, and missed a
-- deployed unit the day the cast grew. The arrays are contiguous, so a bound past these
-- reads the next faction's units as this one's.
Board.FACTIONS = {
    { name = "blue", sym = "gUnitArrayBlue", count = 62 },
    { name = "red", sym = "gUnitArrayRed", count = 50 },
    { name = "green", sym = "gUnitArrayGreen", count = 20 },
}
local BY_NAME = {}
for _, f in ipairs(Board.FACTIONS) do BY_NAME[f.name] = f end
local PHASE = { [0x00] = "blue", [0x40] = "green", [0x80] = "red" }

local function onFieldState(state, x, y)
    return x >= 0 and y >= 0 and (state & OFF_FIELD) == 0
end
Board.onFieldState = onFieldState

-- include/constants/terrains.h
Board.TERRAIN_ROOF = 0x22
-- UpdateRoofedUnits' rule (bmtrick.c), the one owner: a unit hidden under a roof
-- (US_UNDER_A_ROOF, set with US_HIDDEN by UnitHideIfUnderRoof) whose tile's terrain is no roof
-- now comes out: both bits cleared, US_BIT8 set. -> its new state word, or nil when it stays
-- as it is (not roofed, or `terrain` still a roof or unknown). sight.unroof applies it in a
-- sandbox; the planner's re-listing reads a plan's door with it (#766).
function Board.unroofed(state, terrain)
    if (state or 0) & Board.US_UNDER_A_ROOF == 0 or terrain == nil or terrain == Board.TERRAIN_ROOF then
        return nil
    end
    return (state & ~(Board.US_UNDER_A_ROOF | Board.US_HIDDEN)) | Board.US_BIT8
end

-- An item's attack reach, (minRange, maxRange), as bmitem.c GetItemMinRange/GetItemMaxRange read
-- it (encodedRange >> 4 and & 0xF, read off ItemData with no game call), or nil for a staff /
-- non-weapon (IA_WEAPON unset) or no item. WHICH item a unit attacks with is the game's answer
-- (sight.lua range(): GetUnitEquippedWeapon), never read off a slot here.
function Board.itemRange(mem, SYM, item)
    local attributes, er = Board.itemData(mem, SYM, item)
    if not attributes or (attributes & IA_WEAPON) == 0 then return nil end
    return er >> 4, er & 0xF
end

-- The longest max range of any weapon in `items` ({ id, ... } as Board.items reads a bag; 0 with
-- none): the one owner of "how far a unit's bag reaches" (sight's itemReach, an arrival's
-- stand-in).
-- `itemRange` is the reader's itemRange(item) (Board.bind's), so a caller's fake reads alike.
function Board.itemsReach(itemRange, items)
    local far = 0
    for _, it in ipairs(items or {}) do
        local _, mx = itemRange(it.id)
        if mx and mx > far then far = mx end
    end
    return far
end

-- An item's ItemData attributes (+0x08, IA_*) and encodedRange (+0x19, min << 4 | max), as
-- bmitem.c GetItemAttributes and GetItemEncodedRange read them; nil for no item. The one owner
-- of both reads: itemRange and staffRange are made of it.
function Board.itemData(mem, SYM, item)
    item = item & 0xFF
    if item == 0 then return nil end
    local data = SYM.gItemData + item * Board.ITEMDATA_STRIDE
    return mem.u32(data + 0x08), mem.u8(data + 0x19)
end

-- `item` (id | uses << 8) after one use, as bmitem.c GetItemAfterUse makes it: an
-- IA_UNBREAKABLE item as it was, else one use less, 0 once none is left. Read here, not asked of
-- the game: the enemy phase's wear (sight.wear, #644) takes thousands of uses a chapter, and a
-- call each cost CPU the bot's reading does not need (the function reads only the attributes).
function Board.itemAfterUse(mem, SYM, item)
    -- id 0 (no item) reads no ItemData here; the game reads its row, which has no attributes
    -- (data_items.c), so it loses a use as any breakable item (the parity test,
    -- test_playtest_harness.py TestItemAfterUse, found the two apart there)
    local attributes = Board.itemData(mem, SYM, item) or 0
    if (attributes & IA_UNBREAKABLE) ~= 0 then return item end
    item = item - (1 << 8)
    if item < (1 << 8) then return 0 end
    return item
end

-- A staff's reach, GetItemMaxRange (encodedRange & 0xF): 0 is its holder's Mag/2, which the
-- game asks GetUnitMagBy2Range for (GetUnitItemUseReachBits, bmitem.c). nil for an item that is
-- no staff (IA_STAFF unset: a Vulnerary heals only its holder).
function Board.staffRange(mem, SYM, item)
    local attributes, er = Board.itemData(mem, SYM, item)
    if not attributes or (attributes & IA_STAFF) == 0 then return nil end
    return er & 0xF
end

-- Tile distance, FE8's RECT_DISTANCE (include/bmmap.h): |dx| + |dy|. The one owner of it here.
function Board.distance(ax, ay, bx, by)
    return math.abs(ax - bx) + math.abs(ay - by)
end

-- One unit across attempts at the same chapter start (a retry's memory, ADR 0399, 0449). A unit
-- on the field at the start keeps its slot (`id`: every attempt loads the same start, so the slot
-- is its stable name, and a player recalls it by where it stood, which the slot stands for), with
-- its character and class (most enemies share one generic character id, so the character alone
-- does not tell two soldiers apart). An ARRIVAL (`arrival` = the turn it first stood on the
-- board, > 0) is named the way a player recalls it, by class and wave: arrivals reuse the slots
-- of units that died, so the slot is not stable between attempts (#713: the Sniper of slot 147
-- in attempt 2 held a Great Knight and a Warrior in attempt 1). The one owner of the key:
-- campaign.lua's memory and sight's knows() both build it here.
function Board.memoryKey(id, charId, classId, arrival)
    if arrival and arrival > 0 then
        return "a:" .. tostring(charId) .. ":" .. tostring(classId) .. ":" .. tostring(arrival)
    end
    return tostring(id) .. ":" .. tostring(charId) .. ":" .. tostring(classId)
end

-- Whether an enemy counts as seen (ADR 0399): not hidden by fog, or one a retry remembers
-- (`knows`, sight.knows). The one owner of the rule: sight's judged phases, closings' looters
-- and keySources (from the unit's state, US_BIT9) and Bot.enemiesOf (from the board's `fogged`)
-- all ask it.
function Board.playsAsSeen(fogged, knows) return not fogged or knows == true end

-- Where a player places red unit `u`, and how he knows it (ADR 0399, 0455): "seen" on its own
-- tile in sight; "ghost" on the tile this attempt last saw it, once the fog took it
-- (`sight.ghostOf`, no retry remembering it); "known" on its own tile when a retry remembers it
-- (`sight.knows`, played as seen); nil when none. -> kind, { x, y }. The one owner of the order: Bot.enemiesOf plays by
-- it, and Goals.seenAt places a looter by it.
function Board.placeOf(u, sight)
    if not u.fogged then return "seen", { x = u.x, y = u.y } end
    local g = sight and sight.ghostOf and sight.ghostOf(u)
    if g then return "ghost", { x = g.x, y = g.y } end
    if sight and sight.knows and sight.knows(u) then return "known", { x = u.x, y = u.y } end
    return nil
end

-- Where a planned act leaves its unit (bot.lua's act shape): the tile a Canto unit moves on
-- to after it (`canto`, playerphase.c TryMakeCantoUnit), else the act's own (`move`). The one
-- owner of it: the bot's exposure and the planner's board both read it.
function Board.endTile(a) return a.canto or a.move end

-- Of `weapons` (sight.weapons: { slot, min, max } in item order), the first that strikes (bx, by)
-- from (ax, ay) -- only item `slot`'s when one is given -- or nil. It is MakeTargetListForWeapon's
-- range test: MapAddInBoundedRange marks the tiles min..max away by RECT_DISTANCE, and a unit
-- not allied standing on one is a target. Asked here, not of the game, for its cost: the bot
-- asks it for every (weapon, wait tile, enemy) of every unit at each decide, and a target list
-- is a game call per (weapon, tile). The act it plays is confirmed by the game's own list
-- (sight.legal), and the other half of that test, that the target stands on gBmMapUnit (not
-- hidden in fog), is the bot's enemy list itself.
function Board.weaponFor(weapons, ax, ay, bx, by, slot)
    local d = Board.distance(ax, ay, bx, by)
    for _, w in ipairs(weapons or {}) do
        if (slot == nil or w.slot == slot) and d >= w.min and d <= w.max then return w end
    end
    return nil
end

-- The unit's CHARACTER carries CA_BOSS (named bosses). The class attribute is not read:
-- the clear-bot has always meant "this chapter's named boss", not "a boss-class unit".
function Board.isBoss(mem, addr)
    local chptr = mem.u32(addr)
    if chptr == 0 then return false end
    return (mem.u32(chptr + 0x28) & Board.CA_BOSS) ~= 0
end

local function factionOf(SYM, base)
    for _, f in ipairs(Board.FACTIONS) do
        if SYM[f.sym] == base then return f.name end
    end
    return nil
end

-- LEAN: one array slot's position/hp/state, or nil when the slot is empty (no character
-- pointer). `faction` is derived from `base` when it is one of the three arrays.
function Board.leanAt(mem, SYM, base, slot)
    local a = base + slot * Board.UNIT_SIZE
    local chptr = mem.u32(a)
    if chptr == 0 then return nil end
    local state = mem.u32(a + 0x0C)
    -- xPos/yPos are s8, and FE8 parks a unit that is NOT on the map at -1. Read unsigned,
    -- that unit reported x=255 and the clear-bot drove the cursor at (255,8) (#335).
    local x, y = mem.s8(a + 0x10), mem.s8(a + 0x11)
    return {
        addr = a, slot = slot, faction = factionOf(SYM, base),
        charId = mem.u8(chptr + 0x04),
        x = x, y = y, onMap = x >= 0 and y >= 0, onField = onFieldState(state, x, y),
        hp = mem.u8(a + 0x13), maxhp = mem.u8(a + 0x12),
        -- +08 level, +12 maxHP, +14 pow, +17 def: the difficulty shift re-projects these, so
        -- they are what a mode probe reads.
        level = mem.u8(a + 0x08), pow = mem.u8(a + 0x14), def = mem.u8(a + 0x17),
        state = state,
        dead = (state & Board.US_DEAD) ~= 0,
        acted = (state & Board.US_UNSELECTABLE) ~= 0,
        fogged = (state & Board.US_BIT9) ~= 0,
    }
end

-- include/bmunit.h: CA_PROMOTED, a class (or character) attribute
Board.CA_PROMOTED = 1 << 8
-- CA_CRITBONUS: the class adds to its crit rate (ComputeBattleUnitCritRate)
Board.CA_CRITBONUS = 1 << 6
-- CA_CANTO: a second move after an act (playerphase.c TryMakeCantoUnit), read off the character's
-- and the class's attributes ORed (UNIT_CATTRIBUTES)
Board.CA_CANTO = 1 << 1
-- CA_SUMMON: the class command Summon (bmmenu.c SummonCommandUsability), which also asks
-- gSummonConfig (classchg-data.c) for the unit's character
Board.CA_SUMMON = 1 << 27
Board.EXP_NONE = 0xFF   -- struct Unit +09 exp at a level cap: the unit gains no more (UNIT_EXP_DISABLED)

-- struct CharacterData +1C growthHP, +1D Pow, +1E Skl, +1F Spd, +20 Def (bmunit.h); struct Unit
-- +28 ranks[8], one per weapon type (sword, lance, axe, bow, staff, anima, light, dark)
Board.CHAR_GROWTHS, Board.COMBAT_GROWTHS = 0x1C, 5
Board.UNIT_RANKS, Board.RANK_TYPES, Board.STAFF_RANK = 0x28, 8, 4

-- How far the unit at `addr` has grown and can grow: { exp (+09, 0xFF when it gains no more),
-- promoted (CA_PROMOTED on its character or class, UNIT_CATTRIBUTES), expLevel, combatGrowth,
-- fights, heals }. expLevel is the game's own GetUnitExpLevel (bmbattle.c): the level, plus 20
-- for a promoted unit, the level the game weighs experience by. combatGrowth is the sum of its
-- character's HP, Pow, Skl, Spd and Def growths: a player unit levels by its character's
-- growths alone (bmbattle.c CheckBattleUnitLevelUp reads pCharacterData->growth*; a class's
-- growths only autolevel). fights: a rank in some weapon type other than the staff; heals: a
-- staff rank. The trainee rule (prep.lua M.trainees) and the records read it.
function Board.growth(mem, addr)
    local level = mem.u8(addr + 0x08)
    local ch = mem.u32(addr)
    local attrs = mem.u32(ch + 0x28) | mem.u32(mem.u32(addr + 0x04) + 0x28)
    local promoted = (attrs & Board.CA_PROMOTED) ~= 0
    local combat = 0
    for k = 0, Board.COMBAT_GROWTHS - 1 do combat = combat + mem.u8(ch + Board.CHAR_GROWTHS + k) end
    local fights, heals = false, false
    for k = 0, Board.RANK_TYPES - 1 do
        if mem.u8(addr + Board.UNIT_RANKS + k) > 0 then
            if k == Board.STAFF_RANK then heals = true else fights = true end
        end
    end
    return { level = level, exp = mem.u8(addr + 0x09), promoted = promoted,
             expLevel = level + (promoted and 20 or 0), combatGrowth = combat,
             fights = fights, heals = heals }
end

-- The bag of the unit at `addr`: { { id, uses }... }, empty slots left out.
function Board.items(mem, addr)
    local items = {}
    for k = 0, Board.ITEM_COUNT - 1 do
        local raw = mem.u16(addr + Board.UNIT_ITEMS + k * 2)
        if (raw & 0xFF) ~= 0 then items[#items + 1] = { id = raw & 0xFF, uses = raw >> 8 } end
    end
    return items
end

-- The convoy's items, { id, uses, index } each (gConvoyItemArray, id | uses << 8; index its
-- slot, from 0), every non-empty one of its CONVOY_ITEM_COUNT slots, as GetConvoyItemCount
-- counts them. The game keeps the array packed (AddItemToConvoy fills the first empty slot;
-- the Supply screen's rebuild, ClearSupplyItems then one AddItemToConvoy an item, packs it),
-- but the read does not lean on it: a gap hides nothing (convoyFault names one). Not
-- gConvoyItemCount: convoymenu.c sets that only when its chooser opens, in an EWRAM overlay
-- other screens reuse.
function Board.convoyItems(mem, SYM)
    local out = {}
    for i = 0, Board.CONVOY_ITEM_COUNT - 1 do
        local v = mem.u16(SYM.gConvoyItemArray + i * 2)
        if v ~= 0 then out[#out + 1] = { id = v & 0xFF, uses = v >> 8, index = i } end
    end
    return out
end

-- Why the convoy cannot be the game's own, or nil: an item after an empty slot (the game's
-- adds and rebuild keep it packed), an item with no id, or an id gItemData has no row for (every
-- row's `number` is its own id; past the table the bytes are whatever follows it). What
-- RemoveItemFromConvoy's pack would leave (it copies the scratch buffer in, ADR 0413's
-- amendment); a give or take refuses such a convoy rather than carry it on.
function Board.convoyFault(mem, SYM)
    local gap = false
    for i = 0, Board.CONVOY_ITEM_COUNT - 1 do
        local v = mem.u16(SYM.gConvoyItemArray + i * 2)
        local id = v & 0xFF
        if v == 0 then gap = true
        elseif gap then return string.format("an item after an empty slot (slot %d)", i)
        elseif id == 0 then return string.format("an item with no id (slot %d)", i)
        elseif mem.u8(SYM.gItemData + id * Board.ITEMDATA_STRIDE + Board.ITEMDATA_NUMBER) ~= id then
            return string.format("item 0x%X has no row in the item table (slot %d)", id, i)
        end
    end
    return nil
end

-- FULL: the lean read plus index, class, items and boss attribute.
function Board.unitAt(mem, SYM, base, slot)
    local u = Board.leanAt(mem, SYM, base, slot)
    if not u then return nil end
    local a = u.addr
    local clptr = mem.u32(a + 0x04)
    local items = Board.items(mem, a)
    -- asleep or berserked: on the board, never an actor (vanilla Ch14, the scout lap of
    -- 2026-11-14: a berserked Cormag was planned an attack and the harness's move failed).
    -- Here, not in leanAt: the lean read is per-frame and counted (test_board)
    -- the +30 byte whole (status and duration): Board.berserks reads how long it lasts
    u.status = mem.u8(a + Board.UNIT_STATUS)
    local status = Board.statusOf(u.status)
    u.held = Board.statusHeld(status) or nil
    u.stone = Board.statusStone(status) or nil   -- petrified: no Dance lists it (statusStone)
    u.id = mem.u8(a + 0x0B)
    -- the Rescue pair (bmunit.c UnitRescue): `carrying` the id it carries, `carriedBy` the id
    -- that carries it. A carried unit is off the field (onField) but alive, at its carrier's
    -- tile (UnitRescue writes it there; a carrier's move takes it along)
    local partner = mem.u8(a + Board.UNIT_RESCUE)
    u.carrying = (u.state & Board.US_RESCUING) ~= 0 and partner or nil
    u.carriedBy = (u.state & Board.US_RESCUED) ~= 0 and partner or nil
    u.classId = clptr ~= 0 and mem.u8(clptr + 0x04) or nil
    u.items = items
    u.isBoss = Board.isBoss(mem, a)
    return u
end

-- The live map's size (gBmMapSize, a struct Vec2 of two s16): -> w, h. The one reader of it:
-- Board.read, harness.lua's mapSize and Sight.keepMaps (the map pools' span) all use it.
function Board.mapSize(mem, SYM)
    return mem.u16(SYM.gBmMapSize), mem.u16(SYM.gBmMapSize + 2)
end

function Board.header(mem, SYM)
    return { turn = mem.u16(SYM.gPlaySt + 0x10), phase = PHASE[mem.u8(SYM.gPlaySt + 0x0F)] }
end

function Board.read(mem, SYM)
    local units = {}
    for _, f in ipairs(Board.FACTIONS) do
        local base = SYM[f.sym]
        for slot = 0, f.count - 1 do
            local u = Board.unitAt(mem, SYM, base, slot)
            if u then units[#units + 1] = u end
        end
    end
    local board = Board.header(mem, SYM)
    local w, h = Board.mapSize(mem, SYM)
    board.map = { w = w, h = h }
    board.units = units
    return board
end

-- Is the player phase of turn `phaseTurn` still the one running? False once FE8 has moved on
-- -- to another faction's phase, or to a LATER player phase. A bare "player map is idle" cannot
-- tell turn N's player phase from turn N+1's, and acting on that confusion ends a fresh turn
-- with nobody moved. `header` is Board.header's (or a board's) {turn, phase}.
function Board.inPhase(header, phaseTurn)
    return header.phase == "blue" and header.turn == phaseTurn
end

-- Every occupied slot of `faction`, LEAN, in array order (dead ones included: filter).
function Board.leanList(mem, SYM, faction)
    local f, out = BY_NAME[faction], {}
    local base = SYM[f.sym]
    for slot = 0, f.count - 1 do
        local u = Board.leanAt(mem, SYM, base, slot)
        if u then out[#out + 1] = u end
    end
    return out
end

-- Iterator over `faction`'s occupied slots at the decomp bound: `for slot, u in Board.each(...)`.
-- LEAN and LAZY -- each unit is read when the loop reaches it, not up front -- so a scenario
-- that kills or moves units as it goes sees the live board on the next turn of the loop, as
-- the `for i = 0, N do unitAt(base, i)` it replaces did. Empty slots are skipped.
function Board.each(mem, SYM, faction)
    local f = BY_NAME[faction]
    local base, slot = SYM[f.sym], -1
    return function()
        while true do
            slot = slot + 1
            if slot >= f.count then return nil end
            local u = Board.leanAt(mem, SYM, base, slot)
            if u then return slot, u end
        end
    end
end

-- How many of `faction`'s units are on the field (alive, on a tile, not hidden/rescued/
-- undeployed). Leaner than leanAt: a per-frame stop condition calls it.
function Board.liveCount(mem, SYM, faction)
    local f, n = BY_NAME[faction], 0
    local base = SYM[f.sym]
    for slot = 0, f.count - 1 do
        local a = base + slot * Board.UNIT_SIZE
        if mem.u32(a) ~= 0
            and onFieldState(mem.u32(a + 0x0C), mem.s8(a + 0x10), mem.s8(a + 0x11)) then
            n = n + 1
        end
    end
    return n
end

-- The first on-field red unit whose character carries CA_BOSS, LEAN, or nil.
function Board.liveBoss(mem, SYM)
    local base = SYM.gUnitArrayRed
    for slot = 0, BY_NAME.red.count - 1 do
        local a = base + slot * Board.UNIT_SIZE
        -- On-field first: it is three reads, the boss attribute two more through a pointer.
        if mem.u32(a) ~= 0
            and onFieldState(mem.u32(a + 0x0C), mem.s8(a + 0x10), mem.s8(a + 0x11))
            and Board.isBoss(mem, a) then
            return Board.leanAt(mem, SYM, base, slot)
        end
    end
    return nil
end

-- Is an on-field unit of any faction standing on (x, y)? Callers ask once per tile of a
-- movement range, so it reads pointer, x, y and state only.
-- Not gBmMapUnit: under fog the engine leaves a hidden red unit OFF that map
-- (bmmap.c RefreshUnitsOnBmMap), and a destination picker must still not walk into it.
function Board.occupied(mem, SYM, x, y)
    for _, f in ipairs(Board.FACTIONS) do
        local base = SYM[f.sym]
        for slot = 0, f.count - 1 do
            local a = base + slot * Board.UNIT_SIZE
            if mem.u32(a) ~= 0 and mem.s8(a + 0x10) == x and mem.s8(a + 0x11) == y
                and onFieldState(mem.u32(a + 0x0C), x, y) then
                return true
            end
        end
    end
    return false
end

-- Where a Canto unit's second move goes once its act has played: `canto` (the planner's tile,
-- chosen before the act) if no unit stands there now, else nil -- the unit ends where it
-- stands. An act's own event can fill the tile after the plan was made (a village's door
-- hands over a recruit beside it, vanilla Ch12 s4003 turn 8: the A on the occupied tile was an
-- illegal input and ended the run). Not asked of the planner: it cannot see the event's unit.
function Board.cantoTile(mem, SYM, canto)
    if canto and not Board.occupied(mem, SYM, canto.x, canto.y) then return canto end
    return nil
end

-- The first unit with `charId` in the `count` slots from `base`, LEAN, or nil. The one owner
-- of live lookup by character id (harness blue/red via Board.find); Board.unit is its snapshot twin.
function Board.findIn(mem, SYM, base, count, charId)
    for slot = 0, count - 1 do
        local a = base + slot * Board.UNIT_SIZE
        local chptr = mem.u32(a)
        if chptr ~= 0 and mem.u8(chptr + 0x04) == charId then
            return Board.leanAt(mem, SYM, base, slot)
        end
    end
    return nil
end

-- The first unit of `faction` with `charId`, over that faction's whole decomp array, LEAN, or
-- nil. A literal count at the call site is how a scan stopped at slot 19 or 23 (#531 audit 13).
function Board.find(mem, SYM, faction, charId)
    local f = BY_NAME[faction]
    return Board.findIn(mem, SYM, SYM[f.sym], f.count, charId)
end

-- Snapshot lookups over a Board.read result.
-- The first unit of `faction` with `charId`, or nil. Generics SHARE a charId: use Board.at.
function Board.unit(board, faction, charId)
    for _, u in ipairs(board.units) do
        if u.faction == faction and u.charId == charId then return u end
    end
    return nil
end

function Board.at(board, faction, slot)
    for _, u in ipairs(board.units) do
        if u.faction == faction and u.slot == slot then return u end
    end
    return nil
end

-- `faction`'s units that are not dead, in array order. Off-field units are included: being
-- alive and standing on the field are separate questions, and `onField` answers the second.
function Board.live(board, faction)
    local out = {}
    for _, u in ipairs(board.units) do
        if u.faction == faction and not u.dead then out[#out + 1] = u end
    end
    return out
end

-- ---- placing a unit (#531 audit 4) ----------------------------------------------------
-- Pure over `io = { rs8(a), write8(a, v), grid(x, y), setGrid(x, y, v) }` so test_board.lua runs
-- it with no emulator. The map's size comes in as an ARGUMENT, read live by the caller: six
-- copies of this dance carried the literal `tx <= 24 and ty <= 15` from a bigger chapter, and
-- on ch03's 17x16 map an off-map tile reads gBmMapUnit's zero border as "empty" and was
-- accepted.
function Board.inMap(x, y, w, h)
    return x >= 0 and x < w and y >= 0 and y < h
end

-- Stand the unit at `addr` on (x, y) and keep the tile->unit grid in step: vacate its old tile,
-- write the new position, occupy the new tile. Returns true, or false + the reason when (x, y)
-- is off the map (nothing is touched then). `o.grid` overrides the id written to the new tile
-- (default: the id read live from the unit's old tile, which preserves faction bits);
-- `o.vacate == false` skips clearing the old tile (a unit that was never on the grid).
-- `o.tracked` also refuses, touching nothing, when the id to write is 0: the default read finds
-- the old tile empty in the grid (or the unit off the map), so the move would leave the new tile
-- reading "empty" and the engine unable to select the unit there. The teleports always refused
-- that case; a site that places a unit the grid does not hold yet leaves it off.
function Board.place(io, addr, x, y, w, h, o)
    o = o or {}
    if not Board.inMap(x, y, w, h) then
        return false, string.format("tile (%d,%d) is off the %dx%d map", x, y, w, h)
    end
    local ox, oy = io.rs8(addr + 0x10), io.rs8(addr + 0x11)
    local was = Board.inMap(ox, oy, w, h)
    local grid = o.grid
    if grid == nil then grid = was and io.grid(ox, oy) or 0 end
    if o.tracked and grid == 0 then
        return false, string.format("the unit at (%d,%d) is not tracked in the grid", ox, oy)
    end
    if o.vacate ~= false and was then io.setGrid(ox, oy, 0) end
    io.write8(addr + 0x10, x); io.write8(addr + 0x11, y)
    io.setGrid(x, y, grid)
    return true
end

-- The first tile beside (ax, ay), taken in `order` (a list of { dx, dy }), that is on the map and
-- empty in the grid and passes `ok(x, y)` when given. Returns x, y or nil.
function Board.freeBeside(io, ax, ay, order, w, h, ok)
    for _, d in ipairs(order) do
        local tx, ty = ax + d[1], ay + d[2]
        if Board.inMap(tx, ty, w, h) and io.grid(tx, ty) == 0 and (not ok or ok(tx, ty)) then
            return tx, ty
        end
    end
    return nil
end

-- The last REAL battle, as the game rolled it (the bot's trace, #510 step 9 F3): who fought,
-- the numbers the forecast shows, and every blow. include/bmbattle.h: struct BattleStats +00
-- config (BATTLE_CONFIG_REAL 1 << 0; the AI's simulations set SIMULATE and write the same
-- arrays). struct BattleUnit (0x80): +00 the Unit (its +13 curHP is the HP AFTER the battle,
-- +08 its level after, +04 pClassData), +48 weapon, +52 canCounter, +5A attack, +5C defense, +64 effective hit, +6A effective
-- crit, +6E exp gained, +70 level before, +72 HP before, +7D weapon broke. struct BattleHit
-- (u32, 7 of them): bits 0-18 attributes (CRIT 1 << 0, MISS 1 << 1, DEVIL 1 << 7), 19-23 info (FINISHES 1 << 1,
-- RETALIATION 1 << 3 = the target's blow, END 1 << 4), 24-31 the signed HP change it dealt.
Board.BATTLE_REAL = 1 << 0
Board.BATTLE_HIT_MAX = 7
Board.HIT_CRIT, Board.HIT_MISS, Board.HIT_DEVIL = 1 << 0, 1 << 1, 1 << 7
Board.HIT_FINISHES, Board.HIT_RETALIATION, Board.HIT_END = 1 << 1, 1 << 3, 1 << 4

-- include/types.h UNIT_ACTION_*: what gActionData +11 (ACTION_KIND, its offset) says an act
-- was, named for the trace.
Board.ACTION_KIND = 0x11
Board.ACTION_COMBAT, Board.ACTION_STAFF, Board.ACTION_PICK, Board.ACTION_TRAPPED = 0x02, 0x03, 0x15, 0x1E
Board.ACTIONS = { [0x01] = "wait", [0x02] = "attack", [0x03] = "staff", [0x04] = "dance",
                  [0x06] = "steal", [0x07] = "summon", [0x08] = "summon", [0x09] = "rescue",
                  [0x0A] = "drop", [0x0B] = "take", [0x0C] = "give", [0x0E] = "talk",
                  [0x10] = "visit", [0x11] = "seize", [0x12] = "door", [0x14] = "chest",
                  [0x15] = "pick", [0x1A] = "item", [0x1E] = "trapped", [0x1F] = "wait" }
-- include/cp_common.h struct AiDecision (gAiDecision): +00 actionId, +01 unitId, +02/+03
-- xMove/yMove, +06 targetId, +07 itemSlot (0xFF = the ballista, AiAttemptBallistaCombat's -1),
-- +0A actionPerformed (AiSetDecision sets it: the unit decided to move or act at all).
Board.AI_DEC = { ACTION = 0x00, UNIT = 0x01, X = 0x02, Y = 0x03, TARGET = 0x06, SLOT = 0x07,
                 X_TARGET = 0x08, Y_TARGET = 0x09, PERFORMED = 0x0A }
-- AI_ACTION_*: what the AI chose. A theft (AiStartStealAction) and a village pillage
-- (AiPillageAction) set no action type of their own.
Board.AI_ACTION_COMBAT, Board.AI_ACTION_ESCAPE, Board.AI_ACTION_STEAL, Board.AI_ACTION_PILLAGE =
    1, 2, 3, 4
Board.AI_ACTION_STAFF = 5
-- A use-item decision (cp_common.h AI_ACTION_USEITEM). A thief's Lockpick on a chest is one:
-- cpextra_80407F0.c AiSpecialItemLockpick decides it with UNIT_ACTION_STEAL (0x06, the same
-- value) on the chest's own tile.
Board.AI_ACTION_USEITEM = 6
-- A Rogue's door or chest (cpextra_80407F0.c sub_8040C5C: xTarget/yTarget name the lock it
-- opens from its move tile; cp_perform.c AiPickAction, then bmusemind.c ActionPick)
Board.AI_ACTION_PICK = 13

-- What became of a unit the death watch saw on the field (`was` = { charId, faction }), read off
-- what the game wrote to its slot at `addr` this frame; nil = it is still there.
--   killed    UnitKill ran on it (bmunit.c), the one function every death runs (a fight, a
--             hazard, a trap, an event's kill): US_DEAD on a blue unit; on any other only its
--             character pointer cleared, the rest of the unit kept
--   phantom   a blue summon's UnitKill (UNIT_IS_PHANTOM: only the pointer cleared), never a
--             player unit
--   escaped   AiEscapeAction (cp_perform.c) clears the same pointer without UnitKill: the unit
--             is gActiveUnit with gAiDecision an escape
--   unloaded  ClearUnit zeroed it, its class pointer too: a script removed it (a chapter
--             ending's), nobody killed it
--   replaced  another unit holds the slot: the slot was freed and reloaded within the frame,
--             and what freed it can no longer be read
function Board.fate(mem, SYM, addr, was)
    if addr == 0 then return "unloaded" end
    local chptr, clptr = mem.u32(addr), mem.u32(addr + 0x04)
    if chptr == 0 and clptr == 0 then return "unloaded" end
    if was.faction == "blue" and (mem.u32(addr + 0x0C) & Board.US_DEAD) ~= 0 then return "killed" end
    if chptr == 0 then
        if was.faction == "blue" then return "phantom" end
        if mem.u32(SYM.gActiveUnit) == addr
                and mem.u8(SYM.gAiDecision + Board.AI_DEC.ACTION) == Board.AI_ACTION_ESCAPE then
            return "escaped"
        end
        return "killed"
    end
    if mem.u8(chptr + 0x04) ~= was.charId then return "replaced" end
    return nil
end

-- A battle unit's (gBattleActor/gBattleTarget) unit index (+0x0B) and character (+0x00 ->
-- +0x04): who fought, for Board.killer and battleSide.
local function fighterOf(mem, b) return mem.u8(b + 0x0B), mem.u8(mem.u32(b) + 4) end

-- Who killed unit index `uid`: the other fighter of the fight it fell in, read off
-- gBattleActor/gBattleTarget (+0x0B the unit index, +0x00 the character) -> its charId,
-- whether it is a player unit (a blue index) and its unit index, or nil. Only while a fight
-- resolves (`fighting`): the battle structs keep the last fight's units, so a phase start's poison
-- tick or an event's kill would otherwise be credited to it.
function Board.killer(mem, SYM, uid, fighting)
    if not fighting then return nil end
    local by
    if fighterOf(mem, SYM.gBattleActor) == uid then by = SYM.gBattleTarget
    elseif fighterOf(mem, SYM.gBattleTarget) == uid then by = SYM.gBattleActor end
    if not by then return nil end
    local id, charId = fighterOf(mem, by)
    return charId, (id & 0xC0) == 0, id
end

local function s16(v) return v >= 0x8000 and v - 0x10000 or v end

-- struct BattleUnit: +08 the Unit's level (after the battle), +70 levelPrevious (before it)
local BU_LEVEL, BU_LEVEL_BEFORE = 0x08, 0x70

local function battleSide(mem, b)
    local exp = mem.s8(b + 0x6E)
    local id, charId = fighterOf(mem, b)
    return { id = id, charId = charId,
             classId = mem.u32(b + 0x04) ~= 0 and mem.u8(mem.u32(b + 0x04) + 4) or nil,
             canCounter = mem.s8(b + 0x52) ~= 0,
             hpBefore = mem.s8(b + 0x72), hp = mem.u8(b + 0x13), weapon = mem.u16(b + 0x48) & 0xFF,
             attack = s16(mem.u16(b + 0x5A)), defense = s16(mem.u16(b + 0x5C)),
             hit = s16(mem.u16(b + 0x64)), crit = s16(mem.u16(b + 0x6A)),
             -- InitObstacleBattleUnit builds a wall's (index 0) without InitBattleUnit, so its
             -- levelPrevious is whatever the last battle left there
             exp = exp, levelUp = id ~= 0 and mem.s8(b + BU_LEVEL) ~= mem.s8(b + BU_LEVEL_BEFORE),
             levelBefore = mem.s8(b + BU_LEVEL_BEFORE),
             broke = mem.s8(b + 0x7D) ~= 0 }
end

-- The blows of the last battle generated, real or simulated, in order (gBattleHitArray, up to
-- its BATTLE_HIT_INFO_END): { { by = "actor"|"target", miss, crit, devil, dmg, finishes } }.
-- dmg is the blow's hpChange (gBattleStats.damage, capped at its victim's HP); devil = a Devil
-- Axe's blow that struck its own wielder (BATTLE_HIT_ATTR_DEVIL, BattleGenerateHitEffects).
function Board.hits(mem, SYM)
    local out = {}
    for i = 0, Board.BATTLE_HIT_MAX - 1 do
        local w = mem.u32(SYM.gBattleHitArray + i * 4)
        local attr, info, dmg = w & 0x7FFFF, (w >> 19) & 0x1F, (w >> 24) & 0xFF
        if (info & Board.HIT_END) ~= 0 then break end
        out[#out + 1] = {
            by = (info & Board.HIT_RETALIATION) ~= 0 and "target" or "actor",
            miss = (attr & Board.HIT_MISS) ~= 0, crit = (attr & Board.HIT_CRIT) ~= 0,
            devil = (attr & Board.HIT_DEVIL) ~= 0,
            dmg = dmg >= 0x80 and dmg - 0x100 or dmg, finishes = (info & Board.HIT_FINISHES) ~= 0 }
    end
    return out
end

-- { actor, target, hits = Board.hits' } of the last real battle, or nil when the last battle
-- generated was a simulation.
function Board.battle(mem, SYM)
    if (mem.u16(SYM.gBattleStats) & Board.BATTLE_REAL) == 0 then return nil end
    return { actor = battleSide(mem, SYM.gBattleActor),
             target = battleSide(mem, SYM.gBattleTarget), hits = Board.hits(mem, SYM) }
end

-- The battle unit the Staff command last set up (gBattleActor, BattleInitItemEffect): who used
-- the item and the experience the game awarded it (BattleApplyItemExpGains: +6E expGain). A
-- staff's use is no REAL battle, so Board.battle refuses it; this reads its actor alone.
function Board.itemUser(mem, SYM) return battleSide(mem, SYM.gBattleActor) end

-- The message handler of every xpcall in the bot's path that catches an error to clean up and
-- raise it again (sight's machine and sandboxes, bot's wall reads, botrun's decision and run): a
-- string error gains the traceback of where it was raised, once (a rethrown one already holds
-- it); a table (the watch's timeout) passes through as it is. Without it an error raised from C
-- ("attempt to index a nil value": ipairs over nil) reached the run's log with no line (#849,
-- the Ch12 replay that crashed on turn 3).
function Board.traced(e)
    if type(e) == "table" then return e end
    local msg = tostring(e)
    if msg:find("stack traceback:", 1, true) then return msg end
    return debug.traceback(msg, 2)
end

-- The reader with its memory and symbols bound, for harness.lua: one top-level local there
-- instead of one per helper.
function Board.bind(mem, SYM)
    return {
        read = function() return Board.read(mem, SYM) end,
        header = function() return Board.header(mem, SYM) end,
        mapSize = function() return Board.mapSize(mem, SYM) end,
        unitAt = function(base, slot) return Board.unitAt(mem, SYM, base, slot) end,
        leanAt = function(base, slot) return Board.leanAt(mem, SYM, base, slot) end,
        each = function(faction) return Board.each(mem, SYM, faction) end,
        leanList = function(faction) return Board.leanList(mem, SYM, faction) end,
        liveCount = function(faction) return Board.liveCount(mem, SYM, faction) end,
        liveBoss = function() return Board.liveBoss(mem, SYM) end,
        findIn = function(base, count, charId) return Board.findIn(mem, SYM, base, count, charId) end,
        find = function(faction, charId) return Board.find(mem, SYM, faction, charId) end,
        itemRange = function(item) return Board.itemRange(mem, SYM, item) end,
        itemsReach = function(items)
            return Board.itemsReach(function(item) return Board.itemRange(mem, SYM, item) end, items)
        end,
        staffRange = function(item) return Board.staffRange(mem, SYM, item) end,
        itemAfterUse = function(item) return Board.itemAfterUse(mem, SYM, item) end,
        hits = function() return Board.hits(mem, SYM) end,
        isBoss = function(addr) return Board.isBoss(mem, addr) end,
        items = function(addr) return Board.items(mem, addr) end,
        growth = function(addr) return Board.growth(mem, addr) end,
        convoyItems = function() return Board.convoyItems(mem, SYM) end,
        convoyFault = function() return Board.convoyFault(mem, SYM) end,
        occupied = function(x, y) return Board.occupied(mem, SYM, x, y) end,
        cantoTile = function(canto) return Board.cantoTile(mem, SYM, canto) end,
        battle = function() return Board.battle(mem, SYM) end,
        itemUser = function() return Board.itemUser(mem, SYM) end,
        distance = Board.distance, weaponFor = Board.weaponFor, inMap = Board.inMap, place = Board.place,
        freeBeside = Board.freeBeside, memoryKey = Board.memoryKey, playsAsSeen = Board.playsAsSeen,
        terrainHealSkips = Board.terrainHealSkips, addHp = Board.addHp,
        sortedKeys = Board.sortedKeys, tileKey = Board.tileKey, tileSet = Board.tileSet,
        unit = Board.unit, at = Board.at, statusHeld = Board.statusHeld, canAct = Board.canAct,
        statusStone = Board.statusStone, statusOf = Board.statusOf, STATUS_BERSERK = Board.STATUS_BERSERK,
        statusAfter = Board.statusAfter, berserks = Board.berserks,
        STATUS_STAVES = Board.STATUS_STAVES,
        castLands = Board.castLands,
        STATUS_TURNS = Board.STATUS_TURNS, AI_ACTION_STAFF = Board.AI_ACTION_STAFF,
        US_HAS_MOVED_AI = Board.US_HAS_MOVED_AI, FOG_BITS = Board.FOG_BITS,
        UNIT_STATUS = Board.UNIT_STATUS, live = Board.live, inPhase = Board.inPhase,
        FACTIONS = Board.FACTIONS, UNIT_SIZE = Board.UNIT_SIZE, US_DEAD = Board.US_DEAD, US_HIDDEN = Board.US_HIDDEN,
        US_UNDER_A_ROOF = Board.US_UNDER_A_ROOF, US_NOT_DEPLOYED = Board.US_NOT_DEPLOYED,
        US_HAS_MOVED = Board.US_HAS_MOVED, US_DROP_ITEM = Board.US_DROP_ITEM, US_BIT9 = Board.US_BIT9,
        US_BIT8 = Board.US_BIT8, TERRAIN_ROOF = Board.TERRAIN_ROOF, unroofed = Board.unroofed,
        US_UNSELECTABLE = Board.US_UNSELECTABLE, CA_CANTO = Board.CA_CANTO, CA_SUMMON = Board.CA_SUMMON,
        US_RESCUING = Board.US_RESCUING, US_RESCUED = Board.US_RESCUED, UNIT_RESCUE = Board.UNIT_RESCUE,
        ITEMDATA_STRIDE = Board.ITEMDATA_STRIDE, UNIT_ITEMS = Board.UNIT_ITEMS,
        ITEM_COUNT = Board.ITEM_COUNT, CONVOY_ITEM_COUNT = Board.CONVOY_ITEM_COUNT, copy = Board.copy,
        BATTLE_REAL = Board.BATTLE_REAL, ACTIONS = Board.ACTIONS,
        ACTION_COMBAT = Board.ACTION_COMBAT, ACTION_STAFF = Board.ACTION_STAFF,
        ACTION_PICK = Board.ACTION_PICK, ACTION_TRAPPED = Board.ACTION_TRAPPED,
        ACTION_KIND = Board.ACTION_KIND,
        AI_DEC = Board.AI_DEC, AI_ACTION_COMBAT = Board.AI_ACTION_COMBAT,
        fate = function(addr, was) return Board.fate(mem, SYM, addr, was) end,
        killer = function(uid, fighting) return Board.killer(mem, SYM, uid, fighting) end,
        AI_ACTION_STEAL = Board.AI_ACTION_STEAL, AI_ACTION_PILLAGE = Board.AI_ACTION_PILLAGE,
        AI_ACTION_USEITEM = Board.AI_ACTION_USEITEM,
        -- sight.closings reads it off api.Board: without it the compare was nil == action, never
        -- true, and no recruit's escape was ever seen (#699)
        AI_ACTION_ESCAPE = Board.AI_ACTION_ESCAPE, AI_ACTION_PICK = Board.AI_ACTION_PICK,
    }
end

-- The keys of a set in one order every run (a key may be a number or a string: numbers by value,
-- else by their text). The one owner of the sorted-set walks: the judge's records, the change
-- key and the bot's recruit lists use it, so a record logged as JSON and a memo key come out
-- the same each time.
function Board.sortedKeys(set)
    local ks = {}
    for k in pairs(set) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta < tb end   -- a total order: by type first, then within it
        return a < b
    end)
    return ks
end

-- a tile's key in a set or map keyed by tile
function Board.tileKey(x, y) return x .. "," .. y end
-- A list of tiles ({ x, y }) as a set { ["x,y"] = true }: the one conversion (sight's unseenSet,
-- Bot.fogRead's `hidden`)
function Board.tileSet(list)
    local out = {}
    for _, t in ipairs(list) do out[Board.tileKey(t.x, t.y)] = true end
    return out
end

-- The keys of set `set` that `other` holds too, in `set` itself (a key set: { [k] = true }); a nil
-- `set` (none narrowed yet) is a copy of `other`. botrun narrows the tiles never seen this
-- attempt by each phase's unseen tiles (sight.unseenSet).
function Board.intersect(set, other)
    if not set then
        local out = {}
        for k in pairs(other) do out[k] = true end
        return out
    end
    for k in pairs(set) do
        if not other[k] then set[k] = nil end
    end
    return set
end

-- the death a plan's protected entry (planner.lua's st.protected, a plan record's `protected`)
-- is admitted by at stage 2, and graded by: the next phase alone, kept as `capDie` before the
-- wear or the lookahead raise `die` (ADR 0470, 0515), except a unit a retry remembers losing,
-- read over two phases (ADR 0514). Stage 1 reads the wear too (Board.capDieWear, ADR 0517). A
-- record from before ADR 0515 kept it only when extended, the wear in it. The planner's stage 2
-- and over-cap reads, its reseat at stage 2, and botrun's grading read it here
function Board.capDie(pr) return pr.capDie or pr.die end

-- the death stage 1 of admission reads (ADR 0517): the next phase and the wear, `capWear`, kept
-- once the wear read raised `die` and again for a unit a retry remembers losing; before then,
-- and for a plan whose wear was not read (`wear_unread`), the next phase's own (Board.capDie)
function Board.capDieWear(pr) return pr.capWear or Board.capDie(pr) end

-- A death chance `die` composed of an independent part `part` (die = 1 - (1 - rest)(1 - part))
-- with that part taken out: `rest`, in 0..1; `die` itself where the part is none or certain.
function Board.without(die, part)
    part = part or 0
    if part <= 0 or part >= 1 then return die end
    return math.max(0, math.min(1, (die - part) / (1 - part)))
end

-- the death stage 3 of admission reads (ADR 0529): stage 2's (Board.capDie) with the fog read's
-- part (`fog`, the protected entry's) taken out, where no plan passes stage 2 with it; a
-- certain fog leaves the phase's own (`bare`)
function Board.capDieFree(pr)
    if (pr.fog or 0) >= 1 then return pr.bare or 0 end
    return Board.without(Board.capDie(pr), pr.fog)
end

-- whether `v` is one of `list`'s entries
function Board.listed(list, v)
    for _, x in ipairs(list) do
        if x == v then return true end
    end
    return false
end

return Board
