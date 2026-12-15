-- controller.lua -- pure FE8 playtest state classification and legal actions.
--
-- The mGBA-facing observer/driver lives in harness.lua. It converts decomp memory into
-- the plain observation tables consumed here, asks for legal intentions, executes one
-- guarded key, and verifies the resulting observation. Keeping this module pure makes
-- the controller contract testable without an emulator.

local M = {}

local MENU_ENABLED = 1
local MENU_WEAPON_FIRST = 0x49
local MENU_WEAPON_LAST = 0x4D
local MENU_SEIZE = 0x4E
local MENU_ATTACK = 0x4F
local MENU_BALLISTA_ATTACK = 0x50
local MENU_TALK = 0x5A
local MENU_RESCUE = 0x63   -- menu_def.c: Rescue and Drop, after Arena
local MENU_DROP = 0x64
local MENU_VISIT = 0x5C
local MENU_CHEST = 0x5D
local MENU_DOOR = 0x5E
local MENU_ARMORY = 0x5F   -- the shop commands on an Armory / Vendor tile (menu_def.c)
local MENU_VENDOR = 0x60
local MENU_ARENA = 0x62
local MENU_ITEM = 0x67
local MENU_STAFF = 0x51
local MENU_SUMMON = 0x57   -- menu_def.c: Summon (CA_SUMMON, SummonCommandUsability)
local MENU_PLAY, MENU_DANCE = 0x54, 0x55   -- menu_def.c: Play (CA_PLAY) and Dance (CA_DANCE), one effect
local MENU_TRADE = 0x68   -- menu_def.c: the unit menu's Trade (ItemSubMenu_IsTradeAvailable)
local MENU_SUPPLY = 0x69
local MENU_WAIT = 0x6B
-- The two arms of ConvoyMenuProc_StarMenu (convoymenu.c), which is raised whenever a unit is
-- handed an item it has no room for: gConvoyMenuItems (0x24-0x29) when the convoy is FULL,
-- gSendToConvoyMenuItems (0x2A-0x2F) when it has room. Contiguous in menu_def.c, and they
-- block the chapter identically, so they are one state.
local MENU_CONVOY_SEND_FIRST = 0x24
local MENU_CONVOY_SEND_LAST = 0x2F
-- gItemSubMenuItems: what a chosen inventory item offers -- Use, Equip, Trade, Discard
-- (menu_def.c).
local MENU_ITEM_USE = 0x34
local MENU_ITEM_EQUIP = 0x35
local MENU_ITEM_SUB_LAST = 0x37
-- gStaffItemSelectMenuItems: the Staff command's list, one row per staff slot (menu_def.c).
local MENU_STAFF_SLOT_FIRST = 0x3E
local MENU_STAFF_SLOT_LAST = 0x42
-- gItemSelectMenuItems: one row per inventory slot (menu_def.c).
local MENU_ITEM_SLOT_FIRST = 0x43
local MENU_ITEM_SLOT_LAST = 0x47
local MENU_UNIT_LIST = 0x6E
local MENU_STATUS = 0x6F
local MENU_END_PHASE = 0x78

local function proc(observation, name)
    return observation.procs and observation.procs[name] or nil
end

local function idleIs(observation, name, idle)
    local p = proc(observation, name)
    return p ~= nil and p.idle == idle
end

local function enabledMenuItems(observation)
    local out = {}
    if not observation.menu or type(observation.menu.items) ~= "table" then return out end
    for _, item in ipairs(observation.menu.items) do
        if item.availability == MENU_ENABLED then out[#out + 1] = item end
    end
    return out
end

local function menuKinds(observation)
    local unit, map, weapon = false, false, false
    for _, item in ipairs(enabledMenuItems(observation)) do
        if item.override_id >= MENU_WEAPON_FIRST and item.override_id <= MENU_WEAPON_LAST then
            weapon = true
        end
        if item.override_id == MENU_SEIZE or item.override_id == MENU_ATTACK
            or item.override_id == MENU_BALLISTA_ATTACK
            or item.override_id == MENU_TALK or item.override_id == MENU_CHEST
            or item.override_id == MENU_RESCUE or item.override_id == MENU_DROP
            or item.override_id == MENU_DOOR or item.override_id == MENU_ARENA
            or item.override_id == MENU_ITEM or item.override_id == MENU_STAFF
            or item.override_id == MENU_SUPPLY or item.override_id == MENU_WAIT then unit = true end
        if item.override_id == MENU_END_PHASE then map = true end
    end
    return unit, map, weapon
end

-- ---------------------------------------------------------------- classification rules
-- Ordered rules, evaluated top to bottom. One rule list serves both classify() (the
-- verdict) and explain() (the verdict PLUS what every earlier rule rejected and why),
-- so the two can never drift apart. #232 spent a full build-and-run cycle per hypothesis
-- because a `transition` verdict said nothing about what had been considered.
--
-- A rule returns exactly one of:
--   matched(state, detail, unclassified)  this is the state; detail says how we know
--   rejected(reason)                      not this state, and why -- the diagnostic payload
--   unsupported(why)                      fail closed; the observation makes no sense
--
-- `unclassified` marks a transition matched purely on a proc EXISTING, without
-- recognizing what it is currently waiting in. Those are the ones that hide an input
-- wait nothing can advance -- ch01's Northlook scene is exactly this shape.
local function matched(state, detail, unclassified)
    return { state = state, detail = detail, unclassified = unclassified or false }
end
local function rejected(reason) return { reject = reason } end
local function unsupported(why) return { error = why } end

local function idleOf(observation, name)
    local p = proc(observation, name)
    return p and p.idle or nil
end

-- One of the shop's two lists (the buy list and the sell list, each its own key handler): the
-- rule for `state` matches while the shop is in `idle`. The other list's idle is that rule's, and
-- any other idle is the shop fading, opening or closing: its prompts are talk choices and
-- dialogue, which the rules above already took. Neither list takes input while a page scrolls
-- (the key handlers return before reading A or B: IsShopPageScrolling), so a press then is lost.
local SHOP_IDLES = { shop_buy = "shop_buy_input", shop_sell = "shop_sell_input" }
local function shopList(observation, state, idle)
    if not proc(observation, "shop") then return rejected("shop proc absent") end
    if not idleIs(observation, "shop", idle) then
        for other, name in pairs(SHOP_IDLES) do
            if other ~= state and idleIs(observation, "shop", name) then
                return rejected("the shop is in its " .. other .. " list")
            end
        end
        return matched("transition", string.format("shop idle=%s, not its list",
            tostring(idleOf(observation, "shop"))), true)
    end
    if not observation.shop then
        return matched("transition", "shop live with no observed list structure")
    end
    if observation.shop.scrolling then
        return matched("transition", "the shop list is scrolling")
    end
    return matched(state, "shop in its " .. state .. " list")
end

-- "absent" and "live but in another callback" are different bugs with different fixes,
-- so the rejection has to distinguish them by name.
local function missIs(observation, name, wanted)
    local idle = idleOf(observation, name)
    if idle == nil then return name .. " proc absent" end
    return string.format("%s idle=%s, not %s", name, tostring(idle), wanted)
end

-- The boot/menu states that are identified by one proc sitting in one exact callback.
local SIMPLE_INPUT_RULES = {
    { rule = "health_safety_wait", proc = "game_early_start", idle = "health_safety_wait" },
    { rule = "title_idle", proc = "title", idle = "title_idle" },
    { rule = "save_menu_input", proc = "save_menu", idle = "save_menu_input" },
    { rule = "save_slot_input", proc = "save_menu", idle = "save_slot_input" },
    { rule = "difficulty_input", proc = "difficulty", idle = "difficulty_input" },
    { rule = "chapter_intro_input", proc = "chapter_intro", idle = "chapter_intro_input" },
}

-- Procs that make the game passive without ever offering an input. A match here means
-- "something is running and we have no name for what it wants" -- the blind spot.
local PASSIVE_PROCS = { "talk_wait", "std_event", "battle_forecast", "battle" }
local BOOT_PROCS = {
    "game_control", "game_early_start", "title", "save_menu", "difficulty", "chapter_intro",
    "talk_wait", "std_event", "map_fade", "battle_forecast", "battle", "at_menu", "sally",
}

local function anyLive(observation, names)
    for _, name in ipairs(names) do
        if proc(observation, name) then
            return string.format("%s live (idle=%s)", name, tostring(idleOf(observation, name)))
        end
    end
    return nil
end

local RULES = {
    {
        -- the harness read this frame while a proc was inside Proc_Start (PROCS.torn): that
        -- proc's fields were the slot's leftovers and were not read. Wait a frame (vanilla
        -- chapter 61: the prep menu read "current=11 count=1" and the lap failed at once).
        -- Unclassified, so a torn state that never clears reaches the stall watch
        name = "torn_frame",
        check = function(observation)
            if observation.torn then return matched("transition", observation.torn, true) end
            return rejected("no proc was caught inside Proc_Start")
        end,
    },
    {
        name = "observation",
        check = function(observation)
            if observation.error then return unsupported(observation.error) end
            -- the cursor's cell holds an id gUnitLookup has no unit for (0x3F, 0x55-0x7F, 0xB3-0xBF:
            -- blue ends at 0x3E, green at 0x54, red at 0xB2, bmunit.c; the observer leaves purple,
            -- 0xC0 up, out). Malformed only where a unit is chosen from the map: the player phase or
            -- the prep screen's formation cursor. Between chapters the map is mid-load and such
            -- bytes clear on their own (vanilla, entering Ch10: 1 frame, then 4).
            local c = observation.cursor
            if c and c.unit_unknown and (proc(observation, "player_phase") or proc(observation, "sally")) then
                return unsupported(string.format("gBmMapUnit id 0x%02X has no gUnitLookup entry", c.unit))
            end
            return rejected("the observer reported no malformed structure")
        end,
    },
    {
        name = "pre_boot",
        check = function(observation)
            if observation.world and observation.world.chapter == 0 and observation.world.turn == 0
                and next(observation.procs or {}) == nil then
                return matched("transition", "empty proc pool before FE8 startup")
            end
            return rejected("the proc pool is not empty, or the game is past startup")
        end,
    },
    {
        -- Ordered ABOVE `dialogue_wait` and the passive rules on purpose, and that order is
        -- pinned by tests. The prompt runs INSIDE a live event scene, so `std_event` would
        -- swallow it as a transition -- which is how ch01's lord-select prompt stayed
        -- invisible through #232. `dialogue_wait` is the subtler version of the same trap:
        -- it would answer "press A", the choice's key handler would CONSUME that A, and the
        -- prompt would be answered by accident with the run still green (#241 review).
        -- General rule for this table: the more SPECIFIC state outranks the more general
        -- one -- a live choice in its key handler owns the A button, whatever else is on
        -- screen. FE8 has two implementations: cgtext.c's YesNoChoice and scene.c's inline
        -- TalkChoice used by [Yes] text controls such as the arena wager.
        name = "yes_no_choice",
        check = function(observation)
            local name = proc(observation, "yes_no") and "yes_no"
                or (proc(observation, "talk_choice") and "talk_choice")
            if not name then return rejected("choice proc absent") end
            local input = name == "yes_no" and "yes_no_input" or "talk_choice_input"
            if not idleIs(observation, name, input) then
                return matched("transition", string.format("%s idle=%s, not its key handler",
                    name, tostring(idleOf(observation, name))))
            end
            if not observation.choice then
                return matched("transition", name .. " live with no observed choice")
            end
            return matched("yes_no_choice", name .. " in its key handler")
        end,
    },
    {
        name = "dialogue_wait",
        check = function(observation)
            if idleIs(observation, "talk_wait", "talk_wait_input") then
                return matched("dialogue_wait", "talk_wait in talk_wait_input")
            end
            return rejected(missIs(observation, "talk_wait", "talk_wait_input"))
        end,
    },
    {
        name = "target_selection",
        check = function(observation)
            if not proc(observation, "target_selection") then
                return rejected("target_selection proc absent")
            end
            if not idleIs(observation, "target_selection", "target_selection_input") then
                return matched("transition", string.format("target_selection idle=%s, not its input loop",
                    tostring(idleOf(observation, "target_selection"))))
            end
            if not observation.target then
                return matched("transition", "target_selection live with no observed target")
            end
            if observation.target.frozen then
                return matched("transition", "target_selection is frozen")
            end
            -- TargetSelection_Loop starts its camera scroll BLOCKING on itself
            -- (EnsureCameraOntoPosition, bm.c): until it ends the loop does not run and an A
            -- pressed then is dropped (vanilla Ch3, 2026-10-30: a Talk confirm lost 600 frames).
            if proc(observation, "target_selection").locked then
                return matched("transition", "target_selection is blocked on its camera scroll")
            end
            local kind = observation.target.kind
            if kind ~= "attack" and kind ~= "talk" and kind ~= "heal" and kind ~= "rescue"
                    and kind ~= "drop" and kind ~= "trade" and kind ~= "dance"
                    and kind ~= "summon" then
                return unsupported("unsupported target selection kind")
            end
            return matched("target_selection", "target_selection in its input loop")
        end,
    },
    {
        name = "menu",
        check = function(observation)
            local menuProc = proc(observation, "menu")
            if not menuProc then return rejected("menu proc absent") end
            if not idleIs(observation, "menu", "menu_input") then
                return matched("transition", string.format("menu idle=%s, not menu_input",
                    tostring(menuProc.idle)))
            end
            for _, flag in ipairs({ "locked", "frozen", "ending", "doomed" }) do
                if menuProc[flag] then
                    return matched("transition", "menu is " .. flag)
                end
            end
            if not observation.menu then
                return matched("transition", "menu proc live with no observed menu structure")
            end
            local unit, map, weapon = menuKinds(observation)
            if weapon and (unit or map) then
                return unsupported("ambiguous standard menu mixes weapon and command items")
            end
            if unit and map then
                return unsupported("ambiguous standard menu contains unit and map commands")
            end
            -- Raised by ConvoyMenuProc_StarMenu when a unit is given an item with no free
            -- slot. Nothing in the game advances until it is answered, so a driver that reads
            -- it as an ordinary menu and waits for the scene to end waits forever.
            for _, item in ipairs(observation.menu.items) do
                if item.override_id >= MENU_CONVOY_SEND_FIRST
                    and item.override_id <= MENU_CONVOY_SEND_LAST then
                    return matched("send_to_convoy", "menu rows are convoy-send choices")
                end
            end
            -- Checked against EVERY observed row, not just the enabled ones. uimenu.c builds a
            -- MenuItemProc for anything that is not MENU_NOTSHOWN, so a row we can see is a
            -- slot that holds an item -- and MENU_DISABLED here only means the unit cannot USE
            -- it, not that A does nothing (Menu_OnIdle's A path never consults availability).
            for _, item in ipairs(observation.menu.items) do
                if item.override_id >= MENU_ITEM_SLOT_FIRST
                    and item.override_id <= MENU_ITEM_SLOT_LAST then
                    return matched("item_list", "menu rows are inventory slots")
                end
            end
            for _, item in ipairs(observation.menu.items) do
                if item.override_id >= MENU_STAFF_SLOT_FIRST
                    and item.override_id <= MENU_STAFF_SLOT_LAST then
                    return matched("staff_menu", "menu rows are the Staff command's staves")
                end
            end
            for _, item in ipairs(observation.menu.items) do
                if item.override_id >= MENU_ITEM_USE and item.override_id <= MENU_ITEM_SUB_LAST then
                    return matched("item_submenu", "menu rows are an item's Use/Equip/Trade/Discard")
                end
            end
            if weapon then return matched("weapon_menu", "menu offers weapon items") end
            if unit then return matched("unit_command_menu", "menu offers unit commands") end
            if map then return matched("map_command_menu", "menu offers map commands") end
            local enabled = enabledMenuItems(observation)
            local callbacks = #enabled > 0
            for _, item in ipairs(enabled) do
                if not item.on_selected then callbacks = false break end
            end
            if callbacks then return matched("generic_menu", "every enabled item has a callback") end
            return unsupported("unsupported standard menu has no recognized semantic commands")
        end,
    },
    {
        -- Ordered ABOVE player_phase, and that order is load-bearing. The Character screen is
        -- opened from the map menu DURING the player phase, so gProcScr_PlayerPhase is still
        -- in the pool underneath it -- and the player_phase rule would answer
        -- `player_map_idle`, advertising cursor moves for a map nothing can reach. It is not
        -- a MenuProc either, so the menu rule never sees it: this is a whole screen with its
        -- own key handler, and until it was named a scenario walking the roster was pressing
        -- DOWN into a state the controller had no word for (#238).
        name = "unit_list",
        check = function(observation)
            if not proc(observation, "unit_list") then return rejected("unit_list proc absent") end
            if not idleIs(observation, "unit_list", "unit_list_input") then
                return matched("transition", string.format("unit_list idle=%s, not its key handler",
                    tostring(idleOf(observation, "unit_list"))))
            end
            if not observation.unit_list then
                return matched("transition", "unit_list live with no observed list structure")
            end
            -- unk_29 selects which branch sub_8091AEC runs: 0 is the key handler, 1 and 2 are
            -- the row/page scroll animating, and 3 is sub_80917D8, the sort-column mode. Only
            -- 0 reads the D-pad, so a press sent in 1 or 2 is simply LOST -- the exact shape of
            -- failure #232 spent sessions on. 3 is a persistent INPUT state we deliberately do
            -- not drive: nothing needs it, and legalActions refuses to offer the UP that opens
            -- it, so a run should never arrive here (see unit_list_screen below).
            if observation.unit_list.scrolling then
                return matched("transition", "the unit list is mid-scroll")
            end
            return matched("unit_list_screen", "unit_list in its key handler")
        end,
    },
    {
        -- The status screen's help box (gProcScr_HelpBoxMoveCtrl), a blocking child of the
        -- status screen: while it is up the status screen reads no keys, so it is checked
        -- first. HbMoveCtrl_OnIdle walks HelpBoxInfo.adj* on the D-pad and closes on B or R.
        name = "help_box",
        check = function(observation)
            if not proc(observation, "help_box") then return rejected("help_box proc absent") end
            if not idleIs(observation, "help_box", "help_box_input") then
                return matched("transition", string.format("help_box idle=%s, not its key handler",
                    tostring(idleOf(observation, "help_box"))))
            end
            return matched("stat_screen_help", "help_box in its key handler")
        end,
    },
    {
        -- A unit's status screen (gProcScr_StatScreen), opened by R on a unit under the map
        -- cursor. Above player_phase for the unit list's reason: the map is still underneath.
        name = "stat_screen",
        check = function(observation)
            if not proc(observation, "stat_screen") then return rejected("stat_screen proc absent") end
            if not idleIs(observation, "stat_screen", "stat_screen_input") then
                return matched("transition", string.format("stat_screen idle=%s, not its key handler",
                    tostring(idleOf(observation, "stat_screen"))))
            end
            return matched("stat_screen", "stat_screen in its key handler")
        end,
    },
    {
        -- The in-map convoy (ProcScr_BmSupplyScreen), opened by the unit menu's Supply
        -- command. Above player_phase for the same reason as the unit list: the map is still
        -- underneath it, and answering `player_map_idle` here offers cursor moves that go
        -- nowhere.
        name = "supply_screen",
        check = function(observation)
            if not proc(observation, "supply_screen") then
                return rejected("supply_screen proc absent")
            end
            if not idleIs(observation, "supply_screen", "supply_input") then
                return matched("transition", string.format("supply_screen idle=%s, not its key handler",
                    tostring(idleOf(observation, "supply_screen"))))
            end
            return matched("supply_screen", "supply_screen in its key handler")
        end,
    },
    {
        -- The Trade screen (ProcScr_TradeMenu, bmtrade.c), opened by the unit menu's Trade on a
        -- chosen ally. Above player_phase: it locks the game (LockGame) with the map underneath.
        -- It reads keys in two loops: TradeMenu_OnLoopUnselected (the hand picks a cell) and
        -- TradeMenu_OnLoopSelected (one cell held, the hand picks where it goes); between them
        -- it is drawing or ending.
        name = "trade_menu",
        check = function(observation)
            if not proc(observation, "trade_menu") then return rejected("trade_menu proc absent") end
            if not (idleIs(observation, "trade_menu", "trade_pick_input")
                    or idleIs(observation, "trade_menu", "trade_place_input")) then
                return matched("transition", string.format("trade_menu idle=%s, not a key loop",
                    tostring(idleOf(observation, "trade_menu"))))
            end
            if not observation.trade then
                return matched("transition", "trade_menu live with no observed hand")
            end
            return matched("trade_menu", "trade_menu in a key loop")
        end,
    },
    {
        name = "prep_units",
        check = function(observation)
            if not proc(observation, "prep_units") then return rejected("prep_units proc absent") end
            if not idleIs(observation, "prep_units", "prep_units_input") then
                return matched("transition", string.format("prep_units idle=%s, not prep_units_input",
                    tostring(idleOf(observation, "prep_units"))))
            end
            if not observation.prep_units then
                return matched("transition", "prep_units live with no observed list structure")
            end
            -- ProcPrepUnit_Idle gates its ENTIRE key handler on list_num_pre == list_num_cur:
            -- while the list scrolls to a new row it reads nothing, so an input sent in that
            -- window is lost and the driver goes on believing it landed.
            if not observation.prep_units.settled then
                return matched("transition", "the deploy list is scrolling to a new row")
            end
            return matched("prep_pick_units", "prep_units in its input loop")
        end,
    },
    {
        name = "prep_menu",
        check = function(observation)
            if not proc(observation, "prep_menu") then return rejected("prep_menu proc absent") end
            if not idleIs(observation, "prep_menu", "prep_menu_input") then
                return matched("transition", string.format("prep_menu idle=%s, not prep_menu_input",
                    tostring(idleOf(observation, "prep_menu"))))
            end
            if not observation.prep then
                return matched("transition", "prep_menu live with no observed prep structure")
            end
            if observation.prep.help_open then return matched("transition", "prep help window is open") end
            if proc(observation, "at_menu") then return matched("prep_main", "at_menu owns the prep list") end
            if proc(observation, "sally") then return matched("prep_map_menu", "sally owns the prep list") end
            return unsupported("preparations menu has no recognized owner")
        end,
    },
    {
        name = "simple_input",
        check = function(observation)
            -- Two rules watch save_menu (New Game vs the between-chapters prompt), so the
            -- same "absent" reason would otherwise be reported twice.
            local misses, seen = {}, {}
            for _, spec in ipairs(SIMPLE_INPUT_RULES) do
                if idleIs(observation, spec.proc, spec.idle) then
                    return matched(spec.rule, spec.proc .. " in " .. spec.idle)
                end
                local miss = missIs(observation, spec.proc, spec.idle)
                if not seen[miss] then
                    seen[miss] = true
                    misses[#misses + 1] = miss
                end
            end
            return rejected(table.concat(misses, "; "))
        end,
    },
    {
        name = "map_fade",
        check = function(observation)
            if proc(observation, "map_fade") then
                return matched("transition", "map_fade is animating")
            end
            return rejected("map_fade proc absent")
        end,
    },
    {
        -- The prep screen's Formation (prep_sallycursor.c): PrepMapMenu_OnFormation leaves the
        -- map menu for the map, its lastCmd FORMATION, and PrepScreenProc_MapIdle reads the
        -- cursor there (A on a unit starts the swap); PrepScreen_UnitSwapIdle is the swap's
        -- tile pick (A on a start tile places it). Below map_fade: MapIdle reads no key while
        -- the map fades. Only with no prep menu up: the map menu is the prep_menu rule's.
        name = "prep_formation",
        check = function(observation)
            if not proc(observation, "sally") then return rejected("sally proc absent") end
            if proc(observation, "prep_menu") then return rejected("the prep menu is up") end
            if idleIs(observation, "sally", "prep_swap_idle") then
                return matched("prep_formation_swap", "sally in PrepScreen_UnitSwapIdle")
            end
            if idleIs(observation, "sally", "prep_map_idle") then
                if observation.sally and observation.sally.formation then
                    return matched("prep_formation", "sally in PrepScreenProc_MapIdle, lastCmd FORMATION")
                end
                return matched("transition", "sally in PrepScreenProc_MapIdle, not on Formation", true)
            end
            return rejected("sally is in neither Formation callback")
        end,
    },
    {
        -- The shop's item list (gProcScr_Shop in Shop_Loop_BuyKeyHandler, bmshop.c). Its
        -- greeting, price and convoy prompts are talk choices and dialogue, named above; this is
        -- the list between them. Below the prompts (a save or intro screen outranks a proc blocked under it), above
        -- player_phase: a map shop blocks the player phase under it.
        name = "shop_buy",
        check = function(observation) return shopList(observation, "shop_buy", "shop_buy_input") end,
    },
    {
        -- The same shop's sell list (Shop_Loop_SellKeyHandler): the buyer's own bag, one row an
        -- item (#711: the bot sells a money item for a wanted plan the purse cannot pay).
        name = "shop_sell",
        check = function(observation) return shopList(observation, "shop_sell", "shop_sell_input") end,
    },
    {
        -- The world map's free cursor (ProcScr_WorldMapMain in WorldMap_Loop, worldmap_main.c):
        -- L moves the cursor to the next open node, A on a node walks the lord there or, on the
        -- lord's own node, enters what is there.
        name = "world_map",
        check = function(observation)
            if not proc(observation, "world_map") then return rejected("world_map proc absent") end
            -- Outside WorldMap_Loop it is scrolling, walking the lord or fading; its scenes are
            -- dialogue, taken above.
            if not idleIs(observation, "world_map", "world_map_input") then
                return matched("transition", string.format("world_map idle=%s, not its cursor",
                    tostring(idleOf(observation, "world_map"))), true)
            end
            if not observation.world_map then
                return matched("transition", "world map live with no observed cursor")
            end
            return matched("world_map_idle", "world_map in WorldMap_Loop")
        end,
    },
    {
        name = "passive_proc",
        check = function(observation)
            local live = anyLive(observation, PASSIVE_PROCS)
            if live then return matched("transition", live, true) end
            return rejected("no passive proc live (" .. table.concat(PASSIVE_PROCS, ", ") .. ")")
        end,
    },
    {
        name = "player_phase",
        check = function(observation)
            if not proc(observation, "player_phase") then return rejected("player_phase proc absent") end
            if idleIs(observation, "player_phase", "player_main_idle") then
                return matched("player_map_idle", "player_phase in player_main_idle")
            end
            if idleIs(observation, "player_phase", "player_range_idle") then
                return matched("unit_selected", "player_phase in player_range_idle")
            end
            if idleIs(observation, "player_phase", "player_move_wait") then
                return matched("unit_moving", "player_phase in player_move_wait")
            end
            return matched("transition", string.format("player_phase idle=%s is not a known callback",
                tostring(idleOf(observation, "player_phase"))), true)
        end,
    },
    {
        name = "boot_proc",
        check = function(observation)
            local live = anyLive(observation, BOOT_PROCS)
            if live then return matched("transition", live, true) end
            return rejected("no boot-owner proc live")
        end,
    },
}

local function evaluate(observation)
    local considered = {}
    for _, rule in ipairs(RULES) do
        local verdict = rule.check(observation)
        if verdict.state then
            return verdict.state, nil, considered, rule.name, verdict.detail, verdict.unclassified
        end
        if verdict.error then
            return nil, verdict.error, considered, rule.name, nil, false
        end
        considered[#considered + 1] = { rule = rule.name, reason = verdict.reject }
    end
    return nil, "unsupported FE8 state", considered, nil, nil, false
end

function M.classify(observation)
    local state, why = evaluate(observation or {})
    return state, why
end

-- The same verdict, with the reasoning attached. Pure, so the emulator is never needed
-- to answer "why did this read as a transition" (#236).
function M.explain(observation)
    observation = observation or {}
    local state, why, considered, rule, detail, unclassified = evaluate(observation)
    local live = {}
    for name, p in pairs(observation.procs or {}) do
        live[#live + 1] = { name = name, idle = p.idle, addr = p.addr }
    end
    table.sort(live, function(a, b) return a.name < b.name end)
    return {
        state = state,
        error = why,
        matched = rule,
        detail = detail,
        considered = considered,
        live_procs = live,
        unclassified_wait = state == "transition" and unclassified or false,
    }
end

-- The liveness proxy behind the stall detector. Every long-running FE8 proc is
-- PROC_REPEAT -- ProcScr_StdEventEngine (event.c), gProcScr_TalkWaitForInput (scene.c),
-- sProcScr_BMXFADE (bmxfade.c), gProcScr_YesNoChoice (cgtext.c) -- so scrCur/idleCb/
-- lockCnt are constant for an ENTIRE scene and cannot show progress inside a callback.
-- What the signature can see is churn: a proc entering or leaving the pool, and a
-- sleepTime counting down (a timed wait IS progress, and excluding it made a proc mid-STAL
-- look frozen -- INSPECT.snapshot's own `frozen` field already compared it, so the feature
-- held two different definitions of "not moving"). #241.
function M.procSignature(observation)
    local raw = (observation or {}).raw_procs or {}
    local parts = { tostring(#raw) }
    for _, p in ipairs(raw) do
        parts[#parts + 1] = string.format("%d:%08X:%08X:%08X:%d:%d",
            p.slot, p.script, p.scr_cur, p.idle, p.lock, p.sleep or 0)
    end
    return table.concat(parts, ",")
end

-- A `transition` the classifier has no NAME for, holding a byte-identical proc pool, is
-- not a slow scene -- it is an input wait nothing will ever send. #232's ch01 burned a
-- 12000-iteration loop and then reported a timeout that named nothing.
--
-- Returns a per-loop closure: call it with each observation and its state, and act on the
-- first non-nil return (the explanation, ready to snapshot). Pure and unit-tested here;
-- the harness only wraps it with logging, because this is now the thing that decides FAIL
-- for a whole suite and it lived where nothing could test it (#241).
--
-- `samples` counts CALLS, not frames. The harness drives one call per frame on the
-- transition path, which is what makes TUNE.stallFrames read as frames -- add a wait to
-- that branch and the tunable stops meaning what it says.
function M.stallWatch(samples)
    local signature, held = nil, 0
    return function(observation, state)
        if state ~= "transition" then signature, held = nil, 0 return nil end
        local now = M.procSignature(observation)
        if now ~= signature then signature, held = now, 1 return nil end
        held = held + 1
        if held < samples then return nil end
        -- explain() sorts the live-proc list, so it is called ONCE per hold rather than on
        -- every frame of a 36000-iteration loop.
        local explanation = M.explain(observation)
        signature, held = nil, 0
        -- Only an UNCLASSIFIED transition can stall this way. A named one (a map fade, a
        -- menu animating in) is a state we can already wait out, and arming on those would
        -- trade a silent hang for a noisy false positive.
        if not explanation.unclassified_wait then return nil end
        return explanation
    end
end

local function add(actions, intention, key, source, target)
    actions[#actions + 1] = {
        intention = intention,
        key = key,
        source = source,
        target = target,
    }
end

local function prepEnabled(item)
    return item.effect ~= nil and ((item.color or 0) & 1) == 0
end

local function addMenuCommand(actions, observation, id, intention)
    for _, item in ipairs(enabledMenuItems(observation)) do
        if item.override_id == id then
            add(actions, intention, observation.menu.current == item.slot and "A" or nil,
                string.format("menu.override_id=0x%02X", id), item.slot)
        end
    end
end

local function addCursorActions(actions, cursor)
    if not cursor then return end
    if cursor.x and cursor.x > 0 then add(actions, "cursor_left", "LEFT", "map.bounds") end
    if cursor.y and cursor.y > 0 then add(actions, "cursor_up", "UP", "map.bounds") end
    if cursor.width and cursor.x and cursor.x + 1 < cursor.width then
        add(actions, "cursor_right", "RIGHT", "map.bounds")
    end
    if cursor.height and cursor.y and cursor.y + 1 < cursor.height then
        add(actions, "cursor_down", "DOWN", "map.bounds")
    end
end

local function addMenuNavigation(actions, observation)
    if observation.menu and #observation.menu.items > 1 then
        add(actions, "menu_previous", "UP", "menu.current")
        add(actions, "menu_next", "DOWN", "menu.current")
    end
    if observation.menu and observation.menu.on_b then
        add(actions, "cancel_menu", "B", "menu.on_b=" .. observation.menu.on_b)
    end
end

function M.legalActions(observation)
    local state, why = M.classify(observation)
    if not state then return nil, why end
    local actions = {}

    if state == "health_safety_wait" then
        add(actions, "continue", "A", "game_early_start.health_safety_wait")
    elseif state == "title_idle" then
        add(actions, "new_game", "START", "title.title_idle")
    elseif state == "save_menu_input" then
        add(actions, "new_game", "A", "save_menu.save_menu_input")
    elseif state == "save_slot_input" then
        add(actions, "select_save_slot", "A", "save_menu.save_slot_input")
    elseif state == "difficulty_input" then
        -- FE8's difficulty menu always initialises to option 0 (Tutorial), and A commits
        -- whatever is HIGHLIGHTED (DifficultySelect_Loop_KeyHandler -> difficultymenu.c).
        -- So a scenario that wants Normal or Difficult has to MOVE first, exactly like a
        -- yes/no choice. Without this every run silently graded Tutorial (#303): option 0
        -- is controller=0/HARD=0, which takes the `-easyModeLevelMalus` branch.
        local want = observation.difficulty and observation.difficulty.want
        local current = observation.difficulty and observation.difficulty.current
        if want ~= nil and current ~= nil and current ~= want then
            -- DOWN only: the menu wraps (0 -> 1 -> 2 -> 0), so one direction reaches
            -- every option and the harness needs no shortest-path logic.
            add(actions, "select_difficulty_down", "DOWN", "difficulty.current~=want")
        else
            add(actions, "confirm_difficulty", "A", "difficulty.difficulty_input")
        end
    elseif state == "chapter_intro_input" then
        add(actions, "continue_chapter_intro", "A", "chapter_intro.chapter_intro_input")
    elseif state == "dialogue_wait" then
        add(actions, "advance_dialogue", "A", "talk_wait.talk_wait_input")
    elseif state == "yes_no_choice" then
        -- A commits whatever is highlighted (YesNoChoice_Loop_KeyHandler, cgtext.c), so
        -- only the highlighted answer carries a key; the other is legal but must be
        -- selected first. Same contract as a menu command that needs navigating to.
        local current = observation.choice.current
        add(actions, "answer_yes", current == "yes" and "A" or nil, "choice.current")
        add(actions, "answer_no", current == "no" and "A" or nil, "choice.current")
        if current == "no" then add(actions, "select_yes", "LEFT", "choice.current=no") end
        if current == "yes" then add(actions, "select_no", "RIGHT", "choice.current=yes") end
        add(actions, "cancel_choice", "B", "yes_no.cancel")
    elseif state == "prep_main" then
        if observation.prep.on_start == "prep_main_fight" then
            add(actions, "fight", "START", "prep.on_start")
        end
        -- B is PrepScreenMenu_OnBPress, Check Map: the way to Formation (never an exit)
        if observation.prep.on_b == "prep_main_check_map" then
            add(actions, "check_map", "B", "prep.on_b")
        end
        for _, item in ipairs(observation.prep.items or {}) do
            if prepEnabled(item) and item.index == 0 and item.effect == "prep_pick_units" then
                add(actions, "pick_units", observation.prep.current == item.slot and "A" or nil,
                    "prep.command.index=0", item.slot)
            end
        end
    elseif state == "prep_map_menu" then
        -- PrepMenu_CtrlLoop: UP/DOWN walk the rows (and wrap), A runs the row under the hand,
        -- B is PrepMapMenu_OnBPress (back to the main menu). START (the map menu's Fight) is
        -- not offered: prep is left through the main menu's (driveThroughPrep)
        local prep = observation.prep
        if #prep.items > 1 then
            add(actions, "prep_previous", "UP", "prep.current")
            add(actions, "prep_next", "DOWN", "prep.current")
        end
        for _, item in ipairs(prep.items) do
            if prepEnabled(item) and item.effect == "prep_formation" then
                add(actions, "formation", prep.current == item.slot and "A" or nil,
                    "prep.command=prep_formation", item.slot)
            end
        end
        if prep.on_b == "prep_map_back" then add(actions, "prep_map_back", "B", "prep.on_b") end
    elseif state == "prep_formation" then
        -- PrepScreenProc_MapIdle on Formation: A on a unit the player moves starts its swap; B
        -- opens the map menu again
        addCursorActions(actions, observation.cursor)
        local c = observation.cursor
        if c and c.unit_select_kind == "control" then
            add(actions, "formation_pick", "A", "cursor.unit_select_kind")
        end
        add(actions, "formation_menu", "B", "sally.map_idle")
    elseif state == "prep_formation_swap" then
        -- PrepScreen_UnitSwapIdle: A places the unit only on a start tile (gMapRangeSigned set,
        -- Prep_ShowDeployableTiles); elsewhere it buzzes. B cancels the swap
        addCursorActions(actions, observation.cursor)
        local c = observation.cursor
        if c and c.start_tile then add(actions, "formation_place", "A", "cursor.start_tile") end
        add(actions, "formation_cancel", "B", "sally.swap_idle")
    elseif state == "prep_pick_units" then
        -- ProcPrepUnit_Idle (prep_unitselect.c) walks a TWO-COLUMN list, and its bounds are
        -- reproduced here rather than approximated: LEFT only from an odd index, RIGHT only
        -- from an even one short of the end, UP/DOWN by two. A press outside those bounds
        -- moves nothing at all -- so a driver that assumed a straight list would act on
        -- whoever it was still parked on and report success.
        local pick = observation.prep_units
        if (pick.cursor & 1) == 1 then add(actions, "pick_left", "LEFT", "prep_units.column") end
        if (pick.cursor & 1) == 0 and pick.cursor < pick.count - 1 then
            add(actions, "pick_right", "RIGHT", "prep_units.column")
        end
        if pick.cursor - 2 >= 0 then add(actions, "pick_previous", "UP", "prep_units.row") end
        if pick.cursor + 2 <= pick.count - 1 then
            add(actions, "pick_next", "DOWN", "prep_units.row")
        end
        add(actions, "toggle_deploy", "A", "prep_units.cursor")
        -- START only launches with someone deployed; on an empty field FE8 just buzzes.
        if pick.deployed > 0 then add(actions, "fight", "START", "prep_units.deployed") end
        add(actions, "cancel_pick", "B", "prep_units.on_b")
    elseif state == "shop_buy" or state == "shop_sell" then
        -- Shop_Loop_BuyKeyHandler and Shop_Loop_SellKeyHandler: the hand walks the list
        -- (head_loc), A asks the price of the row under it (the intention is the state's name),
        -- B leaves the list for the "anything else?" prompt. The buy list's rows are the stock
        -- (`count`), the sell list's the buyer's bag (`bag`).
        local shop = observation.shop
        local rows = state == "shop_buy" and shop.count or shop.bag
        if shop.cursor > 0 then add(actions, "shop_previous", "UP", "shop.head_loc") end
        if shop.cursor < rows - 1 then add(actions, "shop_next", "DOWN", "shop.head_loc") end
        add(actions, state, "A", "shop.head_loc", shop.cursor)
        add(actions, "shop_leave", "B", "shop.on_b")
    elseif state == "world_map_idle" then
        -- WorldMap_LoopExt: L on a node moves the cursor to the next open one (and off a node,
        -- to the nearest); A on a node is that node's action.
        add(actions, "wm_next_node", "L", "world_map.on_l")
        if observation.world_map.cursor_node then
            add(actions, "wm_select", "A", "world_map.cursor_node", observation.world_map.cursor_node)
        end
    elseif state == "supply_screen" then
        add(actions, "close_supply", "B", "supply_screen.on_b")
    elseif state == "trade_menu" then
        -- TradeMenu_UpdateSelection: LEFT/RIGHT cross to the other bag (from the right one,
        -- from the left one), UP/DOWN walk the rows the bag holds (wrapping); A picks the cell
        -- under the hand, or, holding one, swaps the two (TradeMenu_ApplyItemSwap); B ends the
        -- screen, or, holding one, lets it go.
        local t = observation.trade
        if t.column == 1 then add(actions, "trade_left", "LEFT", "trade.hoverColumn") end
        if t.column == 0 then add(actions, "trade_right", "RIGHT", "trade.hoverColumn") end
        add(actions, "trade_up", "UP", "trade.hoverRow")
        add(actions, "trade_down", "DOWN", "trade.hoverRow")
        add(actions, "trade_choose", "A", "trade.hover")
        add(actions, t.holding and "trade_release" or "trade_close", "B", "trade.on_b")
    elseif state == "stat_screen" then
        -- StatScreen_OnIdle: R starts the help box (StartStatScreenHelp, on Str on page 1), B
        -- leaves. Page turns are not offered: nothing needs them yet.
        add(actions, "open_help", "R", "stat_screen.on_r")
        add(actions, "close_stat_screen", "B", "stat_screen.on_b")
    elseif state == "stat_screen_help" then
        if observation.help_box and observation.help_box.left then
            add(actions, "help_left", "LEFT", "help_box.adjLeft")
        end
        add(actions, "close_help", "B", "help_box.on_b")
    elseif state == "unit_list_screen" then
        -- sub_809144C (unitlistscreen.c): DOWN/UP walk the roster, LEFT/RIGHT change page, A
        -- opens the highlighted unit's stat screen, B leaves. The roster index it moves is
        -- unk_30 -- NOT the on-screen row, which clamps while the list scrolls under it, so a
        -- driver that watched the row would stop believing it had reached the end of a list
        -- it was still halfway down.
        -- Bounded at BOTH ends off gUnknown_0200F158, the same field sub_809144C bounds
        -- against -- and UP at row 0 is not merely a no-op: it sets unk_29 = 3, routing
        -- sub_8091AEC into sub_80917D8 (the sort-column mode). The observer reports that as
        -- `scrolling`, i.e. as a transition offering nothing, so advertising UP there hands a
        -- driver an action that walks it into a screen with no enumerated way out, to sit
        -- until the stall watch fires on a wait the controller itself caused.
        local list = observation.unit_list
        if list.row > 0 then add(actions, "list_previous", "UP", "unit_list.row") end
        if list.row < list.count - 1 then add(actions, "list_next", "DOWN", "unit_list.row") end
        add(actions, "select_list_entry", "A", "unit_list.row")
        add(actions, "close_list", "B", "unit_list.on_b")
    elseif state == "unit_command_menu" then
        addMenuNavigation(actions, observation)
        addMenuCommand(actions, observation, MENU_SEIZE, "seize")
        addMenuCommand(actions, observation, MENU_ATTACK, "attack")
        addMenuCommand(actions, observation, MENU_BALLISTA_ATTACK, "attack")
        addMenuCommand(actions, observation, MENU_TALK, "talk")
        addMenuCommand(actions, observation, MENU_RESCUE, "rescue")
        addMenuCommand(actions, observation, MENU_DROP, "drop")
        addMenuCommand(actions, observation, MENU_VISIT, "visit")
        -- The map-interaction and inventory commands. Each of these used to be reached by
        -- pressing A on a row the scenario ASSUMED was top ("Door (row 0)"), which holds only
        -- while the command's neighbours happen to be unavailable -- give the unit a talkable
        -- ally or a chest on the same tile and the blind press fires the wrong command and
        -- the run stays green (#238).
        addMenuCommand(actions, observation, MENU_CHEST, "open_chest")
        addMenuCommand(actions, observation, MENU_DOOR, "open_door")
        addMenuCommand(actions, observation, MENU_ARENA, "arena")
        addMenuCommand(actions, observation, MENU_ARMORY, "armory")
        addMenuCommand(actions, observation, MENU_VENDOR, "vendor")
        addMenuCommand(actions, observation, MENU_ITEM, "open_items")
        addMenuCommand(actions, observation, MENU_STAFF, "staff")
        addMenuCommand(actions, observation, MENU_PLAY, "dance")
        addMenuCommand(actions, observation, MENU_DANCE, "dance")
        addMenuCommand(actions, observation, MENU_SUMMON, "summon")
        addMenuCommand(actions, observation, MENU_TRADE, "trade")
        addMenuCommand(actions, observation, MENU_SUPPLY, "open_supply")
        addMenuCommand(actions, observation, MENU_WAIT, "wait")
    elseif state == "map_command_menu" then
        addMenuNavigation(actions, observation)
        addMenuCommand(actions, observation, MENU_UNIT_LIST, "unit_list")
        addMenuCommand(actions, observation, MENU_STATUS, "status")
        addMenuCommand(actions, observation, MENU_END_PHASE, "end_phase")
    elseif state == "weapon_menu" then
        addMenuNavigation(actions, observation)
        for _, item in ipairs(enabledMenuItems(observation)) do
            if item.override_id >= MENU_WEAPON_FIRST and item.override_id <= MENU_WEAPON_LAST then
                add(actions, "select_weapon", observation.menu.current == item.slot and "A" or nil,
                    string.format("menu.override_id=0x%02X", item.override_id), item.slot)
            end
        end
    elseif state == "staff_menu" then
        addMenuNavigation(actions, observation)
        for _, item in ipairs(enabledMenuItems(observation)) do
            if observation.menu.current == item.slot then
                add(actions, "select_staff", "A",
                    string.format("menu.override_id=0x%02X", item.override_id), item.slot)
            end
        end
    elseif state == "send_to_convoy" then
        addMenuNavigation(actions, observation)
        for _, item in ipairs(observation.menu.items) do
            if observation.menu.current == item.slot then
                add(actions, "send_item", "A", "menu.convoy_send_slot", item.slot)
            end
        end
    elseif state == "item_list" then
        addMenuNavigation(actions, observation)
        for _, item in ipairs(observation.menu.items) do
            if observation.menu.current == item.slot then
                add(actions, "select_item", "A", "menu.item_slot", item.slot)
            end
        end
    elseif state == "item_submenu" then
        addMenuNavigation(actions, observation)
        addMenuCommand(actions, observation, MENU_ITEM_USE, "use_item")
        -- Equip (ItemSubMenu_EquipItem: EquipUnitItemSlot, then back to the inventory list),
        -- named by its id as Use is: a bait holds its weapon before the Wait (#641)
        addMenuCommand(actions, observation, MENU_ITEM_EQUIP, "equip_item")
    elseif state == "generic_menu" then
        addMenuNavigation(actions, observation)
        for _, item in ipairs(enabledMenuItems(observation)) do
            if observation.menu.current == item.slot then
                add(actions, "select_current_menu_item", "A",
                    "menu.on_selected=" .. item.on_selected, item.slot)
            end
        end
    elseif state == "target_selection" then
        add(actions, "confirm_target", "A", "target.currentTarget", observation.target.uid)
        -- B backs out of target selection to the command menu. Enumerating it is what
        -- lets a driver RECOVER from a selector it cannot commit instead of wedging
        -- there for the rest of the run (#232).
        add(actions, "cancel_target", "B", "target.selection")
        -- RIGHT steps to the next target in range (uiselecttarget.c TargetSelection_Loop:
        -- DPAD_RIGHT | DPAD_DOWN), so a driver can reach a CHOSEN enemy, not only the first.
        add(actions, "next_target", "RIGHT", "target.cycle")
    elseif state == "player_map_idle" then
        addCursorActions(actions, observation.cursor)
        if observation.cursor then
            if observation.cursor.unit_select_kind == "no_unit"
                or observation.cursor.unit_select_kind == "turn_ended" then
                add(actions, "open_map_menu", "A", "map.cursor.no_unit_or_turn_ended")
            elseif observation.cursor.unit_select_kind == "control" then
                add(actions, "select_unit", "A", "map.cursor.blue_unit")
            elseif observation.cursor.unit_select_kind == "no_control" then
                add(actions, "inspect_unit", "A", "map.cursor.no_control_unit")
            end
            -- PlayerPhase_MainIdle opens the status screen on R for any unit under the cursor.
            if observation.cursor.unit_select_kind == "control"
                or observation.cursor.unit_select_kind == "no_control" then
                add(actions, "open_stat_screen", "R", "map.cursor.on_unit")
            end
        end
    elseif state == "unit_selected" then
        addCursorActions(actions, observation.cursor)
        if observation.cursor and observation.cursor.reachable and observation.cursor.unit == 0 then
            add(actions, "confirm_move", "A", "movement.reachable_and_unoccupied")
        end
        add(actions, "cancel_selection", "B", "player_phase.range_idle")
    end

    return actions
end

-- The action for `intention`: the one pressable now (it has a key) when several are listed --
-- Weapon Select lists a select_weapon per enabled row, and only the current row's is keyed, so
-- the first would walk the cursor off the row a caller chose (INSPECT.menuTo) -- else the first.
function M.findAction(actions, intention)
    local first
    for _, candidate in ipairs(actions or {}) do
        if candidate.intention == intention then
            if candidate.key then return candidate end
            first = first or candidate
        end
    end
    return first
end

local function jsonString(value)
    return '"' .. tostring(value):gsub('[%z\1-\31\\"]', function(c)
        local escapes = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
            ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
        return escapes[c] or string.format("\\u%04x", string.byte(c))
    end) .. '"'
end

local function jsonEncode(value)
    local kind = type(value)
    if kind == "nil" then return "null" end
    if kind == "boolean" or kind == "number" then return tostring(value) end
    if kind ~= "table" then return jsonString(value) end
    local count, array = 0, true
    for key in pairs(value) do
        count = count + 1
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then array = false end
    end
    if array then
        for i = 1, count do if value[i] == nil then array = false break end end
    end
    local out = {}
    if array then
        for i = 1, count do out[#out + 1] = jsonEncode(value[i]) end
        return "[" .. table.concat(out, ",") .. "]"
    end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = tostring(key) end
    table.sort(keys)
    for _, key in ipairs(keys) do out[#out + 1] = jsonString(key) .. ":" .. jsonEncode(value[key]) end
    return "{" .. table.concat(out, ",") .. "}"
end

-- Deterministic (sorted-key) JSON. The trace format and the #236 inspector snapshot are
-- the same wire format, so they share one encoder -- two would drift.
M.encode = jsonEncode

-- gPlaySt's faction byte: 0 player, 0x40 green, 0x80 red (FACTION_ID_*, bmunit.h).
local FACTION_PLAYER = 0

--- Is FE8 doing work a waiting driver can only sit through?
---
--- awaitControllerState's budget measures NOTHING HAPPENING, not wall clock, so whatever
--- counts as the engine working must be exempt from it. Three things do:
---
---   * the event engine -- a wait for the map to become playable spans whole cutscenes,
---     and the ch01 opening outran a 300-frame budget (#232);
---   * a phase the player does not control -- the driver cannot act during it and the
---     engine is stepping units through it. clear_ch02's turn 1 spends ~2100 frames on
---     seven raiders with map-animation battles, and counting that as a stall logged a
---     controller fault on a chapter the scenario went on to rout (#335);
---   * a live battle, which outlives its phase byte at the boundary.
---
--- This is not a licence to hang: awaitControllerState's STALL_CEILING still bounds the
--- total, so an engine genuinely wedged in any of these states fails closed with a trace.
function M.engineIsWorking(observation)
    if not observation then return false end
    local procs = observation.procs
    if procs and (procs.std_event or procs.battle) then return true end
    local world = observation.world
    if world and world.faction and world.faction ~= FACTION_PLAYER then return true end
    return false
end

-- What a failed target step says (harness INSPECT.stepTarget; the act's crash record carries it):
-- the target wanted (`targetTile` an obstacle's tile, else unit `targetId`) and where the
-- selector stands (`at`, its live target, or nil for none).
function M.targetNotOffered(targetId, targetTile, at)
    local want = targetTile and string.format("the tile (%d,%d)", targetTile.x, targetTile.y)
        or string.format("unit 0x%02X", targetId or 0)
    return string.format("the selector never offered %s; it stands on %s", want,
        at and string.format("(%d,%d) uid 0x%02X", at.x or -1, at.y or -1, at.uid or 0) or "no target")
end

-- What a wait answers on its own (harness INSPECT.answerWait), or nil when the caller yields:
-- a dialogue box is always pressed through; the full-bag chooser only when the bot installed
-- one (`o.fullBag`); a yes/no question only inside a Talk act (`o.talk`). A talk can ask: the
-- paid recruit (common-events.h EventScr_9EEB00, vanilla E_14's Eirika and Rennac, charIds
-- 0x01 and 0x1C) asks once the party holds the price, and Yes pays it and recruits the unit,
-- so a talk the bot chose is answered Yes. With no answer the wait timed out and the run
-- crashed (#679).
function M.waitAnswer(state, o)
    o = o or {}
    if state == "dialogue_wait" then return "advance_dialogue" end
    if state == "send_to_convoy" and o.fullBag then return "full_bag" end
    if state == "yes_no_choice" and o.talk then return "answer_yes" end
    return nil
end

--- Whether the tail of a unit's action is over, read from one observation after its command
--- menu closed. The game checks AREA events when an action ends, Wait included, and the
--- event runs after the menu is gone: vanilla Ch15's hidden treasure (ch15a-eventinfo.h AREA
--- 0,0-2,2, EventScr_GiveTreasureToLuckyDog) gives an item there, and a full bag opens the
--- send-to-convoy chooser on top of it (ch15diag2 turn 12 crashed on the next act's move).
--- "No event running" alone is not the end: the event engine may start a frame after the
--- menu closed. The tail is over once the map is the player's to command again, or once the
--- phase has left the player (the last unit's action ends it).
function M.actionTailOver(observation)
    if not observation then return false end
    local world = observation.world
    if world and world.faction and world.faction ~= FACTION_PLAYER then return true end
    local procs = observation.procs or {}
    if procs.std_event or procs.battle then return false end
    return M.classify(observation) == "player_map_idle"
end

function M.formatTrace(record)
    return jsonEncode({
        event = "transition",
        state = record.state,
        legal = record.legal,
        action = record.intention,
        input = record.input,
        expected = record.expected,
        result = record.result,
        before = record.before,
        after = record.after,
    })
end

M.MENU_ATTACK = MENU_ATTACK
M.MENU_WEAPON_FIRST = MENU_WEAPON_FIRST
M.MENU_SEIZE = MENU_SEIZE
M.MENU_BALLISTA_ATTACK = MENU_BALLISTA_ATTACK
M.MENU_TALK = MENU_TALK
M.MENU_VISIT = MENU_VISIT
M.MENU_ARENA = MENU_ARENA
M.MENU_ARMORY = MENU_ARMORY
M.MENU_VENDOR = MENU_VENDOR
M.MENU_WAIT = MENU_WAIT
M.MENU_STATUS = MENU_STATUS
M.MENU_END_PHASE = MENU_END_PHASE

-- Whether the chapter that began as `start` has been won. The game's usual win moves the chapter
-- index on (a next chapter is set); the last chapter's does not: its boss's DefeatBoss script
-- ends in MNC4, which sets no next chapter, `save_menu_type = 3` and GAME_ACTION_PLAYED_THROUGH
-- (eventscr.c EVSUBCMD_MNC4) and hands the game to the post-chapter save menu (gamecontrol.c,
-- label 16), so `finished` is the other way a chapter is won (#696). The one owner of the rule:
-- harness.lua supplies the reads (`reads`, injectable so a test stubs them).
-- A skirmish sets no next chapter either: its end (EventScr_SkirmishCommonEnd, eventinfo.c
-- CallEndEvent) hands the game back to the world map on the same chapter index, so `back` (the
-- world map is up again after a skirmish that began as `start`; reads.skirmishBack) is the third.
function M.won(start, now, finished, back)
    return now ~= start or finished == true or back == true
end

-- gPlaySt +0x4A: `u8 unk4A_1:1; u8 save_menu_type:3; u8 tutorial_exec_type:4` (types.h struct
-- PlaySt; offset checked by compiling the struct, 0x4C bytes, config at 0x40, unk48 at 0x48).
-- GBA bitfields fill from the low bit, so the type is bits 1-3.
M.SAVE_MENU_TYPE_OFFSET = 0x4A
M.SAVE_MENU_PLAYED_THROUGH = 3
function M.saveMenuType(byte)
    return (byte // 2) % 8
end

-- The game is finished: the post-chapter save menu is up AND it was entered by MNC4. The menu
-- proc alone is not the end: gProcScr_SaveMenuPostChapter is also the prep screen's Save
-- (prep_sallycursor.c StartPrepSaveScreen, type 2 or 4, on the chapter's own index), the
-- world-map and between-chapter saves, and a debug command (bmmenu.c, bmdebug.c). Only MNC4
-- sets type 3 (eventscr.c: MNCH 1, MNC2 2, worldmap_main.c 1, prep 2/4, bmdebug 2).
function M.gameFinished(menuUp, menuByte)
    return menuUp == true and M.saveMenuType(menuByte) == M.SAVE_MENU_PLAYED_THROUGH
end

-- reads = { chapter = fn() -> the chapter index, menuUp = fn() -> bool, menuByte = fn() -> u8 }
function M.readFinished(reads)
    if not reads.menuUp() then return false end
    return M.gameFinished(true, reads.menuByte())
end

function M.chapterWon(start, reads)
    return M.won(start, reads.chapter(), M.readFinished(reads),
                 reads.skirmishBack and reads.skirmishBack(start) or false)
end

-- The chapter a run starts in. A finished game on the first sample would read as won from the
-- first call, so it is loud, not a silent win.
function M.sampleStart(reads)
    if M.readFinished(reads) then
        error("the game is already finished (the played-through save menu is up) where a "
            .. "chapter's start is sampled; the run would read as won at once", 0)
    end
    return reads.chapter()
end

return M
