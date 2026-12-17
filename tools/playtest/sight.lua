-- sight.lua -- what the bot SEES, read from the game itself (#510 step 9, PR D).
--
-- bot.lua decides from a `sight` table and re-creates nothing; this file builds that table
-- from the running ROM. Every answer is computed by FE8's own code, run as the game runs it --
-- never a rule written here (Nicolas, 2026-10-26: "we need not reinvent vanilla AI behavior,
-- it's all there"; ADR 0369).
--
-- HOW THE GAME'S CODE IS RUN. Sight.machine(cpu) is a sandbox: it saves the emulator's state,
-- points the CPU at a game function (args in r0-r3 and on the stack, IRQs masked, lr at a
-- return loop it writes into scratch RAM, which halts in the BIOS: ADR 0380), lets the emulator
-- run frames until the call is back in that loop, reads what the caller asks for, and loads the
-- state back -- registers, RAM and RNG exactly as they were. It never single-steps: a call
-- long enough to cross the end of a frame (ch01's danger zone) deadlocks mGBA's emu:step()
-- inside its frame callback, so the call runs as ordinary emulation, between frames. The
-- forecast WINDOW cannot answer the enemy phase: FE8 zeroes the weapon of a target outside its
-- range (SetBattleUnitWeapon, BattleInitTargetCanCounter), so it never shows an enemy's strike
-- on a tile it is not beside.
--
-- WHEN A JUDGED PHASE DISAGREES WITH THE BOARD ONE ACT LATER, SUSPECT THIS FILE BEFORE THE
-- PLANNER. Nested sandboxes undo only api.write*; a game call that writes a unit struct (an
-- equip reorders the bag) needs api.keep16 first, or one judged plan leaks into the next (#554:
-- found in one instrumented run that logged every enemy decision and the target's bag). The
-- AI's own decision is one: it advances the unit's scripts (M.keepAi, #510). The map refresh
-- is another: it rewrites each red's fog bits, and the unit, hidden and fog maps, for where
-- our units stand (M.refresh, M.keepMaps, #510, #681).
-- And a ballista's rider that decides to strike with its own weapon steps off it (M.keepRide).
-- PT_LEAKGUARD=1 (run.sh) logs every word of a unit struct a nested sandbox leaves changed,
-- puts it back and plays on; the run fails at its end, listing them all (M.leaks; botrun's
-- `leaks`): run one after changing what a sandbox calls.
-- A game-backed read gets its unit test (test_sight.lua) through a pure helper beside it:
-- M.loots, M.opensChests, M.closingsKey, M.sackedTerrain, M.waveCloses, M.keepAi, M.refresh,
-- M.keepMaps, M.keepRide, M.aiPhaseStart, M.phaseStarted, M.phaseKey, M.decisionCalls,
-- M.battleWord, M.phaseWays, M.watched.
--
-- ── Sight.new(api) -> sight (bot.lua's contract) ────────────────────────────────────────────
-- api: { mem = { u8, s8, u16, s16, u32 }, write8, write16, write32, SYM, cpu (Sight.machine's),
--        Board (board.lua's bound reader, Board.bind: itemRange(item), staffRange(item),
--        distance(ax, ay, bx, by)),
--        map = function() -> w, h, chapter = function() -> index,
--        turn = function() -> n, board = Board.read }
-- ONE sight per run. Its answers about the board are kept until refresh(), which the caller
-- calls whenever the board may have changed (after every action, at every phase); the chapter's
-- goal and Seize tile are read once.
--   refresh()                drop every board answer; recount the objective's turns left.
--   watch(fn | nil)          fn() is asked before every game call from now on, and what it
--                            raises ends the read (M.watched; botrun's decision budget).
--   newPhase()               refresh(), and a fresh `cache` for the phase: an AI a turn event
--                            rewrote between phases is in no cache key.
--   remember(enemies)        a retry's memory (ADR 0399): enemies = { { id, charId, classId, arrival } }, every
--                            red unit earlier attempts at this start showed on screen (nil or
--                            {} on attempt 1). From then on a remembered unit counts as seen
--                            wherever the fog alone would hide it: danger, threat, keySources,
--                            closings' looters and both judged phases (M.playsAsSeen).
--   knows(u)                 whether red unit `u` is one remember() named (Board.memoryKey: a unit
--                            on the field at the start by its slot, character and class; an
--                            arrival by its character, class and arrival turn, ADR 0449, for
--                            it can take a slot another unit died out of).
--   arrived(list)            botrun's stamps: { { id, charId, classId, turn } }, the turn each
--                            red unit arrived on (0: there at the start), what knows() reads
--   sighted(units)           botrun's every board: the red units it shows out of the fog, each
--                            one's tile kept as where this attempt last saw it (#713, ADR 0455)
--   ghostOf(u) -> {x, y}|nil a ghost (M.ghostOf): red unit `u` in fog now, seen earlier this
--                            attempt and not remembered by a retry, played from its last-seen
--                            tile in the danger maps and both judged phases -- what a player
--                            knows of it. nil when another unit holds that tile.
--   plays(u)                 whether a fogged red plays as seen: knows(u), a ghost placed
--                            in the sandbox open now (placeGhosts), or one in sight on the
--                            board as read, which a staged plan's refresh put in fog (#739)
--   danger(x, y)             gBmMapRange after GenerateDangerZoneRange(FALSE), fog and roofs as
--                            the game shows them, the tile of every red that plays
--                            (plays(u)) lifted out of the fog for the call: 0 when no enemy
--                            reaches (x, y), else its
--                            COVERAGE -- GenerateUnitCompleteAttackRange adds 1 for every tile
--                            an enemy could strike it from, so it is not an enemy count.
--   threat(e) -> function(x, y) -> coverage: GenerateDangerZoneRange itself, every other enemy
--                            marked US_UNDER_A_ROOF for the call -- the one state its loop skips
--                            a unit for and nothing else reads -- so it walks `e` alone while
--                            the others stay valid units: they block it on gBmMapUnit and a
--                            Magic Seal still seals (GenerateMagicSealMap). Fog: the game's,
--                            a remembered unit's tile lifted as danger's.
--   reach(unit, friends)     tiles with gBmMapMovement < 120 after GenerateUnitMovementMap,
--                            less those another unit stands on (gBmMapUnit). Either faction.
--   cantoTiles(unit, act)    where a Canto unit may move on to after `act` (TryMakeCantoUnit,
--                            GenerateUnitMovementMapExt from the act's tile); empty for any
--                            other. See s.cantoTiles.
--   weapons(unit)            the weapons the Attack command's Weapon Select lists, in item
--                            order: per item CanUnitUseWeaponNow allows (AttackCommandUsability's
--                            loop), { slot, min, max } with GetItemMinRange/GetItemMaxRange's
--                            reach. Board.weaponFor says which of them strikes a tile.
--   canSeize(unit)           the game's CanUnitSeize (bmdifficulty.c), the Seize command's check.
--   attack(u, e, x, y, slot) our unit from (x, y) on enemy `e` where it stands, with the weapon in
--                            item `slot` (nil = the first of weapons(u) that reaches), as the forecast
--                            window shows it (BattleGenerateSimulation +
--                            InitBattleForecastBattleStats): hit, dmg, crit, hits; `e`'s
--                            counter* (counterHit, counterDmg, counterCrit, counterHits) and
--                            `counters` (false, counter* 0, when it cannot answer) -- all for
--                            the logs. What it does is played (ADR 0377): the simulation run
--                            once per way its rolls can go, each BattleRoll1RN/2RN caught and
--                            forced (cpu.breakpoint): dealt / counterDist = { [HP lost] = p }
--                            for `e` / our unit, kill / die = the chance it kills `e` / our unit,
--                            killsTarget = the plain simulation (every hit lands, nothing
--                            procs) leaves `e` at 0. nil when (x, y) is out of our range.
--   strike(u, e, x, y, slot, from)  `e`'s own strike on `u` standing on (x, y), on its phase: the
--                            enemy phase's per-unit step (cp_decide.c CpDecide_Main: the maps
--                            rebuilt, AiUpdateNoMoveFlag, the combat weight table,
--                            AiInitDangerMap, AiClearDecision), then AiDecideMain itself -- the
--                            unit's own AI scripts, STAY, ballista and thief branches included
--                            -- with every other target hidden for the decision, so it can only
--                            choose `u`. Its decision is simulated and
--                            played as attack()'s: takenHit, takenDmg, takenCrit, takenHits
--                            (the window's), takenSlot, takenTile, takenDist (what it takes off
--                            `u`), counterDist (what `u`'s counter takes off `e`). All 0 (slot/
--                            tile nil, takenDist nothing) when the AI does not strike `u` there.
--                            `from` ({ x, y }, optional): `e` is first stood there, in the
--                            sandbox only -- the strike an unseen red would make from a tile
--                            it may stand on (Bot.fogRead, ADR 0529).
--   batch(fn)                fn's reads in one save/load: one decision's worth of questions
--                            cost one state round trip, not one each.
--   fullInfo(fn)             batch(), the fog off (M.fullInfo): fn(board), the board read with
--                            no unit fogged. A diagnostic's (FR-019), in place of batch, never
--                            inside a sandbox; nothing it reads outlives the call.
--   changed(change, fn)      fn() on the board a plan leaves: each door opened and wall broken
--                            in change.opened ({ ["x,y"] = true }) and each enemy killed in
--                            change.gone ({ [id] = true }) applied as enemyPhase applies them
--                            (M.openMap, M.takeOff), in one sandbox; the board's answers read
--                            inside are dropped after it (M.changed). The planner's re-listing
--                            (#661, #670).
--   enemyPhase(plan)        the enemy phase the AI would play against a planned board, in
--                            one batch. plan = { blues = { { unit, x, y, hp } }, waits = { { unit, x, y, order } }, gone =
--                            { [enemy id] = true } }: our units stand where the plan leaves
--                            them with its HP (plan.waits, optional: the units the plan acts, each at
--                            its end tile in act order `order`, a unit its counter killed
--                            among them; the AI changes the Misc events make at those waits are
--                            played first, M.areaWake; the result's .areaPositional and
--                            .areaTruncated count what its scripts left unread), the gone are off the map, plan.opened =
--                            { ["x,y"] = true } the doors it opens and walls it breaks, each
--                            map change applied (M.openMap), the game builds its
--                            own turn order (BuildAiUnitList, SortAiUnitList), and each enemy
--                            in it the player can see or plays() makes its own decision (the setup
--                            strike() uses, every target open). A strike moves the enemy to
--                            its tile and leaves the target at its likeliest HP
--                            (M.strikeLeft) before the next decides. plan.reds =
--                            { [enemy id] = hp } (optional): the HP the plan leaves an enemy.
--                            Where the target's counter may kill the striker (its played chance,
--                            `felled`), the rest of the phase is played both ways, the
--                            striker's tile freed in the second
--                            (ch02: a Brigand Marty killed let the next one in), while the
--                            rarer way is at least M.SPLIT_FLOOR of the phase (M.phaseWays).
--                            -> { { enemy, target, taken* as strike(), counterDist, felled,
--                            strikerHp, targetHp } }: the likeliest
--                            outcome's strikes, with .outcomes = { { p, strikes } } (p sums
--                            to 1) for every way the phase went, and .unsplit = the
--                            uncertain counter kills below the floor, played one way.
--                            plan.joined = { [recruit id] = true } (optional, a subset of
--                            gone): the recruits the plan Talks over, blue on their tiles
--                            (M.joinUs); .joined = { [recruit id] = its blue id }, the id
--                            the strikes on it carry; .unjoined = the recruits no blue slot was
--                            free for (taken off, no death read).
--   nextPhase(plan, reply, safe)  the enemy phase AFTER the next (the planner's lookahead,
--                            FR-017), our units holding between, or with `reply` playing
--                            armyReply's turn (`safe`'s units making no kill there): plan as
--                            enemyPhase's; the next phase
--                            played along its expected way, every enemy moving, then the turn
--                            advanced, the fog refreshed and the second played as enemyPhase
--                            plays one. -> as enemyPhase, plus .hp (each blue and green unit's
--                            HP when it begins, 0 if dead) and .moved. See s.nextPhase.
--   objective                { kind, tile, turnsLeft, boss, gameOver } -- see objective();
--                            boss = where a boss's death ends the chapter (a Defeat Boss goal, or
--                            a Misc DefeatBoss event beside another goal), the charId whose death
--                            quote raises EVFLAG_DEFEAT_BOSS (GetDefeatTalkEntry), read at the start;
--                            gameOver = the charIds, on any side, whose death sets
--                            EVFLAG_GAMEOVER (SetPidDefeatedFlag: a lord's), read at the start,
--                            a unit that arrives later too (M.endings).
--   march(unit, goal)       dist[y][x] = the movement cost from `goal` to (x, y), FE8's
--                            GenerateExtendedMovementMap with `unit`'s own costs (its march
--                            distance); nil = unreached.
--   fieldUnit()              the first deployed unit that can Seize, else the first deployed.
--   terrain(x, y)            gBmMapTerrain[y][x].
--   redCount()               CountRedUnits: every red not dead (a Rout's count).
--   unseen()                 every tile the fog hides now: gBmMapFog 0 there, which
--                            RefreshEntityBmMaps never leaves without fog (bmmap.c). An enemy
--                            in fog is the game's US_BIT9 (board.lua), no target.
--   fogChapter()             whether the chapter has fog (gPlaySt.chapterVisionRange > 0).
--   staves(u)                the staves `u` can heal with, { slot (0-based), amount, exp,
--                            range (its reach: Board.staffRange, Physic's Mag/2) }:
--                            one of M.HEAL_STAVES that CanUnitUseStaff allows.
--   canTalk(u, t)            the Talk command's own pair check, CheckForCharacterEvents (what
--                            MakeTalkTargetList adds a neighbour by).
--   offers(u, tiles, act, target)  of `tiles`, those where `u` standing there gets the unit
--                            menu's own command for `act` (MENU_CHECK: TalkCommandUsability,
--                            DoorCommandUsability, ...) enabled, its target list holding
--                            `target` (a unit for Talk, a door's tile for Door), in one sandbox.
--   opens(u, terrain)        `u` holds what opens that terrain (TERRAIN_DOOR, TERRAIN_CHEST_FULL):
--                            GetUnitKeyItemSlotForTerrain, a key or a thief's lockpick.
--   convoyKey(u, terrain)    the convoy's first item that opens `terrain` (a door's by default) for
--                            `u`, { id, uses }; nil with a full bag or none (what Supply's Take
--                            hands).
--   opensChest(u)            opens() for a chest (#699: a chest key is the convoy's to give).
--   isChestLock(terrain)     whether a locked() terrain is a chest's (a door's is the other).
--   opensDoor(u), holdsKey(u)  opens() for a door; for a door or a chest (what a keys claim
--                            hunts: an enemy carrying a key, or a thief's lockpick).
--   locked(u, x, y)          the terrain at (x, y) when it is a door or a full chest `u` holds
--                            nothing to open (opens()), else nil.
--   keySources(u, terrain)   the enemies whose fall gives `u` what opens `terrain`: red (a
--                            green ally is never struck, ADR 0384), on the field, seen (no US_BIT9) or knows(), marked US_DROP_ITEM -- the game gives
--                            a downed unit's last item to the blue unit that downs it
--                            (bmmind.c, GetUnitLastItem) -- and `u` holding that item passes
--                            GetUnitKeyItemSlotForTerrain (a lockpick only for a thief).
--   bagKey(u, m, terrain)    the first { id, uses, slot } in teammate `m`'s bag that opens `terrain`
--                            for `u` (GetUnitKeyItemSlotForTerrain, as u): what a Trade hands u.
--   bagFacts(u, new)         { held, new }: the game's facts of u's bag and of item `new` (the
--                            harness's unitItemFacts, outer.itemFacts) that Bot.fullBag weighs;
--                            nil with no such read.
--   explorable()             the villages and chests still open now: { x, y, kind =
--                            "visit"|"chest", house (a Visit whose entry has flag 0) } per tile whose Visit or Chest command (read with
--                            the Seize tile) GetAvailableTileEventCommand still returns -- a
--                            visited, pillaged or opened tile's flag drops it -- and, for a
--                            village, whose Visit VisitCommandUsability still shows one of our
--                            units standing there (a razed one keeps its command). Read once per
--                            board. A tile whose event only opens later in the chapter is not
--                            in the start list, so it is never offered.
--   canExplore(u, x, y, kind) the unit menu's own check with `u` standing on (x, y) as the
--                            active unit: VisitCommandUsability (not a Phantom, not Silenced)
--                            or ChestCommandUsability (a key or lockpick, CanUnitUseChestKeyItem)
--                            returns MENU_ENABLED.
--   legal(a, u) -> why|nil   whether the game still offers act `a` (the bot's act table) to
--                            `u`, the unit's live record, moving to a.move: its movement map
--                            reaches the tile (reach), and the unit menu's own check passes with
--                            it standing there as the active unit -- the Attack target list of
--                            a weapon CanUnitUseWeaponNow allows (MakeTargetListForWeapon: the
--                            unit or the wall still standing), heals() for a staff, CanUnitUseItem
--                            for an item, and Talk/Door/Visit/Chest/Seize's *Usability with
--                            Talk's target in its list; a Trade's (ItemSubMenu_IsTradeAvailable)
--                            with its target listed and the items it names still in the bags.
--                            nil = legal, else why not. A kept plan
--                            plays its next act on this word, not its own (Planner.surprise).
--   strikeWall(u, o, x, y)   `u`'s strike from (x, y) on the wall o = { x, y, hp }, as the
--                            Attack menu forecasts it (InitObstacleBattleUnit, then
--                            BattleGenerateSimulation): { dealt, wear, wearSlot, wearAt }
--                            (M.strikeWallIn). A wall is always hit and never crit
--                            (ComputeBattleObstacleStats).
--   doors()                  the door tiles still closed: a tile whose command is Door
--                            (read with the Seize tile) and whose terrain is still a door.
--   mapChange(x, y)          the tiles opening the door or breaking the wall at (x, y) opens:
--                            its map change's drawn tiles fieldUnit() can walk, { x, y, tile,
--                            terrain, cost } (M.mapChangeTiles); nil when no change covers it.
--                            Kept for the run.
--   heals(u, x, y, hurt)     what `u` could heal standing on (x, y): per staff in staves(u)
--                            that CanUnitUseItem allows there -- which builds vanilla's own heal
--                            target list -- { slot, amount = GetUnitItemHealAmount, targets =
--                            { unit index bytes } }. `hurt` (optional, units): allies read as
--                            one HP short, for a heal the planner means to follow a blow.
--   maxHps(units)            sets each unit's `maxhp` to GetUnitMaxHp (maxHP + the equipped
--                            weapon's HP bonus), the cap AddUnitHp holds a heal to.
--   terrainHeal(u)           the HP the tile `u` stands on heals it at the start of its own
--                            faction's phase, as MakeTerrainHealTargetList reads it
--                            (bmtarget.c): GetTerrainHealAmount(terrain) * GetUnitMaxHp(u) / 100,
--                            truncated toward zero as C does (a fort 20%, a gate or throne 10%);
--                            0 off a heal tile, and for a unit the game skips
--                            (Board.terrainHealSkips). The raw amount: AddUnitHp's clamp to max
--                            HP (Board.addHp) is the caller's. The phases enemyPhase and
--                            nextPhase play heal every red this way as each begins (healFaction).
--   mends(u)                 the items that heal `u` itself (a Vulnerary, an Elixir): not a staff
--                            (IA_STAFF), GetUnitItemHealAmount > 0, CanUnitUseItem (its HP is
--                            short) -- { { slot, amount, uses } }, one per item kind, the one
--                            with the fewest uses left (M.mends); {} when none.
--   salve(u)                 the most HP one such item of `u`'s heals, whatever its HP, and
--                            the uses its holder has of that amount: { amount, uses }, or nil
--                            when it holds none (the planner's wear, ADR 0421, 0495): mends()
--                            offers none at full HP.
--   trapAt(x, y)             the hit the damaging traps due at the end of this turn (fire, gas,
--                            arrow: M.trapsDue) deal a unit standing on (x, y): { dmg, poison }
--                            (M.trapMap), nil off them. The game fires them after the reds' and
--                            greens' phases, so a unit the plan leaves there takes them before
--                            it can move. trapStrike(state, hp, x, y): the HP the tick leaves
--                            it (nil: spared; M.trapStrike, the one rule); trapBlows(hit): its
--                            blows as the planner reads them.
--   obstacles()              every obstacle the Attack command can strike, as
--                            TryAddTrapsToTargetList (bmtarget.c) lists them from the trap pool:
--                            a TRAP_OBSTACLE's damaged wall at its tile, or the tile below where
--                            two are stacked (InitMapObstacles traps the top one only), or its
--                            snag. { x, y, hp, trap } -- hp = the trap's `extra`, trap = its
--                            tile ("x,y"): a two-tile wall's tiles share it, and its HP.
--   nextTurnEvent(turn)      the first later turn at which a turn event the game would fire is
--                            not already firing now (SearchAvailableEvent over the chapter's
--                            turnBasedEvents, the turn and phase set to each), or nil.
--   scriptedUnits()          the units the chapter's turn events load and remove, read once off
--                            their script bytes (#724): { arrivals = { { charId, x, y, turn,
--                            boardTurn } }, removals = { [charId] = boardTurn } }.
--   arrivalsDue()            first, second: the scripted red arrivals (arrivalUnits') that act in
--                            the next enemy phase and in the one after it, none in a fog chapter
--                            (M.arrivalsDue, ADR 0525). enemyPhase and nextPhase stand them in.
--   cache                    {} for ONE player phase (bot.lua keeps attacks and strikes there).
--   demands()                what the map asks of a team (M.demandsOf), at the prep screen:
--                            the board's red units and the chapter's tile commands (read once,
--                            with the Seize tile), fog from gPlaySt.chapterVisionRange, and a
--                            `talk` demand per recruit a unit brings over for free (M.freeTalks).
--   answer(u, d) -> answered, strength: how `u` answers demand `d`, by the game's own checks.
--                            enemy: attack() on d.rep from r.max away (N, E, S, W, the first on
--                            the map), answered when it kills in one round and outlives the
--                            counter (M.answerOf); strength = its expected damage that round.
--                            chests/doors: GetUnitKeyItemSlotForTerrain finds a key or lockpick
--                            (ChestCommandUsability, DoorCommandUsability). fog: GetUnitFogViewRange
--                            sees past the chapter's range (a thief, a torch). sustain: a
--                            staff it heals with (staves()). village: it reaches the tile, from
--                            fieldUnit()'s tile, in no more turns than the fastest red unit
--                            from its own (GenerateExtendedMovementMap on each one's costs,
--                            turns = cost / UNIT_MOV rounded up).
-- Sight.seed(api, s)         InitRN(s): the game's own seeding, written into gRNSeeds.
-- Sight.dice(api)            the three u16 words at gRNSeeds, as { s0, s1, s2 } (the one reader).
-- Sight.advance(api, n)      n draws of the game's own NextRN taken from gRNSeeds and written
--                            back (no new seed: the stream moves along, never restarts).

local M = {}

M.calls = {}                 -- game calls made, by function address (the run's cost record)
M.FRAME_BUDGET = 600         -- frames one call may run; a full map's danger zone takes a few
M.MOVE_LIMIT = 120           -- include/bmmap.h: a movement-map cost at or above it is unreachable
M.UNREACHED = 0xFF           -- GenerateMovementMap fills its map with -1 before it floods
M.ISLOT_AUTO = -1            -- include/bmbattle.h BU_ISLOT_AUTO
M.TILE_COMMAND_SEIZE = 0x11  -- include/eventinfo.h
M.TILE_COMMAND_VISIT, M.TILE_COMMAND_DOOR, M.TILE_COMMAND_CHEST = 0x10, 0x12, 0x14
M.TERRAIN_DOOR, M.TERRAIN_CHEST_FULL = 0x1E, 0x21   -- include/constants/terrains.h
M.TERRAIN_VILLAGE_CLOSED, M.TERRAIN_CHEST_EMPTY = 0x04, 0x20
-- The terrain a demand kind (api.needs' `doors`, `chests`) opens: the one owner of kind -> lock.
M.LOCK_TERRAIN = { doors = M.TERRAIN_DOOR, chests = M.TERRAIN_CHEST_FULL }
-- the tile command that offers each lock demand kind: with LOCK_TERRAIN, the one owner of
-- command -> kind -> terrain (demandsOf, lockNeeded, isChestLock, locked)
M.LOCK_KIND = { [M.TILE_COMMAND_CHEST] = "chests", [M.TILE_COMMAND_DOOR] = "doors" }
M.ITEM_BOOSTER_SKL = 0x5D    -- include/constants/items.h: ADR 0379's line, the first booster
M.MENU_ENABLED = 1           -- include/uimenu.h
M.BMST_TAKEN_ACTION = 0x3D    -- include/types.h struct BmSt +3D taken_action
M.MENU_NOTSHOWN = 3
M.FACTION_MASK = 0xC0        -- include/bmunit.h: a unit index's faction bits (blue 0x00)
M.EVFLAG_WIN = 3             -- the same; the completion flag of a win event
M.EVFLAG_DEFEAT_BOSS = 2     -- include/constants/event-flags.h; DefeatTalkEnt +04 flag
M.EVFLAG_GAMEOVER = 101      -- the same; RunWaitEvents ends the game when it is set
M.DEFEAT_TALK_FLAG = 0x04
M.TERRAIN_WALL_DAMAGED, M.TERRAIN_SNAG = 0x1B, 0x33
-- TERRAIN_NONE: -1 (impassable) on every class's movement table (data_terrains.c)
M.TERRAIN_NONE = 0x00
-- The turns a red holding a goal's only way adds to it (s.turnsTo, #767): the least its
-- fall can take, the one player phase it is struck in. Not the kill's own odds: the planner
-- prices the strike and its risk.
M.BLOCKER_FALL = 1

-- s.solidFor's set from `holders` (s.holders' { { id, x, y } }): every holder but one on `tile`
-- (a boss on the throne is the goal, not its way) and those `cleared` names. nil when none is
-- left; `key` names the tiles, for costGrid's memo. Pure.
function M.solidFor(holders, tile, cleared)
    local tiles, keys = {}, {}
    for _, r in ipairs(holders) do
        if not (r.x == tile.x and r.y == tile.y) and not (cleared and cleared[r.id]) then
            tiles[#tiles + 1] = r
            keys[#keys + 1] = r.x .. "," .. r.y
        end
    end
    if #tiles == 0 then return nil end
    return { tiles = tiles, key = "#" .. table.concat(keys, ";") }
end

-- s.turnsTo's answer from its two costs: `cost` on the barred map (nil: unreached), `past` on
-- the free one (asked only when `cost` is nil and a holder bars it). A tile reached only past a
-- holder is that walk and M.BLOCKER_FALL more; nil when neither reaches it. Pure.
function M.walkTurns(cost, past, mov)
    if cost then return cost / mov end
    if not past then return nil end
    return past / mov + M.BLOCKER_FALL
end
-- bmtrick.h: struct Trap { u8 xPos, yPos, type, extra; s8 data[4] } in sTrapPool, ended by
-- TRAP_NONE; TRAP_OBSTACLE = walls and snags. A ballista's uses are its data[2]
-- (TRAP_EXTDATA_BLST_ITEMUSES), at +06.
M.TRAP_SIZE, M.TRAP_MAX, M.TRAP_OBSTACLE, M.TRAP_BLST_USES = 8, 64, 2, 6
-- The damaging traps (bmtrick.h): TRAP_FIRETILE 4, TRAP_GAS 5, TRAP_LIGHTARROW 7. Their
-- data[2] (+06) is the turn counter and data[3] (+07) the damage (TRAP_EXTDATA_TRAP_COUNTER,
-- TRAP_EXTDATA_TRAP_DAMAGE), both s8; a gas trap's `extra` (+03) is its facing (types.h:
-- LEFT 0, RIGHT 1, DOWN 2, UP 3).
M.TRAP_FIRETILE, M.TRAP_GAS, M.TRAP_LIGHTARROW = 4, 5, 7
M.TRAP_COUNTER, M.TRAP_DAMAGE = 6, 7
local FACING_STEP = { [0] = { -1, 0 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { 0, -1 } }
local function s8(v) return v >= 128 and v - 256 or v end

-- The damaging traps the game fires at the end of the coming turn, read off the trap pool.
-- bm.c BmMain_UpdateTraps runs gProcScr_UpdateTraps only when the phase that just ended is the
-- green one (the phase always runs, with no greens it is empty), so once a turn, after the reds'
-- phase and before the player's next: CountDownTraps takes 1 off every such trap's counter, and
-- GenerateTrapDamageTargets (bmtrick.c) hits the units of those left at 0; ResetCountedDownTraps
-- then sets the counter back to its interval. A trap fires on the coming tick while its counter
-- is 1. -> { { kind, x, y, facing, dmg } }
function M.trapsDue(mem, S)
    local out = {}
    for i = 0, M.TRAP_MAX - 1 do
        local t = S.sTrapPool + i * M.TRAP_SIZE
        local kind = mem.u8(t + 2)
        if kind == 0 then break end
        if (kind == M.TRAP_FIRETILE or kind == M.TRAP_GAS or kind == M.TRAP_LIGHTARROW)
                and s8(mem.u8(t + M.TRAP_COUNTER)) == 1 then
            out[#out + 1] = { kind = kind, x = mem.u8(t), y = mem.u8(t + 1), facing = mem.u8(t + 3),
                              dmg = s8(mem.u8(t + M.TRAP_DAMAGE)) }
        end
    end
    return out
end

-- The damage the due traps (M.trapsDue) do on each tile of a `w` x `h` map: "x,y" -> { dmg, poison },
-- whoever stands there. A fire tile hits its own tile (GenerateFireTileTrapTargets), a gas trap
-- the three tiles past it in its facing (GenerateGasTrapTargets), an arrow trap every tile of its
-- column (GenerateArrowTrapTargets). Each trap that reaches a unit is a hit of its own
-- (TrapDamageDisplay_Next: ApplyHazardHealing(-damage), not held at 1 HP), so they add up; a hit
-- of under 6 also leaves the unit poisoned (the same function's UNIT_STATUS_POISON), `poison`.
-- Pure.
function M.trapMap(due, w, h)
    local out = {}
    local function hit(x, y, dmg)
        if x < 0 or y < 0 or x >= w or y >= h then return end
        local k = x .. "," .. y
        local e = out[k] or { dmg = 0, poison = false }
        e.dmg, e.poison = e.dmg + dmg, e.poison or dmg < 6
        out[k] = e
    end
    for _, t in ipairs(due) do
        if t.kind == M.TRAP_FIRETILE then
            hit(t.x, t.y, t.dmg)
        elseif t.kind == M.TRAP_LIGHTARROW then
            for y = 0, h - 1 do hit(t.x, y, t.dmg) end
        else
            local step = FACING_STEP[t.facing]
            for n = 1, 3 do
                if step then hit(t.x + step[1] * n, t.y + step[2] * n, t.dmg) end
            end
        end
    end
    return out
end

-- The HP a unit (`state`: its +0C word, `hp`) is left on by a tile's trap hit (M.trapMap's entry),
-- or nil when the tick does not reach it: the one rule for the trap's kill, for the sandbox's
-- tick, the playout judge and the planner's blow alike. The tick's targets are the units on
-- gBmMapUnit (GenerateTrapDamageTargets), which RefreshUnitsOnBmMap fills for every faction
-- but a hidden unit (bmmap.c:535, :557, :592: US_HIDDEN, a rescued unit's too); a dead or
-- undeployed unit stands on no tile either (Board.terrainHealSkips). 0 is a death. Pure.
function M.trapStrike(Board, state, hp, hit)
    if not hit or hp <= 0 or (state & Board.US_HIDDEN) ~= 0 or Board.terrainHealSkips({ state = state }) then
        return nil
    end
    return math.max(0, hp - hit.dmg)
end

-- A hit's blows as the planner's distributions ({ [damage] = probability }, in the order the
-- game deals them): the trap's own damage, always landing; then, for a hit of under 6 that
-- leaves the unit poisoned, the player's phase start (bm.c:84-87: status decay, the terrain heal,
-- the poison): the tile's heal `heal` (held to `maxhp`), then the poison's 1 to 3
-- (bmtarget.c MakePoisonDamageTargetList: NextRN_N(3) + 1, no floor: a unit left on 3 HP or
-- less may die of it). Pure.
function M.trapBlows(hit, heal, maxhp)
    if not hit then return {} end
    local out = { { [hit.dmg] = 1 } }
    if hit.poison then
        if (heal or 0) > 0 then out[#out + 1] = { heal = heal, maxhp = maxhp } end
        out[#out + 1] = { [1] = 1 / 3, [2] = 1 / 3, [3] = 1 / 3 }
    end
    return out
end

-- The unit ids (blue below 0x40, green below 0x80, red from it: the game's id ranges) -> faction.
function M.factionOfId(id)
    return id < 0x40 and "blue" or id < 0x80 and "green" or "red"
end

-- bmunit.h: US_IN_BALLISTA, and ballistaIndex at 0x1C (its trap's index in sTrapPool; the
-- halfword's other byte is movBonus) and pMapSpriteHandle at 0x3C, what M.keepRide keeps
M.US_IN_BALLISTA, M.UNIT_BALLISTA, M.UNIT_SPRITE = 1 << 11, 0x1C, 0x3C
-- whether a unit state word (+0C) is a ballista's rider's
function M.riding(state) return ((state or 0) & M.US_IN_BALLISTA) ~= 0 end
-- include/cp_script.h: struct AiScr is 0x10 bytes, `cmd` at +00; AI_CMD_PILLAGE runs
-- AiScriptCmd_10_DoLooting, and a script loops back with AI_CMD_GOTO.
M.AI_SCR_SIZE, M.AI_CMD_PILLAGE, M.AI_CMD_GOTO, M.AI_SCR_MAX = 0x10, 0x10, 0x03, 32
-- include/constants/items.h; include/bmunit.h CA_STEAL, CA_BALLISTAE
M.ITEM_CHESTKEY, M.ITEM_LOCKPICK, M.CA_STEAL, M.CA_BALLISTAE = 0x69, 0x6B, 0x04, 1 << 7
M.ITEM_GOLD = 0x77   -- include/constants/items.h: a chest of gold puts nothing in the bag
-- The staves the game heals one ally with: bmitemuse.c DoItemUse sends Heal, Mend and Recover
-- (0x4B-0x4D) and Physic (0x4E) to DoUseHealStaff, gSelectInfo_Heal's target selection, the one
-- the harness plays. GetUnitItemHealAmount (bmitem.c) is no test of it: it adds its holder's
-- power for ANY staff (IA_STAFF), so a Barrier read as a heal and its use opened
-- gSelectInfo_Barrier (vanilla E_16, campaign 4006, turn 5: a crash). Fortify heals in
-- an area with no target selection (SetStaffUseAction): not one of them.
M.HEAL_STAVES = { [0x4B] = true, [0x4C] = true, [0x4D] = true, [0x4E] = true }
-- include/bmunit.h CA_DANCE / CA_PLAY (CA_REFRESHER): the class commands that refresh an adjacent
-- ally who has acted (bmmenu.c DanceCommandUsability, PlayCommandUsability)
M.CA_DANCE, M.CA_REFRESHER = 1 << 4, (1 << 4) | (1 << 5)
-- Whether the army's reply may strike a red `d` tiles from the striker's tile: one standing in
-- fog (`fogged`, its US_BIT9) only from within the striker's fog view range `view`
-- (GetUnitFogViewRange): bmtarget.c lists no unit on a fogged tile, and the striker's own
-- vision is what lifts it (ADR 0507). Pure.
function M.replyStrikable(fogged, d, view) return not fogged or d <= view end
-- The acts that hand a Canto unit its second move: any but Wait, Combat or Staff
-- (TryMakeCantoUnit's switch) of those the bot plays and drives one through (harness
-- awaitActed's `canto`).
M.CANTO_ACTS = { rescue = true, drop = true, visit = true, chest = true, talk = true }

-- What act `a` of unit `uid` leaves carried, in stageCarry's shape (the planner's st.carry):
-- a Rescue's target carried by `uid`, a Drop's set on its tile; nil for any other act.
function M.carryOf(a, uid)
    if a.act == "rescue" then return { [a.targetId] = { by = uid } } end
    if a.act == "drop" then return { [a.targetId] = { x = a.dropAt.x, y = a.dropAt.y } } end
    return nil
end
M.CLOSE_HORIZON = 8   -- enemy phases closings() plays forward
-- turns s.scriptedUnits() reads the turn events of: a turn an event can name runs to
-- M.LAST_EVENT_TURN (a byte); the scan stops at 30: the latest start turn any vanilla turn event names is
-- 19 (grep of src/events/*eventinfo.h TurnEvent*, 255 = open-ended end excluded), and each turn
-- costs three game calls. A turn event starting later than the horizon is not read
M.SCRIPT_HORIZON = 30
-- include/types.h goal window types, chapter data +0x8C (goalWindowDataType); +0x8D is
-- goalWindowEndTurnNumber, whose LAST turn the game's own goal window shows as End - 1
-- (player_interface.c), so the turns left on turn T are End - T.
M.GOALS = { [0] = "seize", [1] = "rout", [2] = "survive", [3] = "boss", [4] = "special" }
M.CHAPTER_GOAL, M.CHAPTER_GOAL_TURN = 0x8C, 0x8D
M.BATTLEMAP_KIND_SKIRMISH = 2   -- include/types.h, GetBattleMapKind's answer for a skirmish
-- The Tower of Valni's floors (constants/chapters.h CHAPTER_T_01..T_08), its world-map node
-- (NODE_TOWER_OF_VALNI, a dungeon node: worldmap_node_data.c). A floor's win asks "Proceed to
-- next floor?" (events_script_utils.c EventScr_FloorClearInTower, MSG_8FD). Every floor is a
-- rout (src/events/tower*-eventinfo.h: EVFLAG_DEFEAT_ALL), its chapter data aside.
-- GetBattleMapKind is not read for it: on a tower floor its answer turns on the node's cleared
-- bit (worldmap_path.c), the chapter index does not.
M.TOWER = { first = 0x24, last = 0x2B, node = 0x1A }
function M.inTower(chapter) return chapter >= M.TOWER.first and chapter <= M.TOWER.last end
-- A floor's "Proceed to next floor?" is up: a choice is open (`choiceOpen`) right after a tower
-- floor the bot played (`playedAt`: the battle's chapter index as it started, nil once that
-- battle is over). Never by the chapter index now: Ch8's route split asks its Yes/No on index
-- 0x2B, the eighth floor's, with no floor played (run tr764f). Pure.
function M.floorQuestion(playedAt, choiceOpen)
    return playedAt ~= nil and M.inTower(playedAt) and choiceOpen == true
end
M.LAST_EVENT_TURN = 0xFF     -- eventinfo.c EvCheck02_TURN: turns are a byte (0xFF = open-ended)
M.PHASES = { 0x00, 0x40, 0x80 }   -- gPlaySt.faction: blue, green, red

-- struct BattleUnit (include/bmbattle.h) and BattleForecastProc (include/bksel.h) offsets.
local BU = { weapon = 0x48, weaponBefore = 0x4A, weaponAttributes = 0x4C, weaponSlotIndex = 0x51,
             canCounter = 0x52, attack = 0x5A, defense = 0x5C, hit = 0x64, crit = 0x6A,
             statusOut = 0x6F, hpInitial = 0x72, nonZeroDamage = 0x7C, weaponBroke = 0x7D }
-- board.lua's status reads (Board.statusStone, the petrified statuses), loaded as planner.lua does
local Board = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/board.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "board.lua"))
-- the error handler every rethrowing xpcall here keeps its traceback with (Board.traced, #849)
local traced = Board.traced
-- struct BattleUnit is 0x80 bytes; its word at +0x10 holds xPos, yPos (the low half), maxHP
-- and curHP. struct BattleStats: +00 config and +02 range share its first word.
local BU_SIZE, BU_POSITION, POSITION_BITS = 0x80, 0x10, 0xFFFF
-- The AI's two bytes on a unit the enemy phase's start rewrites (M.battleWord): +0A aiFlags,
-- the third byte of the word at +08 (level, exp, aiFlags, index), and +46 ai_counter, the
-- third of the word at +44 (ai2, ai_b_pc, ai_counter).
local BU_AI_FLAGS, BU_AI_COUNTER, AI_BYTE_BITS = 0x08, 0x44, 0x00FF0000
local PROC_HITS_A, PROC_HITS_B = 0x50, 0x51
M.SCRATCH_SIZE = 0x54        -- the forecast proc; EventInfo (0x1C) reuses the same bytes
-- struct Unit (include/bmunit.h): +00 pCharacterData, +0C state, +10/+11 xPos/yPos,
-- +40 u16 ai_config. Its state bits are board.lua's (Board.US_*).
local UNIT_STATE, UNIT_X, UNIT_Y, UNIT_HP, UNIT_AI_CONFIG = 0x0C, 0x10, 0x11, 0x13, 0x40
M.UNIT_STATE, M.UNIT_X, M.UNIT_Y = UNIT_STATE, UNIT_X, UNIT_Y   -- the harness's probes'
-- struct AiState (include/cp_common.h): +79 decideState, +7A dangerMapFilled, +7C unk7C (the
-- staff AI's HP threshold), +7D combatWeightTableId; the weight table comes from ai_config
-- bits 3..7 (AI_UNIT_CONFIG_COMBATWEIGHT_*). cp_decide.c's per-unit loop writes these as field
-- assignments, which are copied here as they stand.
local AI_DECIDE_STATE, AI_DANGER_FILLED, AI_STAFF_HP, AI_WEIGHT_TABLE = 0x79, 0x7A, 0x7C, 0x7D
local AI_WEIGHT_SHIFT, AI_WEIGHT_MASK = 3, 0x1F << 3
-- What cp_phase.c AiPhaseInit writes at an enemy phase's start (M.aiPhaseStart): +78 orderState,
-- +7B flags (AI_FLAG_0 = 1), +7E unk7E, +80 u32 specialItemFlags, +84 unk84, +85 bestBlueMov
-- (SetupUnitInventoryAIFlags's), +86 cmd_result[8].
local AI_ORDER_STATE, AI_FLAGS, AI_UNK7E, AI_ITEM_FLAGS, AI_UNK84, AI_BEST_MOV, AI_CMD_RESULT =
    0x78, 0x7B, 0x7E, 0x80, 0x84, 0x85, 0x86
local AI_FLAG_0, AI_CMD_RESULTS = 1, 8
-- cp_phase.c AiPhaseBerserkInit's gAiState.flags (AI_FLAG_BERSERKED)
local AI_FLAG_BERSERKED = 4
-- gAiDecision's itemSlot for the ballista (AiAttemptBallistaCombat's -1); its layout is
-- board.lua's (Board.AI_DEC).
local BALLISTA_SLOT = 0xFF
-- struct ActionData (include/bmmind.h): +13 xOther, +14 yOther, +15 trapType (a wall's HP when
-- the Attack menu forecasts a strike on it).
local ACTION_X_OTHER, ACTION_Y_OTHER, ACTION_TRAP_TYPE = 0x13, 0x14, 0x15
-- struct EventInfo (include/eventinfo.h): +00 listScript, +04 script, +1A pidA, +1B pidB;
-- 0x1C bytes. A talk entry (EvtListTalk, struct EvCheck03/04) holds script +04, pidA +08,
-- pidB +09.
local EVENT_INFO_SIZE, EVENT_SCRIPT, EVENT_PID_A, EVENT_PID_B = 0x1C, 0x04, 0x1A, 0x1B
-- struct EventInfo +08 flag, +14 givenItem, +18/+19 xPos/yPos; struct ChapterEventGroup +08
-- locationBasedEvents
local EVENT_FLAG, EVENT_ITEM, EVENT_X, EVENT_Y = 0x08, 0x14, 0x18, 0x19
local CHAPTER_TURNS, CHAPTER_LOCATIONS, CHAPTER_MISC = 0x00, 0x08, 0x0C
local TALK_SCRIPT, TALK_PID_A, TALK_PID_B, NO_PID = 0x04, 0x08, 0x09, 0xFF
-- struct ChapterEventGroup (include/chapterdata.h): +04 characterBasedEvents, the talks.
local CHAPTER_TALKS = 0x04
-- struct PlaySt: +0D chapterVisionRange (0 = no fog), +0F faction, +10 u16 chapterTurnNumber.
local PLAY_VISION, PLAY_FACTION, PLAY_TURN = 0x0D, 0x0F, 0x10
M.PLAY_VISION = PLAY_VISION
-- UNIT_MOV (bmunit.h): struct Unit +04 pClassData, +1D s8 movBonus; struct ClassData +12 baseMov.
local UNIT_CLASS, UNIT_MOV_BONUS, CLASS_MOV = 0x04, 0x1D, 0x12
-- UNIT_MOV of the unit struct at `addr`: the class's MOV plus the unit's bonus. Pure over mem.
function M.movOf(mem, addr)
    return mem.s8(addr + UNIT_MOV_BONUS) + mem.s8(mem.u32(addr + UNIT_CLASS) + CLASS_MOV)
end
-- struct ClassData +28 attributes (CA_*), as CharacterData's; struct Unit +42 ai1, +44 ai2 (the
-- AI script indices)
local CLASS_ATTRIBUTES, UNIT_AI1, UNIT_AI2 = 0x28, 0x42, 0x44
-- bmunit.h, what M.keepAi keeps: aiFlags is the byte at 0x0A (0x0B, the other byte of its
-- halfword, is the unit's index, written only when the unit is made); the AI block is the
-- UNIT_AI_WORDS halfwords from ai_config, 0x40 to 0x47: ai_config, ai1 and ai_a_pc, ai2 and
-- ai_b_pc, ai_counter and a padding byte
M.UNIT_AI_FLAGS, M.UNIT_AI_CONFIG, M.UNIT_AI_WORDS = 0x0A, UNIT_AI_CONFIG, 4

-- Sight.machine(cpu) -> sandbox(fn): cpu = { read(reg), write(reg, v), read32(addr),
-- write16(addr, v), write32(addr, v), save() -> state, load(state), frames(done, max) -> bool
-- (run emulated frames until done() or `max` have passed) }. sandbox(fn) runs fn(call, scratch)
-- between a save and a load and returns what fn returns; call(addr, args) runs one game function
-- and returns its r0. `scratch` is SCRATCH_SIZE free bytes for the caller. The CPU is put in
-- System mode FIRST: sp and lr are banked, so they are read and written in the mode the call runs
-- in -- a frame that ends inside an IRQ or SWI would otherwise hand out that mode's registers.
-- Above the call's stack sit `scratch` and the return loop; the load puts back whatever was there.
--
-- Sight.machine(cpu, true) is the same call KEPT (#510 step 9 PR E): what the game function
-- wrote stays -- a shop proc it started runs on the next frame -- and only the registers are put
-- back, so the game resumes where the frame left it: at its rest between frames, which a kept
-- call first runs real frames to reach (M.REST_PC, below). They are read and written in the mode the
-- frame ended in, System's sp and lr too (the call's own mode). pc is put back through a
-- measured write: mGBA's pc write refills the pipeline, so it reads one instruction past what
-- was written (measured 2026-10-27 at a frame boundary, the BIOS halt loop, ARM: +4).
local THUMB_B_SELF = 0xE7FE
-- The return loop of a call that is loaded back HALTS rather than spins: a CPU spinning in
-- `b .` is emulated instruction by instruction to the frame's end (measured, Manchego Stars
-- ch01: 0.47 ms a sandbox frame against ~0.13 for a live one, which sits in the BIOS's
-- VBlankIntrWait; 1.05 ms with breakpoints held), and mGBA skips a halted CPU from event to
-- event. A RAM write to HALTCNT is ignored outside the BIOS (mGBA io.c, as on hardware), so
-- the loop calls the BIOS's Halt (swi 2), REG_IE cleared first so nothing wakes it. The halted
-- CPU's pc sits in the BIOS, outside the loop, so the loop first marks a word that the call
-- has returned. Each call writes the game's IE back before it starts: the frame ends with the
-- CPU halted (the game's VBlankIntrWait, or this loop), and only an enabled, pending interrupt
-- (VBlank's IF, never acknowledged: IRQs stay masked) wakes it. The load puts IE back.
--   +00 ldr r1, [pc, #12]   (the marker's address, the word at +10)
--   +02 str r1, [r1, #0]    (marker = its own address)
--   +04 ldr r1, [pc, #12]   (REG_IE, the word at +14)
--   +06 movs r2, #0
--   +08 strh r2, [r1, #0]   (IE = 0)
--   +0A swi 2
--   +0C b +0A
-- The next call leaves the BIOS's SWI frame unreturned, so each call also puts the SVC
-- stack pointer back where the sandbox found it (without, ~46 calls crept the SVC stack into
-- the game's IRQ area and a call never returned). A KEPT call keeps `b .`: its SWI would
-- overwrite the game's own SVC lr and spsr, which a frame ending inside VBlankIntrWait still
-- needs, and no load puts them back.
M.HALT_LOOP = { 0x4903, 0x6009, 0x4903, 0x2200, 0x800A, 0xDF02, 0xE7FD, 0x46C0 }
local HALT_LOOP = M.HALT_LOOP
M.HALT_MARKER, M.HALT_IE = 0x10, 0x14         -- the loop's two literal words: the marker's
local HALT_MARKER, HALT_IE = M.HALT_MARKER, M.HALT_IE   -- address, then REG_IE
M.MARKER_AT = 0x7C                            -- the marker word, at top + 7C (under the loop)
local MARKER_AT = M.MARKER_AT
M.REG_IE = 0x04000200
local REG_IE = M.REG_IE
local SVC_NOIRQ = 0x13 | 0x80                 -- CPSR mode Supervisor, I
-- A call LIST runs every call of it in one stretch of emulation: each call takes a whole frame
-- however little of it the function uses (the rest spins in the loop), and one enemy's
-- decision was five calls of its own (#510 step 9: ~8,000 of ch02's 9,748 calls an attempt). The stub,
-- Thumb, ARMv4T (no blx): r4 walks a list of { addr|1, r0, r1, r2, r3, [sp] } words ended by
-- addr 0; it calls each through a `bx r5` veneer and branches to the return loop at the end.
-- r4-r6 are callee-saved (AAPCS), so every called function keeps them.
-- Calls in one list. The list sits at loop + LIST_AT = top + 0xC0 and the caller's stack starts
-- at top + 0x180 or above, so 0xC0 bytes hold up to seven entries and the end word; the
-- longest list is six, a decision inside its phase (aiDecide).
M.LIST_MAX = 6
M.LIST_STUB = {
    0x6825,           -- +00 ldr r5, [r4, #0]
    0x2D00,           -- +02 cmp r5, #0
    0xD009,           -- +04 beq +1A            (the end)
    0x6860,           -- +06 ldr r0, [r4, #4]
    0x68A1,           -- +08 ldr r1, [r4, #8]
    0x68E2,           -- +0A ldr r2, [r4, #12]
    0x6923,           -- +0C ldr r3, [r4, #16]
    0x6966,           -- +0E ldr r6, [r4, #20]
    0x9600,           -- +10 str r6, [sp, #0]   (a fifth argument, where call() puts it)
    0x3418,           -- +12 add r4, #24
    0xF000, 0xF802,   -- +14 bl +1C             (lr = +18)
    0xE7F2,           -- +18 b +00
    0xE7E1,           -- +1A b loop             (loop = stub - 0x20)
    0x4728,           -- +1C bx r5
}
local LIST_STUB = M.LIST_STUB
M.LIST_STUB_AT = 0x20                                  -- past the halt loop's 0x18 bytes
local LIST_STUB_AT, LIST_AT, LIST_ENTRY = M.LIST_STUB_AT, 0x40, 24
local SYSTEM_THUMB_NOIRQ = 0x1F | 0x20 | 0x80   -- CPSR mode System, T, I
local GPRS = { "r0", "r1", "r2", "r3", "r4", "r5", "r6", "r7", "r8", "r9", "r10", "r11", "r12",
               "sp", "lr" }
local function readRegisters(cpu)
    local regs = { cpsr = cpu.read("cpsr"), pc = cpu.read("pc") }
    for _, r in ipairs(GPRS) do regs[r] = cpu.read(r) end
    cpu.write("cpsr", (regs.cpsr & ~0xFF) | SYSTEM_THUMB_NOIRQ)
    regs.systemSp, regs.systemLr = cpu.read("sp"), cpu.read("lr")
    cpu.write("cpsr", regs.cpsr)
    return regs
end
local function writeRegisters(cpu, regs)
    cpu.write("cpsr", (regs.cpsr & ~0xFF) | SYSTEM_THUMB_NOIRQ)
    cpu.write("sp", regs.systemSp)
    cpu.write("lr", regs.systemLr)
    cpu.write("cpsr", regs.cpsr)
    for _, r in ipairs(GPRS) do cpu.write(r, regs[r]) end
    cpu.write("pc", regs.pc)
    local ahead = cpu.read("pc") - regs.pc
    if ahead ~= 0 then cpu.write("pc", regs.pc - ahead) end
    if cpu.read("pc") ~= regs.pc then
        error(string.format("sight: pc reads 0x%08X after it was put back at 0x%08X",
            cpu.read("pc"), regs.pc))
    end
end
-- An enemy phase's outcomes, { { p, strikes } } (p sums to 1), and how many uncertain counter
-- kills, deaths of our units and status staves it left unsplit. A blow that may kill its target
-- (t.dies, t.kill, t.deadT, t.aliveT: M.deathSplit's, #743, ADR 0460) splits the phase first,
-- each way with that side's record, the alive one then split on its counter. strikeAt(k, done)
-- plays the k-th enemy of `n` after `done`'s strikes: nil when it neither strikes nor casts a
-- status staff; for a strike, `t` (t.felled: the played chance the target's counter kills it),
-- `done` with t added, and free(), which takes the striker off its tile. A status staff (#674)
-- is no strike: `t` = { lands = its hit's chance }, `done` as it was, and free() its hit.
-- Either splits the phase alike, and one left unsplit takes its likelier side (a hit at even
-- odds or better lands).
-- A striker the counter may kill splits the phase: the enemies after it decide once with it
-- standing and once with its tile free (each in a nested `sandbox`, so neither sees the
-- other's board), the second as likely as the counter kills it (ch02: a Brigand Marty killed
-- let the next one in). A split is played only while its rarer side is at least `floor`
-- (M.SPLIT_FLOOR) of the whole phase: below it the phase goes on the likelier way alone
-- (the striker gone at even odds or better, as nextPhase's expected way has it) and the kill
-- is counted, never silent. Every split played both ways doubled the phase with each such
-- striker, a certain kill included: vanilla Ch15 (Eirika)'s first decision ran 8.4 million
-- frames in one such phase without an answer (ADR 0411). The floor bounds the outcomes at
-- 1 / floor, since each split leaves both sides at least that likely. The value is a tuning
-- one (the ADR has what 1/64 and 1/256 cost and played).
-- `mass0` (optional, default 1): the phase's own chance within the plan the planner judges (one
-- way of the plan's uncertain kills, ADR 0415), so one floor bounds the whole judged plan. The
-- lookahead's phase (nextPhase) is the plan's average way, the whole plan: its default 1 is right.
-- `tail(done, mass)` (optional): what follows the list on each way, played at its end on that
-- way's board -> its own outcomes, as phaseWays' (our berserk phase's ways each end in the enemy
-- phase that board starts, #660). `done0` (optional): the strikes before the list.
M.SPLIT_FLOOR = 1 / 64
-- A strike's hardest blow (M.hitSplit) is played as a way of its own only when it makes a
-- later enemy switch to its target for a kill (M.switchesToKill), found by playing the rest of
-- the phase on it (a probe). A phase plays at most this many probes, each a rest of the phase
-- and, where it finds a switch, two more (ADR 0526). The probes after it are not played: the
-- strike stays at its likeliest HP, as before, and the count of them (phaseWays' third result)
-- rides on the result.
M.HIT_PROBES = 4
-- Of them, at most this many are for a pile-on (the reds together, ADR 0532): the likelier
-- case of one red that kills alone keeps the rest of the budget.
M.PILE_PROBES = 2
function M.phaseWays(n, strikeAt, sandbox, floor, mass0, tail, done0)
    floor = floor or M.SPLIT_FLOOR
    local unsplit, probes, unprobed = 0, 0, 0   -- probes: played, unprobed: past the budget
    local piles = 0                              -- of the probes, for a pile-on
    local play, onward
    -- whether a split on chance q is played: the rarer side is at least `floor` of the plan
    local function splits(q, mass) return q > 0 and q < 1 and mass * math.min(q, 1 - q) >= floor end
    -- both sides of a split, each played in its own sandbox: `keep` as likely as 1 - q, `change`
    -- (which first changes the board) as likely as q
    local function both(q, keep, change)
        local out = {}
        for _, side in ipairs({ { 1 - q, sandbox(keep) }, { q, sandbox(change) } }) do
            for _, o in ipairs(side[2]) do
                out[#out + 1] = { p = o.p * side[1], strikes = o.strikes }
            end
        end
        return out
    end
    -- the phase from enemy k + 1 on, after strike `t` (its list `now`): split where our counter
    -- may kill its striker, or its status staff may land
    local function after(k, t, now, free, mass)
        local q = t.lands or t.felled
        if splits(q, mass) then
            return both(q, function() return onward(k, t, now, mass * (1 - q)) end,
                        function() free(); return onward(k, t, now, mass * q) end)
        elseif q > 0 then
            if q < 1 then unsplit = unsplit + 1 end
            if q >= 0.5 then free() end
        end
        return onward(k, t, now, mass)
    end
    -- the phase from enemy k + 1 on, after strike `t` (its list `now`) left its target at its
    -- likeliest HP; where t has a harder blow (t.harder, M.hitSplit) that makes a later enemy switch
    -- to its target for a kill, the phase plays that blow as a way of its own (ADR 0526)
    function onward(k, t, now, mass)
        local h = t.harder
        if not h or not splits(h.p, mass) then return play(k + 1, now, mass) end
        local function with(rec)
            local w = {}
            for i, x in ipairs(now) do w[i] = x end
            w[#now] = rec
            w.thefts = now.thefts
            return w
        end
        local u0 = unsplit
        local mainOut = sandbox(function() return play(k + 1, now, mass) end)
        -- the probe is worth its rest of the phase only when a red that could kill the unit at the
        -- harder blow's HP (h.cands) did not already strike it in the likelier phase
        -- or, for a pile-on, when its reds together have not struck it in one way of the likelier phase
        if h.pile then
            if M.piled(h.cands, mainOut, #now, t.target) then return mainOut end
        elseif not M.unstruck(h.cands, mainOut, #now, t.target) then
            return mainOut
        end
        if probes >= M.HIT_PROBES or (h.pile and piles >= M.PILE_PROBES) then
            unprobed = unprobed + 1
            return mainOut
        end
        probes = probes + 1
        if h.pile then piles = piles + 1 end
        local mainUnsplit = unsplit - u0
        unsplit = u0
        local altOut = sandbox(function() t.hurt(h.hp); return play(k + 1, with(h.alt), mass * h.p) end)
        local altUnsplit = unsplit - u0
        if not M.switchesToKill(altOut, mainOut, #now, t.target) then
            unsplit = u0 + mainUnsplit
            return mainOut
        end
        unsplit = u0 + altUnsplit
        local restOut = sandbox(function() return play(k + 1, with(h.rest), mass * (1 - h.p)) end)
        local out = {}
        for _, side in ipairs({ { h.p, altOut }, { 1 - h.p, restOut } }) do
            for _, o in ipairs(side[2]) do out[#out + 1] = { p = o.p * side[1], strikes = o.strikes } end
        end
        return out
    end
    function play(i, done, mass)
        for k = i, n do
            local t, now, free = strikeAt(k, done)
            if t then
                -- a blow that may kill its target (#743, M.deathSplit: t.dies, t.deadT, t.aliveT,
                -- t.kill takes the unit off the map): each way carries its side's record, so the
                -- planner reads the death once. Unsplit, the blow's whole record stays and the
                -- board is the likelier side's: a unit never stays on the map at 0 HP
                local d = t.kill and t.dies or 0
                if splits(d, mass) then
                    return both(d,
                        function() return after(k, t.aliveT, M.chain(done, t.aliveT), free, mass * (1 - d)) end,
                        function()
                            t.kill()
                            return after(k, t.deadT, M.chain(done, t.deadT), free, mass * d)
                        end)
                elseif d > 0 then
                    if d < 1 then unsplit = unsplit + 1 end
                    if d >= 0.5 then t.kill() end
                end
                return after(k, t, now, free, mass)
            end
        end
        if tail then return tail(done, mass) end
        return { { p = 1, strikes = done } }
    end
    return play(1, done0 or {}, mass0 or 1), unsplit, unprobed, probes
end

-- The reds worth a probe (ADR 0526, ADR 0532) among those after a strike that reach its target:
-- `reach` = { { id, worst, mean } } (their strongest blow on it, M.windowWorst, and what it is
-- expected to take, M.windowMean), `hp` the HP a harder blow leaves it. A red whose worst blow takes
-- that HP alone is the one that may switch to a kill: those, "alone". With none, the reds that
-- could finish it together: each strikes the unit the earlier blows left low (the AI picks the weakest
-- it can hurt) and the last kills it. They are the fewest reds, the most expected first, whose
-- expected blows (their sum is an expected total, never the worst case: many weak reds each short of
-- it do not make a likely pile) reach the HP: "pile". Pure -> the ids in order, the kind (nil, "alone"
-- or "pile").
function M.pilers(reach, hp)
    local alone = {}
    for _, r in ipairs(reach) do
        if r.worst >= hp then alone[#alone + 1] = r.id end
    end
    if #alone > 0 then return alone, "alone" end
    local by = {}
    for _, r in ipairs(reach) do
        if r.mean > 0 then by[#by + 1] = r end
    end
    table.sort(by, function(a, b)
        if a.mean ~= b.mean then return a.mean > b.mean end
        return a.id < b.id
    end)
    local ids, sum = {}, 0
    for _, r in ipairs(by) do
        ids[#ids + 1] = r.id
        sum = sum + r.mean
        if sum >= hp then return ids, "pile" end
    end
    return {}, nil
end

-- The reds among `reds` ({ { id, x, y, mov, reach } }, the ones after a strike in the phase's order) that
-- reach the unit's tile (tx, ty) -- their MOV and longest weapon in Manhattan steps: a superset of
-- their danger zone, read with no search -- and what they are worth as a probe (M.pilers) at `hp`.
-- `blow(red)` -> its worst and expected blow on the unit, asked only of those that reach. -> ids, kind.
function M.probeReds(tx, ty, hp, reds, blow)
    local reach = {}
    for _, o in ipairs(reds) do
        if math.abs(o.x - tx) + math.abs(o.y - ty) <= o.mov + o.reach then
            local worst, mean = blow(o)
            reach[#reach + 1] = { id = o.id, worst = worst, mean = mean }
        end
    end
    return M.pilers(reach, hp)
end

-- Whether some outcome of `main` has every red of `group` strike unit `target` after the `n` strikes
-- up to and with the unit's: the pile-on is already played there. Pure.
function M.piled(group, main, n, target)
    for _, o in ipairs(main) do
        local all = #group > 0
        for _, id in ipairs(group) do
            local struck = false
            for i = n + 1, #o.strikes do
                if o.strikes[i].enemy == id and o.strikes[i].target == target then struck = true end
            end
            if not struck then all = false end
        end
        if all then return true end
    end
    return false
end

-- Whether one of the reds `cands` has no strike on unit `target` in any outcome of `main` after the
-- `n` strikes up to and with the unit's (the ones left to switch). Pure.
function M.unstruck(cands, main, n, target)
    for _, id in ipairs(cands or {}) do
        local struck = false
        for _, o in ipairs(main) do
            for i = n + 1, #o.strikes do
                if o.strikes[i].enemy == id and o.strikes[i].target == target then struck = true end
            end
        end
        if not struck then return true end
    end
    return false
end

-- Whether a phase played on a harder blow (`alt`, phaseWays' outcomes after the `n` strikes up to
-- and with it) has an enemy strike unit `target` for a kill (its worst blow takes the HP it came
-- at) that the likelier phase (`main`) has not: the pair of enemy and target is new. Pure.
function M.switchesToKill(alt, main, n, target)
    local known = {}
    for _, o in ipairs(main) do
        for i = n + 1, #o.strikes do known[o.strikes[i].enemy .. ">" .. tostring(o.strikes[i].target)] = true end
    end
    for _, o in ipairs(alt) do
        for i = n + 1, #o.strikes do
            local t = o.strikes[i]
            if t.target == target and (t.takenWorst or 0) >= (t.targetHp or math.huge)
                and not known[t.enemy .. ">" .. tostring(t.target)] then
                return true
            end
        end
    end
    return false
end

-- The work RAM a live stage (s.liveStage) diffs: EWRAM whole and IWRAM up to its stacks, each the
-- GBA's size up to the linker's end (S: SYM). IWRAM's last M.STACKS bytes are the stacks (the
-- linker's __sp_usr 0x7E00 bytes in, the IRQ's and the BIOS's above), the BIOS's interrupt flags
-- and the IRQ vector: no variable of the game's, and a sandbox's own frames, return loop and
-- the BIOS halt it runs write there. Written back, they froze the live game in the BIOS's
-- VBlank wait (run p764d). -> { { at, size } }
M.EWRAM_SIZE, M.IWRAM_SIZE, M.STACKS = 0x40000, 0x8000, 0x1000
function M.ramSpans(S)
    assert(S.EWRAM_END and S.IWRAM_END, "sight: symbols.lua lacks the RAM bounds (run gen_symbols.py)")
    return { { at = S.EWRAM_END - M.EWRAM_SIZE, size = M.EWRAM_SIZE },
             { at = S.IWRAM_END - M.IWRAM_SIZE, size = M.IWRAM_SIZE - M.STACKS } }
end
-- -> { spans, [at] = bytes }
function M.ram(cpu, S)
    local out = { spans = M.ramSpans(S) }
    for _, r in ipairs(out.spans) do out[r.at] = cpu.range(r.at, r.size) end
    return out
end
-- The writes that turn RAM `a` into RAM `b` (M.ram's), each a run of changed bytes. Compared in
-- blocks of M.DIFF_BLOCK first: most of the RAM is the same. Pure. -> { { addr, bytes } }, by
-- address
M.DIFF_BLOCK = 64
function M.ramDiff(a, b)
    local out = {}
    for _, r in ipairs(a.spans) do
        local x, y = a[r.at], b[r.at]
        local runAt, run = nil, {}
        local function flush()
            if runAt then out[#out + 1] = { addr = runAt, bytes = table.concat(run) } end
            runAt, run = nil, {}
        end
        for off = 0, r.size - 1, M.DIFF_BLOCK do
            local hi = math.min(off + M.DIFF_BLOCK, r.size)
            if x:sub(off + 1, hi) == y:sub(off + 1, hi) then
                flush()
            else
                for i = off, hi - 1 do
                    local addr = r.at + i
                    if x:byte(i + 1) ~= y:byte(i + 1) then
                        if not runAt or runAt + #run ~= addr then flush(); runAt = addr end
                        run[#run + 1] = y:sub(i + 1, i + 1)
                    else
                        flush()
                    end
                end
            end
        end
        flush()
    end
    return out
end

-- Where a sandbox's frame starts below the game's sp (the call's stack top), and where its return
-- loop sits above that.
function M.top(sp) return (sp - 0x180) & ~7 end
M.SCRATCH_AT, M.LOOP_AT = 0x10, 0x80   -- below SCRATCH_AT: a fifth argument, at the stack top
-- A kept call runs only while the game rests between frames, its CPU halted in the BIOS's
-- VBlankIntrWait: pc reads M.REST_PC there (measured 2026-11-15, vanilla Ch15's prep, every
-- resting boundary 0x1F8 with cpsr 0x2000001F). A frame can also end inside the game's own
-- VBlank work (the same run: pc 0x2E8, a BIOS routine called from OnVBlank's Proc_Run, the
-- terrain window drawing). The registers put back resume that work where it stood, with the
-- pointers it held: StartShopScreen kept there ended the terrain window, the shop took its
-- freed slot (the free list hands back the last slot freed), and the resumed draw wrote its
-- text over the shop's stock (#620: the list shrank under the hand and the purchase failed).
-- So a kept call first runs frames until the CPU rests, and fails loudly if it never does.
-- The halt is reached only from the end of a main loop (bm.c's, the two battle loops', the link
-- error screen's: every VBlankIntrWait in src/ follows its loop's Proc_Run), so a CPU resting
-- there holds no proc walk. 0x1F8 is the halt of the BIOS the emulator runs: mGBA's built-in
-- one (no gba.bios is configured); another BIOS rests elsewhere and fails the wait loudly.
-- A kept call's frames, the wait and the call's own, are real frames (cpu.live): no load
-- rewinds them, so they are not counted as the sight's (cpu.frames).
M.REST_PC, M.REST_FRAMES = 0x1F8, 600
function M.machine(cpu, keep)
    return function(fn)
        local frames = keep and assert(cpu.live, "sight: a kept call needs cpu.live") or cpu.frames
        if keep and cpu.read("pc") ~= M.REST_PC
                and not frames(function() return cpu.read("pc") == M.REST_PC end, M.REST_FRAMES) then
            error(string.format("sight: the CPU never rested between frames in %d frames (pc 0x%08X, "
                .. "rest 0x%X, mGBA's built-in BIOS): a kept call would resume the game mid-frame",
                M.REST_FRAMES, cpu.read("pc"), M.REST_PC))
        end
        -- The load puts every register back; only cpsr is kept here. A kept call loads
        -- nothing, so it reads every register first.
        local state = keep and readRegisters(cpu) or cpu.save()
        -- every open sandbox's saved state, outermost first: its first is the game as it really
        -- stands, what the playout judge plays on (M.realState)
        if not keep then
            cpu.saves = cpu.saves or {}
            cpu.saves[#cpu.saves + 1] = state
        end
        local cpsr, top, scratch, loop, marker, ie, svcSp
        local function returned()
            if marker then return cpu.read32(marker) == marker end
            local pc = cpu.read("pc")
            return pc >= loop and pc <= loop + 8
        end
        -- the CPU sent to `pc` (lr = the loop, unless the stub sets its own) with the return
        -- loop armed, run until it is back in it -> r0. sp and lr are banked: written after the
        -- switch.
        local function run(pc, what, lr)
            if keep then
                cpu.write16(loop, THUMB_B_SELF)
            else
                for i, h in ipairs(HALT_LOOP) do cpu.write16(loop + (i - 1) * 2, h) end
                cpu.write32(loop + HALT_MARKER, marker)
                cpu.write32(loop + HALT_IE, REG_IE)
                cpu.write32(marker, 0)
                cpu.write16(REG_IE, ie)
                cpu.write("cpsr", (cpsr & ~0xFF) | SVC_NOIRQ)
                cpu.write("sp", svcSp)
            end
            cpu.write("cpsr", (cpsr & ~0xFF) | SYSTEM_THUMB_NOIRQ)
            cpu.write("sp", top)
            if lr then cpu.write("lr", lr) end
            cpu.write("pc", pc)
            if not frames(returned, M.FRAME_BUDGET) then
                error(string.format("sight: %s did not return in %d frames (pc 0x%08X)",
                    what, M.FRAME_BUDGET, cpu.read("pc")))
            end
            return cpu.read("r0")
        end
        local function call(addr, args)
            if type(addr) == "table" then
                -- a list: { { addr, args }... }, each args at most five -> the last call's r0
                local list = addr
                assert(#list >= 1 and #list <= M.LIST_MAX,
                    "sight: a call list holds 1-" .. M.LIST_MAX .. " calls")
                local stub, at = loop + LIST_STUB_AT, loop + LIST_AT
                for i, h in ipairs(LIST_STUB) do cpu.write16(stub + (i - 1) * 2, h) end
                for k, c in ipairs(list) do
                    M.calls[c[1]] = (M.calls[c[1]] or 0) + 1
                    local e = at + (k - 1) * LIST_ENTRY
                    assert(#c[2] <= 5, "sight: a listed call takes at most five arguments")
                    cpu.write32(e, c[1] | 1)
                    for i = 1, 5 do cpu.write32(e + i * 4, (c[2][i] or 0) & 0xFFFFFFFF) end
                end
                cpu.write32(at + #list * LIST_ENTRY, 0)
                cpu.write("r4", at)
                return run(stub, string.format("a call list (0x%08X first)", list[1][1]))
            end
            M.calls[addr] = (M.calls[addr] or 0) + 1
            for i, a in ipairs(args) do
                if i <= 4 then cpu.write("r" .. (i - 1), a & 0xFFFFFFFF)
                else cpu.write32(top + (i - 5) * 4, a & 0xFFFFFFFF) end
            end
            return run(addr & ~1, string.format("call 0x%08X", addr), loop | 1)
        end
        -- Everything after the save is inside the pcall, the mode switch included: whatever
        -- raises, the state is loaded back.
        local ok, a, b = xpcall(function()
            cpsr = cpu.read("cpsr")
            cpu.write("cpsr", (cpsr & ~0xFF) | SYSTEM_THUMB_NOIRQ)
            top = M.top(cpu.read("sp"))
            -- SCRATCH_SIZE fits between scratch and the loop; a call list's stub and list
            -- sit above the loop (LIST_STUB_AT, LIST_AT: LIST_MAX entries and the end)
            scratch, loop = top + M.SCRATCH_AT, top + M.LOOP_AT
            if not keep then
                marker, ie = top + MARKER_AT, cpu.read32(REG_IE) & 0xFFFF
                cpu.write("cpsr", (cpsr & ~0xFF) | SVC_NOIRQ)
                svcSp = cpu.read("sp")
                cpu.write("cpsr", (cpsr & ~0xFF) | SYSTEM_THUMB_NOIRQ)
            end
            return fn(call, scratch)
        end, traced)
        if keep then
            writeRegisters(cpu, state)
        else
            cpu.saves[#cpu.saves] = nil
            cpu.load(state)
        end
        if not ok then error(a, 0) end
        return a, b
    end
end
-- The game as it really stands while sandboxes are open: the outermost one's saved state (a
-- decision's reads run in one, sight.batch), or nil when none is open and the emulator holds it.
function M.realState(cpu) return cpu.saves and cpu.saves[1] end

-- `cache[key]`, else read(), kept there only when no sandbox is `open()`: a read made inside one
-- may see its writes (journaled, or a game call's own), so it is returned and dropped.
function M.keptRead(cache, key, read, open)
    if cache[key] ~= nil then return cache[key] end
    local now = read()
    if not open() then cache[key] = now end
    return now
end

-- `body()` run with a breakpoint on each of `holds` ({ { addr, fn }... }: fn runs each time the
-- CPU reaches addr), every one cleared after it returns or raises: mGBA steps the CPU one
-- instruction at a time while any is set, so they are held only for the calls that need them.
-- -> what body returns. (INSPECT.breakWhile is the live game's: held frame by frame.)
function M.withBreaks(cpu, holds, body)
    local ids = {}
    local out = table.pack(xpcall(function()
        for _, h in ipairs(holds) do ids[#ids + 1] = cpu.breakpoint(h[1], h[2]) end
        return body()
    end, traced))
    for _, id in ipairs(ids) do cpu.unbreak(id) end
    if not out[1] then error(out[2], 0) end
    return table.unpack(out, 2, out.n)
end

-- An inventory entry as the unit struct holds it: the item id, its uses in the high byte.
local function itemOf(it) return it.id | (it.uses << 8) end

-- The staves in `u`'s inventory it heals one ally with (M.HEAL_STAVES) and CanUnitUseStaff
-- allows, in order: { slot, amount (GetUnitItemHealAmount), exp (M.staffExp), range (its reach,
-- Board.staffRange; 0 is Physic's Mag/2: GetUnitItemUseReachBits, bmitem.c, and
-- GetUnitMagBy2Range, bmunit.c) }. `call` is a sandbox's, `Board` the bound reader; s.staves'
-- one owner, and through it the `sustain` demand's.
function M.healStaves(Board, call, S, u)
    local out = {}
    for i, it in ipairs(u.items) do
        local item = itemOf(it)
        if M.HEAL_STAVES[item & 0xFF] and call(S.CanUnitUseStaff, { u.addr, item }) ~= 0 then
            local range = Board.staffRange(item) or 1
            if range == 0 then range = call(S.GetUnitMagBy2Range, { u.addr }) end
            out[#out + 1] = { slot = i - 1, amount = call(S.GetUnitItemHealAmount, { u.addr, item }),
                              exp = M.staffExp(call, S, u.addr, i - 1), range = range,
                              uses = item >> 8 }
        end
    end
    return out
end

-- The items in `u`'s inventory that heal their holder (a Vulnerary, an Elixir), in order:
-- { slot, item, amount }. A heal that is no staff (Board.staffRange, IA_STAFF): asking
-- CanUnitUseStaff instead would let through a staff its holder cannot use (no rank, asleep,
-- silenced: bmitem.c CanUnitUseStaff), which heals others, never its holder. `call` is a
-- sandbox's, `Board` the bound reader; s.mends and s.salve's one owner.
function M.selfHeals(Board, call, S, u)
    local out = {}
    for i, it in ipairs(u.items) do
        local amount = call(S.GetUnitItemHealAmount, { u.addr, itemOf(it) })
        if amount > 0 and Board.staffRange(itemOf(it)) == nil then
            out[#out + 1] = { slot = i - 1, item = itemOf(it), amount = amount }
        end
    end
    return out
end

-- The most HP one of `heals` (M.selfHeals') restores, and the uses there are of that amount,
-- summed over the items that heal it: { amount, uses }, nil when there is none (s.salve). The
-- uses are the item's high byte, as M.mends reads them. Pure.
function M.bestSalve(heals)
    local best
    for _, h in ipairs(heals) do
        local uses = h.item >> 8
        if not best or h.amount > best.amount then
            best = { amount = h.amount, uses = uses }
        elseif h.amount == best.amount then
            best.uses = best.uses + uses
        end
    end
    return best
end

-- Every heal `u` may use on itself now (CanUnitUseItem), one per item kind, in bag order:
-- { { slot, amount, uses } }, {} when none; s.mends' read. Each kind, not the first: an Elixir first
-- in the bag hid the Vulnerary behind it (vanilla Ch21, R6), and the planner prices what each
-- throws away. Two of one kind heal alike, so one stands for both: the one with the fewest uses
-- left, which a player spends first (it frees its bag slot soonest).
function M.mends(Board, call, S, u)
    local out, at = {}, {}
    for _, h in ipairs(M.selfHeals(Board, call, S, u)) do
        local kind, uses = h.item & 0xFF, h.item >> 8
        local i = at[kind]
        if (not i or uses < out[i].uses) and call(S.CanUnitUseItem, { u.addr, h.item }) ~= 0 then
            if not i then i = #out + 1; at[kind] = i end
            out[i] = { slot = h.slot, amount = h.amount, uses = uses }
        end
    end
    return out
end

local function s16(v) return v >= 0x8000 and v - 0x10000 or v end
local function s32(v) return v >= 0x80000000 and v - 0x100000000 or v end

-- What one use of an item costs, from its price `cost` at its full `uses` (GetItemCost on
-- GetItemMaxUses, bmitem.c), in gold (#642): 0 for an unbreakable item, which never wears out
-- (IA_UNBREAKABLE: GetItemAfterUse takes no use, and GetItemMaxUses reads 0xFF for it, a count
-- no breakable item has in data_items.c; GetItemCost then gives costPerUse alone, which would
-- read as a 255th of its price); its price over its uses (ItemData costPerUse) otherwise; nil
-- when the game gives it no price (costPerUse 0: a Sacred Twin, Excalibur).
M.UNBREAKABLE_USES = 0xFF
function M.usePriceOf(cost, uses)
    if uses == M.UNBREAKABLE_USES then return 0 end
    if not cost or cost <= 0 or not uses or uses <= 0 then return nil end
    return cost / uses
end

-- One side of a simulated exchange, as the forecast window shows it (bksel.c): hit, crit,
-- damage (the window's own sum: battleAttack less the other side's battleDefense, bksel.c
-- :233), how many blows (the proc's hit count for that side), and whether it is armed (a
-- weapon, or one that broke). Display only, for the logs: what an exchange DOES is `played`.
-- spendsMiss: the weapon spends a use on a miss too (bmbattle.c BattleGenerateHitEffects: a
-- use goes on a hit, or on every blow of an IA_MAGIC or IA_UNCOUNTERABLE weapon; #642).
-- unbreakable: the weapon never loses a use (IA_UNBREAKABLE, GetItemAfterUse). wearSlot: the
-- bag slot its uses come off (M.wearSlotOf).
M.SPENDS_MISS = 0x82   -- IA_MAGIC (1 << 1) | IA_UNCOUNTERABLE (1 << 7), include/bmitem.h
M.IA_UNBREAKABLE = 1 << 3
-- How a battle unit's weapon spends its uses (its weaponAttributes): spendsMiss, unbreakable,
-- and uses, the uses it had as the battle took it up (weaponBefore): no more can be spent.
function M.spendRule(mem, bu)
    local attributes = mem.u32(bu + BU.weaponAttributes)
    return { spendsMiss = (attributes & M.SPENDS_MISS) ~= 0,
             unbreakable = (attributes & M.IA_UNBREAKABLE) ~= 0,
             uses = mem.u16(bu + BU.weaponBefore) >> 8 }
end
function M.side(mem, me, other, proc, hitsAt)
    local dmg = s16(mem.u16(me + BU.attack)) - s16(mem.u16(other + BU.defense))
    local rule = M.spendRule(mem, me)
    return { hit = s16(mem.u16(me + BU.hit)), crit = s16(mem.u16(me + BU.crit)),
             spendsMiss = rule.spendsMiss, unbreakable = rule.unbreakable, uses = rule.uses,
             dmg = dmg > 0 and dmg or 0, hits = mem.s8(proc + hitsAt),
             armed = mem.u16(me + BU.weapon) ~= 0 or mem.s8(me + BU.weaponBroke) ~= 0,
             wearSlot = M.wearSlotOf(mem, me) }
end

-- The HP a battle unit lost in the simulation just run. A blow that petrifies ends the battle
-- as a death does (BattleGenerateHit), and a petrified unit is out of the fight, so the bot
-- counts it as every HP lost: our pricing, not the game's.
function M.lost(mem, bu)
    local initial = mem.s8(bu + BU.hpInitial)
    local status = mem.s8(bu + BU.statusOut)
    if Board.statusStone(status) then return initial end
    return initial - mem.u8(bu + UNIT_HP)
end

-- The bag slot (0-based) whose item a battle unit's spent uses come off, or nil when they come
-- off none of its items (#644 review): BattleApplyUnitUpdates writes the battle's weapon back to
-- unit.items[weaponSlotIndex] only when canCounter. A ballista's strike
-- (SetBattleUnitWeaponBallista) sets canCounter FALSE and leaves weaponSlotIndex as the last
-- battle left it, so its slot names whatever item that battle used. A borrowed item's slot is
-- 0xFF (SetBattleUnitWeapon), past the bag: M.wear takes nothing there.
function M.wearSlotOf(mem, bu)
    if mem.s8(bu + BU.canCounter) == 0 then return nil end
    return mem.u8(bu + BU.weaponSlotIndex)
end

-- The uses the battle just run took off one battle unit's weapon (#644): BattleGenerateHitEffects
-- (bmbattle.c) spends them with GetItemAfterUse, from weaponBefore, the weapon as the battle took
-- it up (SetBattleUnitWeapon). A weapon that broke (weaponBroke) spent all it had; one the
-- battle set to 0 without breaking was never swung (out of range: SetBattleUnitWeapon) and
-- spent none. An unbreakable one keeps its uses, so it reads 0.
function M.worn(mem, bu)
    local before = mem.u16(bu + BU.weaponBefore) >> 8
    if mem.s8(bu + BU.weaponBroke) ~= 0 then return before end
    local after = mem.u16(bu + BU.weapon)
    if after == 0 then return 0 end
    return before - (after >> 8)
end

-- The uses each side's weapon spent in one played way, by the HP the target had lost when each
-- blow came (#644 review): { actor = { [lost] = uses }, target = { [lost] = uses } }. The way
-- was played at the target's own HP; an earlier blow of a plan can leave it on less, and there
-- its death comes sooner and the blows after it are never thrown (Planner.wearAt reads it so).
-- `hits` = the way's blows in order (Board.hits); `sides` = { actor, target }, each M.side's
-- (spendsMiss, unbreakable, uses; uses nil = no cap, as a wall's unbreakable side). As BattleGenerateHitEffects spends them: a use on a hit, or on any
-- blow of a weapon that spends on a miss, none of an IA_UNBREAKABLE one (GetItemAfterUse). The
-- target loses HP to the actor's hits, and to its own Devil Axe's (a devil blow strikes its own
-- wielder). A weapon spends no more than the uses it had (side.uses, M.spendRule): a Brave
-- weapon on its last use breaks on the round's first blow and still throws the second
-- (BattleGenerateRoundHits tests the weapon once per round; GetItemAfterUse of the broken 0 is
-- 0), which lands and costs nothing (vanilla Ch19, campaign 4006, #684). `worn` = { actor,
-- target }: the uses the game took (M.worn). This reading of the hit array must count the
-- same, else it is wrong and fails loudly. Pure.
-- Whether a landed hit takes the target's HP: the actor's own blow, or the target's Devil Axe
-- striking its own wielder (a devil blow of the actor's strikes the actor). wornBy's and cutOf's
-- one rule.
local function hurtsTarget(h) return (h.by == "actor") ~= (h.devil == true) end

function M.wornBy(hits, sides, worn)
    local out, spent, lost = { actor = {}, target = {} }, { actor = 0, target = 0 }, 0
    for _, h in ipairs(hits) do
        local side = sides[h.by]
        if not side.unbreakable and (not h.miss or side.spendsMiss)
                and (side.uses == nil or spent[h.by] < side.uses) then
            out[h.by][lost] = (out[h.by][lost] or 0) + 1
            spent[h.by] = spent[h.by] + 1
        end
        if not h.miss and hurtsTarget(h) then lost = lost + h.dmg end
    end
    for _, by in ipairs({ "actor", "target" }) do
        if spent[by] ~= worn[by] then
            error(string.format("sight: the hit array reads %d uses spent by the %s, the game "
                .. "took %d (weaponBefore less weapon)", spent[by], by, worn[by]))
        end
    end
    return out
end

-- One played way's counter by where our blows had brought the target (#764 R8 item 3): for each
-- blow that takes the target's HP, { dealt = the HP it had lost once that blow landed, back =
-- the HP our unit had lost before it }, in order. Read off the way's hits (Board.hits) by
-- hurtsTarget, wornBy's rule. At a target with less
-- HP, the first blow whose `dealt` reaches it is the one that kills, and `back` is all the
-- counter our unit took. A drain heals our unit outside the hit array: `back` counts the hits'
-- damage alone, never less than the counter took. Pure.
function M.cutOf(hits)
    local out, dealt, back = {}, 0, 0
    for _, h in ipairs(hits) do
        if not h.miss then
            if hurtsTarget(h) then
                dealt = dealt + h.dmg
                out[#out + 1] = { dealt = dealt, back = back }
            else
                back = back + h.dmg
            end
        end
    end
    return out
end

-- The chance one of the game's rolls passes (rng.c): Roll1RN draws one NextRN_100, Roll2RN
-- the floor of two draws' mean, and passes below the threshold; NextRN_100 is NextRN() * 100
-- / 0x10000. The game has no function for a roll's odds (ADR 0377, reason 1): this counts
-- them over every 16-bit NextRN, each taken as equally likely. `threshold` is the u16 the
-- BattleRoll functions take.
-- ODDS[n][t]: a roll of `n` draws passing at threshold t (0..100), built once: draw[k] counts
-- the NextRN values whose NextRN_100 is k, and Roll2RN's floor((a + b) / 2) < t is a + b < 2t,
-- so its odds are a prefix sum over the pair sums' counts.
local ODDS
local function buildOdds()
    local draw, pairs2 = {}, {}
    for k = 0, 99 do draw[k] = 0 end
    for v = 0, 0xFFFF do
        local k = v * 100 // 0x10000
        draw[k] = draw[k] + 1
    end
    for sum = 0, 199 do pairs2[sum] = 0 end
    for a = 0, 99 do
        for b = 0, 99 do pairs2[a + b] = pairs2[a + b] + draw[a] * draw[b] end
    end
    local one, two = { [0] = 0 }, { [0] = 0 }
    local n1, n2 = 0, 0
    for t = 1, 100 do
        n1 = n1 + draw[t - 1]
        n2 = n2 + pairs2[2 * t - 2] + pairs2[2 * t - 1]
        one[t], two[t] = n1 / 0x10000, n2 / 0x100000000
    end
    return { one, two }
end
function M.rollChance(numbers, threshold)
    if threshold >= 100 then return 1 end
    if threshold <= 0 then return 0 end
    ODDS = ODDS or buildOdds()
    return ODDS[numbers][threshold]
end

-- An exchange's played outcomes (`leaves`: { p, dealt, back }, each the HP one side lost) as
-- two distributions { [hp lost] = probability }: the target's (dealt) and the actor's (back),
-- and the two together (joint: { { p, dealt, back } }, one per pair that can happen, in
-- dealt-then-back order): whether a counter lands depends on whether our blow killed first,
-- and the planner plays the enemy phase on each pair (T100b); a pair's `cuts` ({ { p, steps } },
-- its leaves' M.cutOf, by their order) say what its counter is at less target HP
-- (M.counterAt). wear = { actor, target,
-- actorAt, targetAt }: the weapon uses each side is expected to spend, over the same ways (a
-- leaf's `wear` and `counterWear`, M.worn's; a leaf without them spent none), and the same by
-- the HP the target had lost when each blow came (a leaf's `wornAt`, M.wornBy's), #644.
function M.exchangeOf(leaves)
    local dealt, back, pair = {}, {}, {}
    local wear = { actor = 0, target = 0, actorAt = {}, targetAt = {} }
    for _, l in ipairs(leaves) do
        dealt[l.dealt] = (dealt[l.dealt] or 0) + l.p
        back[l.back] = (back[l.back] or 0) + l.p
        wear.actor = wear.actor + l.p * (l.wear or 0)
        wear.target = wear.target + l.p * (l.counterWear or 0)
        for by, at in pairs({ actor = wear.actorAt, target = wear.targetAt }) do
            for lost, n in pairs(l.wornAt and l.wornAt[by] or {}) do
                at[lost] = (at[lost] or 0) + l.p * n
            end
        end
        local k = l.dealt .. ":" .. l.back
        pair[k] = pair[k] or { p = 0, dealt = l.dealt, back = l.back }
        pair[k].p = pair[k].p + l.p
        if l.cut then
            -- the pair's ways by their blows' order (M.cutOf): two ways with the same totals can
            -- reach a lower HP after different counters
            local sig = {}
            for _, c in ipairs(l.cut) do sig[#sig + 1] = c.dealt .. "/" .. c.back end
            sig = table.concat(sig, " ")
            local x = pair[k]
            x.cuts = x.cuts or {}
            x.byCut = x.byCut or {}
            if not x.byCut[sig] then
                x.byCut[sig] = { p = 0, steps = l.cut }
                x.cuts[#x.cuts + 1] = x.byCut[sig]
            end
            x.byCut[sig].p = x.byCut[sig].p + l.p
        end
    end
    for _, x in pairs(pair) do x.byCut = nil end
    local joint = {}
    for _, x in pairs(pair) do joint[#joint + 1] = x end
    table.sort(joint, function(a, b)
        if a.dealt ~= b.dealt then return a.dealt < b.dealt end
        return a.back < b.back
    end)
    return dealt, back, joint, wear
end

-- What the exchange just simulated teaches one side of it, by the game's own count
-- (GetBattleUnitExpGain, bmbattle.c: BattleApplyExpGains awards it to both sides after a real
-- battle; a simulation never calls it): `side` "actor" (our attack) or "target" (our unit an
-- enemy strikes, its counter's), its experience when its blows deal nothing, when they deal
-- damage, and when they kill. The count tells the three apart by two fields only, the side's
-- nonZeroDamage and the other's HP (the Unit sits at +00 of a battle unit, so its curHP is
-- UNIT_HP there too), so each read sets those two on the simulation's battle units, the side
-- alive: a dead one gains nothing, which the planner reads off the exchange's ways. Which of
-- the three a plan gets is the planner's, at the HPs the plan leaves. Inside a sandbox, on the
-- plain simulation (ADR 0414).
function M.expOf(api, call, S, side)
    local me, them = S.gBattleActor, S.gBattleTarget
    if side == "target" then me, them = them, me end
    api.write8(me + UNIT_HP, 1)
    local function count(damaged, hp)
        api.write8(me + BU.nonZeroDamage, damaged)
        api.write8(them + UNIT_HP, hp)
        return call(S.GetBattleUnitExpGain, { me, them })
    end
    return { none = count(0, 1), hit = count(1, 1), kill = count(1, 0) }
end

-- The experience the unit at `uAddr` would earn killing the one at `eAddr`, by the game's own count
-- (M.expOf's kill read: GetBattleUnitExpGain with its special cases, a gorgon egg's 50, the Demon
-- King's 0, no gain at the level cap), on battle units holding copies of both units' structs
-- (the Unit sits at +00 of a battle unit). The blows of the last exchange are cleared
-- (gBattleHitArray): GetUnitExpMultiplier doubles an Assassin's count for a silencer among
-- them, and a kill not fought has none. Writes through api.write8 only, so the caller's sandbox
-- puts it all back (ADR 0414).
M.BATTLE_HIT_BYTES = 7 * 4   -- struct BattleHit gBattleHitArray[BATTLE_HIT_MAX = 7], 4 bytes each
function M.killExp(api, call, S, uAddr, eAddr)
    local mem = api.mem
    for off = 0, api.Board.UNIT_SIZE - 1 do
        api.write8(S.gBattleActor + off, mem.u8(uAddr + off))
        api.write8(S.gBattleTarget + off, mem.u8(eAddr + off))
    end
    for off = 0, M.BATTLE_HIT_BYTES - 1 do api.write8(S.gBattleHitArray + off, 0) end
    return M.expOf(api, call, S, "actor").kill
end

-- The experience a heal with the staff in item `slot` teaches the unit at `addr`, by the game's
-- own count (GetBattleUnitStaffExp, bmbattle.c: 10 + the staff's cost per use / 20, halved once
-- promoted, 0 for a unit that cannot gain levels), on the battle unit the Staff command sets up
-- (BattleInitItemEffect). The count's 1 for a miss never applies to a heal: the setup clears
-- the blows (ClearBattleHits) and a heal rolls none. Inside a sandbox (ADR 0414).
function M.staffExp(call, S, addr, slot)
    call(S.BattleInitItemEffect, { addr, slot })
    return call(S.GetBattleUnitStaffExp, { S.gBattleActor })
end

-- An exchange's played results, kept by its battle key (`memo`: key -> { dealt, back, joint,
-- exp }): `play()` makes the first three on a miss, and `count()` (M.expOf) the fourth for a
-- `teaches` read whenever the entry lacks it, so an entry a non-teaching read (an enemy's
-- strike) made first is filled in, and none is ever cleared. The count runs first: both are
-- called on the plain simulation the key was read from, and the played ways leave the last
-- way's battle units behind. The count leaves the battle units written (its cases' fields);
-- the sandbox puts them back, and no caller reads them after an exchange. Pure.
function M.known(memo, key, teaches, count, play)
    local known = memo[key]
    -- the count is one side's: a key read for the other side is a broken assumption (the key's
    -- actor decides the side), never a count to hand back
    assert(not (teaches and known and known.side and known.side ~= teaches),
           "sight: one battle key read for both sides' experience")
    local exp = known and known[4]
    if teaches and not exp then exp = count() end
    if not known then
        known = play()
        memo[key] = known
    end
    if exp then known[4], known.side = exp, known.side or teaches end
    return known
end

-- Every way one exchange can go, as the game plays it (ADR 0377): `sim` ({ addr, args }:
-- BattleGenerateSimulation or its ballista twin) is run again and again, each roll it makes caught
-- at S.BattleRoll1RN/S.BattleRoll2RN's entry (M.withBreaks) and its simResult (r1, which a
-- simulation returns in place of rolling) forced, depth first: pass where it can, then fail. A roll
-- that cannot go the other way (threshold 0, or 100 and up) is not split. `lost()` -> the HP the
-- target and the actor lost in the run just made, then the weapon uses the actor and the target
-- spent in it (M.worn), the same by the target's HP lost (M.wornBy), and the way's counter by
-- the target's HP lost (M.cutOf); all optional.
-- -> { { p, dealt, back, wear, counterWear, wornAt, cut } }. Inside a sandbox; the breakpoints are
-- set only for these calls (mGBA steps while one is set).
function M.played(cpu, call, sim, S, lost)
    local path, odds, at = {}, {}, 0
    local function catch(numbers)
        return function()
            at = at + 1
            if path[at] == nil then
                odds[at] = M.rollChance(numbers, cpu.read("r0") & 0xFFFF)
                path[at] = odds[at] > 0
            end
            cpu.write("r1", path[at] and 1 or 0)
        end
    end
    local leaves = {}
    M.withBreaks(cpu, { { S.BattleRoll1RN, catch(1) }, { S.BattleRoll2RN, catch(2) } }, function()
        local split
        repeat
            at = 0
            call(sim[1], sim[2])
            local p = 1
            for i = 1, at do p = p * (path[i] and odds[i] or 1 - odds[i]) end
            local dealt, back, wear, counterWear, wornAt, cut = lost()
            leaves[#leaves + 1] = { p = p, dealt = dealt, back = back, wear = wear,
                                    counterWear = counterWear, wornAt = wornAt, cut = cut }
            -- the next outcome: the deepest roll forced to pass that can also fail
            split = at
            while split > 0 and not (path[split] and odds[split] < 1) do split = split - 1 end
            for i = split + 1, #path do path[i], odds[i] = nil, nil end
            if split > 0 then path[split] = false end
        until split == 0
    end)
    return leaves
end

-- The HP several independent exchanges take off one unit, as a distribution { [damage] =
-- probability }, capped at `cap` (the unit's HP: past it, it is dead and the rest does not
-- matter). Each of `dists` is one exchange's { [damage] = probability }, or a heal between
-- them, { heal = HP, maxhp = its max HP } (the planner's wear, ADR 0495: the turn between two
-- enemy phases): it gives a living unit back `heal`, never past its max HP (damage `cap` less
-- maxhp, 0 or below), and a dead one nothing.
function M.damage(dists, cap)
    local dist = { [0] = 1 }
    for _, one in ipairs(dists) do
        local nxt = {}
        for d, p in pairs(dist) do
            if one.heal then
                -- Board.addHp's clamp (AddUnitHp's), in damage terms: this pure helper has no
                -- Board (sight's readers get it through `api`)
                local to = d >= cap and d
                    or math.max(d - one.heal, math.min(0, cap - (one.maxhp or cap)))
                nxt[to] = (nxt[to] or 0) + p
            else
                for x, q in pairs(one) do
                    local to = math.min(d + x, cap)
                    if p * q > 0 then nxt[to] = (nxt[to] or 0) + p * q end
                end
            end
        end
        dist = nxt
    end
    return dist
end

-- P(`dists` together take at least `hp`), and the expected damage (capped at `hp`).
function M.odds(dists, hp)
    local dead, mean = 0, 0
    for d, p in pairs(M.damage(dists, hp)) do
        if d >= hp then dead = dead + p end
        mean = mean + d * p
    end
    return dead, mean
end

-- M.damage's distribution of `dists` on `hp`, and its losses that leave the unit alive (with a
-- chance above 0): likeliestLeft's and leastLeft's one read. Pure.
local function livingOutcomes(dists, hp)
    local dist, keys = M.damage(dists, hp), {}
    for d, p in pairs(dist) do
        if d < hp and p > 0 then keys[#keys + 1] = d end
    end
    return dist, keys
end

-- The HP a unit of `hp` keeps after `dists` together (M.damage's), at the likeliest of the
-- outcomes it lives through (#743, ADR 0463): a player reads a blow by its likeliest case ("he
-- probably gets hit, so he'll be at 20"), never by the mean, an HP the game cannot produce (23
-- after a 70% hit for 10 on 30). Equal chances go to the larger loss. nil when no outcome
-- leaves it alive. Pure.
function M.likeliestLeft(dists, hp)
    local dist, keys = livingOutcomes(dists, hp)
    -- the larger loss first, so a chance within M.TIE of the best never displaces it: the winner
    -- does not hang on pairs' order (a replay must decide alike)
    table.sort(keys, function(a, b) return a > b end)
    local lost, best
    for _, d in ipairs(keys) do
        if not best or dist[d] > best + M.TIE then lost, best = d, dist[d] end
    end
    return lost and hp - lost
end

-- The least HP a unit of `hp` can be left alive at after `dists` together (M.damage's), nil
-- when no outcome leaves it alive: the planner's wear asks whether a heal between two phases
-- brings it back in every way it lives (ADR 0495). Pure.
function M.leastLeft(dists, hp)
    local _, keys = livingOutcomes(dists, hp)
    local most
    for _, d in ipairs(keys) do
        if not most or d > most then most = d end
    end
    return most and hp - most
end

-- A strike's blow (`t`: takenDist, targetHp, and the window's takenDmg, takenCrit, takenHits),
-- read at more HP than the target had when it came: the game's simulation stops at a kill, so
-- every way that killed shows as the targetHp it took. Each such way is given the least the
-- blow's hits can deal at or past it (each hit takenDmg, or three times it when it can crit),
-- a bound that never reads more than the blow dealt: the planner's wear carries a struck unit's
-- HP into a phase played on the copy's likeliest way, so a kill at 2 HP read on 12 HP was a
-- scratch (vanilla Ch21 s4007 a1, run w495j; ADR 0495). The distribution as it was when
-- nothing is capped or the window is missing. Pure.
function M.uncapped(t)
    local hp, dist, dmg = t.targetHp, t.takenDist, t.takenDmg or 0
    if not hp or not dist or dmg <= 0 or (dist[hp] or 0) <= 0 then return dist end
    local least
    local crits = (t.takenCrit or 0) > 0
    for n = 1, math.max(1, t.takenHits or 1) do
        for c = 0, crits and n or 0 do
            local d = (n - c) * dmg + c * 3 * dmg
            if d >= hp and (not least or d < least) then least = d end
        end
    end
    if not least or least == hp then return dist end
    local out = {}
    for d, p in pairs(dist) do
        local to = d >= hp and least or d
        out[to] = (out[to] or 0) + p
    end
    return out
end

-- The HP a judged phase's strike `t` (M.strikeAt's, t.berserk set) leaves its target at, given
-- `split` (M.deathSplit's of t, or nil): the HP it lives at (aliveHp), or 0 when it surely
-- dies; with no split, the likeliest HP (M.likeliestLeft). A berserk strike is never split: it
-- kills at even odds or better, as the next phase's likeliest way takes a kill (M.berserkKills
-- then takes the red off). Pure.
function M.strikeLeft(t, split)
    if split then return split.alive and split.aliveHp or 0 end
    if t.berserk and M.odds({ t.takenDist }, t.targetHp) >= 0.5 then return 0 end
    return M.likeliestLeft({ t.takenDist }, t.targetHp) or 0
end

-- The most and the least a distribution can take: its largest and smallest damage with any
-- chance.
function M.worst(dist)
    local w = 0
    for d, p in pairs(dist) do
        if p > 0 and d > w then w = d end
    end
    return w
end
function M.least(dist)
    local l = math.huge
    for d, p in pairs(dist) do
        if p > 0 and d < l then l = d end
    end
    return l
end

-- Our attack read off its simulation: `ours` is our side, with `ours.counter` the enemy's,
-- `ours.killsTarget` the game's own simulation (every hit lands, nothing procs) and
-- `ours.dealt`/`ours.back` its played distributions. kill / die: the chance the exchange
-- kills `e` (at eHp) / our unit (at uHp); sure: every way it goes kills `e`; expected: the
-- damage it is expected to deal; counterWorst: the most the counter can take off our unit
-- (nothing when `e` cannot answer, or dies before it can). Pure, so test_sight.lua builds
-- every case.
function M.attackOf(ours, eHp, uHp)
    local c = ours.counter
    local counters = c.armed and c.hits > 0
    local kill, expected = M.odds({ ours.dealt }, eHp)
    -- wear: the weapon uses the attack is expected to spend, as the game's played ways spent
    -- them (M.worn, exchangeOf; #644), at the target's own HP; wearAt the same by the HP the
    -- target had lost when each blow came (M.wornBy), wearSlot the bag slot they come off
    -- (M.wearSlotOf). #642's price and #644's phase both read it (ADR 0423's 2026-11-18 note).
    -- counterWear / counterWearAt / counterSlot: the same for the target's counter.
    return { hit = ours.hit, dmg = ours.dmg, crit = ours.crit, hits = ours.hits,
             spendsMiss = ours.spendsMiss, wear = ours.wear or 0, wearAt = ours.wearAt,
             wearSlot = ours.wearSlot, counterWear = c.wear or 0, counterWearAt = c.wearAt,
             counterSlot = c.wearSlot, counters = counters,
             counterHit = counters and c.hit or 0, counterDmg = counters and c.dmg or 0,
             counterCrit = counters and c.crit or 0, counterHits = counters and c.hits or 0,
             killsTarget = ours.killsTarget, dealt = ours.dealt, counterDist = ours.back,
             joint = ours.joint, exp = ours.exp,
             kill = kill, die = (M.odds({ ours.back }, uHp)), sure = M.least(ours.dealt) >= eHp,
             expected = expected, counterWorst = M.worst(ours.back) }
end

-- The army's reply's kills (sight.nextPhase with `reply`; #510 comment 6906859807): options =
-- { { unit, enemy, tile, p } }, every kill one of our units can make from a free tile it
-- reaches, p its chance. A kill at even odds or better is made, as the lookahead's own line
-- has a striker our counter kills at even odds gone: the likeliest first, one act a unit, one
-- death an enemy, one unit a tile. -> the kills made, in that order. Pure.
function M.replyKills(options)
    local sure = {}
    for _, o in ipairs(options) do
        if o.p >= 0.5 then sure[#sure + 1] = o end
    end
    table.sort(sure, function(a, b)
        if a.p ~= b.p then return a.p > b.p end
        if a.unit ~= b.unit then return a.unit < b.unit end
        if a.enemy ~= b.enemy then return a.enemy < b.enemy end
        if a.tile.y ~= b.tile.y then return a.tile.y < b.tile.y end
        return a.tile.x < b.tile.x
    end)
    local acted, dead, taken, out = {}, {}, {}, {}
    for _, o in ipairs(sure) do
        local at = o.tile.x .. "," .. o.tile.y
        if not acted[o.unit] and not dead[o.enemy] and not taken[at] then
            acted[o.unit], dead[o.enemy], taken[at] = true, true, true
            out[#out + 1] = o
        end
    end
    return out
end

-- The army's reply's step for a unit that kills nothing: the tile of `tiles` the fewest
-- enemies reach (`danger(x, y)`), its own tile `at` on a tie, then the nearest, then the first
-- in `tiles`. nil when `tiles` is empty. Pure.
function M.safest(tiles, danger, at)
    local best, bestDanger, bestDist
    for _, t in ipairs(tiles) do
        local d = danger(t.x, t.y)
        local dist = math.abs(t.x - at.x) + math.abs(t.y - at.y)
        if not best or d < bestDanger or (d == bestDanger and dist < bestDist) then
            best, bestDanger, bestDist = t, d, dist
        end
    end
    return best
end

-- A strike record's blow and counter: `dealt` / `back` the distributions of what its blow takes
-- off its target / our counter takes off its striker, takenWorst the most of the first, and, with
-- `strikerHp`, felled the chance the counter kills the striker. The one owner of these four
-- fields (strikeOf, strikeAt, deathSplit's side records). -> `r`.
function M.blowOf(r, dealt, back, strikerHp)
    r.takenDist, r.takenWorst, r.counterDist = dealt, M.worst(dealt), back
    if strikerHp then r.felled = (M.odds({ back }, strikerHp)) end
    return r
end

-- A judged phase's strike by enemy `id` on unit `target` (strikeOf's, `side` its simulation),
-- played at the HPs the phase had left when it came: strikerHp / targetHp, which its exchange's
-- ways were simulated at, felled the chance our counter kills the striker, and targetLevel the
-- target's level (the board's), the one its count (`taught`) was read at: a level-up since
-- changes the count. Pure.
function M.strikeAt(side, id, target, strikerHp, targetHp, level)
    local t = M.strikeOf(side)
    t.enemy, t.target = id, target
    t.strikerHp, t.targetHp, t.targetLevel = strikerHp, targetHp, level
    return M.blowOf(t, t.takenDist, t.counterDist, strikerHp)
end

-- An exchange's joint outcomes `joint` ({ p, dealt, back }, exchangeOf's) at a target of `hp`,
-- grouped by whether our blow takes its HP (dealt >= hp) and by the counter that follows (back), in
-- the order first met -> { { p, dead, back, items, left } }: `items` the joint entries the group
-- holds; `left`, for a group that lives, the HP the target keeps at the group's likeliest blow
-- (M.likeliestLeft, ADR 0463), never its mean. The one split of a joint by the target's death, read
-- by M.deathSplit and the planner's plan-wide kill ways. Pure.
function M.jointAt(joint, hp)
    local ways, by = {}, {}
    for _, x in ipairs(joint) do
        local dead = x.dealt >= hp
        local k = (dead and "d" or "l") .. ":" .. x.back
        local w = by[k]
        if not w then
            w = { p = 0, dead = dead, back = x.back, items = {} }
            by[k] = w
            ways[#ways + 1] = w
        end
        w.p = w.p + x.p
        w.items[#w.items + 1] = x
    end
    for _, w in ipairs(ways) do
        if not w.dead then
            local dealt = {}
            for _, x in ipairs(w.items) do dealt[x.dealt] = (dealt[x.dealt] or 0) + x.p end
            w.left = M.likeliestLeft({ dealt }, hp)
        end
    end
    return ways
end

-- The counter our unit takes from an exchange (`joint`, exchangeOf's, played at a
-- target of `hp`) once the plan's earlier blows on that target (`earlier`, M.damage's dists) have
-- landed, as { [hp lost] = probability } (#764 R8 item 3, H4): the plan's later striker on a
-- boss others wore down was charged the counter of the boss at full HP, so a fragile striker
-- seated after a heavy blow read a sure death. A pair that deals less than the HP left is the
-- same battle. One that deals it or more kills the target with the first blow that reaches it,
-- and our unit took the counter before that blow (its `cuts`, M.cutOf): the game's own order,
-- read exactly. Where the earlier blows already killed the target, the strike is never made: no
-- counter. A pair cut short with no `cuts` is a broken caller, never a guess. Pure.
function M.counterAt(joint, earlier, hp)
    local out = {}
    local function add(back, p)
        if p > 0 then out[back] = (out[back] or 0) + p end
    end
    for d, q in pairs(M.damage(earlier, hp)) do
        local left = hp - d
        if left <= 0 then
            add(0, q)
        else
            for _, x in ipairs(joint) do
                if x.dealt < left then
                    add(x.back, q * x.p)
                else
                    assert(x.cuts, "sight.counterAt: a joint pair with no cuts")
                    for _, c in ipairs(x.cuts) do
                        -- no landed blow reaching the HP left: the way ended on a status, not
                        -- damage (a petrify counts the target's whole HP lost, M.lost, with no hit
                        -- for it), so the battle up to that blow is the same and its counter is
                        -- the pair's own
                        local back = x.back
                        for _, step in ipairs(c.steps) do
                            if step.dealt >= left then back = step.back break end
                        end
                        add(back, q * c.p)
                    end
                end
            end
        end
    end
    return out
end

-- A side of a split is real only above this chance: a sure death sums its outcomes to 0.9999999999
-- and a float's dust is no way of the game.
M.SPLIT_DUST = 1e-9
-- Two chances closer than this are equal (M.likeliestLeft's tie): products of the same chances
-- taken in another order differ by a float's dust.
M.TIE = 1e-12

-- A phase strike `t` (M.strikeAt's) split by whether its target dies (#743): the game plays one
-- or the other, and the enemies after it decide on that board (a dead unit is off the map). From
-- the exchange's joint outcomes (t.joint, else its blow's alone; M.jointAt): dies = the chance
-- the blow takes at least the target's HP (exactly 1 when no alive side is left above
-- M.SPLIT_DUST); dead / alive = t's record given that side, its blow what that side's outcomes
-- took and, with a joint, its counter too (felled read again: a dead target's counter fells no
-- one; with none, t's own counter stays, whole, on both); aliveHp = the HP the target keeps
-- given it lives, at that side's likeliest outcome (M.likeliestLeft). nil when the blow cannot
-- kill.
-- `t` is left as it was. Pure.
function M.deathSplit(t)
    local hp = t.targetHp
    local joint = t.joint
    if not joint then
        joint = {}
        for d, p in pairs(t.takenDist or {}) do joint[#joint + 1] = { p = p, dealt = d, back = 0 } end
    end
    local sides = { dead = { p = 0, items = {} }, alive = { p = 0, items = {} } }
    for _, w in ipairs(M.jointAt(joint, hp)) do
        local s = sides[w.dead and "dead" or "alive"]
        s.p = s.p + w.p
        for _, x in ipairs(w.items) do s.items[#s.items + 1] = x end
    end
    if sides.dead.p < M.SPLIT_DUST then return nil end
    local out = { dies = sides.alive.p < M.SPLIT_DUST and 1 or sides.dead.p }
    for name, s in pairs(sides) do
        if s.p >= M.SPLIT_DUST then
            local r, dealt = M.sideRecord(t, s.items, s.p)
            out[name] = r
            if name == "alive" then out.aliveHp = M.likeliestLeft({ dealt }, hp) end
        end
    end
    return out
end

-- A copy of strike record `t` given only the joint outcomes `items` ({ p, dealt, back }), which
-- hold `p` of the whole: its blow what they took, its counter theirs (t's own when it has no
-- joint). The one owner of a side's record (M.deathSplit's, M.hitSplit's). -> record, dealt
-- distribution. `harder` is never carried: a side is not split again.
function M.sideRecord(t, items, p)
    local dealt, back, j = {}, {}, {}
    for _, x in ipairs(items) do
        local q = x.p / p
        dealt[x.dealt] = (dealt[x.dealt] or 0) + q
        back[x.back] = (back[x.back] or 0) + q
        j[#j + 1] = { p = q, dealt = x.dealt, back = x.back }
    end
    local r = {}
    for k, v in pairs(t) do r[k] = v end
    r.harder = nil
    M.blowOf(r, dealt, t.joint and back or t.counterDist, t.strikerHp)
    r.joint = t.joint and j or nil
    return r, dealt
end

-- A strike `t` that leaves its target alive, split by the hardest blow it may land short of a
-- kill (ADR 0526): the phase plays the target at its likeliest HP (M.strikeLeft), and an
-- enemy after it that would kill the unit at the HP of a harder hit chooses it over another
-- (vanilla Ch13 s4003 attempt 3: a 41% hit left a unit at the HP the boss's Purge kills, and
-- the boss, which struck another, killed it). -> { p, hp, alt, rest } or nil: p the chance of
-- the hardest blow that is more than the likeliest one's and leaves the target alive, hp the
-- HP it leaves, alt / rest t's record given that blow / given any other. nil when there is
-- none, or no unit to wound (t.hurt, sight's, is how the board takes the HP). Pure.
function M.hitSplit(t)
    if not t.hurt or t.berserk then return nil end
    local hp = t.targetHp
    local joint = t.joint
    if not joint then
        joint = {}
        for d, p in pairs(t.takenDist or {}) do joint[#joint + 1] = { p = p, dealt = d, back = 0 } end
    end
    local seen = {}
    for _, x in ipairs(joint) do seen[x.dealt] = (seen[x.dealt] or 0) + x.p end
    local likeliest = M.likeliestLeft({ seen }, hp)
    if not likeliest then return nil end
    local pick, mass = nil, 0
    local rest, alt = {}, {}
    for _, x in ipairs(joint) do
        if x.dealt < hp and hp - x.dealt < likeliest and x.p >= M.SPLIT_DUST then
            pick = math.max(pick or 0, x.dealt)
        end
    end
    if not pick then return nil end
    for _, x in ipairs(joint) do
        if x.dealt == pick then
            alt[#alt + 1] = x
            mass = mass + x.p
        else
            rest[#rest + 1] = x
        end
    end
    local total = 0
    for _, x in ipairs(joint) do total = total + x.p end
    local q = mass / total
    if q <= M.SPLIT_DUST or q >= 1 - M.SPLIT_DUST then return nil end
    return { p = q, hp = hp - pick, alt = (M.sideRecord(t, alt, mass)), rest = (M.sideRecord(t, rest, total - mass)) }
end

-- The enemy's strike read off its simulation, or none (nil) when its AI does not strike:
-- taken* as the window shows it, takenDist what it takes off our unit (takenWorst: the most),
-- counterDist what our counter takes off it; joint the two together (exchangeOf's, dealt =
-- what it takes off our unit, back = what our counter takes off it); taught our unit's count
-- (expOf's, its side "target"), nil when the target is no player unit.
function M.strikeOf(t)
    return M.blowOf({ takenHit = t and t.armed and t.hit or 0, takenDmg = t and t.dmg or 0,
                      takenCrit = t and t.crit or 0, takenHits = t and t.hits or 0,
                      takenSlot = t and t.slot or nil, takenTile = t and t.tile or nil,
                      joint = t and t.joint or nil, taught = t and t.exp or nil,
                      wear = t and t.wear or 0, wearSlot = t and t.wearSlot or nil,
                      counterWear = t and t.counter and t.counter.wear or 0,
                      counterSlot = t and t.counter and t.counter.wearSlot or nil },
                    t and t.dealt or { [0] = 1 }, t and t.back or { [0] = 1 })
end

-- Whether our attack ANSWERS its target, and how hard: the game's own simulation kills it
-- and no way the exchange can go kills our unit; strength = the damage it is expected to deal
-- (capped at the target's HP).
-- Pure.
function M.answerOf(a, hp)
    return a.killsTarget and a.counterWorst < hp, a.expected
end

-- Whether a lock tile (command `c`, the terrain `terrain` on it now) is one a key may still be
-- needed for: still shut (a full chest, a closed door), and some fielded unit in `blues` has a
-- march path to it (`turnsTo` is not nil: sight's, the game's costs; the cost itself, so how many
-- turns, is not read). With no unit on the map nothing is known to be out of reach, so every shut
-- lock counts. A lock behind another lock has no path and is not counted: its key is the
-- mid-map fetch's (bot.lua supplyKey).
function M.lockNeeded(c, terrain, blues, turnsTo)
    if terrain ~= M.LOCK_TERRAIN[M.LOCK_KIND[c.cmd]] then return false end
    if #blues == 0 then return true end
    for _, u in ipairs(blues) do
        if turnsTo(u, { x = c.x, y = c.y }) then return true end
    end
    return false
end

-- What the map asks of a team, for Bot.team (#510 plan comment, "Party selection"). Pure, so
-- test_sight.lua builds every case. units = Board.read's; commands = {{ x, y, cmd }...} the
-- chapter's tile commands; fog = gPlaySt.chapterVisionRange. One demand per red class on the
-- field (need = how many stand there, rep = the first), one per village tile, one for chests
-- and one for doors when there are any, fog when the chapter has it, and sustain always. A lock
-- demand's `need` is the openers the team seats; its `locks` the tiles a key may still be needed
-- for (#711), those `needed(command)` accepts (default: all), so a door nobody can reach does
-- not pull a spare key into a bag.
-- `freeTalks` (M.freeTalks) adds one `talk` demand per recruit a unit may bring over for free:
-- answered only by those talkers, so Bot.team seats one of them (#699).
function M.demandsOf(units, commands, fog, freeTalks, needed)
    local out, byClass, once = {}, {}, {}
    for _, u in ipairs(units) do
        if u.faction == "red" and u.onField and u.classId then
            local d = byClass[u.classId]
            if not d then
                d = { id = "enemy:" .. u.classId, kind = "enemy", need = 0, rep = u }
                byClass[u.classId] = d
                out[#out + 1] = d
            end
            d.need = d.need + 1
        end
    end
    local kinds = M.LOCK_KIND
    for _, c in ipairs(commands) do
        if c.cmd == M.TILE_COMMAND_VISIT then
            out[#out + 1] = { id = string.format("village:%d,%d", c.x, c.y), kind = "village",
                              need = 1, tile = { x = c.x, y = c.y } }
        elseif kinds[c.cmd] then
            -- `need` is the openers the team seats (one opener opens every lock); `locks` is the
            -- tiles to open, one key each (Bot.supply's takeKeys, #711)
            if not once[c.cmd] then
                once[c.cmd] = { id = kinds[c.cmd], kind = kinds[c.cmd], need = 1, locks = 0 }
                out[#out + 1] = once[c.cmd]
            end
            if not needed or needed(c) then once[c.cmd].locks = once[c.cmd].locks + 1 end
        end
    end
    if fog > 0 then out[#out + 1] = { id = "fog", kind = "fog", need = 1 } end
    local recruits = {}
    for recruit in pairs(freeTalks or {}) do recruits[#recruits + 1] = recruit end
    table.sort(recruits)
    for _, recruit in ipairs(recruits) do
        -- a list: the demand goes into the run's record, whose objects take string keys only
        local talkers = {}
        for talker in pairs(freeTalks[recruit]) do talkers[#talkers + 1] = talker end
        table.sort(talkers)
        out[#out + 1] = { id = string.format("talk:%d", recruit), kind = "talk", need = 1,
                          talkers = talkers }
    end
    out[#out + 1] = { id = "sustain", kind = "sustain", need = 1 }
    return out
end

-- The walk of an event script's bytes (talkPrice, scriptEffects): `visit(at, cmd, sub)` is
-- called for each command, in order, and the walk stops early when it returns true (walkScript
-- then returns true). A CALL or ENQUEUE_CALL (the script pointer at +4 either way) is visited
-- and then walked into, so a called script's commands come in place and a visitor's own state
-- (the slot 2 SVAL set before a CALL) holds through it: Eirika's E_14 talk reaches the paid-recruit
-- script through a second CALL. A command's length is its first halfword's second nibble, in
-- halfwords (event.c), its label the halfword after it (EvtLabel, EvtGoto, EvtBEQ...).
-- The bytecode is linear and a GOTO or branch can jump over an END to a CALL behind a later
-- LABEL, so an END stops the walk only when every label a GOTO/branch named is already behind it.
-- Bounded: EV_SCRIPT_LIMIT commands a script, and a pointer is followed only inside the ROM
-- (a script in RAM, or garbage, is not read). `opts`: { budget = n } stops the walk after n
-- commands in all (a visitor's state holds through CALLs, as scriptEffects' slot 2 and
-- talkPrice's slot 4 do, so a script CALLed twice is walked twice and the total is bounded
-- instead). walkScript returns (stopped, truncated): `truncated` is true when the budget ended a
-- walk. The scripts being walked are a stack that guards a loop. Branches are not
-- evaluated unless `opts.jump(at, cmd, sub, script)` is given (scriptEffects' guard read, ADR 0525): asked
-- at each GOTO and branch, its label means the jump is taken (the commands up to that LABEL
-- later in the same script are skipped, never visited), false that it is not (its label is not
-- wanted), nil that it is not known (the linear walk, as with no jump). A taken jump to a label
-- already behind (a loop) ends that script's walk; one ahead is skipped to past an END, as the
-- game's GOTO finds it. Otherwise every command the bytes reach
-- linearly is visited. `visit(at, cmd, sub, script)`:
-- `script` is the address of the script the command is in (labels are local to it). Pure over mem.
-- Every ENQUEUE_CALL is followed, whatever its subcommand: an enqueued paid script reads as paid,
-- which only withholds a free-talker demand, never adds a wrong one.
local EV_CMD_LABEL, EV_CMD_GOTO, EV_CMD_CALL, EV_CMD_ENQUEUE_CALL, EV_CMD_BRANCH, EV_CMD_END =
    0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x01
M.EV_SCRIPT_LIMIT = 512
M.EV_WALK_BUDGET = 8 * M.EV_SCRIPT_LIMIT
-- the cartridge ROM is the 32MB the GBA maps at 0x08 and 0x09 (top byte), so `ptr >> 25 == 4`
local ROM_REGION, ROM_SHIFT = 4, 25
function M.walkScript(mem, script, visit, opts)
    opts = opts or {}
    local stack, left, truncated = {}, opts.budget or math.huge, false
    local function walk(from)
        if from >> ROM_SHIFT ~= ROM_REGION or stack[from] then return false end
        stack[from] = true
        local at, reached, wanted, stopped, skipTo = from, {}, {}, false, nil
        for _ = 1, M.EV_SCRIPT_LIMIT do
            local head = mem.u16(at)
            local cmd, len = head >> 8, (head >> 4) & 0xF
            if len == 0 then break end
            -- a command a taken jump skips runs nothing and costs no budget (the script's own
            -- M.EV_SCRIPT_LIMIT bounds the skip)
            if not skipTo then
                if left <= 0 then truncated = true; break end
                left = left - 1
            end
            if skipTo then
                -- a taken jump: nothing runs until its label
                -- (a label already behind is a loop back: the walk ends there)
                if reached[skipTo] then break end
                if cmd == EV_CMD_LABEL then
                    reached[mem.u16(at + 2)] = true
                    if mem.u16(at + 2) == skipTo then skipTo = nil end
                end
                at = at + len * 2
                goto continue
            end
            if visit(at, cmd, head & 0xF, from) then stopped = true; break end
            if cmd == EV_CMD_LABEL then
                reached[mem.u16(at + 2)] = true
            elseif cmd == EV_CMD_GOTO or cmd == EV_CMD_BRANCH then
                local j = opts.jump and opts.jump(at, cmd, head & 0xF, from)
                if j then
                    skipTo = j
                elseif j == nil then
                    wanted[mem.u16(at + 2)] = true
                end
            elseif cmd == EV_CMD_CALL or cmd == EV_CMD_ENQUEUE_CALL then
                if walk(mem.u32(at + 4)) then stopped = true; break end
            elseif cmd == EV_CMD_END then
                local ahead = false
                for label in pairs(wanted) do
                    if not reached[label] then ahead = true end
                end
                if not ahead then break end
            end
            at = at + len * 2
            ::continue::
        end
        stack[from] = nil
        return stopped
    end
    local stopped = walk(script)
    return stopped, truncated
end

-- What an event script does to the field's units, read from its bytes (#724): the units it loads
-- and the ones it removes. -> { loads = { { charId, x, y } }, removals = { charId }, truncated }.
-- Encodings (include/eventscript.h, src/eventscr.c): a command's head halfword is cmd << 8 | len
-- << 4 | sub (_EvtCmd, eventscript.h:570); SVAL (EvtSetSlot, :591) is slot at +2 and a u32 at +4;
-- LOAD1-3 (EvtLoadUnit1.., :687, sub 0-2) is a UnitDefinition array at +4, and a pointer < 0
-- means slot 2 (Event2C_LoadUnits, eventscr.c:2797); LOADSINGLEUNIT (:722, Event32_SpawnSingleUnit,
-- eventscr.c:3128) is the allegiance in sub, the char at +2 (-3: slot 2), x and y bytes at +4, +5;
-- CHANGESTATE (EvtKillUnit/EvtRemoveUnit, :720-723, Event34_MessWithUnitState) sub 0xD KILL or
-- 0xF DISA is the char at +2. DISA_IF (0xE, EvtWaitUnitDeathFade) is not counted: it waits for a
-- death fade a script began, not a removal of its own. A UnitDefinition (bmunit.h:195) is 0x14
-- bytes, an array ends at charIndex 0 (GetLoadUnitsAmount), x is the 6 bits and y the next 6 of
-- the halfword at +4. A LOAD1-3 load also carries its definition (`def`, its address) and
-- whether it loads an enemy (`red`: allegiance 2, the bits 1-2 of +3), for s.arrivalUnits.
-- Slot 2 is tracked by the walk through its CALLs (SVAL slot 2 then CALL(EventScr_LoadReinforce),
-- LOAD1(1, -1)). A unit the script loads AND removes (a cutscene cast) is no removal of the
-- field's: the removal is dropped. An ESTIMATE: with no `ctx` (below) no guard is evaluated, and
-- with one only those on known values are (CHECK_ALIVE, CHECK_ALLEGIANCE, a flag are not), so a
-- removal that only holds for a unit in some state reads as always; a REDA walks a loaded unit off the tile read; LOAD_PRECONF's
-- SETCOUNT and SETCHANCE (eventscript.h:451-453) are not read, so an array is loaded whole. The
-- walk is bounded to M.EV_WALK_BUDGET commands in all: a read the budget cut short has
-- `truncated = true` and is an estimate of less than the script does. Pure over mem.
local EV_CMD_SVAL, EV_CMD_LOADUNIT, EV_CMD_LOADSINGLEUNIT, EV_CMD_CHANGESTATE =
    0x05, 0x2C, 0x32, 0x34
local EVSUB_KILL, EVSUB_DISA, EVENT_SLOT_2, EVENT_SLOT_4 = 0xD, 0xF, 2, 4
local UDEF_SIZE, UDEF_LIMIT = 0x14, 64
local MAP_COORD_LIMIT = 64   -- x and y are 6-bit fields in a UnitDefinition; a byte's 7th bit is a sign
-- A UnitDefinition's allegiance (bmunit.h:202: the 2 bits above autolevel in +3): 0 blue, 1
-- green, 2 red (LoadUnit's switch, bmunit.c:586)
local UDEF_RED = 2
function M.udefAllegiance(byte3) return (byte3 >> 1) & 3 end

-- (the encodings countGates and scriptEffects' guard read share)
local EV_CMD_CHECKVARIOUS, EVSUB_CHECK_OTHERS, EV_CMD_SLOT_OPS, EVSUB_SADD = 0x19, 5, 0x06, 0
local EV_CMD_GIVEITEM, EVSUB_GIVEITEMTO, EVENT_SLOT_C, EVENT_SLOT_3 = 0x37, 0, 0xC, 3
-- The event engine's slot arithmetic on known values (eventscr.c Event06_SlotOperation; slots are
-- u32, gEventSlots): sub 0-9 SADD SSUB SMUL SDIV SMOD SAND SORR SXOR SLSL SLSR -> the u32, or nil
-- (an unknown sub, a division by 0). Pure.
local U32 = 0xFFFFFFFF
local SLOT_OPS = {
    [0] = function(a, b) return a + b end, [1] = function(a, b) return a - b end,
    [2] = function(a, b) return a * b end,
    [3] = function(a, b) return b ~= 0 and a // b or nil end,
    [4] = function(a, b) return b ~= 0 and a % b or nil end,
    [5] = function(a, b) return a & b end, [6] = function(a, b) return a | b end,
    [7] = function(a, b) return a ~ b end,
    [8] = function(a, b) return b < 32 and a << b or 0 end,
    [9] = function(a, b) return b < 32 and a >> b or 0 end,
}
function M.slotOp(sub, a, b)
    local f = SLOT_OPS[sub]
    local v = f and f(a, b)
    return v and (v & U32) or nil
end
-- Whether a branch is taken on slot values v1, v2 (Event0C_Branch: each read as an int, sub 0-5
-- BEQ BNE BGE BGT BLE BLT) -> true, false, or nil for an unknown sub. Pure.
local BRANCH_TESTS = {
    [0] = function(a, b) return a == b end, [1] = function(a, b) return a ~= b end,
    [2] = function(a, b) return a >= b end, [3] = function(a, b) return a > b end,
    [4] = function(a, b) return a <= b end, [5] = function(a, b) return a < b end,
}
local function asInt(v) return v >= 0x80000000 and v - 0x100000000 or v end
function M.branchTaken(sub, v1, v2)
    local f = BRANCH_TESTS[sub]
    if not f then return nil end
    return f(asInt(v1), asInt(v2))
end
-- What a CHECKVARIOUS sub writes to slot C on a known game (Event19_Checks): the turn
-- (CHECK_TURNS 3), the hard flag (CHECK_HARD 2), the tutorial (CHECK_TUTORIAL 7: not the
-- controller option and not hard). `ctx` = { turn, hard, controller }. -> the value, or nil for
-- a check the read does not know (the unit counts, the mode, the gold...). Pure.
local EVSUB_CHECK_HARD, EVSUB_CHECK_TURNS, EVSUB_CHECK_TUTORIAL = 2, 3, 7
function M.checkValue(sub, ctx)
    if sub == EVSUB_CHECK_TURNS then return ctx.turn end
    if ctx.hard == nil then return nil end
    if sub == EVSUB_CHECK_HARD then return ctx.hard and 1 or 0 end
    if sub == EVSUB_CHECK_TUTORIAL and ctx.controller ~= nil then
        return (ctx.controller or ctx.hard) and 0 or 1
    end
    return nil
end

-- `ctx` (optional, ADR 0525): the game the script would run on, { turn, hard, controller }. With
-- it the script's guards are read as the game reads them where their values are known: slots set
-- by SVAL, the slot ops (M.slotOp) and the checks M.checkValue knows, and a branch on two known
-- slots taken or not (M.branchTaken), a GOTO always (M.walkScript's jump). Any other command may
-- write slot C, so it leaves slot C unknown; a queue op leaves every slot unknown. A branch on an
-- unknown slot is walked linearly, as with no ctx: vanilla Ch13's east wave (CHECK_TURNS, SAND
-- with 1, BEQ) loads on odd turns only, and EventScr_LoadReinforceHardMode only in hard mode.
-- Each branch the read could not decide is in `unread` ({ script, at, cond }: the script it is in,
-- its address, and one line naming the test and what left each slot unknown), so a guard walked
-- as if both ways run is in the run's record (botrun's guard_unread anomaly), not only here.
local EV_CMD_QUEUE_OPS = 0x07
local BRANCH_NAMES = { [0] = "BEQ", "BNE", "BGE", "BGT", "BLE", "BLT" }
function M.scriptEffects(mem, script, ctx)
    local loads, removed, slot2, unread = {}, {}, 0, {}
    local known, why = { [0] = 0 }, {}
    local function forget(slot, reason) known[slot], why[slot] = nil, reason end
    local function guard(at, cmd, sub)
        if cmd == EV_CMD_SVAL then
            known[mem.u16(at + 2)] = mem.u32(at + 4)
        elseif cmd == EV_CMD_SLOT_OPS then
            local arg = mem.u16(at + 2)
            local a, b = known[(arg >> 4) & 0xF], known[(arg >> 8) & 0xF]
            local v = a and b and M.slotOp(sub, a, b)
            if v then known[arg & 0xF] = v
            else forget(arg & 0xF, ("slot op %d on an unknown slot"):format(sub)) end
        elseif cmd == EV_CMD_CHECKVARIOUS then
            local v = M.checkValue(sub, ctx)
            if v then known[EVENT_SLOT_C] = v else forget(EVENT_SLOT_C, ("CHECKVARIOUS sub %d"):format(sub)) end
        elseif cmd == EV_CMD_QUEUE_OPS then
            known, why = { [0] = 0 }, {}
        elseif cmd ~= EV_CMD_BRANCH and cmd ~= EV_CMD_GOTO and cmd ~= EV_CMD_LABEL
                and cmd ~= EV_CMD_CALL and cmd ~= EV_CMD_END then
            forget(EVENT_SLOT_C, ("command 0x%02X sub %d"):format(cmd, sub))
        end
    end
    local function slotText(slot)
        if known[slot] ~= nil then return ("slot %X = %d"):format(slot, known[slot]) end
        return ("slot %X (%s)"):format(slot, why[slot] or "never set")
    end
    local function jump(at, cmd, sub, from)
        if cmd == EV_CMD_GOTO then return mem.u16(at + 2) end
        local s1, s2 = mem.u16(at + 4), mem.u16(at + 6)
        local v1, v2 = known[s1], known[s2]
        if v1 == nil or v2 == nil then
            unread[#unread + 1] = { script = from, at = at, cond = ("%s %s, %s"):format(
                BRANCH_NAMES[sub] or ("branch " .. sub), slotText(s1), slotText(s2)) }
            return nil
        end
        local taken = M.branchTaken(sub, v1, v2)
        if taken == nil then return nil end
        return taken and mem.u16(at + 2) or false
    end
    local _, truncated = M.walkScript(mem, script, function(at, cmd, sub)
        if ctx then guard(at, cmd, sub) end
        if cmd == EV_CMD_SVAL then
            if mem.u16(at + 2) == EVENT_SLOT_2 then slot2 = mem.u32(at + 4) end
        elseif cmd == EV_CMD_LOADUNIT and sub <= 2 then
            local ud = mem.u32(at + 4)
            if ud >= 0x80000000 then ud = slot2 end
            if ud >> ROM_SHIFT == ROM_REGION then
                for i = 0, UDEF_LIMIT - 1 do
                    local d = ud + i * UDEF_SIZE
                    if mem.u8(d) == 0 then break end
                    local xy = mem.u16(d + 4)
                    loads[#loads + 1] = { charId = mem.u8(d), x = xy & 0x3F, y = (xy >> 6) & 0x3F,
                                          def = d, red = M.udefAllegiance(mem.u8(d + 3)) == UDEF_RED }
                end
            end
        elseif cmd == EV_CMD_LOADSINGLEUNIT then
            local pid = mem.u16(at + 2)
            if pid == 0xFFFD then pid = slot2 end
            local x, y = mem.u8(at + 4), mem.u8(at + 5)
            if pid > 0 and pid < 0x100 and x < MAP_COORD_LIMIT and y < MAP_COORD_LIMIT then
                loads[#loads + 1] = { charId = pid, x = x, y = y }
            end
        elseif cmd == EV_CMD_CHANGESTATE and (sub == EVSUB_KILL or sub == EVSUB_DISA) then
            local pid = mem.u16(at + 2)
            if pid > 0 and pid < 0x100 then removed[#removed + 1] = pid end
        end
        return false
    end, { budget = M.EV_WALK_BUDGET, jump = ctx and jump or nil })
    local cast = {}
    for _, l in ipairs(loads) do cast[l.charId] = true end
    local removals = {}
    for _, c in ipairs(removed) do
        if not cast[c] then removals[#removals + 1] = c end
    end
    return { loads = loads, removals = removals, truncated = truncated, unread = unread }
end

-- The units an event script tests for life, read from its bytes (#788): every CHECK_ALIVE
-- (EvtCheckUnitNotDead, include/eventscript.h:700: CHECKSTATE 0x33, sub EVSUBCMD_CHECK_ALIVE 2,
-- the pid at +2) the walk reaches, CALLs followed. -> { [charId] = true }, truncated. Branches are
-- not evaluated, so a check reads as made whatever its guard (vanilla Ch6's ending tests its three
-- villagers before it gives the Orion's Bolt, EventScr_Ch6_EndingScene). A pid outside 1-0xFF (an
-- event slot, CHAR_EVT_*) names no one and is dropped. Pure over mem.
local EV_CMD_CHECKSTATE, EVSUB_CHECK_ALIVE = 0x33, 2
function M.aliveChecks(mem, script)
    local out = {}
    local _, truncated = M.walkScript(mem, script, function(at, cmd, sub)
        if cmd == EV_CMD_CHECKSTATE and sub == EVSUB_CHECK_ALIVE then
            local pid = mem.u16(at + 2)
            if pid > 0 and pid < 0x100 then out[pid] = true end
        end
        return false
    end, { budget = M.EV_WALK_BUDGET })
    return out, truncated
end

-- Inside a sandbox: the word at `offset` in this chapter's struct ChapterEventGroup
-- (include/chapterdata.h), the group from GetChapterEventDataPointer: an event list or a script.
-- The one read of the group, eventSearch's and M.endingChecks'.
local function chapterEvents(api, call, offset)
    local group = call(api.SYM.GetChapterEventDataPointer, { api.chapter() })
    return api.mem.u32(group + offset)
end

-- The units whose life the chapter's ending scene tests (#788): M.aliveChecks over
-- ChapterEventGroup +4C endingSceneEvents (include/chapterdata.h:147). A green on it may gate a
-- reward (Ch6's villagers, Ch10b's three, Ch17a's four beside Syrene), so its death spoils a clean
-- clear; any other green's does not. -> { [charId] = true }, or nil when the walk's budget cut it
-- short: a partial read could miss a gated green, so the caller keeps ADR 0376's rule instead.
local CHAPTER_ENDING = 0x4C
function M.endingChecks(api, sandbox)
    return (sandbox or M.machine(api.cpu))(function(call)
        local got, truncated = M.aliveChecks(api.mem, chapterEvents(api, call, CHAPTER_ENDING))
        if truncated then return nil end
        return got
    end)
end

-- The count gates an event script holds, read from its bytes (#764): a reward the
-- script gives only while enough green units live. CHECK_OTHERS (EvtGetNpcAmount,
-- include/eventscript.h:647: CHECKVARIOUS 0x19 sub 5) puts CountGreenUnits (bmunit.c: every green
-- unit not dead) in slot 0xC (Event19_Checks, eventscr.c:826); SADD (EvtSlotADD, :592: SLOT_OPS
-- 0x06 sub 0, the to/a/b slots in the nibbles at +2) copies it on (slot 0 reads 0); SVAL (:591)
-- sets a slot to the u32 at +4; a branch (EV_CMD_BRANCH 0x0C, :610-615: label at +2, s1 at +4, s2
-- at +6) on the count against a constant, with a GIVEITEMTO (EvtGiveItemAtSlot3, :725: GIVEITEM
-- 0x37 sub 0, the item in slot 3) before its label, gates that gift: it is given only when the
-- branch is not taken. -> { { min = the fewest greens that get it, item = slot 3's item } },
-- truncated. Vanilla Ch19's ending (ch19a-eventscript.h EventScr_089F8688): CHECK_OTHERS, SADD 7
-- = C + 0, SVAL 8 = 6, BLT past GIVEITEMTO of 0x10, the Light Brand: 6. Branches are not
-- evaluated (M.walkScript), so a gate inside a mode check is applied in every mode: a false miss,
-- never a false pass. A label is the script's own (a CALLed script's LABEL leaves its caller's
-- gate standing). Slot C holds the count only until another command runs: CHECK_MODE,
-- CHECK_ALIVE and the other checks write it too. A gift whose item slot 3 does not name (set by
-- other than an SVAL) is a gate with no `item`. Pure over mem.
-- per branch sub (EVSUBCMD_BGE 2, BGT 3, BLE 4, BLT 5), the fewest greens that do NOT take it:
-- `count` the count's side (1 = s1, 2 = s2) and n the constant
local GATE_MIN = {
    [2] = function(side, n) return side == 1 and nil or n + 1 end,  -- skip when s1 >= s2
    [3] = function(side, n) return side == 1 and nil or n end,      -- skip when s1 > s2
    [4] = function(side, n) return side == 1 and n + 1 or nil end,  -- skip when s1 <= s2
    [5] = function(side, n) return side == 1 and n or nil end,      -- skip when s1 < s2
}
function M.countGates(mem, script)
    local out, slots, pending = {}, {}, {}
    local function value(slot)
        if slot == 0 then return { const = 0 } end
        return slots[slot]
    end
    local _, truncated = M.walkScript(mem, script, function(at, cmd, sub, from)
        -- slot C's count lasts only through the slot ops, SVALs, branches and labels (each slot op
        -- or SVAL updates the slot it writes): any other command may write slot C (CHECK_MODE,
        -- CHECK_ALIVE, ...)
        if cmd ~= EV_CMD_SVAL and cmd ~= EV_CMD_SLOT_OPS and cmd ~= EV_CMD_BRANCH
                and cmd ~= EV_CMD_LABEL then
            slots[EVENT_SLOT_C] = nil
        end
        if cmd == EV_CMD_SVAL then
            slots[mem.u16(at + 2)] = { const = mem.u32(at + 4) }
        elseif cmd == EV_CMD_CHECKVARIOUS and sub == EVSUB_CHECK_OTHERS then
            slots[EVENT_SLOT_C] = { count = true }
        elseif cmd == EV_CMD_SLOT_OPS and sub ~= EVSUB_SADD then
            -- SSUB, SMUL and the rest (EvtSlotSUB.., :593-601: the same to/a/b nibbles): the
            -- `to` slot's value is no longer known
            slots[mem.u16(at + 2) & 0xF] = nil
        elseif cmd == EV_CMD_SLOT_OPS and sub == EVSUB_SADD then
            local arg = mem.u16(at + 2)
            local a, b = value((arg >> 4) & 0xF), value((arg >> 8) & 0xF)
            local sum
            if a and b and a.const and b.const then sum = { const = M.slotOp(EVSUB_SADD, a.const, b.const) }
            elseif a and a.count and b and b.const == 0 then sum = a
            elseif b and b.count and a and a.const == 0 then sum = b end
            slots[arg & 0xF] = sum
        elseif cmd == EV_CMD_BRANCH and GATE_MIN[sub] then
            local s1, s2 = value(mem.u16(at + 4)), value(mem.u16(at + 6))
            local side, n
            if s1 and s1.count and s2 and s2.const then side, n = 1, s2.const
            elseif s2 and s2.count and s1 and s1.const then side, n = 2, s1.const end
            local min = side and GATE_MIN[sub](side, n)
            if min then pending[from .. ":" .. mem.u16(at + 2)] = min end
        elseif cmd == EV_CMD_LABEL then
            pending[from .. ":" .. mem.u16(at + 2)] = nil
        elseif cmd == EV_CMD_GIVEITEM and sub == EVSUB_GIVEITEMTO then
            for _, min in pairs(pending) do
                local item = value(EVENT_SLOT_3)
                out[#out + 1] = { min = min, item = item and item.const }
            end
        end
        return false
    end, { budget = M.EV_WALK_BUDGET })
    return out, truncated
end

-- The chapter's ending scene's count gate (#764): the strictest of M.countGates over
-- endingSceneEvents (+4C), { min, item }, false when it has none, nil when the walk's budget cut
-- it short (an unread gate gates nothing: the caller pays no green for it).
function M.endingCount(api, sandbox)
    return (sandbox or M.machine(api.cpu))(function(call)
        local gates, truncated = M.countGates(api.mem, chapterEvents(api, call, CHAPTER_ENDING))
        if truncated then return nil end
        local best = false
        for _, g in ipairs(gates) do
            if not best or g.min > best.min then best = g end
        end
        return best
    end)
end

-- The AI changes an event script makes, read from its bytes (#712): the units it switches to
-- another AI. -> { changes = { { charId, ai1, ai2 } }, positional, truncated }, in script order.
-- Encodings: CHAI (EvtChangeAI, include/eventscript.h:729, EV_CMD_CHANGEAI 0x39) is the char at +2
-- (a negative one: slot 2) and the AI in slot 1, ai1 its low byte and ai2 the next
-- (Event39_ChangeAiScript, eventscr.c:3604-3623 -> ChangeAiForCharacter, eventscr3.c:61: every
-- unit of that character in the green and red factions). SVAL (slot at +2, a u32 at +4) is tracked
-- through the walk's CALLs as scriptEffects tracks slot 2. CHAI_AT (sub 1, EvtChangeAIat :730)
-- takes its units from a queue and a position slot the script fills (vanilla E_10's and E_14's
-- AREA scripts, through EventScr_ChangeAIinQueue, events_script_utils.c:523): `positional` counts
-- them, none is read. An ESTIMATE as scriptEffects is: guards are not evaluated (the
-- UnTriggerIfNotFaction call at the head of an AREA script ends it for a unit not of the
-- faction it names, and the player's units are the ones asked). Pure over mem.
local EV_CMD_CHANGEAI, EVSUB_CHAI_AT, EVENT_SLOT_1 = 0x39, 1, 1
function M.scriptAiChanges(mem, script)
    local changes, positional, slot1, slot2 = {}, 0, 0, 0
    local _, truncated = M.walkScript(mem, script, function(at, cmd, sub)
        if cmd == EV_CMD_SVAL then
            local slot = mem.u16(at + 2)
            if slot == EVENT_SLOT_1 then slot1 = mem.u32(at + 4)
            elseif slot == EVENT_SLOT_2 then slot2 = mem.u32(at + 4) end
        elseif cmd == EV_CMD_CHANGEAI then
            if sub == EVSUB_CHAI_AT then
                positional = positional + 1
            else
                local pid = mem.u16(at + 2)
                if pid >= 0x8000 then pid = slot2 end
                changes[#changes + 1] = { charId = pid & 0xFF, ai1 = slot1 & 0xFF,
                                          ai2 = (slot1 >> 8) & 0xFF }
            end
        end
        return false
    end, { budget = M.EV_WALK_BUDGET })
    return { changes = changes, positional = positional, truncated = truncated }
end

-- The turn events' effects (M.scriptEffects of each, in the order the game offers them: `events`
-- = { { turn, boardTurn, eventTurn, loads, removals, truncated, unread } }) as s.scriptedUnits'
-- answer: { arrivals = { { charId, x, y, turn, boardTurn, eventTurn, phase, def, red } }, removals
-- = { [charId] = boardTurn }, truncated, unread }. `eventTurn` is the turn the event itself runs on (its phase may be
-- the enemy's, so the unit acts on that turn; nil in `events`: the boardTurn), `phase` the
-- faction whose phase start runs it (M.PHASES: M.arrivalsDue reads when it lands); `def` and `red`
-- are the load's own (M.scriptEffects). A unit's earliest removal is
-- kept, and a removal at or before the unit's earliest arrival is dropped: a cast loaded in one
-- event and removed in an earlier or the same one was never a unit of the field. `unread` is each
-- branch the guard read left undecided (scriptEffects' `unread`, an event's `unread`), once per
-- branch, with the first turn and phase it was walked on: { { script, at, cond, eventTurn, phase } }.
-- Pure.
function M.foldScripted(events)
    local out, first, heard = { arrivals = {}, removals = {}, unread = {} }, {}, {}
    for _, e in ipairs(events) do
        out.truncated = out.truncated or e.truncated
        for _, g in ipairs(e.unread or {}) do
            local key = g.script .. ":" .. g.at
            if not heard[key] then
                heard[key] = true
                out.unread[#out.unread + 1] = { script = g.script, at = g.at, cond = g.cond,
                                                eventTurn = e.eventTurn or e.boardTurn, phase = e.phase }
            end
        end
        for _, l in ipairs(e.loads) do
            out.arrivals[#out.arrivals + 1] = { charId = l.charId, x = l.x, y = l.y, turn = e.turn,
                                                boardTurn = e.boardTurn,
                                                eventTurn = e.eventTurn or e.boardTurn,
                                                phase = e.phase, def = l.def, red = l.red }
            first[l.charId] = math.min(first[l.charId] or e.boardTurn, e.boardTurn)
        end
    end
    for _, e in ipairs(events) do
        for _, c in ipairs(e.removals) do
            if e.boardTurn > (first[c] or 0) then
                out.removals[c] = math.min(out.removals[c] or e.boardTurn, e.boardTurn)
            end
        end
    end
    return out
end

-- Whether a turn event's walk is kept (s.scriptedUnits): its first walk always; a repeat (an event
-- with no completion flag, walked again on a later turn of its range: M.walksAgain) when that
-- turn's guards let it load or remove a unit. A repeat that does neither (its guard held) adds
-- nothing. Pure.
function M.keepsWalk(again, fx)
    return not again or #fx.loads > 0 or #fx.removals > 0
end

-- The gold the talk script at `script` asks for a hire: nil when it never reaches the
-- paid-recruit script `paid` (a free talk), else the price it set before the CALL. The game
-- marks no talk free or paid, so the script is read (#766: the march sent Eirika, whose Talk
-- costs 9,980 gold, to hire Ch14's Rennac with 9,420 in the purse).
-- common-events.h EventScr_9EEB00 is CHECK_MONEY then BLT(0, EVT_SLOT_C, EVT_SLOT_4): it hires
-- only when the party's gold is at least slot 4, and charges slot 4 (SADD slot 3 from slot 4,
-- GIVETOSLOT3). Slot 4 is set by an SVAL (EvtSetSlot: slot at +2, a u32 at +4) earlier in the
-- walk, the state held through CALLs (M.walkScript): E_14's EventScr_089F61C4 sets it to 0x26fc
-- and CALLs EventScr_9EEAAC, which CALLs the paid script. Of vanilla's six slot-4 SVALs only
-- E_14a's and E_14b's reach it (E_9a/b's are text ids before EventScr_089F3C34, E_19a/b's a
-- UnitDefinition before EventScr_089F82FC, and neither CALLs it), so a paid CALL reached with
-- slot 4 never set, or set to a ROM address, is a script this read does not know: it raises,
-- as does a walk the budget cut short (it could hide the paid CALL and read as free). Pure.
function M.talkPrice(mem, script, paid)
    local slot4, price = nil, nil
    local function visit(at, cmd)
        if cmd == EV_CMD_SVAL and mem.u16(at + 2) == EVENT_SLOT_4 then
            slot4 = mem.u32(at + 4)
        elseif (cmd == EV_CMD_CALL or cmd == EV_CMD_ENQUEUE_CALL) and mem.u32(at + 4) == paid then
            if slot4 == nil or slot4 >> ROM_SHIFT == ROM_REGION then
                error(string.format("sight.talkPrice: script 0x%08X reaches the paid-recruit "
                    .. "script with slot 4 %s, not a price", script,
                    slot4 and string.format("= 0x%08X", slot4) or "never set"), 0)
            end
            price = slot4
            return true
        end
        return false
    end
    -- a talk whose script IS the paid one sets no price of its own before it
    if script == paid then
        error(string.format("sight.talkPrice: script 0x%08X is the paid-recruit script itself, "
            .. "with slot 4 never set", script), 0)
    end
    local _, truncated = M.walkScript(mem, script, visit, { budget = M.EV_WALK_BUDGET })
    if truncated and price == nil then
        error(string.format("sight.talkPrice: the walk of script 0x%08X was cut short", script), 0)
    end
    return price
end

-- What the party may spend, the game's answer on the machine `call` runs (the shop's, and the
-- paid-recruit script's CHECK_MONEY), not the PlaySt field: GetPartyGoldAmount is 0 in Ch5x
-- (bmgold.c), where the shop refuses every purchase. The one owner: s.gold and harness.lua's
-- api.gold (INSPECT.spendableGold) each run it on their own machine.
function M.spendableGold(call, S) return call(S.GetPartyGoldAmount, {}) end

-- The gold talker `a`'s Talk to `b` hires `b` for: of `talks` (M.talks' entries, available or
-- not), those naming the pair (a = 0 is anyone), priced by M.talkPrice; the dearest when more
-- than one names it, 0 for free or none. An entry's flag only says whether it runs now; its
-- script is what it charges, so a script this read does not know raises whatever its flag. Pure.
function M.pairPrice(mem, talks, paid, a, b)
    local p = 0
    for _, e in ipairs(talks) do
        if (e.a == a or e.a == 0) and e.b == b then
            p = math.max(p, M.talkPrice(mem, e.script, paid) or 0)
        end
    end
    return p
end

-- The recruits a unit brings over for FREE: of `talks` (M.recruitTalks), the talks to a unit not
-- yet in the party (`joined`, a set of charIds) whose script asks no price (M.talkPrice).
-- a = 0 is anyone: no demand. -> { [recruit] = { [talker] = true } }
function M.freeTalks(mem, talks, paid, joined)
    local out = {}
    for _, t in ipairs(talks) do
        if t.a ~= 0 and not (joined or {})[t.b] and M.talkPrice(mem, t.script, paid) == nil then
            out[t.b] = out[t.b] or {}
            out[t.b][t.a] = true
        end
    end
    return out
end

-- Turns left on a Defense map on turn `turn`: End - turn. FE8 has no function for it: the goal
-- window does the same sum inline, drawing "turn / goalWindowEndTurnNumber - 1" and "Last Turn"
-- from End - 1 on (player_interface.c). Pure.
function M.turnsLeft(endTurn, turn) return endTurn - turn end

-- Of a turn-event scan, the first later turn whose available scripts include one not available
-- now. `now` is a set of scripts; `later` a list of {turn, scripts}. Pure.
--
-- What "later" is: the check runs at the START of a player phase, when only (turn, blue) has
-- fired. So `now` is (turn, blue) alone, and the scan goes (turn, green), (turn, red), then every
-- phase of each later turn -- M.eventOrder. An event due in this turn's enemy phase is ahead.
function M.eventOrder(turn)
    local out = {}
    for _, phase in ipairs(M.PHASES) do
        if phase ~= M.PHASES[1] then out[#out + 1] = { turn = turn, phase = phase } end
    end
    for t = turn + 1, M.LAST_EVENT_TURN do
        for _, phase in ipairs(M.PHASES) do out[#out + 1] = { turn = t, phase = phase } end
    end
    return out
end
-- Whether AI script `index` loots (AiScriptCmd_10_DoLooting): table[0][index] holds
-- AI_CMD_PILLAGE before the GOTO that loops it. `scripts` = gpAi1Table's or gpAi2Table's
-- address (cp_data.c: vanilla's looters are AI2 0x04 and 0x05, PillageThen*).
function M.loots(mem, scripts, index)
    local at = mem.u32(mem.u32(scripts) + index * 4)
    for i = 0, M.AI_SCR_MAX - 1 do
        local cmd = mem.u8(at + i * M.AI_SCR_SIZE)
        if cmd == M.AI_CMD_PILLAGE then return true end
        if cmd == M.AI_CMD_GOTO then return false end
    end
    return false
end

-- Whether an enemy's AI script (gpAi1Table's or gpAi2Table's address `scripts`, index `index`)
-- can decide on anything outside its own reach, for the bot's strike memo (bot.lua strikeKey,
-- ADR 0431): the strike is the unit's whole decision, so a step that runs before the combat
-- step can pre-empt it, and the memo keys the reds such a step reads.
-- Read off cp_script.c's commands, each classed by what it reads of a red (an ally):
--   * neutral: conditional (its left side is a counter or a result of a function call, and
--     any call is `unsafe`), goto, label, nop, the staff actions (a unit with a staff is whole-
--     board anyway, bot.lua), the no-ops;
--   * an action (05, 07): AiAttemptOffensiveAction reads only the units it may attack and, for a
--     thief, the tiles beside them, all within the unit's movement and weapon range;
--   * a move (0C, 0D, 0F, 10, 11, 12, 13, 16-1A): tile occupancy anywhere on the map (a looter
--     walks 0x7c, a march picks the free tile nearest its goal). It pre-empts a strike only when
--     it runs before the action: after one that always runs (chance 99+: NextRN_N(100) <= it)
--     it is reached only when the action found nothing, so the strike is nil either way;
--   * unsafe: a function call (01: a leader's script, a summon, a unit looked up by id), a
--     script change (02), an action on a character or a class (04, 08), a command the game does
--     not know. Any of them reachable = true.
-- A script with no action step cannot produce a strike at all. The walk follows every branch
-- (a conditional's label and its fall-through), and an unreadable one (a label that is not
-- there, a script past M.AI_SCR_LIMIT commands) counts as reading.
M.AI_SCR_LIMIT = 64
local SCRIPT_CMD = { neutral = {}, action = { [0x05] = true, [0x07] = true }, move = {} }
for _, c in ipairs({ 0x00, 0x03, 0x06, 0x09, 0x0A, 0x0B, 0x0E, 0x14, 0x15, 0x1B, 0x1C }) do
    SCRIPT_CMD.neutral[c] = true
end
for _, c in ipairs({ 0x0C, 0x0D, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x16, 0x17, 0x18, 0x19, 0x1A }) do
    SCRIPT_CMD.move[c] = true
end
-- Script `index`'s command reader and its flow: field(i, off), the byte `off` of command `i`,
-- and after(i), the commands that can run after command `i` (a conditional's label and its
-- fall-through; nil when a label is not there). The one walk M.scriptReadsReds and
-- M.scriptStaysPut share.
local function scriptFlow(mem, scripts, index)
    local base = mem.u32(mem.u32(scripts) + index * 4)
    local function field(i, off) return mem.u8(base + i * M.AI_SCR_SIZE + off) end
    local function after(i)
        local cmd, target = field(i, 0), field(i, 3)
        if cmd ~= 0x03 and cmd ~= 0x00 then return { i + 1 } end
        local jump = 0   -- a label id of 0 starts the script over (AiScriptCmd_03_Goto)
        if target ~= 0 then
            jump = nil
            for j = 0, M.AI_SCR_LIMIT - 1 do
                if field(j, 0) == 0x1C and field(j, 3) == target then jump = j + 1; break end
            end
        end
        if jump == nil then return nil end
        if cmd == 0x03 then return { jump } end
        return { i + 1, jump }
    end
    return field, after
end

-- Whether an AI script (gpAi1Table's or gpAi2Table's address `scripts`, index `index`) never
-- moves its unit: every command it can reach is a conditional (00), goto (03), label (1C), a
-- no-op (06, 0E, 14, 15, 1B) or AI_CMD_ACTION_IN_PLACE (07, AiScriptCmd_07_
-- DoStandardActionNoMove: vanilla's AI_A_03-05, gAiScript_ActionStanding; cp_script.c's table).
-- `strikes`: AI_CMD_ACTION (05, AiScriptCmd_05_DoStandardAction) is allowed too, the move it
-- makes only to strike a unit in its reach (vanilla's AI_A_00, gAiScript_ActionInRange). A staff
-- action (09-0B: a healer walks to its target), any move command, a script change or call (01,
-- 02, 04, 08), and an unreadable walk all may move it.
local STAYS_PUT = {}
for _, c in ipairs({ 0x00, 0x03, 0x06, 0x07, 0x0E, 0x14, 0x15, 0x1B, 0x1C }) do STAYS_PUT[c] = true end
M.AI_CMD_ACTION = 0x05
-- reachScript: every command script `index` can reach, each asked of `visit(cmd)` once: true stops the walk
-- with "unread" (visit's own verdict). -> "unread" when visit stopped it or the walk cannot be
-- read (a label that is not there, a script past M.AI_SCR_LIMIT commands), else "read"; and the
-- script's field and after (scriptFlow). The one reachability walk M.scriptStaysPut and
-- M.scriptReadsReds share.
local function reachScript(mem, scripts, index, visit)
    local field, after = scriptFlow(mem, scripts, index)
    local reach, queue = {}, { 0 }
    while #queue > 0 do
        local i = table.remove(queue)
        if not reach[i] then
            if i >= M.AI_SCR_LIMIT then return "unread", field, after end
            reach[i] = true
            if visit(field(i, 0)) then return "unread", field, after end
            local nexts = after(i)
            if not nexts then return "unread", field, after end
            for _, n in ipairs(nexts) do queue[#queue + 1] = n end
        end
    end
    return "read", field, after
end

function M.scriptStaysPut(mem, scripts, index, strikes)
    return reachScript(mem, scripts, index, function(cmd)
        return not (STAYS_PUT[cmd] or strikes and cmd == M.AI_CMD_ACTION)
    end) == "read"
end

function M.scriptReadsReds(mem, scripts, index)
    -- every command the script can reach, and whether one of them is an action
    local hasAction = false
    local walk, field, after = reachScript(mem, scripts, index, function(cmd)
        if SCRIPT_CMD.action[cmd] then hasAction = true; return false end
        return not SCRIPT_CMD.neutral[cmd] and not SCRIPT_CMD.move[cmd]
    end)
    if walk == "unread" then return true end
    if not hasAction then return false end
    -- a move is harmless once an action that always runs has found nothing
    local seen, stack = {}, { { 0, false } }
    while #stack > 0 do
        local top = table.remove(stack)
        local i, acted = top[1], top[2]
        local k = i * 2 + (acted and 1 or 0)
        if not seen[k] then
            seen[k] = true
            local cmd = field(i, 0)
            if SCRIPT_CMD.move[cmd] and not acted then return true end
            if SCRIPT_CMD.action[cmd] and field(i, 1) >= 99 then acted = true end
            for _, n in ipairs(after(i)) do stack[#stack + 1] = { n, acted } end
        end
    end
    return false
end

-- Whether a looter with `items` (ids) and class `attributes` takes chests as well as villages:
-- AiGetChestUnlockItemSlot (cp_utility.c) -- a Chest Key, or a Lockpick on a CA_STEAL class;
-- a full bag (`capacity` items: Board.ITEM_COUNT) takes nothing (it flags the unit to escape
-- instead).
function M.opensChests(items, attributes, capacity)
    if #items >= capacity then return false end
    for _, it in ipairs(items) do
        if it.id == M.ITEM_CHESTKEY then return true end
        if it.id == M.ITEM_LOCKPICK and (attributes & M.CA_STEAL) ~= 0 then return true end
    end
    return false
end

-- closings()' cache key: what its read depends on -- the turn, the horizon, each looter as it
-- stands (id, tile, HP), each of our units (its tile; with a watched unit also id, HP and who it
-- carries: the second look reads them as the AI's targets, and a carrier's stats halve), the open tiles, each
-- wave's units and the map. A looter killed or moved, a player unit moved or hurt, a tile taken, a
-- door opened is a new key.
function M.closingsKey(turn, k, waves, looters, open, blockers, map, watch)
    -- the map (sight.mapKey): a looter walks through a door the planner's re-listing opened
    -- (sight.changed, #661), and that read must not answer for the shut map
    local parts = { "m" .. tostring(map or "-") }
    for _, o in ipairs(looters) do parts[#parts + 1] = o.id .. "@" .. o.x .. "," .. o.y .. "/" .. o.hp end
    -- the units watched (their paths are in the answer): a watched looter reads as an unwatched one
    for id in pairs(watch or {}) do parts[#parts + 1] = "v" .. id end
    -- our units: the AI's first look hides them (they still block its walk), its second look
    -- (M.secondLook) reads them as targets, so who stands where and how hurt is in the key
    -- (HP and what a unit carries only when a unit is watched: with none, no second look runs
    -- and the tiles are all the first look reads of them)
    local looked = next(watch or {}) ~= nil
    for _, o in ipairs(blockers or {}) do
        parts[#parts + 1] = "b" .. (looked and (o.id or "") or "") .. "@" .. o.x .. "," .. o.y
            .. (looked and ("/" .. (o.hp or 0) .. "c" .. (o.carrying or 0)) or "")
    end
    for key in pairs(open) do parts[#parts + 1] = key end
    for _, w in ipairs(waves or {}) do
        for _, u in ipairs(w.units) do
            parts[#parts + 1] = "w" .. w.turn .. ":" .. u.class .. "@" .. u.x .. "," .. u.y
        end
    end
    table.sort(parts)
    return turn .. "|" .. k .. "|" .. table.concat(parts, ";")
end

-- A watched unit's path (closings' second answer): paths[id][phase] = the tile it stands on after
-- enemy phase `phase`. `at` = { [id] = tile } holds each unit's latest tile; a unit that decided
-- nothing this phase (not played as seen, or no move) keeps the tile it had, so no phase is a
-- hole; one in `gone` (it escaped) is not written: the phase it leaves on has no tile.
function M.carryPaths(paths, at, phase, gone)
    for id, tile in pairs(at) do
        if not gone[id] then
            paths[id] = paths[id] or {}
            paths[id][phase] = tile
        end
    end
end

-- A watched unit that stood on its start tile in every phase of closings()' replay with our units
-- hidden (#724: Ch13's Cormag, a wyvern in the peaks, has no target then and never leaves them).
-- The replay is asked again for these with our units as they stand, because the game's own AI
-- moves a unit toward the units it can see. `starts` = { [id] = tile }, `gone` = the ids that
-- escaped. -> { [id] = true }. Pure.
function M.stayedPut(paths, starts, gone)
    local out = {}
    for id, start in pairs(starts) do
        local path = paths[id]
        if path and next(path) and not gone[id] then
            local still = true
            for _, t in pairs(path) do
                if t.x ~= start.x or t.y ~= start.y then still = false end
            end
            if still then out[id] = true end
        end
    end
    return out
end

-- The second look's paths, `seen` = { [id] = path }, taken where a unit left its start tile or
-- escaped (`escaped` = { [id] = true }: the path is then the phases before it, as closes' deadline
-- less one, empty when it went in the first); one that stayed put again keeps the first (the same
-- stationary path, so a unit the game's AI does not move reads as it did). `paths` is edited. Pure.
function M.takeSecondLook(paths, seen, starts, escaped)
    for id, path in pairs(seen) do
        for _, t in pairs(path) do
            if t.x ~= starts[id].x or t.y ~= starts[id].y then paths[id] = path; break end
        end
    end
    for id in pairs(escaped or {}) do paths[id] = seen[id] or {} end
end

-- The second look of closings() (#724), the one place its steps are wired: the watched units that
-- stayed put in the first (M.stayedPut) are `replayAgain`ed -- a function of the set, run on the
-- board as it stood, which answers (their second paths, the ids that escaped) -- and their answer
-- taken (M.takeSecondLook). Asked of nothing when no unit stayed put. `paths` is edited.
function M.secondLook(paths, starts, gone, replayAgain)
    local again = M.stayedPut(paths, starts, gone)
    if next(again) == nil then return end
    local second, escaped = replayAgain(again)
    M.takeSecondLook(paths, second, starts, escaped)
end

-- The terrain closings() leaves on a tile a looter took, `t` its explorable() entry: an emptied
-- chest, else a closed village -- off the AI's loot lists (cp_utility.c
-- gTerrainList_LootableVillages(AndChests)), so the looter goes on to its next target.
function M.sackedTerrain(t)
    return t and t.kind == "chest" and M.TERRAIN_CHEST_EMPTY or M.TERRAIN_VILLAGE_CLOSED
end

-- The enemy phase, numbered from turn `now`'s as 1, at which a wave loaded on turn `turn`
-- reaches a tile `turns` of its moves away: it first moves on its own turn's phase.
function M.waveCloses(turn, now, turns)
    if not turns then return nil end
    return (turn - now) + turns
end

function M.firstNewEvent(now, later)
    for _, at in ipairs(later) do
        for script in pairs(at.scripts) do
            if not now[script] then return at.turn end
        end
    end
    return nil
end

local function cell(mem, base, x, y) return mem.u32(mem.u32(base) + y * 4) + x end
local function grid(mem, base, x, y) return mem.u8(cell(mem, base, x, y)) end

-- Whether a player sees tile (x, y): gBmMapFog is nonzero there (bmmap.c: BmMapFill(gBmMapFog,
-- !chapterVisionRange) fills every tile 1 without fog, and the refresh marks what a unit sees). The
-- one read of it: s.unseen's list, and the harness's per-act `tileSeen`.
function M.seenTile(mem, S, x, y) return grid(mem, S.gBmMapFog, x, y) ~= 0 end
-- gBmMapUnit's (x, y): set to unit `id` (0 = no unit) by putOn; liftOff clears it only when
-- `id` is the one there (a sandbox may have stood another unit on it), true when it did.
function M.putOn(api, x, y, id) api.write8(cell(api.mem, api.SYM.gBmMapUnit, x, y), id) end
function M.liftOff(api, x, y, id)
    if grid(api.mem, api.SYM.gBmMapUnit, x, y) ~= id then return false end
    M.putOn(api, x, y, 0)
    return true
end
-- Moves `u` onto (x, y): its struct and gBmMapUnit, so movement and blocking see it there.
-- Its id off the struct (+0B, as Board.unitAt reads it): harness.lua hands canAttack a lean unit
-- (Board.leanAt), which has none. A staged plan moves a unit onto a tile whose ally it moves
-- off later (stagePhase, the plan's own order), so by default the new unit takes the cell and
-- the ally's later liftOff then finds it is not the ally's. `keepOccupant` (asActive) leaves a
-- cell another unit holds as it is: the actor is only a struct there, off the map.
local UNIT_INDEX = 0x0B
-- gUnitArrayRed's 50 slots by unit id (bmunit.h:376; Board.FACTIONS' red)
local RED_FIRST, RED_LAST = 0x81, 0xB2
-- the blue ids GetFreeUnit(FACTION_BLUE) searches, in its order, both ends inclusive (bmunit.c
-- scans faction + 1 up to faction + 0x40, exclusive: 0x01..0x3F)
local BLUE_FIRST, BLUE_LAST = 0x01, 0x3F
-- The slots from id `first` to `last` no unit is loaded in (pCharacterData 0), by id, as memory
-- stands: GetFreeUnit's test (bmunit.c). Pure over mem.
function M.freeSlots(mem, S, first, last)
    local out = {}
    for id = first, last do
        local addr = mem.u32(S.gUnitLookup + id * 4)
        if addr ~= 0 and mem.u32(addr) == 0 then out[#out + 1] = { id = id, addr = addr } end
    end
    return out
end
-- Inside a sandbox: the Talk's recruit `e` (a phase's byId record) turned blue as the game turns
-- it (bmunit.c UnitChangeFaction: CopyUnit into GetFreeUnit(FACTION_BLUE)'s slot, ClearUnit on
-- its own), standing on its tile with its HP, so the enemy phase may strike it (#766: vanilla
-- Ch10's Amelia, red until Talked over, killed by the reds on the phase after). The game's own
-- writes are not journaled, so both structs, gActiveUnit and a carried partner's rescue byte
-- are kept first; her gBmMapUnit cell then holds her new id (M.standOn). -> her record as a
-- blue unit (e's fields, the new slot's id and addr, faction "blue"), or nil when no blue slot
-- is free (the game has none to give either).
function M.joinUs(api, call, S, e)
    local mem, Board = api.mem, api.Board
    assert(S.UnitChangeFaction, "sight.joinUs: symbols.lua lacks UnitChangeFaction (run gen_symbols.py)")
    local slot = M.freeSlots(mem, S, BLUE_FIRST, BLUE_LAST)[1]
    if not slot then return nil end
    local words = Board.UNIT_SIZE // 2
    api.keep16(e.addr, words)
    api.keep16(slot.addr, words)
    api.keep16(S.gActiveUnit, 2)
    local partner = mem.u8(e.addr + Board.UNIT_RESCUE)
    if partner ~= 0 then
        api.keep16(mem.u32(S.gUnitLookup + partner * 4) + (Board.UNIT_RESCUE & ~1), 1)
    end
    local x, y = mem.u8(e.addr + UNIT_X), mem.u8(e.addr + UNIT_Y)
    call(S.UnitChangeFaction, { e.addr, 0 })   -- FACTION_BLUE
    local u = {}
    for k, v in pairs(e) do u[k] = v end
    u.id, u.addr, u.faction = slot.id, slot.addr, "blue"
    M.standOn(api, u, x, y)
    return u
end
-- Inside a sandbox: every recruit `plan.joined` names turned blue (M.joinUs), in id order so two
-- recruits take the free slots alike every run. `byId` (a phase's units by id) is changed in
-- place: her red id gone, her blue record under the new id. -> { [red id] = blue id } and the
-- number of recruits no blue slot was free for (they are taken off as the plan's gone are, and
-- no death of theirs is read: the planner counts it, never silently).
function M.joinTalked(api, call, S, byId, plan)
    local joined, unjoined = {}, 0
    for _, id in ipairs(api.Board.sortedKeys(plan.joined or {})) do
        local u = byId[id] and M.joinUs(api, call, S, byId[id])
        if u then
            byId[id], byId[u.id], joined[id] = nil, u, u.id
        elseif byId[id] then
            unjoined = unjoined + 1
        end
    end
    return joined, unjoined
end
-- The Phantom character the summoner `charId` calls (gSummonConfig, classchg-data.c: rows of
-- { summoner, its Phantom }, three of them), or nil when the character is none of the three.
function M.summonOf(mem, S, charId)
    for row = 0, 2 do
        if mem.u8(S.gSummonConfig + row * 2) == charId then
            return mem.u8(S.gSummonConfig + row * 2 + 1)
        end
    end
    return nil
end
-- The characters gSummonConfig gives as summons (its second column, rows in use): { [charId] = true }.
-- A unit of one is the game's Phantom: its death costs nothing (UnitKill clears only its character
-- pointer, UNIT_IS_PHANTOM; ClearTemporaryUnits drops it at the chapter's end), whatever the ROM
-- hack names it.
function M.summonChars(mem, S)
    local out = {}
    for row = 0, 2 do
        local c = mem.u8(S.gSummonConfig + row * 2 + 1)
        if mem.u8(S.gSummonConfig + row * 2) ~= 0 and c ~= 0 then out[c] = true end
    end
    return out
end
-- Inside a sandbox: the blue unit of `charId` that a game call or a write just put in slot `id`,
-- read fresh off that slot alone (Board.unitAt: the whole record a phase's unit is, bag, HP,
-- class, state, which the army's reply and the wear read), stood on (x, y) (M.standOn) with its
-- record's tile set to it, and joined to `byId`. nil, and nothing stood, when the slot holds no
-- such unit. summonPhantoms' and standLoads' one owner.
function M.standFresh(api, byId, id, charId, x, y)
    local u = api.Board.unitAt(api.SYM.gUnitArrayBlue, id - BLUE_FIRST)
    if not (u and u.faction == "blue" and u.charId == charId) then return nil end
    M.standOn(api, u, x, y)
    u.x, u.y = x, y
    byId[id] = u
    return u
end
-- Inside a sandbox: every Summon the plan makes (`plan.summons` = { { id = the summoner's unit
-- id, x, y } }, in the plan's order) played as the game plays it: GenerateSummonUnitDef with the
-- summoner active and the tile in gActionData (SummonSelection_OnSelect), which loads the
-- Phantom (CLASS_PHANTOM, the summoner's level, an axe by that level: mapanim_summon.c) into the
-- first free blue slot, and it stands on its tile. `byId` (a phase's units by id) gains it.
-- The game's own writes are not journaled: the summoner pointer, the action's tile and the
-- slot are kept first (a sandbox that nests puts them back).
-- -> { [summoner id] = { id, charId, hp, x, y, level } } of the Phantoms that stood; a Summon the
-- game refuses (no free slot) is left out
function M.summonPhantoms(api, call, S, byId, plan)
    local mem, Board = api.mem, api.Board
    local out = {}
    for _, sm in ipairs(plan.summons or {}) do
        local who = byId[sm.id]
        local phantom = who and M.summonOf(mem, S, who.charId)
        local slot = phantom and M.freeSlots(mem, S, BLUE_FIRST, BLUE_LAST)[1]
        if slot then
            api.keep16(slot.addr, Board.UNIT_SIZE // 2)
            api.keep16(S.gActiveUnit, 2)
            api.keep16(S.gActionData + (ACTION_X_OTHER & ~1), 2)   -- xOther and yOther, halfword-aligned
            api.write32(S.gActiveUnit, who.addr)
            api.write8(S.gActionData + ACTION_X_OTHER, sm.x)
            api.write8(S.gActionData + ACTION_Y_OTHER, sm.y)
            call(S.GenerateSummonUnitDef, {})
            -- read fresh, off the memory the call wrote: the Phantom's record as a phase's unit
            local u = M.standFresh(api, byId, slot.id, phantom, sm.x, sm.y)
            if u then
                out[sm.id] = { id = u.id, charId = u.charId, hp = mem.u8(u.addr + UNIT_HP),
                               x = sm.x, y = sm.y, level = u.level }
            end
        end
    end
    return out
end
-- Inside a sandbox: each blue unit a plan's act loads that a retry remembers (`plan.loads` =
-- { { charId, x, y, words } }, the planner's loadsIn over Timeline.joins, #849), stood as the
-- earlier attempt's board showed it: its struct (`words`, M.wordsAt's) in the first free blue slot,
-- its index the slot's, on its remembered tile or the nearest free one (M.arrivalTile, as the
-- game's loader moves a unit off a taken tile), so the reds may strike it as any player unit.
-- `byId` (a phase's units by id) gains it. One with no words, no free slot or no tile is not
-- stood. api writes only: the journal undoes them when the sandbox returns.
-- -> { [i] = { id, charId, hp, x, y } } for plan.loads[i] stood, and the number not stood
function M.standLoads(api, byId, loads)
    local mem, S, Board = api.mem, api.SYM, api.Board
    local out, missed = {}, 0
    if not loads then return out, missed end
    local w, h = Board.mapSize()
    local io = { grid = function(x, y) return grid(mem, S.gBmMapUnit, x, y) end }
    for i, l in ipairs(loads) do
        local f = l.words and M.freeSlots(mem, S, BLUE_FIRST, BLUE_LAST)[1]
        local x, y, u
        if f then x, y = M.arrivalTile(io, l.x, l.y, w, h, Board) end
        if x then
            M.standIn(api, { id = f.id, addr = f.addr, words = l.words })
            -- the whole unit, as every other blue of the phase is (the army's reply reads its bag)
            u = M.standFresh(api, byId, f.id, l.charId, x, y)
        end
        if u then
            out[i] = { id = f.id, charId = l.charId, hp = mem.u8(f.addr + UNIT_HP), x = x, y = y }
        else
            missed = missed + 1
        end
    end
    return out, missed
end
-- How many tiles of a just-arrived unit's reach the planner judges it on (#849): the shortlist
-- M.safestTiles gives, each read by a judged phase of its own (planner's `loadPick`).
M.LOAD_SHORTLIST = 3

-- The tiles a unit that has just arrived may move to before the enemy phase (#849, PR 858
-- review), best first, at most `k`: of `tiles` (its reach from where it arrived, { x, y }), the
-- fewest enemies reaching it first (`danger(x, y)`, the game's danger count), then the nearest
-- (x, y), then row order. A count only, so it is a shortlist: the planner judges the arrival's
-- death on each (M.LOAD_SHORTLIST of them) and keeps the lowest. A loaded unit can move and act
-- on the player phase it arrives in (a loaded unit's state is cleared, bmunit.c ClearUnit, and
-- its loader sets no US_UNSELECTABLE), and the bot replans with it after the act. Pure.
function M.safestTiles(tiles, danger, x, y, k)
    local list = {}
    for _, t in ipairs(tiles) do
        list[#list + 1] = { t = t, d = danger(t.x, t.y), n = math.abs(t.x - x) + math.abs(t.y - y) }
    end
    table.sort(list, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        if a.n ~= b.n then return a.n < b.n end
        if a.t.y ~= b.t.y then return a.t.y < b.t.y end
        return a.t.x < b.t.x
    end)
    local out = {}
    for i = 1, math.min(k, #list) do out[i] = list[i].t end
    return out
end

-- Inside a sandbox: each remembered arrival a phase stood (`loaded`, M.standLoads') takes its own
-- move before the enemy phase, to the `picks[i]`-th tile (1 when none) of its shortlist
-- (M.safestTiles, M.LOAD_SHORTLIST long): `read(u, x, y)` -> { tiles (its reach from (x, y), the
-- game's movement map), danger (danger[y][x], the game's GenerateDangerZoneRange count) }. Its
-- struct and gBmMapUnit cell move there (M.standOn), which is where the phase's AI finds and
-- strikes it; `loaded[i]` carries the tile and `choices`, the shortlist's length, for the
-- planner's other picks. Known limit: the bot's real replan may park it elsewhere (its own march,
-- a job), so this is an optimistic bound, as a Talked recruit read where it joins is a
-- pessimistic one (stagePhase). api writes only.
function M.stepLoaded(api, byId, loaded, read, picks)
    for _, i in ipairs(api.Board.sortedKeys(loaded)) do
        local l = loaded[i]
        local u = byId[l.id]
        local r = read(u, l.x, l.y)
        local list = M.safestTiles(r.tiles, function(x, y)
            return r.danger[y] and r.danger[y][x] or 0
        end, l.x, l.y, M.LOAD_SHORTLIST)
        l.choices = #list
        local t = list[math.min((picks or {})[i] or 1, #list)]
        if t and (t.x ~= l.x or t.y ~= l.y) then
            M.standOn(api, u, t.x, t.y)
            u.x, u.y, l.x, l.y = t.x, t.y, t.x, t.y
        end
    end
end

-- Inside a sandbox: the HP a plan leaves its enemies (`reds` = plan.reds, { [id] = hp }) written
-- on each. A recruit that joined (`joined` = M.joinTalked's) stands under her blue id now, and
-- the HP the plan's blows left her is hers there: the planner reads her death off it.
function M.stageRedHp(api, byId, joined, reds)
    for id, hp in pairs(reds or {}) do
        local e = byId[id] or byId[joined[id]]
        if e then api.write8(e.addr + UNIT_HP, hp) end
    end
end
function M.standOn(api, u, x, y, keepOccupant)
    -- where it stands now, not u.x/u.y: a sandbox may have moved it already
    local cx, cy = api.mem.u8(u.addr + UNIT_X), api.mem.u8(u.addr + UNIT_Y)
    local id = api.mem.u8(u.addr + UNIT_INDEX)
    M.liftOff(api, cx, cy, id)
    local held = grid(api.mem, api.SYM.gBmMapUnit, x, y)
    if not (keepOccupant and held ~= 0 and held ~= id) then M.putOn(api, x, y, id) end
    api.write8(u.addr + UNIT_X, x)
    api.write8(u.addr + UNIT_Y, y)
end
-- The red unit in slot `id` as an arrival's stand-in (#713 fix 3, ADR 0456): the board's own
-- read of it (Board.unitAt: classId, level, items { id, uses }), with `mov` (M.movOf), `reach`
-- (the longest maxRange of its weapons, Board.itemRange; 0 with none) and `words` (the
-- struct's halfwords, for M.standIn). `Board` is the bound reader (api.Board). Pure over mem.
function M.arrivalOf(mem, S, Board, id)
    local u = Board.unitAt(S.gUnitArrayRed, id - RED_FIRST)
    u.mov, u.reach, u.words = M.movOf(mem, u.addr), Board.itemsReach(u.items), M.wordsAt(mem, Board, u.addr)
    return u
end

-- The struct at `addr` as its halfwords, in order (Board.UNIT_SIZE // 2 of them): what M.standIn
-- and M.standLoads write back. Pure over mem.
function M.wordsAt(mem, Board, addr)
    local out = {}
    for k = 0, Board.UNIT_SIZE // 2 - 1 do out[k + 1] = mem.u16(addr + k * 2) end
    return out
end

-- Inside a sandbox: the stand-in `e` ({ id, addr, words }, s.strike's) loaded into its free red
-- slot as M.arrivalOf read it, its index the slot's (ClearUnit keeps a slot's index,
-- bmunit.c:229). api writes only: the journal empties the slot again when the sandbox returns,
-- and the words any game call wrote there since with it.
function M.standIn(api, e)
    for k, v in ipairs(e.words) do api.write16(e.addr + (k - 1) * 2, v) end
    api.write8(e.addr + UNIT_INDEX, e.id)
end

-- The scripted arrivals (s.arrivalUnits' entries: eventTurn, phase) that act in the enemy phase of
-- player turn `turn` (`first`) and in the one after it (`second`, the lookahead's), #764 ADR 0525.
-- The game runs a turn event at its phase's start (bm.c BmMain_ChangePhase: SwitchPhases, then
-- RunPhaseSwitchEvents), before that phase builds its AI list (cp_order.c CpOrderMain:
-- BuildAiUnitList), so a unit a red-phase event loads acts in that same phase. The phases run
-- blue, red, green, so between red phase `turn` and red phase `turn` + 1 come green `turn`, blue
-- `turn` + 1 and red `turn` + 1 itself. A blue-phase event of `turn` has run already (its units
-- are on the board), and a green one of `turn` + 1 lands after both phases. Pure.
function M.arrivalsDue(arrivals, turn)
    local BLUE, GREEN, RED = M.PHASES[1], M.PHASES[2], M.PHASES[3]
    local first, second = {}, {}
    for _, a in ipairs(arrivals or {}) do
        local t, p = a.eventTurn, a.phase
        if t == turn and p == RED then
            first[#first + 1] = a
        elseif (t == turn and p == GREEN) or (t == turn + 1 and (p == BLUE or p == RED)) then
            second[#second + 1] = a
        end
    end
    return first, second
end
-- Whether the turn scan walks a turn event offered on turn `t` again (ADR 0525): the first time
-- it is offered, and again on each later turn it is offered when it has no completion flag
-- (`flag` 0, EventInfo +08): the game sets an event's flag when it runs (eventinfo.c
-- StartEventFromInfo), so a flagged event runs once, and flag 0 is never set (CheckChapterFlag),
-- so one with none runs on every turn of its range. `last` is the turn
-- it was last walked on, nil for never. Pure.
function M.walksAgain(last, flag, t)
    return last == nil or (flag == 0 and last ~= t)
end
-- Inside a phase's sandbox: each arrival of `list` (s.arrivalsDue's) loaded as the game's loader
-- left it (M.standIn) into the first free red slot (GetFreeUnit's, bmunit.c) and stood on its tile
-- (M.arrivalTile), so the phase's own AI list (BuildAiUnitList walks the red slots) holds it and it
-- decides as any red does, its bag the arrival's (M.arrivalOf's, which the kill set-up reads). Its record joins `byId`, marked `standIn` (M.plays: it lands in sight,
-- a fog-free chapter's), never `arrival`, which names a board unit's arrival turn for its memory
-- key and ghost (Board.memoryKey, M.ghostOf). One with no free slot or tile is not stood: the
-- game's loader finds no slot either. Every write is through api, so a sandbox's journal undoes it.
-- -> the records stood, in order.
function M.standArrivals(api, byId, list)
    local mem, S, Board = api.mem, api.SYM, api.Board
    local w, h = Board.mapSize()
    local io = { grid = function(x, y) return grid(mem, S.gBmMapUnit, x, y) end }
    local out = {}
    for _, a in ipairs(list) do
        local f = M.freeSlots(mem, S, RED_FIRST, RED_LAST)[1]
        local x, y = M.arrivalTile(io, a.x, a.y, w, h, Board)
        if f and x then
            M.standIn(api, { id = f.id, addr = f.addr, words = a.words })
            local e = { id = f.id, addr = f.addr, faction = "red", charId = a.charId,
                        classId = a.classId, level = a.level, items = a.items, x = x, y = y,
                        standIn = true }
            M.standOn(api, e, x, y)
            byId[f.id] = e
            out[#out + 1] = e
        end
    end
    return out
end
-- Whether a red unit plays in a judged phase as the player would see it (s.plays): a stand-in
-- (M.standArrivals) always, it lands in sight; else one a retry remembers (`knows(u)`), a ghost
-- (`ghost`, ADR 0455) or one in sight at the board read (`seen`). Pure.
function M.plays(u, knows, ghost, seen)
    return u.standIn == true or knows(u) or ghost == true or seen == true
end
-- The second phase's arrivals (M.arrivalsDue's `second`) by when they land between the two enemy
-- phases: a green- or blue-phase event's before the army's reply (the greens' phase and the
-- player's start first), a red-phase one's at the second phase's own start, after the reply.
-- -> beforeReply, atSecond. Pure.
function M.landsBeforeReply(second)
    local before, at = {}, {}
    for _, a in ipairs(second or {}) do
        local into = a.phase == M.PHASES[3] and at or before
        into[#into + 1] = a
    end
    return before, at
end
-- Where a stand-in lands: its load tile, or when a unit holds it the first free tile of the 3x3
-- around it, in the order the game's AdjustNewUnitPosition (muctrl.c) scans them. An ESTIMATE:
-- that function also asks the movement map, which is not read, so a wall beside the tile can be
-- chosen. `io.grid(x, y)` is gBmMapUnit's, `Board` the bound reader. -> x, y, or nil when the
-- 3x3 is full.
local AROUND = { { 0, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 },
                 { 0, 1 }, { 1, 1 } }
function M.arrivalTile(io, x, y, w, h, Board) return Board.freeBeside(io, x, y, AROUND, w, h) end

-- Inside a sandbox: `u` on (x, y) as the active unit, not yet acted, as the unit menu finds
-- it after a move: its struct there and gActiveUnit it, and OFF the unit map, the part of
-- UnitBeginAction (bmunit.c) a menu read sees. Its tile stays clear until
-- PlayerPhase_FinishAction (playerphase.c) puts it back after the act, so no list the menu
-- makes holds the unit itself. Left out: US_HIDDEN and gActiveUnitMoveOrigin, which no menu or
-- target code reads; a RefreshEntityBmMaps after this would put the unit back (bmmap.c skips
-- only hidden units), so no read here calls one.
-- Physic's list (ForEachUnitInRange, bmtarget.c) listed a wounded healer stood on its tile and
-- the game refused the target (vanilla E_20, campaign 4006, turn 24: Saleh, charId 0x17, a crash).
-- `asIs`: the unit's state left as it stands (canAttack asks from where a unit is, which may
-- be after its Canto move: AttackCommandUsability hides Attack from a US_HAS_MOVED unit).
function M.asActive(api, u, x, y, asIs)
    local S = api.SYM
    local id = api.mem.u8(u.addr + UNIT_INDEX)
    -- A wait tile may be an ally's (the plan may vacate it): the actor's struct stands there but
    -- the ally keeps its cell, so no read may ask the map who stands on the actor's tile. Zeroing
    -- it erased the ally for every later read in the sandbox, and the Drop list offered its tile
    -- (vanilla Ch2 seed 4005, turn 5, #654).
    M.standOn(api, u, x, y, true)
    M.liftOff(api, x, y, id)
    if not asIs then
        api.write32(u.addr + UNIT_STATE, api.mem.u32(u.addr + UNIT_STATE) & ~api.Board.US_HAS_MOVED)
    end
    api.write32(S.gActiveUnit, u.addr)
    api.write8(S.gActiveUnitId, id)
end
local function readGrid(mem, base, w, h)
    local g = {}
    for y = 0, h - 1 do
        g[y] = {}
        for x = 0, w - 1 do g[y][x] = grid(mem, base, x, y) end
    end
    return g
end

-- Inside a sandbox: `info` (scratch) made a fresh struct EventInfo over the chapter's event
-- list at `offset` in its ChapterEventGroup (GetChapterEventDataPointer), ready for the game's
-- SearchAvailableEvent -- the turn events (+00), the talks (+04), the location events (+08).
local function eventSearch(api, call, info, offset)
    local list = chapterEvents(api, call, offset)
    for o = 0, EVENT_INFO_SIZE - 4, 4 do api.write32(info + o, 0) end
    api.write32(info, list)
end

-- Inside a sandbox: the scripts the chapter's event list at `offset` offers now, in the game's
-- order, { { script, flag (EventInfo +08) } } (availableList), or { [script] = flag }
-- (availableScripts): the game's SearchAvailableEvent walk.
local function availableList(api, call, info, offset)
    eventSearch(api, call, info, offset)
    local out = {}
    local found = call(api.SYM.SearchAvailableEvent, { info })
    while found ~= 0 do
        out[#out + 1] = { script = api.mem.u32(info + EVENT_SCRIPT),
                          flag = api.mem.u32(info + EVENT_FLAG) }
        found = call(api.SYM.SearchNextAvailableEvent, { info })
    end
    return out
end
local function availableScripts(api, call, info, offset)
    local out = {}
    for _, e in ipairs(availableList(api, call, info, offset)) do out[e.script] = e.flag end
    return out
end

-- Inside a sandbox: the turn-event scripts the game offers at `turn` and `phase` (gPlaySt's
-- turn and faction set, then availableScripts over the chapter's turn events): { [script] = flag }.
-- The one reading of the game's per-phase turn-event check (eventinfo.c), s.nextTurnEvent's and
-- s.scriptedUnits'.
function M.turnScripts(api, call, info, turn, phase)
    api.write16(api.SYM.gPlaySt + PLAY_TURN, turn)
    api.write8(api.SYM.gPlaySt + PLAY_FACTION, phase)
    return availableScripts(api, call, info, CHAPTER_TURNS)
end

-- Inside a sandbox: how the chapter can end by a death, as the game's own death step says.
-- { gameOver = the charIds, on any side (an escort's too), whose death ends the game,
--   boss = the red charId whose death wins the chapter, or nil }.
-- Each candidate's GetDefeatTalkEntry row (the game's filter: route, chapter, flag not yet set)
-- gives the flag its death sets; SetPidDefeatedFlag sets it -- but never EVFLAG_GAMEOVER for the
-- chapter's protected unit on a non-story map -- and that flag is what RunWaitEvents ends the
-- game on. Each flag is cleared after (ClearFlag) before the next is read: GetDefeatTalkEntry
-- skips a row whose flag is set.
-- The candidates are the units on the map, then every other pid in gDefeatTalkList: a unit that
-- arrives mid-map has no slot yet when the Sight is built (vanilla Ch15's Ephraim arrives on
-- turn 2, and his row, any chapter, sets EVFLAG_GAMEOVER). A unit with a slot but off the field
-- (hidden, not loaded yet) is asked with its own faction; only a pid with no slot is unknown.
-- The boss: the red unit whose death raises EVFLAG_DEFEAT_BOSS (its row's flag) -- how the game
-- itself ends the chapter, not CA_BOSS, which a boss on a cloned generic row (Manchego Stars
-- ch03's grell) does not carry. A unit on the map is taken before one that arrives; one not on
-- the map yet is taken as red (only a boss's row raises that flag). On a Defeat Boss goal that
-- flag is the win. On any other goal it is the win only when the flag makes the Misc list offer a
-- new WIN event (M.winEvent: vanilla Ch13's `DefeatBoss(scr)` = AFEV(EVFLAG_WIN, scr,
-- EVFLAG_DEFEAT_BOSS), Main_Code_Helpers.h): a Seize map's boss has the same row (Ch3's Bazba)
-- and ends nothing, and Ch1's Misc list offers a TMP flag's event, not a WIN (#721).
-- struct DefeatTalkEnt; ROWS_MAX bounds the walk so a table with no end row fails loudly (vanilla
-- has 80 rows). PID_MAX: a row's pid is a u16, but a unit's pid is a u8 (struct CharacterData
-- +04 number) and SetPidDefeatedFlag takes a u8, so a row above 0xFF names no unit that can die.
local DEFEAT_TALK_SIZE, DEFEAT_TALK_END, DEFEAT_TALK_ROWS_MAX, PID_MAX = 0x0C, 0xFFFF, 1024, 0xFF
function M.endings(api, call, info, goal)
    local mem, S = api.mem, api.SYM
    local out, boss, asked = {}, nil, {}
    local before   -- the Misc list's scripts with no death flag set, read at the first candidate
    local function ask(charId, red)
        assert(charId, "sight: endings: a board unit with no charId")
        asked[charId] = true
        local ent = call(S.GetDefeatTalkEntry, { charId })
        if ent == 0 then return end
        local flag = mem.u16(ent + M.DEFEAT_TALK_FLAG)
        local candidate = not boss and red and flag == M.EVFLAG_DEFEAT_BOSS
        if candidate and goal.kind ~= "boss" then
            before = before or availableScripts(api, call, info, CHAPTER_MISC)
        end
        call(S.SetPidDefeatedFlag, { charId, flag })
        if call(S.CheckFlag, { M.EVFLAG_GAMEOVER }) & 0xFF ~= 0 then out[#out + 1] = charId end
        if candidate and (goal.kind == "boss"
                or M.winEvent(before, availableScripts(api, call, info, CHAPTER_MISC))) then
            boss = charId
        end
        call(S.ClearFlag, { flag })
    end
    local units, slotted = api.board().units, {}
    for _, u in ipairs(units) do
        if u.onField then ask(u.charId, u.faction == "red") end
        if u.charId then slotted[u.charId] = slotted[u.charId] or u.faction == "red" end
    end
    for row = 0, DEFEAT_TALK_ROWS_MAX do
        local pid = mem.u16(S.gDefeatTalkList + row * DEFEAT_TALK_SIZE)
        if pid == DEFEAT_TALK_END then break end
        assert(row < DEFEAT_TALK_ROWS_MAX, "sight: gDefeatTalkList has no end row")
        if not asked[pid] and pid <= PID_MAX then
            local red = slotted[pid]
            ask(pid, red == nil or red)
        end
    end
    return { gameOver = out, boss = boss }
end

-- ChangeUnitAi (eventscr3.c:33-58), inside a sandbox: `e`'s AI scripts switched, as an event's
-- CHAI does. A hidden or dead unit is left; an ai1 of AI_A_INVALID (0x15, the enumerator after
-- AI_A_14, cp_common.h:110) or an ai2 of AI_B_INVALID (0x13, after AI_B_12, :135) leaves that
-- script alone; each script's counter restarts at 0 and an ai2 of AI_B_0C flags the unit
-- AI_UNIT_FLAG_3 (cp_common.h:58). These are api writes, so the journal puts the board's words
-- back when the sandbox returns, and the decisions' own keep (M.keepAi: it holds the value it
-- finds first, here the woken one) unwinds before them, to the board's: no keep16 is
-- needed (it is for a game call's writes, which no journal sees).
local AI_A_INVALID, AI_B_INVALID, AI_B_0C, AI_UNIT_FLAG_3 = 0x15, 0x13, 0x0C, 0x08
local UNIT_AI_A_PC, UNIT_AI_B_PC = 0x43, 0x45
function M.changeUnitAi(api, e, ai1, ai2)
    if api.mem.u32(e.addr + UNIT_STATE) & (api.Board.US_HIDDEN | api.Board.US_DEAD) ~= 0 then
        return false
    end
    if ai1 ~= AI_A_INVALID then
        api.write8(e.addr + UNIT_AI1, ai1)
        api.write8(e.addr + UNIT_AI_A_PC, 0)
    end
    if ai2 ~= AI_B_INVALID then
        api.write8(e.addr + UNIT_AI2, ai2)
        api.write8(e.addr + UNIT_AI_B_PC, 0)
        if ai2 == AI_B_0C then
            api.write8(e.addr + M.UNIT_AI_FLAGS, api.mem.u8(e.addr + M.UNIT_AI_FLAGS) | AI_UNIT_FLAG_3)
        end
    end
    return true
end

-- The AI changes the plan's own waits cause, played inside a sandbox before the enemy phase
-- (#712). The game runs the chapter's Misc events after every unit's wait (RunWaitEvents,
-- eventinfo.c:1628-1659: SearchAvailableEvent over miscBasedEvents with gActiveUnit the unit that
-- waited, each script started after SetFlag(flag), StartEventFromInfo, eventinfo.c:71-77), and an
-- AREA entry (EvCheck0B_AREA, eventinfo.c:1020) offers its script when gActiveUnit stands in its
-- rectangle and its flag is clear. `waits` = the plan's waits, { { unit, x, y, order } }: for each,
-- in the order the plan acts them (`order`, the act's index; the game runs the events at each wait
-- in turn, so two entries sharing a flag fire for the first unit to wait), the unit is stood on
-- its end tile for the ask (its x and y bytes, journaled and put back: a unit the counter killed is in no board list, and
-- the game keeps a dead unit's tile, UnitKill, bmunit.c:958, and runs the wait events after the
-- action whether or not it died, playerphase.c:98-99, cp_perform.c:85-86) and the game is asked
-- what it offers there; a flag an earlier wait took is not offered again (the game's SetFlag before
-- the script), and each script's CHAI changes (M.scriptAiChanges) are written into the units of that
-- character in `byId` (ChangeAiForCharacter: every non-blue unit; M.changeUnitAi).
-- -> woken { { id, ai1, ai2 } }, and stats { positional, truncated }: the scripts that ran
-- whose CHAI_AT the walk did not read (#727) and whose walk the budget cut short, for the
-- planner's cost line (a plan's silent estimate is never silent).
-- `memo` = { tiles = {}, scripts = {} }, the board's: what the game offers on a tile (the Misc
-- kinds in vanilla -- AREA, the Defeat flags, AFEV, CauseGameOverIfLordDies -- ask the unit's
-- tile and the flags, never who it is) and what each script changes (ROM bytes). An ESTIMATE as
-- M.scriptAiChanges is: not modelled are RunWaitEvents' other work (it sets or clears
-- EVFLAG_DEFEAT_ALL, and runs nothing when flag 0x65 is set or no blue unit is left) and a
-- lookahead reply turn (armyReply: its units end elsewhere and wake nothing). `info` is a sandbox's
-- scratch.
function M.areaWake(api, call, info, byId, waits, memo)
    local S, mem = api.SYM, api.mem
    local fired, woken, stats = {}, {}, { positional = 0, truncated = 0 }
    local order = {}
    for i, w in ipairs(waits) do order[i] = w end
    local rank = {}
    for i, w in ipairs(waits) do rank[w] = i end
    table.sort(order, function(x, y)
        local ox, oy = x.order or math.huge, y.order or math.huge
        if ox ~= oy then return ox < oy end
        return rank[x] < rank[y]
    end)
    for _, b in ipairs(order) do
        local key = b.x * 64 + b.y
        local entries = memo.tiles[key]
        if not entries then
            -- stood on its end tile for the ask alone, then back: a dead actor is in no list of
            -- the phase, and a map refresh would put its struct on the tile it died on
            local ax, ay = mem.u8(b.unit.addr + UNIT_X), mem.u8(b.unit.addr + UNIT_Y)
            api.write8(b.unit.addr + UNIT_X, b.x)
            api.write8(b.unit.addr + UNIT_Y, b.y)
            api.write32(S.gActiveUnit, b.unit.addr)
            entries = availableList(api, call, info, CHAPTER_MISC)
            memo.tiles[key] = entries
            api.write8(b.unit.addr + UNIT_X, ax)
            api.write8(b.unit.addr + UNIT_Y, ay)
        end
        for _, entry in ipairs(entries) do
            if entry.flag == 0 or not fired[entry.flag] then
                fired[entry.flag] = true
                local fx = memo.scripts[entry.script]
                if not fx then
                    fx = M.scriptAiChanges(mem, entry.script)
                    memo.scripts[entry.script] = fx
                end
                stats.positional = stats.positional + fx.positional
                stats.truncated = stats.truncated + (fx.truncated and 1 or 0)
                for _, c in ipairs(fx.changes) do
                    for id, e in pairs(byId) do
                        if e.faction ~= "blue" and e.charId == c.charId
                                and M.changeUnitAi(api, e, c.ai1, c.ai2) then
                            woken[#woken + 1] = { id = id, ai1 = c.ai1, ai2 = c.ai2 }
                        end
                    end
                end
            end
        end
    end
    return woken, stats
end

-- Whether a Misc list's scripts `after` a death flag was set hold one `before` did not that
-- completes EVFLAG_WIN: the chapter's win event (an unconditional entry is in both; a TMP or
-- DefeatAll flag's is no DefeatBoss win). Scripts are keyed by address, so two entries sharing
-- one merge; every such pair in vanilla's Misc lists is AREA entries of one TMP flag (checked by
-- grepping each *-eventinfo.h Misc list for a repeated script), so none hides a WIN. Pure.
function M.winEvent(before, after)
    for script, flag in pairs(after) do
        if not before[script] and flag == M.EVFLAG_WIN then return true end
    end
    return false
end

-- Sight.batching(outer, guarded, log) -> sandbox, api: Sight.machine made re-entrant (the
-- planner's cost, #510 step 9) over `outer` (Sight.new's api), and an api whose writes it
-- journals. guarded = nil, or a function -> the spans of memory ({ { addr, bytes, name } }:
-- the unit structs, the trap pool) a nested sandbox must hand back as it found them, and
-- log = the list each word one did not hand back is added to (M.leaks), once a word, the
-- word then put back so the run plays on as if kept (PT_LEAKGUARD=1, a diagnostic: it reads
-- every span twice a sandbox).
function M.batching(outer, guarded, log)
    -- The outermost sandbox() saves the state and loads it back at the end, as Sight.machine
    -- always did; a call made inside it (s.batch, or one read calling another) runs within
    -- that save, and every byte it wrote through `api` is put back when it returns, so one
    -- read cannot leak into the next. A game function's own writes are not journaled. The
    -- ones a read can make fresh (a movement map, the battle structs, gAiDecision) it makes
    -- fresh first. The ones on a unit struct nothing makes fresh, so they are kept before the
    -- call (keep16: M.equip's bag, M.keepAi's AI bytes, M.keepMaps's state word, M.keepRide's
    -- ballista) and the journal puts them back.
    local mem0 = outer.mem
    -- kept[depth] = the addresses keep16 holds for the sandbox open at that depth
    local journal, kept
    local function journaled(read, write)
        return function(addr, v)
            if journal then journal[#journal + 1] = { addr, read(addr), write } end
            write(addr, v)
        end
    end
    local api = setmetatable({
        write8 = journaled(mem0.u8, outer.write8),
        write16 = journaled(mem0.u16, outer.write16),
        write32 = journaled(mem0.u32, outer.write32),
        -- keep16(addr, n): the n halfwords from addr are put back when the sandbox returns,
        -- for a game call about to write them itself (M.equip, M.keepAi), with no write made
        -- now. A halfword is kept once a sandbox: its first value there is the one put back,
        -- so a second keep (every enemy decision asks, M.keepAi) reads and journals nothing.
        keep16 = function(addr, n)
            if not journal then return end
            local held = kept[#kept]
            -- a span asked for again in this sandbox (every decision keeps the map pools) is
            -- already held whole: skip its walk. The memo lives in `held`, so it resets with it.
            local spans = held.spans
            if not spans then spans = {}; held.spans = spans end
            if (spans[addr] or 0) >= n then return end
            spans[addr] = n
            for k = 0, n - 1 do
                local at = addr + k * 2
                if not held[at] then
                    held[at] = true
                    journal[#journal + 1] = { at, mem0.u16(at), outer.write16 }
                end
            end
        end,
    }, { __index = outer })
    local machine = M.machine(api.cpu)
    local depth, outerCall, outerScratch = 0, nil, nil
    local function sandbox(fn)
        if depth == 0 then
            depth, journal, kept = 1, {}, { {} }
            -- the sandboxed call's own traceback survives the rethrow below (#849)
            local ok, a, b = xpcall(machine, traced, function(call, scratch)
                outerCall, outerScratch = call, scratch
                return fn(call, scratch)
            end)
            depth, journal, kept, outerCall, outerScratch = 0, nil, nil, nil, nil
            if not ok then error(a, 0) end
            return a, b
        end
        local mark = #journal
        local was = guarded and M.spanWords(mem0, guarded())
        depth = depth + 1
        kept[depth] = {}
        local ok, a, b = xpcall(fn, traced, outerCall, outerScratch)
        kept[depth] = nil
        depth = depth - 1
        for k = #journal, mark + 1, -1 do
            local e = journal[k]
            e[3](e[1], e[2])
            journal[k] = nil
        end
        if not ok then error(a, 0) end
        if was then
            for _, l in ipairs(M.leaks(mem0, was)) do
                M.logLeak(log, l)
                outer.write32(l.addr + l.off, l.was)
            end
        end
        return a, b
    end
    -- whether a sandbox is open: memory may then hold its writes, journaled or the game's own
    -- (a call's EquipUnitItemSlot reorders a bag; only M.equip keeps it, so call that)
    local function open() return depth > 0 end
    -- how many sandboxes are open (0 outside one): a ghostly() scope's own depth (#713)
    local function level() return depth end
    return sandbox, api, open, level
end

-- Whether the unit at `unitAddr` opens `terrain` as its bag stands: the game's own check, a key
-- slot of 0 or more (GetUnitKeyItemSlotForTerrain returns -1 for none). The one owner of that
-- read: s.opens, keyItemOpens and a theft's before-and-after (M.pilfer).
function M.opensAt(call, S, unitAddr, terrain)
    return s32(call(S.GetUnitKeyItemSlotForTerrain, { unitAddr, terrain })) >= 0
end

-- Inside a sandbox: `u` holds the weapon in item `slot` as it does after striking with it
-- (WeaponSelectMenu_Selected: EquipUnitItemSlot), the one it counters with next phase.
-- EquipUnitItemSlot reorders the bag in place, a game write no journal sees, so the bag is
-- journaled first and a nested sandbox puts it back: otherwise one judged plan's equip leaks
-- into the next one's, whose slot then names another item (vanilla Ch5: Seth's Iron Sword
-- left in front, his counter judged unable to kill Joshua, who then died to it).
-- It moves items 0..slot only (bmitem.c), so those are kept. api = M.batching's (its
-- Board bound: api.Board), call = the sandbox's. Every equip goes through here.
-- Whether the game takes `value` (id | uses << 8) for a key of the unit at `unitAddr` to
-- `terrain`: the item put alone in its bag, GetUnitKeyItemSlotForTerrain (bmunit.c) asked, the
-- bag put back. A Lockpick is a key only to a thief. io = { read16, write16 }, `call` the
-- sandbox's, B = board.lua's Board. The one owner: sight.keySources and harness's
-- INSPECT.isKey (Bot.fullBag). Not s.holding, which adds items after the unit's own for a
-- read of the unit as it fights: the game's key check finds the first key in the bag, so this
-- one needs the item alone, the others cleared (and, being a plain function over `io`, it is
-- called with no Sight object, from the harness).
function M.keyItemOpens(io, call, S, B, unitAddr, value, terrain)
    local bag = {}
    for k = 0, B.ITEM_COUNT - 1 do
        local at = unitAddr + B.UNIT_ITEMS + k * 2
        bag[k] = io.read16(at)
        io.write16(at, k == 0 and value or 0)
    end
    -- the item alone in slot 0: the slot the game's check finds, so >= 0 is its yes
    local key = M.opensAt(call, S, unitAddr, terrain)
    for k = 0, B.ITEM_COUNT - 1 do io.write16(unitAddr + B.UNIT_ITEMS + k * 2, bag[k]) end
    return key
end

-- What the game says `value` (id | uses << 8) opens for the unit, by demand kind
-- (M.LOCK_TERRAIN): { doors, chests }, each a keyItemOpens read.
function M.keyOpens(io, call, S, B, unitAddr, value)
    local out = {}
    for kind, terrain in pairs(M.LOCK_TERRAIN) do
        out[kind] = M.keyItemOpens(io, call, S, B, unitAddr, value, terrain)
    end
    return out
end

-- Whether a keyOpens read opens any lock: what makes an item a "key" in a bag.
function M.opensAnyLock(opens)
    for kind in pairs(M.LOCK_TERRAIN) do
        if opens[kind] then return true end
    end
    return false
end

-- A keyOpens read kept per unit and item id: the game's key check reads the id, never the uses
-- (the one value `uses` is taken from, the first copy seen), so one read serves every copy.
function M.keyReader(io, call, S, B)
    local memo = {}
    return function(unitAddr, item)
        local k = unitAddr .. ":" .. item.id
        if memo[k] == nil then
            memo[k] = M.keyOpens(io, call, S, B, unitAddr, item.id | (item.uses << 8))
        end
        return memo[k]
    end
end

-- fn(copy) with each of `values` (id | uses << 8, in order) in the first empty slots of `u`'s
-- bag, inside a sandbox: what the game would say of the unit holding those items (what the
-- prep shop would sell it), asked of the game itself and put back on return, fn's error
-- included. `copy` is the board unit with the items listed, so s.answer and s.weapons read it
-- as held. `without` (nil: none) lists items { id, uses } the unit has handed over: each takes
-- one matching item out of the bag first (the bag packed again), so the copy is the unit as it
-- fights after a spare left it. The bag must be packed: the board read (Board.items) and the
-- roster stop at the first empty slot, so an item past a gap is one `u.items` does not list, and
-- a value written after #u.items would land on it. api = M.batching's, sandbox its sandbox.
function M.holding(api, sandbox, u, values, fn, without)
    local Board = api.Board
    local slot = #u.items
    for k = slot, Board.ITEM_COUNT - 1 do
        if api.mem.u16(u.addr + Board.UNIT_ITEMS + k * 2) ~= 0 then
            error("sight.lua: holding: the bag is not packed (an item past slot " .. slot .. ")", 2)
        end
    end
    local kept = {}
    for i, it in ipairs(u.items) do kept[i] = it end
    for _, w in ipairs(without or {}) do
        local found
        for i, it in ipairs(kept) do
            if it.id == w.id and it.uses == w.uses then found = i; break end
        end
        if not found then
            error(string.format("sight.lua: holding: the bag holds no item 0x%X at %s uses", w.id,
                tostring(w.uses)), 2)
        end
        table.remove(kept, found)
    end
    if #kept + #values > Board.ITEM_COUNT then error("sight.lua: holding: the bag is full", 2) end
    return sandbox(function()
        local items = table.move(kept, 1, #kept, 1, {})
        for k, value in ipairs(values) do items[#kept + k] = { id = value & 0xFF, uses = value >> 8 } end
        for k = 1, Board.ITEM_COUNT do
            local it = items[k]
            api.write16(u.addr + Board.UNIT_ITEMS + (k - 1) * 2, it and (it.id | (it.uses << 8)) or 0)
        end
        return fn(setmetatable({ items = items }, { __index = u }))
    end)
end

-- Inside a sandbox: the map change at (x, y) applied as the game applies it, every write
-- journaled through `api` so the next judged plan finds the map as it was. A door's event
-- (EvtListDOOR: script 1, the map change alone) and a broken wall (UpdateObstacleFromBattle)
-- both run ApplyMapChangesById then RefreshTerrainBmMap: each non-zero tile of the change's
-- rectangle (struct MapChange: +01 x, +02 y, +03 w, +04 h, +08 data) into gBmMapBaseTiles, and
-- its terrain gTilesetTerrainLookup[tile >> 2] into gBmMapTerrain. Done by hand, not by
-- TriggerMapChanges, whose own writes no journal sees: one plan's open door leaked into every
-- later plan's board (PR #596 review). Then, as TriggerMapChange does (eventscr_utils.c), the
-- roofed units the change unroofs come out (M.unroof): a door onto a roofed room shows the
-- units in it, and the judged phase plays them (#766: vanilla Ch14's (22,17) door unroofs the
-- corridor that holds Rennac and his squad, and every plan that opened it was judged against an
-- empty corridor). What it leaves out: the change's enabled bit and a wall's trap (read by no
-- enemy's move). No change at the tile: nothing.
function M.openMap(api, call, S, x, y)
    local mem = api.mem
    local unroofed = false
    for _, t in ipairs(M.mapChangeTiles(mem, call, S, x, y) or {}) do
        local at = cell(mem, S.gBmMapTerrain, t.x, t.y)
        unroofed = unroofed or (mem.u8(at) == api.Board.TERRAIN_ROOF and t.terrain ~= api.Board.TERRAIN_ROOF)
        -- a u16 grid: `cell`'s row, two bytes a tile
        api.write16(cell(mem, S.gBmMapBaseTiles, 0, t.y) + t.x * 2, t.tile)
        api.write8(at, t.terrain)
    end
    if unroofed then M.unroof(api, call, S) end
end

-- Inside a sandbox: UpdateRoofedUnits (bmtrick.c), every write journaled. Each unit whose tile
-- is no roof now comes out (Board.unroofed: US_HIDDEN | US_UNDER_A_ROOF cleared, US_BIT8 set),
-- and the entity maps are refreshed (M.refresh, which keeps every unit's state word and the map
-- pools) so it stands on the unit map and the AI plays it. -> the unit ids it brought out (none:
-- no refresh).
function M.unroof(api, call, S)
    local mem, B = api.mem, api.Board
    local out, all = {}, {}
    for _, f in ipairs(B.FACTIONS) do
        for _, u in ipairs(B.leanList(f.name)) do
            all[#all + 1] = u
            local new = u.onMap and B.unroofed(u.state, mem.u8(cell(mem, S.gBmMapTerrain, u.x, u.y)))
            if new then
                api.write32(u.addr + UNIT_STATE, new)
                out[#out + 1] = mem.u8(u.addr + UNIT_INDEX)
            end
        end
    end
    if #out > 0 then M.refresh(api, call, S, all) end
    return out
end

-- The tiles the map change at (x, y) writes, { x, y, tile, terrain } row by row: each non-zero
-- tile of its rectangle, as ApplyMapChangesById writes them, and the terrain
-- RefreshTerrainBmMap reads for it (gTilesetTerrainLookup[tile >> 2]); nil when no change
-- covers the tile. The one walk of a change's rectangle: openMap applies it, sight.mapChange
-- says what a door or wall opens (a gate two tiles deep, a roofed room, opens whole with its
-- first tile). `costs` (optional): a movement cost table (GetUnitMovementCost's s8 per terrain,
-- -1 = no way); only the tiles it walks are kept, each with its `cost` -- a change also draws
-- the walls round what it opens, and they are no ground.
function M.mapChangeTiles(mem, call, S, x, y, costs)
    local id = call(S.GetMapChangeIdAt, { x, y })
    if id >= 0x80000000 then return nil end
    local mc = call(S.GetMapChange, { id })
    if mc == 0 then return nil end
    local x0, y0, w, h = mem.u8(mc + 1), mem.u8(mc + 2), mem.u8(mc + 3), mem.u8(mc + 4)
    local data, lookup = mem.u32(mc + 8), mem.u32(S.gTilesetTerrainLookup)
    local out, k = {}, 0
    for iy = 0, h - 1 do
        for ix = 0, w - 1 do
            local tile = mem.u16(data + 2 * k)
            k = k + 1
            if tile ~= 0 then
                local terrain = mem.u8(lookup + (tile >> 2))
                local cost = costs and mem.s8(costs + terrain)
                if not costs or cost > 0 then
                    out[#out + 1] = { x = x0 + ix, y = y0 + iy, tile = tile, terrain = terrain,
                                      cost = cost or nil }
                end
            end
        end
    end
    return out
end

-- M.spanWords(mem, spans) -> { { addr, words, n, name } }: each span ({ addr, bytes, name }: a
-- unit struct, the trap pool) as it reads now, in its n words.
-- M.leaks(mem, was) -> { { name, addr, off, was, now } }: every word of one that no longer
-- reads as `was` has it. M.batching's guard (PT_LEAKGUARD=1) asks after a nested sandbox put
-- its journal back: a difference is a game call's write that nothing kept, the kind that made
-- one judged plan leak into the next (the bag, #554; the AI bytes, the fog bits and a rider's
-- ballista, #510).
-- M.logLeak(log, leak): `leak` added to the list `log` (log.seen indexes it by word), or the
-- one already there counted again, with any new value it leaked to: one game call leaks the
-- same word every plan it judges, and a second call may leak it to another value.
-- M.leakLine(leak) -> what a run's end says of it.
function M.spanWords(mem, spans)
    local out = {}
    for x, span in ipairs(spans) do
        local words, n = {}, span[2] // 4
        for k = 0, n - 1 do words[k] = mem.u32(span[1] + k * 4) end
        out[x] = { span[1], words, n, span[3] }
    end
    return out
end
function M.leaks(mem, was)
    local out = {}
    for _, u in ipairs(was) do
        for k = 0, u[3] - 1 do
            local now = mem.u32(u[1] + k * 4)
            if now ~= u[2][k] then
                out[#out + 1] = { name = u[4], addr = u[1], off = k * 4, was = u[2][k], now = now }
            end
        end
    end
    return out
end
function M.logLeak(log, l)
    log.seen = log.seen or {}
    local key = l.addr + l.off
    local got = log.seen[key]
    if not got then
        -- nows lists each value it leaked to, in order; nowSeen is the set (a value of 1 kept
        -- in the list itself would overwrite its first entry)
        got = { name = l.name, addr = l.addr, off = l.off, was = l.was, nows = {}, nowSeen = {},
                n = 0 }
        log.seen[key] = got
        log[#log + 1] = got
    end
    got.n = got.n + 1
    if not got.nowSeen[l.now] then
        got.nowSeen[l.now] = true
        got.nows[#got.nows + 1] = l.now
    end
end
function M.leakLine(l)
    local nows = {}
    for k, v in ipairs(l.nows) do nows[k] = ("0x%08X"):format(v) end
    return ("sandbox leak: the %s at 0x%08X, word +0x%02X, was 0x%08X and is %s after its "
        .. "sandbox returned (%d times): a game call wrote it and no keep16 held it "
        .. "(sight.lua's header)"):format(l.name, l.addr, l.off, l.was,
                                          table.concat(nows, " or "), l.n)
end

-- Inside a sandbox, before an enemy decides (aiDecide) or its phase starts (M.aiPhaseStart,
-- whose two game calls write aiFlags and ai_counter): the AI bytes of `units` (every unit on
-- the board, a list or a table by id) are put back when the sandbox returns, the ones the game's
-- AI writes on unit structs as it decides. On the deciding unit (gActiveUnit): ai1, ai2 and both
-- script counters (cp_script.c: AiScriptCmd_02_ChangeAi, and each command's (*pc)++ on ai_a_pc
-- or ai_b_pc), ai_counter (AiScriptCmd_10_DoLooting; cp_battle.c
-- AiAttemptStealActionWithinMovement; cp_0803E2F4.c AiTryMoveToSpecificPosition) and aiFlags
-- (the escape flag: cp_utility.c AiGetChestUnlockItemSlot, which AiFindPillageLocation calls,
-- and cp_script.c AiScriptCmd_17_DoEscape; cpextra_80407F0.c AiSpecialItemLockpick). On
-- ANOTHER unit: aiFlags alone (cp_0803E2F4.c AiTryGetNearestHealPoint flags the unit standing
-- on the heal tile). Every unit's whole AI block is kept all the same, not the decider's
-- alone: a keep is free after the first one in a sandbox (keep16), and that no decision
-- writes another unit's block is a reading of the decomp, not a measurement.
-- Without it a looter the closings replay had played past its last village read as no looter
-- (PillageThenPursue sets AI2 to 0) for the rest of the decision's batch: vanilla Ch9's village
-- read "closes in 3 phases" once and "never closes" every time after, each turn (#510).
function M.keepAi(api, units)
    for _, o in pairs(units) do
        api.keep16(o.addr + M.UNIT_AI_FLAGS, 1)
        api.keep16(o.addr + M.UNIT_AI_CONFIG, M.UNIT_AI_WORDS)
    end
end

-- Inside a sandbox, before the game refreshes its maps: every unit's state word is put back
-- when the sandbox returns. RefreshEntityBmMaps (bmmap.c RefreshUnitsOnBmMap) rewrites a red
-- unit's fog bits for the board it is called on: US_BIT9 set on one standing in fog, and
-- cleared for US_BIT8 on one our units now see. A judged plan stands our units elsewhere, so
-- the refresh inside it marks as seen an enemy only that plan would reveal; the journal puts
-- our units back and, without this, left the enemy seen for every plan judged after it in
-- the batch, where it then decided and struck (s.decides reads the bit before any refresh).
-- Found by PT_LEAKGUARD on vanilla Ch6, turn 2 (#510). `units` as M.keepAi's.
-- M.refresh is that keep and the call; aiDecide, whose refresh rides in its one call list,
-- keeps and lists it itself. Every refresh inside a sandbox is one of the two.
-- The map pools are kept the same way (M.keepMapPools): the refresh clears gBmMapUnit,
-- gBmMapHidden and gBmMapFog and refills them from the structs as the sandbox stands them, a
-- unit it hides left out, and the journal puts only the structs back. The AI's own decision
-- hides our units (closings, onlyTarget), so the refresh in it wiped every blue unit off the
-- unit map for the plans read after it in the batch: Drop's list offered the tile of an ally
-- standing there and the game refused it (vanilla Ch19, campaign 4002 attempt 2 turn 12,
-- #681). The hidden and fog maps are the same refresh's, kept on the same list.
function M.keepMaps(api, units)
    for _, o in pairs(units) do api.keep16(o.addr + UNIT_STATE, 2) end
    M.keepMapPools(api)
end
-- The map pools a refresh rebuilds (bmmap.c RefreshEntityBmMaps: BmMapFill on each).
M.REFRESHED_MAPS = { "gBmMapUnit", "gBmMapHidden", "gBmMapFog" }
-- Each pool's cells, put back when the sandbox returns. BmMapInit lays a map out as h + 4 row
-- pointers then (w + 2)-wide rows, the handle on the third pointer; BmMapFill clears
-- (h + 4) * (w + 2) bytes from the first pointer, an odd count less its last byte (size - 1),
-- and so does this: halfwords, floor. A missing symbol or a map not built yet is a programming
-- error (a refresh only runs on a loaded chapter's map; gen_symbols.py must list the pool), so
-- it raises, naming it, instead of keeping nothing.
function M.keepMapPools(api)
    local mem, S = api.mem, api.SYM
    if not S.gBmMapSize then error("keepMapPools: SYM.gBmMapSize is missing", 0) end
    local w, h = api.Board.mapSize()   -- the bound reader (Board.bind)
    local words = ((w + 2) * (h + 4)) // 2
    for _, name in ipairs(M.REFRESHED_MAPS) do
        if not S[name] then error("keepMapPools: SYM." .. name .. " is missing (gen_symbols.py)", 0) end
        local rows = mem.u32(S[name])
        if rows == 0 then error("keepMapPools: " .. name .. " is not built (no map loaded)", 0) end
        api.keep16(mem.u32(rows - 8), words)
    end
end
function M.refresh(api, call, S, units)
    M.keepMaps(api, units)
    call(S.RefreshEntityBmMaps, {})
end

-- Inside a sandbox, before enemy `e` decides (aiDecide): a ballista's rider is put back on
-- it when the sandbox returns. The AI's attack decision steps the deciding unit off a ballista
-- that is spent, or when it picks its own weapon over it (cp_battle.c
-- AiAttemptOffensiveAction and AiAttemptCombatWithinMovement: bmarch.c
-- TryRemoveUnitFromBallista), which clears US_IN_BALLISTA (the state word: M.keepMaps keeps
-- it), the unit's ballistaIndex, and on the ballista's trap its ridden flag and its tile, set
-- to the unit's. Without it the rider read as on foot, and the ballista as free and standing
-- where a judged plan had stood the rider, for every plan judged after. Found by PT_LEAKGUARD
-- on vanilla Ch13, turn 11 (#510). The step off also redraws (RefreshUnitSprites), which
-- writes every unit's pMapSpriteHandle anew, null on one the plan hid: only drawing reads it,
-- and `units` (as M.keepAi's) have it kept all the same, so the guard stays exact.
function M.keepRide(api, S, e, units)
    if not M.riding(api.mem.u32(e.addr + UNIT_STATE)) then return end
    for _, o in pairs(units) do api.keep16(o.addr + M.UNIT_SPRITE, 2) end
    api.keep16(e.addr + M.UNIT_BALLISTA, 1)
    api.keep16(S.sTrapPool + api.mem.u8(e.addr + M.UNIT_BALLISTA) * M.TRAP_SIZE,
               M.TRAP_SIZE // 2)
end

-- One word of a battle unit, at offset `at`, as the played exchanges are kept by it (the
-- sight's battleKey): less where the unit stands, and less its aiFlags and ai_counter. The
-- enemy phase's start rewrites both on a unit (M.aiPhaseStart: the heal flag from its HP, a
-- player unit's flags from its bag, its ai_counter a count of the units around it), and no
-- battle code reads either: aiFlags is read in cp_*.c, cpextra_80407F0.c, eventscr3.c and
-- bmsave.c alone, ai_counter by the AI on the unit deciding and by bmsave.c. Kept in the key,
-- ai_counter made one exchange a new one wherever the unit stood: vanilla Ch6 seed 1001
-- played 1,949 simulations for the 1,496 it needs, the same decisions.
function M.battleWord(at, word)
    if at == BU_POSITION then return word & ~POSITION_BITS end
    if at == BU_AI_FLAGS or at == BU_AI_COUNTER then return word & ~AI_BYTE_BITS end
    return word
end

-- Inside a sandbox, where a simulated enemy phase begins: the game's own phase start
-- (cp_phase.c AiPhaseInit), which no player-phase read had run. Its field assignments are
-- written here as they stand and its two calls made, the faction red first:
-- UpdateAllPhaseHealingAIStatus sets the heal flag (aiFlags bit 0) of each unit of
-- gPlaySt.faction from its HP, which the turn order (cp_order.c) and the staff AI read on
-- units other than the decider, and SetupUnitInventoryAIFlags reads the player's units for
-- gAiState.bestBlueMov and their aiFlags and ai_counter. AiPhaseInit itself is not called: it
-- starts gProcScr_CpOrder, which would play the phase on the sandbox's next frame.
-- Without it a judged phase read the player phase's leftovers: the flags and cmd_result of
-- the last real enemy phase (the save's on turn 1, specialItemFlags and bestBlueMov too), and
-- the heal flag of an enemy the plan had just wounded as it stood before the wound. Once
-- every player unit had acted the flags read AI_FLAG_BERSERKED (4, cp_phase.c
-- AiPhaseBerserkInit's value), and every enemy then decided as a berserked unit, no script
-- run: vanilla Ch9's looters attacked their own side in each such read, 104 decisions of 320
-- in one attempt, and took no village (#510, ADR 0407).
-- What the sandbox hands back: every write made here (journaled), gAiState.bestBlueMov
-- (journaled with unk84's halfword before the game writes it) and the units' aiFlags and
-- ai_counter (M.keepAi; `units` as its: Board.read's every occupied slot). NOT handed back:
-- the scratch maps SaveNumberOfAlliedUnitsIn0To8Range fills for each player unit
-- (gBmMapMovement zeroed, and its 8-tile range added into whichever map gWorkingBmMap names
-- then, cp_utility.c), as no game call's map writes are; what follows a phase start is an
-- enemy's decision, which makes its maps anew. ai_counter is therefore a count of the units
-- around a player unit only when the working map is the movement map; nothing reads it there.
-- `after` = the caller's next calls, run in the same list (a list is one emulated run, a call
-- of its own a frame more on every phase and strike) -> the last one's r0.
-- `known` = what the two calls wrote on this very board (M.phaseStarted, read after an
-- earlier start), written back in their place: a strike stands one unit elsewhere and
-- changes its equipped weapon, and neither call reads where a unit stands or which weapon
-- is first (the heal flag is from HP, bestBlueMov and a player unit's flags from who is on
-- the map, its Mov and what its bag holds), bar ai_counter and the scratch maps: no decision
-- read off them was seen to change (ADR 0407: the same acts on four runs with the calls on
-- every strike and with them once a board). Called for every strike they cost vanilla Ch14
-- seed 1001 47.8 CPU s against main's 46.2.
-- What both phase starts (AiPhaseInit, AiPhaseBerserkInit) write alike, after keeping the units'
-- AI bytes for the sandbox to hand back: the phase's faction and AI flags, unk7E, cmd_result and
-- the chapter's specialItemFlags. -> their two calls, then `after`'s, as one list.
local function phaseFields(api, S, units, faction, flags, after)
    local mem, A = api.mem, S.gAiState
    M.keepAi(api, units)
    api.write8(S.gPlaySt + PLAY_FACTION, faction)
    api.write8(A + AI_FLAGS, flags)
    api.write8(A + AI_UNK7E, 0xFF)
    for k = 0, AI_CMD_RESULTS - 1 do api.write8(A + AI_CMD_RESULT + k, 0) end
    api.write32(A + AI_ITEM_FLAGS, mem.u32(S.gAiItemConfigTable + api.chapter() * 4))
    local list = { { S.UpdateAllPhaseHealingAIStatus, {} }, { S.SetupUnitInventoryAIFlags, {} } }
    for _, c in ipairs(after or {}) do list[#list + 1] = c end
    return list
end

-- A kept phase start's (M.phaseStarted) writes, put back in place of the two calls.
local function putKnown(api, S, units, known)
    api.write8(S.gAiState + AI_BEST_MOV, known.mov)
    for _, o in pairs(units) do api.write8(o.addr + M.UNIT_AI_FLAGS, known.flags[o.addr]) end
end

function M.aiPhaseStart(api, call, S, units, after, known)
    local A = S.gAiState
    local list = phaseFields(api, S, units, M.PHASES[3], AI_FLAG_0, after)
    api.write8(A + AI_ORDER_STATE, 0)
    api.write16(A + AI_UNK84, 0)
    if known then
        putKnown(api, S, units, known)
        return call(after)
    end
    return call(list)
end

-- Our units the game's berserk phase moves after our player phase (#660): bm.c runs
-- gProcScr_BerserkCpPhase right after each phase, before the next faction's, and
-- cp_order.c CpOrderBerserkInit lists the phase faction's units whose status is BERSERK and
-- whose state is none of the skipped bits (Board.berserks), in unit-index order (no sort). `units` = Board.read's, `after` = the player phases that start
-- before the one this phase follows (0: this turn's; 1: the lookahead's second phase): each
-- start ticks the status down once and clears it at 0 (bmunit.c TickActiveFactionTurn), so a
-- unit berserks then only while its duration is above `after`. `Board` = api.Board (its
-- status and state bits). -> the ids, in the game's order
function M.berserkers(mem, Board, units, after)
    local out = {}
    for _, o in pairs(units) do
        if o.faction == "blue" and Board.berserks(mem.u8(o.addr + Board.UNIT_STATUS),
                                                  mem.u32(o.addr + UNIT_STATE), after) then
            out[#out + 1] = o.id
        end
    end
    table.sort(out)
    return out
end

-- Inside a sandbox, the berserk phase's start for the player's side (cp_phase.c
-- AiPhaseBerserkInit): the fields both starts write (phaseFields), the faction the player's (the
-- phase runs inside the player phase) and AI_FLAG_BERSERKED, then its two calls. Unlike
-- AiPhaseInit it leaves orderState and unk84 alone. What follows is the berserked units'
-- decisions; the enemy phase after starts anew (aiOrder). `known` = what the two calls wrote on
-- this very board (M.phaseStarted), written back in their place as M.aiPhaseStart does.
function M.berserkPhaseStart(api, call, S, units, known)
    local list = phaseFields(api, S, units, M.PHASES[1], AI_FLAG_BERSERKED)
    if known then return putKnown(api, S, units, known) end
    call(list)
end

-- The red units' fog bits (US_BIT9, and US_BIT8 the refresh clears) as they stand, which the
-- berserk phase's refreshes under the player's faction rewrite (bmmap.c RefreshUnitsOnBmMap):
-- `units` as M.berserkers', `Board` its too (Board.FOG_BITS) -> { [addr] = bits }, for M.putFog
function M.keptFog(mem, Board, units)
    local out = {}
    for _, o in pairs(units) do
        if o.faction == "red" then out[o.addr] = mem.u32(o.addr + UNIT_STATE) & Board.FOG_BITS end
    end
    return out
end
-- ... put back on each unit's state word, its other bits as they are now (`kept` may be nil)
function M.putFog(api, Board, kept)
    for addr, bits in pairs(kept or {}) do
        api.write32(addr + UNIT_STATE, (api.mem.u32(addr + UNIT_STATE) & ~Board.FOG_BITS) | bits)
    end
end

-- Whether a berserk strike (t.berserk) kills its target on the phase's likeliest way: its HP
-- `left` after the strike is 0 (M.strikeLeft). Such a target is taken off the map for the units
-- after it, as nextPhase takes one; an enemy's own strike keeps its target (the judged phase
-- reads it on the target's whole odds).
function M.berserkKills(t, left) return t.berserk == true and left <= 0 end

-- An enemy's status staff (#674) as its decision names it: AI_ACTION_STAFF (cp_staff.c
-- AiStaffSleepBerserk, AiStaffSilence: AiSetDecision's target and item slot) with a staff whose
-- hit sets a status (Board.STATUS_STAVES) in the decided slot of the unit at `actor`. `D` =
-- gAiDecision. -> { target = its id, status, tile = { x, y } }, or nil for any other act (a
-- heal staff's included: it sets no status, and the judged phase does not play it)
-- The item id in the decision's slot of the unit at `actor` (AiSetDecision's itemSlot). Read only
-- for an act that names an item: another act leaves the slot stale.
function M.decisionItem(mem, Board, D, actor)
    return mem.u16(actor + Board.UNIT_ITEMS + mem.u8(D + Board.AI_DEC.SLOT) * 2) & 0xFF
end

function M.staffAct(mem, Board, D, actor)
    local DEC = Board.AI_DEC
    if mem.u8(D + DEC.ACTION) ~= Board.AI_ACTION_STAFF then return nil end
    local item = M.decisionItem(mem, Board, D, actor)
    local status = Board.STATUS_STAVES[item]
    if not status then return nil end
    return { target = mem.u8(D + DEC.TARGET), status = status,
             tile = { x = mem.u8(D + DEC.X), y = mem.u8(D + DEC.Y) } }
end
-- A thief's Lockpick on an open chest as its decision names it: AiTryDoSpecialItems runs before
-- the pillage search (cp_script.c AiScriptCmd_10_DoLooting), and its Lockpick step
-- (cpextra_80407F0.c AiSpecialItemLockpick, the one special item that targets chests:
-- sAiSpecialItemFuncLut) decides a use-item act on the chest's own tile with the Lockpick in its
-- slot. It is no pillage, so the closings replay missed every Lockpick thief's chest (vanilla
-- Ch16 s4005, instrumented replay d785a: the east thief decided it on (20,3) every phase, and
-- nothing closed). A Door Key's or an Antitoxin's use-item act names another item. `open` =
-- closings' open tiles by "x,y". -> { x, y } of the chest, or nil for any other act
function M.lockpickAct(mem, Board, D, actor, open)
    local DEC = Board.AI_DEC
    if mem.u8(D + DEC.ACTION) ~= Board.AI_ACTION_USEITEM then return nil end
    if M.decisionItem(mem, Board, D, actor) ~= M.ITEM_LOCKPICK then return nil end
    local x, y = mem.u8(D + DEC.X), mem.u8(D + DEC.Y)
    local t = open[x .. "," .. y]
    return t and t.kind == "chest" and { x = x, y = y } or nil
end
-- An enemy thief's steal as its decision names it: AI_ACTION_STEAL (cp_battle.c
-- AiAttemptStealActionWithinMovement: AiSetDecision's tile, target and the item's slot in the
-- target's bag, taken from the highest-ranked item among every unit the thief can stand beside,
-- the game's own choice, ADR 0379). `D` = gAiDecision. -> { steal = true, target = the id, slot,
-- tile = { x, y } the thief stands on }, or nil for any other act
function M.stealAct(mem, Board, D)
    local DEC = Board.AI_DEC
    if mem.u8(D + DEC.ACTION) ~= Board.AI_ACTION_STEAL then return nil end
    return { steal = true, target = mem.u8(D + DEC.TARGET), slot = mem.u8(D + DEC.SLOT),
             tile = { x = mem.u8(D + DEC.X), y = mem.u8(D + DEC.Y) } }
end
-- ActionSteal's bag change (bmmind.c:365), inside a sandbox: both bags are kept first (api.keep16),
-- since the game's own UnitRemoveItem and UnitAddItem write a unit struct that a nested sandbox
-- does not undo, and one plan's theft would leak into the next plan's board. The target's drop
-- flag goes when the slot is its last item (an api write, journaled), the item leaves its bag
-- (UnitRemoveItem packs it) and UnitAddItem puts it in the thief's first free slot (the AI steals
-- only with one, cp_battle.c:46). A gold item (which ActionSteal pays into the party's gold
-- instead) is never on the AI's steal list, so it is not handled. -> the item's id
function M.moveItem(api, call, S, Board, from, slot, to)
    local mem = api.mem
    local raw = mem.u16(from + Board.UNIT_ITEMS + slot * 2)
    local count = 0
    for i = 0, Board.ITEM_COUNT - 1 do
        if mem.u16(from + Board.UNIT_ITEMS + i * 2) ~= 0 then count = count + 1 end
    end
    local state = mem.u32(from + UNIT_STATE)
    if state & Board.US_DROP_ITEM ~= 0 and slot == count - 1 then
        api.write32(from + UNIT_STATE, state & ~Board.US_DROP_ITEM)
    end
    M.tradeItems(api, call, S, Board, from, slot, to)
    return raw & 0xFF
end
-- Inside a sandbox: the bags of units `from` and `to` (struct addresses) as the game's Trade
-- leaves them, journaled as M.moveItem's: `from`'s item in `slot` (0-based) goes to `to`, and
-- `back` (`to`'s slot, optional) comes to `from` in the same exchange, both taken out before
-- either goes in, so two full bags swap. UnitRemoveItem packs a bag, UnitAddItem fills its first
-- free slot, as the Trade screen's own result does (an order the screen lets a player choose is
-- not kept: no rule we read depends on it). A theft's move (moveItem) is the same with no back.
function M.tradeItems(api, call, S, Board, from, slot, to, back)
    local mem = api.mem
    local raw = mem.u16(from + Board.UNIT_ITEMS + slot * 2)
    local rawBack = back and mem.u16(to + Board.UNIT_ITEMS + back * 2)
    api.keep16(from + Board.UNIT_ITEMS, Board.ITEM_COUNT)
    api.keep16(to + Board.UNIT_ITEMS, Board.ITEM_COUNT)
    call(S.UnitRemoveItem, { from, slot })
    if rawBack then call(S.UnitRemoveItem, { to, back }) end
    call(S.UnitAddItem, { to, raw })
    if rawBack then call(S.UnitAddItem, { from, rawBack }) end
end
-- The 0-based slot of the item `id` with `uses` in the bag of the unit struct at `addr`, or nil.
function M.slotOf(mem, Board, addr, id, uses)
    for i = 0, Board.ITEM_COUNT - 1 do
        local raw = mem.u16(addr + Board.UNIT_ITEMS + i * 2)
        if raw ~= 0 and (raw & 0xFF) == id and (raw >> 8) == uses then return i end
    end
    return nil
end
-- A theft played on the board, inside an open sandbox: the thief `e` stood on the act's tile
-- (`standOn`), the item moved from the target's bag to its own (a theft never misses), so a later
-- enemy decides on the board it leaves and a second thief finds the item gone. -> { thief,
-- target, item, lock = true when the target opened a chest before and no longer does, spoils =
-- true when the game ranks the item above the stat boosters, so the theft costs the clean
-- clear (M.stealSpoils, the record's own line), or when it pushes a spoiling item a dropper held
-- last out of its drop slot; drops = true when the thief holds the drop flag, so its death gives
-- the item back (M.dropsLoot), and false when that displaced item is lost }. A displaced item
-- that is a looted chest's is not read here: sight cannot tell a chest's from a unit's own drop
-- item, so the planner, which holds the loot goals, charges a looter's theft (ADR 0500)
function M.pilfer(api, call, S, Board, standOn, e, act)
    local addr = api.mem.u32(S.gUnitLookup + act.target * 4)
    local chests = M.LOCK_TERRAIN.chests
    local was = M.opensAt(call, S, addr, chests)
    standOn(e, act.tile.x, act.tile.y)
    -- a dropper's last item is its drop: the loot goes after it, so what was last (an earlier
    -- theft's loot) is no longer given back, and a spoiling one is lost by this theft
    local drops = M.dropsLoot(api.mem.u32(e.addr + UNIT_STATE), Board)
    local before = drops and Board.items(e.addr) or {}
    local displaced = before[#before]
    local item = M.moveItem(api, call, S, Board, addr, act.slot, e.addr)
    local _, spoils = M.stealSpoils(call, S, item)
    local lostBefore = displaced ~= nil and select(2, M.stealSpoils(call, S, displaced.id))
    return { thief = e.id, target = act.target, item = item,
             lock = was and not M.opensAt(call, S, addr, chests),
             spoils = spoils or lostBefore, drops = drops and not lostBefore }
end
-- Whether a thief with unit state `state` gives back what it stole when it dies: it holds
-- US_DROP_ITEM, so its last item drops, and ActionSteal's UnitAddItem put the loot last (bmmind.c).
-- A clean clear is the end state (ADR 0475): such a theft is lost only if the thief outlives the
-- chapter, which the record reads (botrun's unrecovered), not a forfeit of the plan.
function M.dropsLoot(state, Board) return (state & Board.US_DROP_ITEM) ~= 0 end
-- What an enemy's decision is, and which handler plays it: a steal (M.stealAct) before a staff
-- (M.staffAct), each an act of its own; else a strike when the AI named a target; else none. The
-- one dispatch of enemyPhase's ways and nextPhase's first phase, so a new act is added once.
-- `on` = { steal, staff, strike, none } functions; -> what the chosen one returns.
function M.stepOf(act, target, on)
    if act and act.steal then return on.steal(act) end
    if act then return on.staff(act) end
    if target then return on.strike(target) end
    return on.none()
end
-- The strikes of a phase's way after one more act: `done`'s, then the strike `t` (nil for a
-- theft), and the thefts so far, then `theft` (a list read by the planner as `.thefts`; the
-- copy is new, so a way never changes the list another way holds). The one owner of how a
-- way's list carries them: a thief that steals after another enemy struck keeps its record.
function M.chain(done, t, theft)
    local now = {}
    for x = 1, #done do now[x] = done[x] end
    if t then now[#now + 1] = t end
    now.thefts = done.thefts
    if theft then
        now.thefts = {}
        for x, th in ipairs(done.thefts or {}) do now.thefts[x] = th end
        now.thefts[#now.thefts + 1] = theft
    end
    return now
end
-- The phase's result list: the likeliest outcome `top`'s strikes and thefts, every outcome and
-- the unsplit count riding on it (what enemyPhase returns).
function M.phaseList(top, outcomes, unsplit, unprobed, probes)
    local out = {}
    for x, t in ipairs(top.strikes) do out[x] = t end
    out.thefts = top.strikes.thefts
    out.outcomes, out.unsplit, out.unprobed, out.probes = outcomes, unsplit, unprobed, probes
    return out
end
-- The most a strike read off the game's forecast window (M.side) can take off its target, by the
-- window's own numbers: every blow of `hits` (a double or a brave weapon is more of them) at
-- `dmg`, tripled when it may crit; 0 when it cannot hit. The same numbers strikeOf's played
-- distribution is made from, so a prefilter and the judged blow have one owner. Pure.
function M.windowWorst(side)
    if side.hit <= 0 or side.dmg <= 0 then return 0 end
    return side.hits * side.dmg * (side.crit > 0 and 3 or 1)
end
-- What a red is expected to take off a unit by the same window: the hit chance times the damage times
-- the blows, a crit adding two more damages at its own chance. The sum of these over the reds that
-- reach a unit is what they do together, not the most they could (M.windowWorst, which every
-- blow lands and crits); a pile-on is read off it. Pure.
function M.windowMean(side)
    if side.hit <= 0 or side.dmg <= 0 then return 0 end
    local hit = math.min(side.hit, 100) / 100
    local crit = math.min(math.max(side.crit, 0), 100) / 100
    return hit * side.hits * side.dmg * (1 + 2 * crit)
end

-- The function a strike keeps as t.hurt: the target's HP written as the game would leave it, through
-- the phase's own `wound` (which marks the deciding side's heal flags stale). Pure over `wound`.
function M.hurter(wound, addr, decides)
    return function(hp) return wound(addr, hp, decides) end
end

-- Whether the player's unit `o` (Board.read's) is asleep or berserked once the next player
-- phase's start ticks it (Board.statusAfter, one start): the army's reply between the
-- lookahead's phases leaves it where it stands, as the planner's own `held` (Board.statusHeld)
-- leaves it on the player's turn. A berserked one moves in the berserk phase instead.
function M.heldAtReply(mem, Board, o)
    return Board.statusHeld(Board.statusAfter(mem.u8(o.addr + Board.UNIT_STATUS), 1))
end
-- A status staff's hit on the unit at `addr`: the status for SetUnitStatus's turns (bmbattle.c
-- BattleApplyUnitUpdates writes statusOut through it). The AI casts only on a living unit with no
-- status (AiStaffSleepBerserk), so a unit an earlier strike of the way killed, or that has a
-- status already, takes none.
function M.setStatus(api, Board, addr, status)
    local mem = api.mem
    if mem.u8(addr + UNIT_HP) == 0 or Board.statusOf(mem.u8(addr + Board.UNIT_STATUS)) ~= 0 then
        return
    end
    api.write8(addr + Board.UNIT_STATUS, status | (Board.STATUS_TURNS << 4))
end

-- What a phase start's two calls left on the board, for M.aiPhaseStart's `known`:
-- gAiState.bestBlueMov and every unit's aiFlags. Read inside the sandbox that started the
-- phase, before any decision (a decision writes its own unit's flags).
function M.phaseStarted(mem, S, units)
    local known = { mov = mem.u8(S.gAiState + AI_BEST_MOV), flags = {} }
    for _, o in pairs(units) do known.flags[o.addr] = mem.u8(o.addr + M.UNIT_AI_FLAGS) end
    return known
end

-- What a kept phase start (M.phaseStarted) is kept by: each unit's HP, state word and AI scripts
-- (ai1, ai2: a plan's wait that wakes an enemy, M.areaWake, writes them, and ChangeUnitAi flags
-- an ai2 of AI_B_0C, which the start's kept aiFlags would write over) as they read now, by
-- its address. They are what the two calls read that a sandbox can have staged
-- (a plan's HP, a unit hidden, carried or off the map), so a strike asked inside a staged
-- board finds no start kept for it and makes its own; a unit's Mov and bag change only with
-- the board (`seen`).
function M.phaseKey(mem, units)
    local parts = {}
    for _, o in pairs(units) do
        parts[#parts + 1] = ("%x:%d:%x:%d:%d"):format(o.addr, mem.u8(o.addr + UNIT_HP),
                                                      mem.u32(o.addr + UNIT_STATE),
                                                      mem.u8(o.addr + UNIT_AI1),
                                                      mem.u8(o.addr + UNIT_AI2))
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

-- One enemy decision's calls after its field writes (cp_decide.c CpDecide_Main's loop body):
-- the per-unit setup, then the decision. `stale` = an enemy's HP was written since the heal
-- flags were last read: UpdateAllPhaseHealingAIStatus leads, as the game runs it after every
-- act (cp_perform.c CpPerform_Cleanup). Run before every decision it changed nothing where no
-- HP had (the flag is HP against two thresholds, the exit one never under the enter one,
-- cp_data.c gAI3HealingThresholdTable, and only that function writes it) and was 36,166 calls
-- in a vanilla Ch5 attempt. `split` = the caller acts between the two (a phase start leads
-- the setup, or the targets are narrowed after it): -> setup, decide; else one list, nil.
function M.decisionCalls(S, unit, stale, split)
    local setup = { { S.RefreshEntityBmMaps, {} }, { S.AiUpdateNoMoveFlag, { unit } },
                    { S.AiInitDangerMap, {} } }
    if stale then table.insert(setup, 1, { S.UpdateAllPhaseHealingAIStatus, {} }) end
    local decide = { { S.AiClearDecision, {} }, { S.AiDecideMain, {} } }
    if split then return setup, decide end
    setup[#setup + 1], setup[#setup + 2] = decide[1], decide[2]
    return setup, nil
end

-- Inside a sandbox: `u`'s weapon of bag `slot` equipped as the game does (EquipUnitItemSlot). The
-- one owner of which slots that is: 1..Board.ITEM_COUNT-1 (slot 0 is already in hand; no slot,
-- a ballista's 0xFF or a borrowed item is no slot of the bag). -> whether it moved the bag.
function M.equip(api, call, S, u, slot)
    if not slot or slot <= 0 or slot >= api.Board.ITEM_COUNT then return false end
    api.keep16(u.addr + api.Board.UNIT_ITEMS, slot + 1)
    call(S.EquipUnitItemSlot, { u.addr, slot })
    return true
end

-- Inside a sandbox: `u`'s strike from (x, y) on the wall `o` ({ x, y, hp }), as the Attack
-- menu forecasts it (AttackMapSelect_SwitchIn: the wall's place and HP in gActionData, then
-- InitObstacleBattleUnit and BattleGenerateSimulation with no target unit) -> { dealt = the HP
-- it takes off the wall, wear = the uses it spends (M.worn), wearSlot (M.wearSlotOf), wearAt =
-- the same uses by the HP the wall had lost before each blow (M.wornBy) }. A wall never
-- counters and every blow on it lands (ComputeBattleObstacleStats: hit 100, crit 0), so the
-- forecast's one way is the strike's only one; a planner reads its wear at the HP an earlier
-- blow of its plan leaves the wall (Planner.wearAt), as for a unit.
function M.strikeWallIn(api, call, S, u, o, x, y, slot)
    local mem = api.mem
    api.write8(S.gActionData + ACTION_X_OTHER, o.x)
    api.write8(S.gActionData + ACTION_Y_OTHER, o.y)
    api.write8(S.gActionData + ACTION_TRAP_TYPE, o.hp)
    call(S.InitObstacleBattleUnit, {})
    call(S.BattleGenerateSimulation, { u.addr, 0, x, y, slot or M.ISLOT_AUTO })
    local worn = M.worn(mem, S.gBattleActor)
    local at = M.wornBy(api.Board.hits(), { actor = M.spendRule(mem, S.gBattleActor),
                                            target = { unbreakable = true } },
                        { actor = worn, target = 0 })
    return { dealt = M.lost(mem, S.gBattleTarget), wear = worn,
             wearSlot = M.wearSlotOf(mem, S.gBattleActor), wearAt = at.actor }
end

-- The phase's wear ledger (#644 review): per unit (its struct's address) and bag slot, the
-- uses the phase is expected to have taken off that item so far (`total`) and the whole uses
-- already written off it (`taken`). Each strike adds its expected wear to the total, and the
-- item has lost the rounded total: three strikes at 0.45 on a 1-use stone spend it (1.35, and
-- the stone is gone 83% of the time), where rounding each strike alone never would. A ledger is
-- never changed in place: the phase splits into ways (M.phaseWays) and each way keeps the
-- ledger its own strikes left. -> the ledger with `expected` more on (addr, slot), and the
-- uses to take off the item now. Pure.
function M.tally(ledger, addr, slot, expected)
    local rows = {}
    for k, row in pairs(ledger[addr] or {}) do rows[k] = row end
    local row = rows[slot] or { total = 0, taken = 0 }
    local total = row.total + expected
    local n = math.floor(total + 0.5) - row.taken
    rows[slot] = { total = total, taken = row.taken + n }
    local out = {}
    for k, v in pairs(ledger) do out[k] = v end
    out[addr] = rows
    return out, n
end

-- The ledger after the item in `slot` of the unit at `addr` is gone and its bag packed
-- (UnitRemoveInvalidItems): the item's row dropped, the rows of the slots after it one slot
-- down, as their items are. Pure.
function M.packed(ledger, addr, slot)
    local rows = {}
    for k, row in pairs(ledger[addr] or {}) do
        if k < slot then rows[k] = row elseif k > slot then rows[k - 1] = row end
    end
    local out = {}
    for k, v in pairs(ledger) do out[k] = v end
    out[addr] = rows
    return out
end

-- Where the item of bag slot `k` is after EquipUnitItemSlot(`slot`) (bmitem.c: the item of
-- `slot` to the front, the ones before it each one slot back). Pure.
function M.afterEquip(slot, k)
    if not k or not slot or slot <= 0 then return k end
    if k == slot then return 0 end
    if k < slot then return k + 1 end
    return k
end

-- Inside a sandbox: the unit at `addr` after a battle that is expected to take `expected` uses
-- off the item in its bag slot `slot` (0-based), as the game leaves it (#644): the uses the
-- ledger's rounded total now takes (M.tally), one GetItemAfterUse each (Board.itemAfterUse: an
-- IA_UNBREAKABLE item keeps its uses, the last use leaves 0), the item written back to its slot
-- (BattleApplyUnitUpdates) and the bag packed (UpdateUnitFromBattle's UnitRemoveInvalidItems),
-- so a weapon spent to 0 is gone and the unit fights the rest of the phase unarmed (vanilla
-- Ch19: Myrrh, charId 0x1E, read at 0% death with the Divinestone she had spent). The phase is
-- worn by its expected uses rounded (a strike's HP is its likeliest, M.strikeLeft). No slot (a
-- ballista's strike, or a counter that wrote nothing back: M.wearSlotOf) or one past the bag (a
-- borrowed item's 0xFF) is no item of the unit's. The packing is a game write no journal sees,
-- so the bag is kept first (M.equip's reason). -> the ledger after it.
function M.wear(api, call, S, ledger, addr, slot, expected)
    local Board = api.Board
    if not expected or expected <= 0 or not slot or slot < 0 or slot >= Board.ITEM_COUNT then
        return ledger
    end
    local n
    ledger, n = M.tally(ledger, addr, slot, expected)
    if n <= 0 then return ledger end
    local at = addr + Board.UNIT_ITEMS + slot * 2
    local item = api.mem.u16(at)
    for _ = 1, n do
        if item == 0 then break end
        item = Board.itemAfterUse(item)
    end
    api.write16(at, item)
    if item == 0 then
        api.keep16(addr + Board.UNIT_ITEMS, Board.ITEM_COUNT)
        call(S.UnitRemoveInvalidItems, { addr })
        ledger = M.packed(ledger, addr, slot)
    end
    return ledger
end

-- Inside a sandbox: a ballista's strike spends the ballista's own uses, which live on its trap
-- (BattleApplyBallistaUpdates writes the battle weapon's uses to TRAP_EXTDATA_BLST_ITEMUSES),
-- never its rider's bag (M.wearSlotOf). At 0 GetBallistaItemAt gives no weapon, so a phase
-- after (the lookahead's second) finds it spent. `trap` = its sTrapPool entry, its own row in
-- the ledger (M.tally). -> the ledger after it.
function M.wearBallista(api, ledger, trap, expected)
    if not expected or expected <= 0 then return ledger end
    local n
    ledger, n = M.tally(ledger, trap, 0, expected)
    if n > 0 then
        local at = trap + M.TRAP_BLST_USES
        api.write8(at, math.max(0, api.mem.u8(at) - n))
    end
    return ledger
end

-- Inside a sandbox: a phase strike `t` (M.strikeOf's) leaves both weapons at the uses it is
-- expected to spend: the striker's at `strikerAddr`, the target's counter's at `targetAddr`.
-- -> the ledger after it (M.wear).
-- `armed` = the bag slot the striker equips first (M.armAsPlanned: the game equips the weapon it
-- strikes with, which moves the slot the strike's uses are read at); none for a strike on a bag
-- left as it was.
function M.strikeWear(api, call, S, ledger, t, strikerAddr, targetAddr, armed)
    ledger = M.armAsPlanned(api, call, S, ledger, { addr = strikerAddr }, armed, t.wearSlot, t.wear)
    return M.wear(api, call, S, ledger, targetAddr, t.counterSlot, t.counterWear)
end

-- Inside a sandbox: our unit `u` holding what the plan leaves it to fight the enemy phase with:
-- the weapon of its act's `slot` equipped (M.equip puts it in slot 0), less the uses that act
-- is expected to spend (`wear`) off the item the battle used (`wearSlot`, the bag slot before
-- the equip: an attack the game armed itself, slot nil, used its first usable weapon, which
-- need not be slot 0), #644. -> the ledger after it (M.wear).
-- The ledger's rows of the unit at `addr` after EquipUnitItemSlot(`slot`) moved its bag
-- (M.afterEquip): each row follows its item, so a use the phase already counted on the sword
-- stays on the sword when a javelin is brought to the front (PR #645 re-review). Pure.
function M.equipRows(ledger, addr, slot)
    if not slot or slot <= 0 or not ledger[addr] then return ledger end
    local rows = {}
    for k, row in pairs(ledger[addr]) do rows[M.afterEquip(slot, k)] = row end
    local out = {}
    for k, v in pairs(ledger) do out[k] = v end
    out[addr] = rows
    return out
end

function M.armAsPlanned(api, call, S, ledger, u, slot, wearSlot, wear)
    -- a slot M.equip refuses leaves the bag as it was, so the rows and the wear slot stay put too
    if not M.equip(api, call, S, u, slot) then slot = nil end
    ledger = M.equipRows(ledger, u.addr, slot)
    return M.wear(api, call, S, ledger, u.addr, M.afterEquip(slot, wearSlot), wear)
end

-- Inside a sandbox: the wear a staged plan starts its phase with (stagePhase), -> the ledger
-- (M.tally). Our units armed as the plan leaves them (M.armAsPlanned: `blues`' slot, wearSlot,
-- wear), and each enemy's weapon worn by its counters to the plan's attacks (#644 review: one
-- whose counter spent its last javelin struck with it in the phase): `redWear` = { [id] =
-- { [slot] = uses } }, each slot as the board's bag has it, so the highest slot first (a
-- packed bag moves only the slots after the one emptied). `byId` = the board's units by id;
-- `joined` (M.joinTalked's, optional): a recruit that joined wears under her blue id.
function M.stageWear(api, call, S, plan, byId, joined)
    local ledger = {}
    for _, b in ipairs(plan.blues) do
        ledger = M.armAsPlanned(api, call, S, ledger, b.unit, b.slot, b.wearSlot, b.wear)
    end
    for id, slots in pairs(plan.redWear or {}) do
        local e = byId[id] or byId[(joined or {})[id]]
        local order = {}
        for slot in pairs(slots) do order[#order + 1] = slot end
        table.sort(order, function(a, b) return a > b end)
        for _, slot in ipairs(order) do
            if e then ledger = M.wear(api, call, S, ledger, e.addr, slot, slots[slot]) end
        end
    end
    return ledger
end

-- The ledger the strikes `done` of a phase's way leave: the last one's (`after`, keyed by the
-- strike), or the phase's `base` when none struck. Pure.
function M.ledgerAfter(after, base, done)
    local last = done[#done]
    return last and after[last] or base
end

-- Inside a sandbox: phase strike `t` (M.strikeAt's, of `side`, the enemy at `strikerAddr` on the
-- unit at `targetAddr`) wears its weapons on the ledger the way's earlier strikes `done` left
-- (M.ledgerAfter), and the ledger it leaves is kept as after[t] for the strikes after it in its
-- way (M.phaseWays splits a phase; each way carries its own). A ballista's strike (its slot
-- BALLISTA_SLOT) wears the trap its rider sits on (sTrapPool[ballistaIndex], M.wearBallista).
function M.strikeLedger(api, call, S, after, base, done, t, side, strikerAddr, targetAddr)
    local ledger = M.ledgerAfter(after, base, done)
    local armed
    if side.slot == BALLISTA_SLOT then
        ledger = M.wearBallista(api, ledger,
            S.sTrapPool + api.mem.u8(strikerAddr + M.UNIT_BALLISTA) * M.TRAP_SIZE, t.wear)
    elseif not t.berserk then
        -- The game equips the weapon it strikes with (EquipUnitItemSlot reorders the bag), so a
        -- striker with two weapons reaches the next phase with the other one in front: Ch13's
        -- enemy 138 alternates its Steel and Killer Lance, and the second phase read the Steel
        -- one (no crit) in the turn the Killer one killed (#743). The strike's uses are read
        -- off the weapon where the equip put it, and the ledger's rows follow their items.
        -- Not for our own berserked unit (t.berserk): the army's reply picks its weapon by the
        -- slot the board lists (s.weapons) when the berserk ends before it, and a bag the strike
        -- reordered would give that slot another item. A slot outside the bag is refused by
        -- M.equip, the one owner of the slot range (M.armAsPlanned then moves nothing).
        armed = side.slot
    end
    after[t] = M.strikeWear(api, call, S, ledger, t, strikerAddr, targetAddr, armed)
    return after[t]
end

-- Inside a sandbox: the army reply's killer `u` armed as its kill `k` (M.replyKills', its weapon
-- `k.slot`) leaves it: that weapon equipped, less the uses the kill's exchange (`kill`, its
-- side as `exchange` reads it: wear, wearSlot) is expected to spend, on `ledger`. -> the ledger.
function M.replyArm(api, call, S, ledger, u, k, kill)
    return M.armAsPlanned(api, call, S, ledger, u, k.slot, kill.wearSlot, kill.wear)
end

-- Sight.fullInfo(sandbox, open, api, S, isolate, fn): FR-019's full-information diagnostic
-- (R-7), never production. fn(board) runs in one outermost sandbox with the fog off -- the
-- vision range (gPlaySt +0D) written 0 through the journaled api, then the game's own
-- RefreshEntityBmMaps, whose RefreshUnitsOnBmMap clears US_BIT9 on every red it now sees
-- (bmmap.c) -- and is handed the board read there, no unit `fogged`. That one write is all it
-- changes: an arrival is a unit no event has loaded yet, and no RNG is drawn, so neither is
-- revealed. The game's writes (unit states, the fog and unit maps) are not journaled, so only
-- the outermost load undoes them: inside an open sandbox it refuses. isolate() swaps the
-- caller's caches for fresh ones and returns their restore, run however fn ends: an answer
-- read with the fog off must not be kept for the fogged board.
function M.fullInfo(sandbox, open, api, S, isolate, fn)
    if open() then
        error("sight.lua: fullInfo inside an open sandbox would leak its game writes", 0)
    end
    return M.isolated(sandbox, isolate, function(call)
        api.write8(S.gPlaySt + PLAY_VISION, 0)
        call(S.RefreshEntityBmMaps, {})
        return fn(api.board())
    end)
end

-- Sight.isolated(sandbox, isolate, fn): fn(call) in a sandbox, the caller's board answers
-- swapped for fresh ones for it: isolate() swaps them and returns their restore, run however
-- fn ends. A read on a board the sandbox changed (fullInfo's fog off, changed's board) must not be
-- kept for the board as it is. fullInfo's and Sight.changed's one shape.
function M.isolated(sandbox, isolate, fn)
    local restore = isolate()
    local ok, a, b = xpcall(sandbox, traced, fn)
    restore()
    if not ok then error(a, 0) end
    return a, b
end

-- Inside a sandbox: every map change in `set` ({ ["x,y"] = true }: the doors a plan opens and
-- the walls it breaks) applied, M.openMap's. The judged phase's (enemyPhase) and changed's.
function M.openAll(api, call, S, set)
    for at in pairs(set or {}) do
        local x, y = at:match("^(%d+),(%d+)$")
        M.openMap(api, call, S, tonumber(x), tonumber(y))
    end
end

-- Inside a sandbox: unit `e` hidden from the AI (US_HIDDEN: its target loops skip it; it keeps its
-- gBmMapUnit entry, so it still blocks), the write journaled. The one owner of the hide: takeOff,
-- onlyTarget. -> a function that writes the state word back as it was.
function M.hideUnit(api, e)
    local was = api.mem.u32(e.addr + UNIT_STATE)
    api.write32(e.addr + UNIT_STATE, was | api.Board.US_HIDDEN)
    return function() api.write32(e.addr + UNIT_STATE, was) end
end

-- Inside a sandbox: unit `e`, standing on (x, y), off the map as a death takes it -- off
-- gBmMapUnit, and US_HIDDEN, which RefreshUnitsOnBmMap skips (bmmap.c) -- every write
-- journaled. The judged phase's (a kill, a counter's) and Sight.changed's.
function M.takeOff(api, e, x, y)
    M.liftOff(api, x, y, e.id)
    M.hideUnit(api, e)
end
-- A decider that neither strikes, casts nor steals still does what it decided before the next
-- enemy decides, as the game's AI phase moves each unit in turn (both judged phases, and the
-- route watcher's `replay`):
-- `follow(e)` (the sandbox's followMove) stands it on its tile, and an escape
-- (AI_ACTION_ESCAPE) then leaves the map, holding no tile. Left where it stood, the first phase
-- showed later enemies a tile free that the game had filled, and a friend's zone the game had
-- moved (#743, ADR 0461: fc743d21 Ch21 T12, enemy 134 on (2,2); 5 of 8 departures).
-- -> its tile and whether it escaped from there, or nil when it performs nothing
function M.idleMove(api, mem, S, Board, follow, e)
    local x, y = follow(e)
    local escaped = x ~= nil and mem.u8(S.gAiDecision + Board.AI_DEC.ACTION) == Board.AI_ACTION_ESCAPE
    if escaped then M.takeOff(api, e, x, y) end
    return x, y, escaped
end

-- Inside a sandbox: Rogue `e`'s pick (AI_ACTION_PICK, #775) played as ActionPick plays it
-- (bmusemind.c): the door or chest event at the decision's xTarget/yTarget. A door opens as its
-- map change draws it (openMap); a chest is emptied (its change when it has one, else the
-- empty chest's terrain), off the AI's lock lists, and its item (`itemAt(x, y)`: sight's
-- chestItem, nil for gold) goes into his bag through the game's MakeNewItem and UnitAddItem,
-- the bag kept first as moveItem keeps a theft's. A full bag is what turns the Ch14 Rogue
-- from locks to his exit (cpextra_80407F0.c sub_8040C5C: 5 items, aiFlags 8). Unplayed, Rennac
-- picked the same shut door every phase of the forecast and read as standing beside it for his
-- whole stay; with an empty bag he went back south for the doors instead of west to his exit.
-- -> the lock's tile and whether it was a chest, or nil when the decision is no pick
function M.playPick(api, call, S, Board, e, itemAt)
    local mem, D = api.mem, S.gAiDecision
    if mem.u8(D + Board.AI_DEC.ACTION) ~= Board.AI_ACTION_PICK then return nil end
    local x, y = mem.u8(D + Board.AI_DEC.X_TARGET), mem.u8(D + Board.AI_DEC.Y_TARGET)
    local at = cell(mem, S.gBmMapTerrain, x, y)
    local chest = mem.u8(at) == M.TERRAIN_CHEST_FULL
    M.openMap(api, call, S, x, y)
    if chest and mem.u8(at) == M.TERRAIN_CHEST_FULL then api.write8(at, M.TERRAIN_CHEST_EMPTY) end
    local item = chest and itemAt(x, y)
    if item then
        api.keep16(e.addr + Board.UNIT_ITEMS, Board.ITEM_COUNT)
        call(S.UnitAddItem, { e.addr, call(S.MakeNewItem, { item }) })
    end
    return x, y, chest
end

-- Where a dying carrier `o` sets down whom it carries, inside a sandbox: the game's own
-- search, bmunit.c UnitGetDeathDropLocation, as bmmind.c DropRescueOnDeath calls it when a unit
-- at 0 HP is US_RESCUING (#739). Left carried, the unit stayed hidden and the enemies after the
-- death could not strike it (vanilla Ch19: green 65 killed in the game, read at 0). The search
-- writes gBmMapUnit's cells of gActiveUnit and of `o` (bmunit.c clears both): they are kept
-- first (a game write is not journaled, ADR 0380's sandbox) and put back after, so the unit
-- map stays as the phase had it; a unit off the map (a stale gActiveUnit) has no cell. It also
-- fills gBmMapMovement with a flier's map from `o`'s tile: left, as every AI read makes that
-- map fresh first (the sandbox's journal note; its working map and costs are set by every
-- generator the AI calls, bmidoten.c). Its two int outputs
-- borrow `scratch`'s first 8 bytes, which in the judged phase are the AI's proc
-- (stagePhase's): they are put back too. The outputs start at `o`'s tile (the game leaves them
-- unset when no tile is free).
-- -> the carried unit's id and its drop tile, or nil when `o` carries no one
function M.deathDropAt(api, call, S, scratch, o)
    local mem, Board = api.mem, api.Board
    if mem.u32(o.addr + UNIT_STATE) & Board.US_RESCUING == 0 then return nil end
    local w, h = Board.mapSize()
    local function onMap(x, y) return x < w and y < h end
    local ox, oy = mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y)
    if not onMap(ox, oy) then return nil end
    local cells = { cell(mem, S.gBmMapUnit, ox, oy) }
    local active = mem.u32(S.gActiveUnit)
    if active ~= 0 then
        local ax, ay = mem.u8(active + UNIT_X), mem.u8(active + UNIT_Y)
        if onMap(ax, ay) then cells[2] = cell(mem, S.gBmMapUnit, ax, ay) end
    end
    local held = {}
    for k, c in ipairs(cells) do
        api.keep16(c & ~1, 1)
        held[k] = mem.u8(c)
    end
    local was = { mem.u32(scratch), mem.u32(scratch + 4) }
    api.write32(scratch, ox)
    api.write32(scratch + 4, oy)
    call(S.UnitGetDeathDropLocation, { o.addr, scratch, scratch + 4 })
    local x, y = mem.u32(scratch), mem.u32(scratch + 4)
    api.write32(scratch, was[1])
    api.write32(scratch + 4, was[2])
    for k, c in ipairs(cells) do api.write8(c, held[k]) end
    return mem.u8(o.addr + Board.UNIT_RESCUE), x, y
end
-- The state bits of a carried unit (bmunit.c UnitRescue): off the map's refresh and hidden.
function M.carried(Board) return Board.US_RESCUED | Board.US_HIDDEN end
-- The carried unit `t` set down on (x, y) by its carrier `r` (nil when gone), as bmunit.c
-- UnitDrop writes it: both rescue words cleared, the carried one shown and on the map there.
-- One owner for the plan's Drop (stageCarry) and a carrier's death (M.dieOff).
function M.drop(api, t, r, x, y)
    local mem, Board = api.mem, api.Board
    api.write32(t.addr + UNIT_STATE, mem.u32(t.addr + UNIT_STATE) & ~M.carried(Board))
    api.write8(t.addr + Board.UNIT_RESCUE, 0)
    if r then
        api.write32(r.addr + UNIT_STATE, mem.u32(r.addr + UNIT_STATE) & ~Board.US_RESCUING)
        api.write8(r.addr + Board.UNIT_RESCUE, 0)
    end
    M.standOn(api, t, x, y)
end
-- The plan's own gone units (`gone`, { [id] = true }) off the map before its enemy phase, by
-- M.takeOff alone: the list holds a recruit talked to (not dead) as well as our kills, and no
-- plan carry rides on an enemy (planner.lua fx.gone), so no drop. -> the ids, as a set
function M.takeGone(api, byId, gone)
    local out = {}
    for id in pairs(gone or {}) do
        out[id] = true
        if byId[id] then M.takeOff(api, byId[id], byId[id].x, byId[id].y) end
    end
    return out
end
-- Unit `e` dies on (x, y) in a judged phase: whom it carries is set down first, where the game
-- sets it (M.deathDropAt, M.drop), then `e` leaves the map (M.takeOff). `byId` is the phase's.
function M.dieOff(api, call, S, scratch, byId, e, x, y)
    local r, dx, dy = M.deathDropAt(api, call, S, scratch, e)
    if r and byId[r] then M.drop(api, byId[r], e, dx, dy) end
    M.takeOff(api, e, x, y)
end

-- The answers a changed board starts from (s.changed): none of `kept`'s, but the march cost
-- grids when `keepGrids` (terrain's alone: no moving unit blocks them, and a holder's
-- tile is in the grid's key, s.solidFor) and the danger and threat grids
-- when `keepDanger` (no door opened and nothing remembered died). A kill changes neither
-- grid: GenerateDangerZoneRange counts a hidden unit (bmidoten.c skips only the roofed and the
-- fogged), and a red's movement is blocked by no red, so the dead enemy's reach stays. The
-- threat table is shared, not copied, so a grid read on that board stays for the next.
function M.freshSeen(kept, keepGrids, keepDanger)
    return { threats = keepDanger and kept.threats or {},
             danger = keepDanger and kept.danger or nil,
             grids = keepGrids and kept.grids or {} }
end

-- Sight.changed(sandbox, api, S, isolate, change, byId, fn, prime): fn() run on the board a plan's
-- changes leave, in one sandbox whose journal undoes them when it returns: change.opened
-- ({ ["x,y"] = true }, the doors it opens and walls it breaks, M.openAll) and change.gone
-- ({ [id] = true }, the enemies it kills, M.takeOff; byId: the units by id, where each stands).
-- The planner's re-listing (#661, #670) asks there which tiles the units still to act now
-- reach, and their acts from those. Every write is journaled, so unlike fullInfo it may run
-- inside a batch. isolate() as M.isolated's: a read on the changed board must not be kept for
-- the board as it is; prime(units), when given, is handed the units read once there.
function M.changed(sandbox, api, S, isolate, change, byId, fn, prime)
    return M.isolated(sandbox, isolate, function(call)
        M.openAll(api, call, S, change.opened)
        for id in pairs(change.gone or {}) do
            local e = byId[id]
            if e then M.takeOff(api, e, e.x, e.y) end
        end
        -- prime(units): the board's units read once, on the board the changes leave, for every
        -- read fn makes (a sandbox open keeps no read of its own: keptRead)
        if prime then prime(api.board().units) end
        return fn()
    end)
end

-- Whether red unit `u` is one a retry remembers: `keys` = { [Board.memoryKey] = true } (s.knows).
-- `arrival`: the turn `u` arrived on (nil or 0 for one on the field at the start). A unit that
-- arrived is asked by its class and turn alone, never by the slot it landed in; one on the field
-- at the start by its slot (Board.memoryKey, ADR 0449). So a memory of the start's unit in a slot
-- does not name an arrival that took the slot later, nor the reverse.
function M.knows(Board, keys, u, arrival)
    return keys ~= nil and u ~= nil and keys[M.keyOf(Board, u, arrival)] == true
end
-- Red unit `u`'s memory key (Board.memoryKey) when it arrived on turn `arrival`: the one step that
-- names a board's unit as the record does (M.knows; s.keyOf for Goals.closings' closers).
function M.keyOf(Board, u, arrival) return Board.memoryKey(u.id, u.charId, u.classId, arrival) end

-- Whether an enemy with unit state `state` counts as seen (Board.playsAsSeen, the game's US_BIT9
-- its fog): what both judged phases' decides, closings' looters and keySources ask.
function M.playsAsSeen(Board, state, knows)
    return Board.playsAsSeen((state & Board.US_BIT9) ~= 0, knows)
end

-- #713 fix 1 (ADR 0455): red unit `u`'s ghost, the record `seen[u.id]` of where this attempt
-- last saw it ({ charId, classId, arrival, x, y }, s.sighted), when `u` is in fog now and is
-- the same unit: its character, class and arrival turn (`arrival`, s.arrivalOf: a slot an
-- arrival refilled is another unit). `known`: a retry remembers it (ADR 0399), which plays it
-- where it stands, so it has no ghost. A player knows where he last saw an enemy, not where it
-- went in the fog: the bot plays it from there, never from its true tile.
function M.ghostOf(seen, u, known, arrival)
    local g = seen and seen[u.id]
    if g and u.faction == "red" and u.onField and not u.dead and u.fogged and not known
        and g.charId == u.charId and g.classId == u.classId and g.arrival == arrival then
        return g
    end
    return nil
end

-- Every unit of `list` that has a ghost record (M.ghostOf), whether or not its tile is free:
-- -> { { unit, g } }. M.ghostsOn's candidates, and s.changed's tiles a kill may free.
function M.ghostCandidates(list, seen, known, arrivalOf)
    local out = {}
    for _, o in ipairs(list) do
        local g = M.ghostOf(seen, o, known(o), arrivalOf(o))
        if g then out[#out + 1] = { unit = o, g = g } end
    end
    return out
end

-- Whether placeGhosts may place now: `state` = the scope's ghosts (nil outside a ghostly()
-- scope, false before placing, a table after), `scopeLevel` its sandbox depth, `level` the
-- depth now. -> "place", "placed" (done for this scope), or raises: outside a scope, or in a
-- sandbox nested in it (its journal would move the ghosts back while the scope still names them).
function M.ghostPlacing(state, scopeLevel, level)
    assert(state ~= nil, "placeGhosts outside a ghostly sandbox")
    assert(level == scopeLevel, "placeGhosts in a sandbox nested in its ghostly scope")
    return state and "placed" or "place"
end

-- The ghosts that play among `list` (#713, ADR 0455): -> { [id] = { x, y } }, each unit's
-- M.ghostOf tile, when no unit the player can see stands there -- a unit of another faction,
-- a red in sight, or a fogged one a retry remembers (known(o)) -- and no ghost seen there more
-- recently (`seq`, s.sighted's order) claims it. A hidden red there blocks nothing: the player
-- cannot know it is there. at(o) -> x, y where o stands now, or nil for a unit that holds no
-- tile there. The board's `at` is its read tile: a unit off the field or dead is skipped by
-- the onField and dead tests here. A sandbox's is its struct's, where a staged plan has stood
-- the player's units, and nil for one the sandbox took off (US_HIDDEN: a judged kill).
-- The one owner of the rule, for s.ghostOf (the board's) and placeGhosts (a sandbox's).
function M.ghostsOn(list, seen, known, arrivalOf, at)
    local cand = M.ghostCandidates(list, seen, known, arrivalOf)
    local out = {}
    for _, c in ipairs(cand) do
        local g, held = c.g, false
        for _, b in ipairs(list) do
            if b.id ~= c.unit.id and b.onField and not b.dead
                and (b.faction ~= "red" or not b.fogged or known(b)) then
                local bx, by = at(b)
                held = held or (bx == g.x and by == g.y)
            end
        end
        for _, d in ipairs(cand) do
            held = held or (d ~= c and d.g.x == g.x and d.g.y == g.y and d.g.seq > g.seq)
        end
        if not held then out[c.unit.id] = { x = g.x, y = g.y } end
    end
    return out
end

-- canExplore's memo key: the act, the tile and the tile's terrain (an opened chest's changes)
function M.exploreKey(kind, x, y, terrain) return kind .. "@" .. x .. "," .. y .. "#" .. terrain end

-- M.watched(cpu) -> a cpu that asks `watch()` before it runs a game call's frames, and
-- set(watch | nil), which names it. The one place every simulation passes through however
-- deep its sandboxes nest, so a caller can end a read that runs away: what watch raises
-- unwinds through each sandbox, which puts its writes back on the way (s.watch; botrun's
-- decision budget, ADR 0411).
function M.watched(cpu)
    local watch
    return setmetatable({ frames = function(done, max)
        if watch then watch() end
        return cpu.frames(done, max)
    end }, { __index = cpu }), function(fn) watch = fn end
end

-- The HP a heal tile gives: `pct` (TerrainTable_HealAmount's s8, read as a register: 0x80 and
-- up is negative) of `maxHp`, truncated toward zero as C's `/ 100` does (Lua's `//` floors).
function M.terrainHealPoints(pct, maxHp)
    if pct >= 0x80 then pct = pct - 0x100 end
    local n = pct * maxHp
    return n >= 0 and n // 100 or -((-n) // 100)
end

function M.new(outer)
    local watchedCpu, setWatch = M.watched(outer.cpu)
    outer = setmetatable({ cpu = watchedCpu }, { __index = outer })
    -- outer.leakGuard (PT_LEAKGUARD=1): the run's leak log. Every nested sandbox hands the
    -- unit structs and the trap pool back as it found them, or what it did not is logged
    -- there and put back (M.leaks). The units are the board's, read each time.
    local sandbox, api, open, level
    sandbox, api, open, level = M.batching(outer, outer.leakGuard and function()
        local spans = { { outer.SYM.sTrapPool, M.TRAP_MAX * M.TRAP_SIZE, "trap pool" } }
        for _, o in ipairs(api.board().units) do
            spans[#spans + 1] = { o.addr, outer.Board.UNIT_SIZE, "unit struct" }
        end
        return spans
    end, outer.leakGuard)
    local mem, S, Board = api.mem, api.SYM, api.Board
    local US_HIDDEN, US_UNDER_A_ROOF = Board.US_HIDDEN, Board.US_UNDER_A_ROOF
    local w, h = api.map()
    -- outer.strikeCheck (PT_STRIKECHECK=1): the run's log for the bot's strike-memo guard
    -- (bot.lua strike), which reads it as s.strikeCheck
    local s = { cache = {}, odds = M.odds, jointAt = M.jointAt, likeliestLeft = M.likeliestLeft,
                counterAt = M.counterAt, leastLeft = M.leastLeft, uncapped = M.uncapped,
                splitFloor = M.SPLIT_FLOOR,
                strikeCheck = outer.strikeCheck }
    -- Every read `fn` makes, in ONE save and load (see sandbox above).
    function s.batch(fn) return sandbox(function() return fn() end) end
    -- watch() is asked before every game call from now on (nil: no longer): M.watched.
    s.watch = setWatch
    local seen   -- this board's answers, dropped by refresh()
    local remembered   -- remember()'s keys: { [Board.memoryKey] = true }, nil on attempt 1
    -- #713 (ADR 0455): where this attempt last saw each red unit, by slot (s.sighted, M.ghostOf),
    -- and the ghosts placed in the sandbox open now: nil outside a ghostly() one, false in one
    -- before placeGhosts ran, { [id] = true } after (the ghosts standing on their tile)
    -- `ghostLevel`: the sandbox depth the open ghostly() scope runs at; `sightings` orders
    -- the records (M.ghostsOn's `seq`)
    local lastSeen, ghosts, ghostLevel, sightings = {}, nil, nil, 0

    -- The board's units, read once per board like every other answer: kept only from a read
    -- made with no sandbox open, the live board (refresh() takes it, so a decision's batch finds
    -- it there), or from s.changed's prime (one read on the changed board). One read inside a
    -- sandbox may see its writes -- a unit stood elsewhere, its HP set, a bag a game call
    -- reordered -- so it is read fresh and dropped.
    local function units()
        return M.keptRead(seen, "units", function() return api.board().units end, open)
    end
    -- The attributes of the unit struct at `addr`: its character's and its class's
    -- (bmunit.h UNIT_CATTRIBUTES); 0 for a slot with no character or class.
    local function attrsOf(addr)
        local chptr, clptr = mem.u32(addr), mem.u32(addr + UNIT_CLASS)
        return chptr ~= 0 and clptr ~= 0
            and (mem.u32(chptr + CLASS_ATTRIBUTES) | mem.u32(clptr + CLASS_ATTRIBUTES)) or 0
    end

    -- The chapter's goal and tile commands, read once: its kind, the Defense map's end turn,
    -- every tile's location event, and the Seize tile (the one whose command is Seize, as
    -- bmcommanddbg.c finds it).
    local commands = {}
    local goal = sandbox(function(call)
        local data = call(S.GetROMChapterStruct, { api.chapter() })
        local g = { kind = M.GOALS[mem.u8(data + M.CHAPTER_GOAL)] or "special",
                    endTurn = mem.u8(data + M.CHAPTER_GOAL_TURN) }
        -- a skirmish plays on a cleared story map (GetBattleMapKind: the node's chapter, its
        -- story already cleared) and is won by routing its monsters, whatever goal the story
        -- chapter's data names
        if (S.GetBattleMapKind and call(S.GetBattleMapKind, {}) == M.BATTLEMAP_KIND_SKIRMISH)
                or M.inTower(api.chapter()) then
            g.kind, g.skirmish = "rout", true
        end
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local cmd = call(S.GetAvailableTileEventCommand, { x, y })
                if cmd ~= 0 then commands[#commands + 1] = { x = x, y = y, cmd = cmd } end
                if g.kind == "seize" and cmd == M.TILE_COMMAND_SEIZE then
                    g.tile = { x = x, y = y }
                end
            end
        end
        return g
    end)
    s.objective = { kind = goal.kind, tile = goal.tile }
    local read = sandbox(function(call, info) return M.endings(api, call, info, goal) end)
    s.objective.gameOver, s.objective.boss = read.gameOver, read.boss

    -- The chapter's recruit talks, searched once per Sight (the search runs the game's event
    -- walk): this Sight is made for one prep screen, as `commands` above is read once.
    local talks
    function s.demands()
        -- the party is every blue slot, benched units too (Board.read), so a recruit already
        -- in it is joined whether or not it is deployed
        local us, joined = units(), {}
        for _, u in ipairs(us) do
            if u.faction == "blue" then joined[u.charId] = true end
        end
        talks = talks or M.recruitTalks(M.talks(api, sandbox))
        local free = M.freeTalks(mem, talks, S.EventScr_9EEB00, joined)
        -- a lock a key may still be needed for: still shut, and some fielded unit's march reaches
        -- it (s.turnsTo: the game's costs, a closed door's own tile the field's start). `blues`
        -- are the units on the field at the prep screen (the game's default deployment), not
        -- Bot.team's pick: the team is chosen from these demands, so its deployment is not known
        -- yet, and a benched unit has no tile to march from. A lock only a benched flier would
        -- reach is not counted; its key then comes mid-map (supplyKey), a miss that costs a
        -- walk, where an over-count costs a bag slot for good. With no unit on the map yet
        -- nothing is known to be out of reach, so every shut lock counts.
        local blues = {}
        for _, u in ipairs(us) do
            if u.faction == "blue" and u.onField then blues[#blues + 1] = u end
        end
        local function needed(c)
            return M.lockNeeded(c, s.terrain(c.x, c.y), blues, s.turnsTo)
        end
        return M.demandsOf(us, commands, mem.u8(S.gPlaySt + PLAY_VISION), free, needed)
    end

    -- FE8's own march distance to `tile`: GenerateExtendedMovementMap from it, out to
    -- MAP_MOVEMENT_EXTENDED -- the map its AI heads for a far target over (cp_0803E2F4.c) --
    -- on `unit`'s movement costs (GetUnitMovementCost: its class's table for the weather).
    -- dist[y][x], nil = unreached. Units do not block it, as they do not block the AI's. One
    -- per class, tile and solid set for the board (a broken wall or an opened door changes the
    -- map). `classData` (optional) puts that class's costs on `unit` first, for a unit not loaded
    -- yet. `solid` (optional, s.solidFor's): tiles read as TERRAIN_NONE, which every class's
    -- movement table makes impassable (data_terrains.c), a red that holds its tile standing there.
    local function costGrid(unit, tile, classData, solid)
        local costGrids = seen.grids
        local cls = classData or mem.u32(unit.addr + UNIT_CLASS)
        local k = cls .. "@" .. tile.x .. "," .. tile.y .. (solid and solid.key or "")
        if costGrids[k] == nil then
            costGrids[k] = sandbox(function(call)
                if classData then api.write32(unit.addr + UNIT_CLASS, classData) end
                for _, t in ipairs(solid and solid.tiles or {}) do
                    api.write8(cell(mem, S.gBmMapTerrain, t.x, t.y), M.TERRAIN_NONE)
                end
                local costs = call(S.GetUnitMovementCost, { unit.addr })
                call(S.GenerateExtendedMovementMap, { tile.x, tile.y, costs })
                local dist = {}
                for y = 0, h - 1 do
                    dist[y] = {}
                    for x = 0, w - 1 do
                        local v = grid(mem, S.gBmMapMovement, x, y)
                        if v ~= M.UNREACHED then dist[y][x] = v end
                    end
                end
                return dist
            end)
        end
        return costGrids[k]
    end
    local function movOf(unit) return M.movOf(mem, unit.addr) end

    -- The reds that hold their tile (M.scriptStaysPut, as the board's AI bytes stand: an event's
    -- CHAI is read when it lands): AI2, the script that runs when there is nothing to strike,
    -- never moves it, and AI1 moves it only to strike a unit in its reach. On the field, alive
    -- and played as seen. { { id, x, y } }, by id. Read once a board. A player's walk goes round
    -- such a unit (the game's move map blocks every enemy), and one in a one-tile way bars it
    -- until it falls or is drawn out (vanilla Ch16's Armor Knight on (2,15), AI_A_00 and
    -- AI_B_03, the only way south into (3,12)'s room: #767).
    -- The scripts are ROM data, so each AI pair's answer is kept for the sight's life
    -- (`holdsBy`), not the board's: every board a plan reads asks it again.
    -- Whether `e` is a red on the field, alive, and played as seen (in sight, or remembered in
    -- fog: M.playsAsSeen with s.knows, no ghost, #713). The one test keySources and holders read.
    function s.seenRed(e)
        return e.faction == "red" and e.onField and not e.dead
            and M.playsAsSeen(Board, e.state or 0, s.knows(e))
    end
    local holdsBy = {}
    local function holds(a1, a2)
        local k = a1 * 256 + a2
        if holdsBy[k] == nil then
            holdsBy[k] = M.scriptStaysPut(mem, S.gpAi1Table, a1, true)
                and M.scriptStaysPut(mem, S.gpAi2Table, a2)
        end
        return holdsBy[k]
    end
    function s.holders()
        if seen.holders then return seen.holders end
        local out = {}
        for _, e in ipairs(units()) do
            if s.seenRed(e) and holds(mem.u8(e.addr + UNIT_AI1), mem.u8(e.addr + UNIT_AI2)) then
                out[#out + 1] = { id = e.id, x = e.x, y = e.y }
            end
        end
        table.sort(out, function(a, b) return a.id < b.id end)
        seen.holders = out
        return out
    end
    -- The solid set for a walk to `tile`: every holder (s.holders) but one on `tile` itself (a boss
    -- on the throne is the goal, not its way) and those `cleared` names (a plan's kills, the
    -- planner's st.gone: { [id] = true }). nil when none is left. Its key names the tiles.
    function s.solidFor(tile, cleared) return M.solidFor(s.holders(), tile, cleared) end
    -- Turns `unit` needs from `at` to `tile` on its own movement costs, nil = never.
    local function turnsTo(unit, tile, at)
        local cost = costGrid(unit, tile)[at.y][at.x]
        if not cost then return nil end
        return math.ceil(cost / movOf(unit))
    end
    function s.mov(u) return movOf(u) end
    -- the api's, for the goals: cost / UNIT_MOV NOT rounded (every step toward a goal counts;
    -- goals.lua rounds up where the real arrival matters), from `from` (default: where u stands)
    -- `cleared` (optional): the holders to read as gone (s.solidFor); the rest bar the
    -- walk. A tile reached only through one of them is the walk past it (no unit bars it) and
    -- M.BLOCKER_FALL more: it must fall first, so a plan that kills it (`cleared`) reads that
    -- much nearer (#767). Never unreached for it: a goal behind it is still the army's to march on.
    function s.turnsTo(u, tile, from, cleared)
        from = from or u
        local solid = s.solidFor(tile, cleared)
        local cost = costGrid(u, tile, nil, solid)[from.y][from.x]
        return M.walkTurns(cost, not cost and solid and costGrid(u, tile)[from.y][from.x], movOf(u))
    end

    -- The fields a way's leg past an obstacle steps over to `tile` (bot's stepsOnto, #767): the
    -- one with the holders standing (s.solidFor, less `cleared`), nil when none stands in the
    -- way, and the one with none, and the turns a holder's fall adds (M.BLOCKER_FALL). A leg only
    -- the open field carries is the walk past a holder and its fall, as s.turnsTo reads a walk:
    -- the march field (s.march) drops the holders wherever the unit itself is cut off, so a way
    -- through a wall and then a door read the Armor Knight on the door's one front tile as no bar
    -- (vanilla Ch8, (1,6) below the (1,5) door: the striker sent at him was called off).
    function s.legFields(u, tile, cleared)
        local solid = s.solidFor(tile, cleared)
        return solid and costGrid(u, tile, nil, solid) or nil, costGrid(u, tile), M.BLOCKER_FALL
    end

    -- The march field from `tile` on `u`'s costs (costGrid, memoised per class and tile): from
    -- where a unit stands, the cost to every tile it could march to; dist[y][x], nil = never.
    -- A holder bars it as it bars turnsTo (s.solidFor); a unit it cuts off marches by the
    -- field past it (it walks up to the blocker, as it did before #767).
    -- `open`: the walk no holder bars (a release's read: the reds the door's room holds are
    -- its front, the fight itself, not a wall before it: #766, R7's Ch14). It is costGrid with
    -- no solid set, memoised under the same key as the barred read's fallback; a holder-aware
    -- memo key must leave this read's entry holder-free
    function s.march(u, tile, open)
        if open then return costGrid(u, tile) end
        local solid = s.solidFor(tile)
        local field = costGrid(u, tile, nil, solid)
        if solid and field[u.y][u.x] == nil then return costGrid(u, tile) end
        return field
    end

    -- What an item is worth: FE8's own GetItemCost (price per use x uses, bmitem.c) on the
    -- item at its full uses (GetItemMaxUses), the number the game sums for the party's worth.
    -- Its full uses are memoised beside it (`maxUses`): usePrice reads them on every strike
    -- the bot weighs, and a game call each time cost #642's price a quarter of its CPU.
    local prices, maxUses = {}, {}
    function s.itemCost(id)
        if prices[id] == nil then
            prices[id], maxUses[id] = sandbox(function(call)
                local uses = call(S.GetItemMaxUses, { id })
                return call(S.GetItemCost, { id | (uses << 8) }), uses
            end)
        end
        return prices[id]
    end
    -- What one use of an item costs (M.usePriceOf on the game's own two numbers). #642's
    -- weapon-use price.
    function s.usePrice(id)
        local cost = s.itemCost(id)
        return M.usePriceOf(cost, maxUses[id])
    end

    local raced = {}   -- village id -> the fastest red unit's turns (false: none reaches)
    local SIDES = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }

    function s.answer(u, d)
        if d.kind == "enemy" then
            -- per weapon, its strike from the first side tile at its longest reach; the best
            -- (an answer first, then the strength)
            local e, best, strength = d.rep, nil, 0
            for _, wp in ipairs(s.weapons(u)) do
                for _, o in ipairs(SIDES) do
                    local x, y = e.x + o[1] * wp.max, e.y + o[2] * wp.max
                    local a = x >= 0 and y >= 0 and x < w and y < h
                        and s.attack(u, e, x, y, wp.slot)
                    if a then
                        local ok, str = M.answerOf(a, u.hp)
                        if best == nil or (ok and not best) or (ok == best and str > strength) then
                            best, strength = ok, str
                        end
                        break
                    end
                end
            end
            return best or false, strength
        elseif d.kind == "chests" or d.kind == "doors" then
            return s.opens(u, M.LOCK_TERRAIN[d.kind]), 0
        elseif d.kind == "fog" then
            return sandbox(function(call)
                return call(S.GetUnitFogViewRange, { u.addr })
            end) > mem.u8(S.gPlaySt + PLAY_VISION), 0
        elseif d.kind == "talk" then
            for _, talker in ipairs(d.talkers) do
                if talker == u.charId then return true, 0 end
            end
            return false, 0
        elseif d.kind == "sustain" then
            return #s.staves(u) > 0, 0
        elseif d.kind == "village" then
            if raced[d.id] == nil then
                local best = false
                for _, e in ipairs(units()) do
                    if e.faction == "red" and e.onField then
                        local n = turnsTo(e, d.tile, e)
                        if n and (not best or n < best) then best = n end
                    end
                end
                raced[d.id] = best
            end
            local from = s.fieldUnit()
            local n = from and turnsTo(u, d.tile, from)
            return n ~= nil and (raced[d.id] == false or n <= raced[d.id]), 0
        end
        error("sight.lua: unknown demand kind " .. tostring(d.kind), 2)
    end

    -- A unit's own answers (its weapon's reach, Seize, staves, Vulnerary, keys) depend on the
    -- unit alone -- class, level, HP, status, items, whether it rides a ballista (a rider has
    -- no weapon of its own: M.weapons) -- never on where anyone stands, so they outlive
    -- refresh(): keyed by those facts, a changed unit is simply a new key.
    local own = {}
    -- `hp` is "-" for an answer HP never moves (max HP)
    local function ownKey(kind, u, hp)
        local parts = { kind, u.id, u.classId or "-", u.level or "-", hp, u.status or "-",
                        M.riding(u.state) and "r" or "-" }
        for _, it in ipairs(u.items or {}) do parts[#parts + 1] = it.id .. "x" .. it.uses end
        return table.concat(parts, ":")
    end
    -- `hp` (optional): "-" for a read its HP does not change (s.salve); default u.hp
    local function mine(kind, u, ask, hp)
        local k = ownKey(kind, u, hp or u.hp)
        local v = own[k]
        if v == nil then
            v = ask()
            if v == nil then v = false end
            own[k] = v
        end
        return v or nil
    end

    function s.refresh()
        seen = M.freshSeen({}, false, false)
        units()
        s.objective.turnsLeft = goal.kind == "survive" and M.turnsLeft(goal.endTurn, api.turn())
            or nil
    end
    s.refresh()

    function s.newPhase()
        s.refresh()
        s.cache = {}
    end

    -- fn(board) with the fog off (M.fullInfo): the board's answers and the phase's cache are
    -- fresh for the call and the fogged ones come back after it
    -- the board's answers fresh for a changed board's read, and the phase's cache too unless
    -- `keepCache` (its memos key on the map, ctx.mapKey); the march cost grids too unless
    -- `keepGrids` (they are the terrain's alone: no unit blocks them, costGrid), the danger and
    -- threat grids too when `keepDanger` (M.freshSeen); -> their restore (M.isolated)
    local function fresh(keepCache, keepGrids, keepDanger)
        local keptSeen, keptCache = seen, s.cache
        seen = M.freshSeen(keptSeen, keepGrids, keepDanger)
        if not keepCache then s.cache = {} end
        return function() seen, s.cache = keptSeen, keptCache end
    end
    function s.fullInfo(fn)
        return M.fullInfo(sandbox, open, api, S, fresh, fn)
    end
    -- fn() on the board `change` leaves (M.changed). The phase's cache is kept: its memos
    -- (bot.lua's attacks and strikes) key on mapKey, which reads the opened map, and on every
    -- unit standing (a kill's board is another key). The cost grids are kept when no map
    -- changes: a kill moves no terrain. The units are read once on the changed board (prime):
    -- every nested sandbox in it already finds the board's read cached, as on the live board
    function s.changed(change, fn)
        local byId = {}
        for _, o in ipairs(units()) do byId[o.id] = o end
        local keepGrids = next(change.opened or {}) == nil
        -- a kill-only change keeps the danger and threat grids too (M.freshSeen), unless a
        -- killed enemy is one the retry remembers: liftRemembered lifts only a unit not hidden
        local keepDanger = keepGrids
        -- nor when one stood on the last-seen tile of a fogged unit (M.ghostOf): its death
        -- frees the tile for that ghost to play from (M.ghostsOn, #713)
        local ghostAt = {}
        for _, c in ipairs(M.ghostCandidates(units(), lastSeen, s.knows, s.arrivalOf)) do
            ghostAt[c.g.x .. "," .. c.g.y] = true
        end
        for id in pairs(change.gone or {}) do
            local k = byId[id]
            if k and (s.knows(k) or ghostAt[k.x .. "," .. k.y]) then keepDanger = false end
        end
        return M.changed(sandbox, api, S, function() return fresh(true, keepGrids, keepDanger) end,
                         change, byId, fn, function(list) seen.units = list end)
    end

    function s.remember(enemies)
        remembered = nil
        for _, e in ipairs(enemies or {}) do
            remembered = remembered or {}
            remembered[Board.memoryKey(e.id, e.charId, e.classId, e.arrival)] = true
        end
        -- every answer read before is without the memory; attempt 1 (none) keeps them
        if remembered then s.refresh() end
    end
    -- The turn each slot's present unit arrived on (botrun's stamp, ADR 0449): slot -> { charId,
    -- classId, turn, x, y }; `list` = { { id, charId, classId, turn, x, y } }, the tile told
    -- for a start unit (turn 0) only. A slot another unit holds now
    -- has no arrival under this unit's name. The answers read before are without a changed
    -- arrival, so they are dropped (once per list), but only when one changes: the start's units
    -- (turn 0) are keyed by slot and change nothing.
    local arrivals = {}
    function s.arrived(list)
        local changed = false
        for _, e in ipairs(list) do
            local was = arrivals[e.id]
            local before = was and was.charId == e.charId and was.classId == e.classId
                and was.turn > 0 and was.turn or nil
            if (e.turn > 0 and e.turn or nil) ~= before then changed = true end
            -- a start unit keeps the tile the chapter placed it on (s.garrison); a re-told
            -- one (a promotion) keeps the tile it was first told with
            local x, y = e.x, e.y
            if x == nil and was and was.charId == e.charId then x, y = was.x, was.y end
            arrivals[e.id] = { charId = e.charId, classId = e.classId, turn = e.turn, x = x, y = y }
        end
        -- a ghost is matched by its arrival too (M.ghostOf)
        if changed and (remembered or next(lastSeen)) then s.refresh() end
    end
    function s.arrivalOf(u)
        local a = arrivals[u.id]
        return a and a.charId == u.charId and a.classId == u.classId and a.turn or nil
    end
    function s.knows(u) return M.knows(Board, remembered, u, s.arrivalOf(u)) end
    -- The reds the chapter placed before the attempt's first player phase (botrun's turn-0
    -- stamps, each with the tile it stood on then: the chapter's own unit placements, #764 ADR
    -- 0529), still in their slot under the same character: { { id, charId, classId, x, y (the
    -- placement tile, never where it stands now), mov (its MOV), reach (Board.itemsReach), ai } }.
    -- The fog read prices the ones no one has seen (Bot.fogRead).
    function s.garrison()
        local out = {}
        for _, u in ipairs(units()) do
            local a = arrivals[u.id]
            if u.faction == "red" and a and a.turn == 0 and a.x and a.charId == u.charId then
                -- its AI (the struct's ai_config, ai1, ai2): a red that holds its tile and one
                -- that roams strike alike from no tile (Bot.fogRead's kit)
                local ai = string.format("%d/%d/%d", mem.u16(u.addr + UNIT_AI_CONFIG),
                                         mem.u8(u.addr + UNIT_AI1), mem.u8(u.addr + UNIT_AI2))
                out[#out + 1] = { id = u.id, charId = u.charId, classId = u.classId, x = a.x,
                                  y = a.y, mov = movOf(u), reach = Board.itemsReach(u.items),
                                  ai = ai }
            end
        end
        return out
    end
    function s.keyOf(u) return M.keyOf(Board, u, s.arrivalOf(u)) end
    function s.sighted(list)
        for _, u in ipairs(list) do
            sightings = sightings + 1
            lastSeen[u.id] = { charId = u.charId, classId = u.classId, arrival = s.arrivalOf(u),
                               x = u.x, y = u.y, seq = sightings }
        end
        if seen then seen.ghosts = nil end   -- boardGhosts' answer is read from these
    end
    -- the board's ghosts as read (units(), M.ghostsOn), kept with its other answers
    local function boardGhosts()
        return M.keptRead(seen, "ghosts", function()
            return M.ghostsOn(units(), lastSeen, s.knows, s.arrivalOf,
                              function(o) return o.x, o.y end)
        end, open)
    end
    -- u's ghost tile on the board as read, nil when it has none or its tile is taken
    function s.ghostOf(u) return boardGhosts()[u.id] end
    -- The reds in sight on the board as read (units(): not `fogged`), by id. Every enemy
    -- decision in a judged phase begins with RefreshEntityBmMaps (M.decisionCalls), which in the
    -- red phase rewrites each red's US_BIT9 to what the plan's staged units see (bmmap.c
    -- RefreshUnitsOnBmMap), so a plan that walks away from an enemy in plain sight hid it from
    -- every decision after the first, and the game's enemy, which ignores the fog, struck at a
    -- read of 0 (vanilla Ch19 s4009 a1 turn 3: Marisa at (19,19), Druid 153 seen at (22,17),
    -- read 0, then 0.39 once a replan found it fogged and a ghost; #739). The player saw it
    -- there, as a ghost's last sighting (#713): it plays.
    -- Kept per board read (the units() list itself): decides asks it once per enemy per
    -- judged phase, inside sandboxes, where keptRead keeps nothing.
    local inSightOf = setmetatable({}, { __mode = "k" })
    local function inSight()
        local list = units()
        local out = inSightOf[list]
        if out then return out end
        out = {}
        for _, o in ipairs(list) do
            if o.faction == "red" and o.onField and not o.fogged then out[o.id] = true end
        end
        inSightOf[list] = out
        return out
    end
    function s.plays(u)
        return M.plays(u, s.knows, ghosts and ghosts[u.id], inSight()[u.id])
    end
    -- fn(call, proc) as a sandbox's body that may place the ghosts (placeGhosts): they stand on
    -- their tile until that sandbox returns, when M.batching's journal writes their structs and
    -- cells back. A sandbox opened inside one that placed them reads them where that one's play
    -- left them, and places none of its own.
    local function ghostly(fn)
        return function(call, proc)
            if ghosts ~= nil then return fn(call, proc) end
            ghosts, ghostLevel = false, level()
            local ok, a, b = xpcall(fn, traced, call, proc)
            ghosts, ghostLevel = nil, nil
            if not ok then error(a, 0) end
            return a, b
        end
    end
    -- In a ghostly() sandbox's own body (not a sandbox nested in it, whose journal would put the
    -- ghosts back while `ghosts` still named them), once: every ghost among `list` that plays
    -- there (M.ghostsOn, each unit where its struct stands: a staged plan's units are already on
    -- their tiles) stood on its last-seen tile (M.standOn: its struct and gBmMapUnit, journaled).
    local function placeGhosts(list)
        if M.ghostPlacing(ghosts, ghostLevel, level()) == "placed" then return end
        ghosts = {}
        local tiles = M.ghostsOn(list, lastSeen, s.knows, s.arrivalOf, function(o)
            if (mem.u32(o.addr + UNIT_STATE) & US_HIDDEN) ~= 0 then return nil end
            return mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y)
        end)
        for _, o in ipairs(list) do
            local g = tiles[o.id]
            if g then
                if mem.u8(o.addr + UNIT_X) ~= g.x or mem.u8(o.addr + UNIT_Y) ~= g.y then
                    M.standOn(api, o, g.x, g.y)
                end
                ghosts[o.id] = true
            end
        end
    end
    -- Inside a sandbox: every red that plays (s.plays) lifted out of the fog (gBmMapFog 1), the one test
    -- GenerateDangerZoneRange skips a fogged unit by (bmidoten.c), so its reach counts as if seen.
    -- Where each stands and its fog bit are read off its unit struct, not the board's snapshot:
    -- inside nextPhase the first phase has moved them (armyReply's danger read)
    local function liftRemembered()
        if not remembered and not ghosts then return end
        for _, o in ipairs(units()) do
            local st = mem.u32(o.addr + UNIT_STATE)
            -- counts as seen (M.playsAsSeen): in sight, its tile is already out of the fog
            -- (inside nextPhase once M.refresh has run, as armyReply runs it first); in fog,
            -- remembered, a ghost on its last-seen tile, or in sight at the board read (s.plays)
            if o.faction == "red" and o.onField and (st & US_HIDDEN) == 0
                and M.playsAsSeen(Board, st, s.plays(o)) then
                api.write8(cell(mem, S.gBmMapFog, mem.u8(o.addr + UNIT_X),
                                mem.u8(o.addr + UNIT_Y)), 1)
            end
        end
    end

    -- Inside a sandbox: the danger map (gBmMapRange, how many enemies reach each tile) on the
    -- board as it stands, every remembered red lifted out of the fog. GenerateDangerZoneRange
    -- counts every unit with a character, a hidden one too, and leaves out only one under a roof
    -- or in fog: a red `roofed(o, state)` names is put under a roof for the read, then taken out.
    -- s.danger's, s.threat's and armyReply's one reader.
    -- dangerRead: the same read on a board whose ghosts already stand (a judged phase's staged
    -- board, in a sandbox nested in it: placeGhosts runs once, in the ghostly scope's own body)
    local function dangerRead(call, roofed)
        local roof = {}
        for _, o in ipairs(units()) do
            local st = mem.u32(o.addr + UNIT_STATE)
            if o.faction == "red" and roofed and (st & US_UNDER_A_ROOF) == 0 and roofed(o, st) then
                api.write32(o.addr + UNIT_STATE, st | US_UNDER_A_ROOF)
                roof[#roof + 1] = o
            end
        end
        liftRemembered()
        call(S.GenerateDangerZoneRange, { 0 })
        local g = readGrid(mem, S.gBmMapRange, w, h)
        for _, o in ipairs(roof) do
            api.write32(o.addr + UNIT_STATE, mem.u32(o.addr + UNIT_STATE) & ~US_UNDER_A_ROOF)
        end
        return g
    end
    local function dangerGrid(call, roofed)
        placeGhosts(units())
        return dangerRead(call, roofed)
    end

    function s.danger(x, y)
        if not seen.danger then
            seen.danger = sandbox(ghostly(function(call) return dangerGrid(call) end))
        end
        return seen.danger[y] and seen.danger[y][x] or 0
    end

    function s.threat(e)
        if not seen.threats[e.id] then
            seen.threats[e.id] = sandbox(ghostly(function(call)
                return dangerGrid(call, function(o) return o.id ~= e.id end)
            end))
        end
        local g = seen.threats[e.id]
        return function(x, y) return g[y] and g[y][x] or 0 end
    end

    -- Inside a sandbox, after a movement map for `u` standing on (ux, uy): the tiles it
    -- reaches (gBmMapMovement < MOVE_LIMIT), less those another unit stands on (gBmMapUnit),
    -- its own left in; with `friends`, an ally's tile too, marked `by`. reach's and
    -- cantoTiles' one reader.
    local function movementTiles(u, ux, uy, friends)
        local out = {}
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local by = grid(mem, S.gBmMapUnit, x, y)
                local own = x == ux and y == uy
                if grid(mem, S.gBmMapMovement, x, y) < M.MOVE_LIMIT then
                    if own or by == 0 then
                        out[#out + 1] = { x = x, y = y }
                    elseif friends and (by & M.FACTION_MASK) == (u.id & M.FACTION_MASK) then
                        out[#out + 1] = { x = x, y = y, by = by }
                    end
                end
            end
        end
        return out
    end

    -- Inside a sandbox: the tiles `u` reaches standing on (x, y) (its struct's own tile: the
    -- movement map reads where it stands), less a rider's forbidden ones. s.reach's,
    -- armyReply's and cantoTiles' readers.
    -- tilesIn: after a movement map is made (reachIn's, or cantoTiles' own Ext one), the tiles
    -- of it `u` may end on from (x, y). reachIn: the map from where it stands, then those.
    local function tilesIn(call, u, x, y, friends)
        return M.riderTiles(api, call, u, movementTiles(u, x, y, friends), { x = x, y = y })
    end
    local function reachIn(call, u, x, y, friends)
        call(S.GenerateUnitMovementMap, { u.addr })
        return tilesIn(call, u, x, y, friends)
    end

    function s.reach(u, friends)
        return sandbox(function(call) return reachIn(call, u, u.x, u.y, friends) end)
    end

    function s.weapons(u)
        return mine("weapons", u, function() return M.weapons(api, u, sandbox) end)
    end

    -- The widest max range of any weapon item in `u`'s bag (0: none): a superset of what the game
    -- counts (AiAttemptOffensiveAction's CanUnitUseWeapon, less ITEM_NIGHTMARE; `weapons` also
    -- drops a magic seal), for the bot's strike memo key (bot.lua strikeScope, strikeKey).
    function s.itemReach(u) return api.Board.itemsReach(u.items) end

    -- Whether `e`'s decision can read reds that are not near it or its target, which the bot's
    -- strike memo keys whole-board: a ballista class or rider (AiAttemptBallistaCombat takes a
    -- ballista tile anywhere in its movement, cp_battle.c), a staff in its bag (AiTryDoStaff: a
    -- heal reaches an ally anywhere in its movement; Fortify counts every red with a flag,
    -- sub_803C364), or an AI script that can decide on one (M.scriptReadsReds).
    function s.readsReds(e)
        if M.riding(e.state) then return true end
        if (attrsOf(e.addr) & M.CA_BALLISTAE) ~= 0 then return true end
        for _, it in ipairs(e.items or {}) do
            if api.Board.staffRange(itemOf(it)) then return true end
        end
        return M.scriptReadsReds(mem, S.gpAi1Table, mem.u8(e.addr + UNIT_AI1))
            or M.scriptReadsReds(mem, S.gpAi2Table, mem.u8(e.addr + UNIT_AI2))
    end

    -- fn(copy) with each of `values` (id | uses << 8) in the first empty slots of `u`'s bag: M.holding.
    function s.holding(u, values, fn, without) return M.holding(api, sandbox, u, values, fn, without) end

    function s.canSeize(u)
        return mine("seize", u, function() return M.canSeize(api, u, sandbox) end) or false
    end

    local function lost(bu) return M.lost(mem, bu) end

    -- One exchange as the forecast window reads it (`sim`, then InitBattleForecastBattleStats)
    -- and as it plays: the actor's side (M.side) with .counter the target's, .killsTarget the
    -- game's own simulation (every hit lands, nothing procs), and .dealt / .back its played
    -- distributions (M.exchangeOf). Inside a sandbox.
    -- The played outcomes, kept by what the game played them from (ADR 0377, reason 2: a
    -- MEASURED cost -- the Manchego Stars ch01 bot run took 7,266 simulations and 17.4 CPU s
    -- without it, 2,116 and 12.0 with it, against 827 and 10.5 before any were played): both
    -- battle units as the simulation set them up, every byte but where they
    -- stand and their ai_counter (M.battleWord), and gBattleStats' config and range. The
    -- chapter (BattleCheckSilencer reads it) is this sight's own.
    local playedBy = {}
    -- whether a strike on a player unit reads its counter's count: only the judged phase
    -- (s.enemyPhase) scores it; the lookahead's phases and a single strike's forecast do not
    local learning = false
    -- fn() with `learning` set to `v`, put back as it was after. No pcall: an error keeps its
    -- traceback, and leaves the flag at `v` only until the next entry sets its own, which
    -- costs reads at most (an unscored count), never a wrong score.
    local function learningAs(v, fn)
        local was = learning
        learning = v
        local out = fn()
        learning = was
        return out
    end
    local function battleKey()
        local parts = { mem.u32(S.gBattleStats) }
        for _, bu in ipairs({ S.gBattleActor, S.gBattleTarget }) do
            for at = 0, BU_SIZE - 4, 4 do
                parts[#parts + 1] = M.battleWord(at, mem.u32(bu + at))
            end
        end
        return table.concat(parts, ":")
    end

    -- The forecast window of simulation `sim` ({ addr, args }: BattleGenerateSimulation or its
    -- ballista twin), inside a sandbox: the actor's side as the game shows it (M.side). The one
    -- opening of an exchange and of a prefilter's read of a blow.
    local function forecast(call, proc, sim)
        call({ sim, { S.InitBattleForecastBattleStats, { proc } } })
        return M.side(mem, S.gBattleActor, S.gBattleTarget, proc, PROC_HITS_A)
    end

    -- `teaches`: the side ("actor" or "target") that is our unit, whose experience the exchange
    -- also reads (expOf). A key's actor is in it, so a key is always read for the same side.
    local function exchange(call, proc, sim, teaches)
        local side = forecast(call, proc, sim)
        side.counter = M.side(mem, S.gBattleTarget, S.gBattleActor, proc, PROC_HITS_B)
        side.killsTarget = mem.u8(S.gBattleTarget + UNIT_HP) == 0
        local known = M.known(playedBy, battleKey(), teaches,
            function() return M.expOf(api, call, S, teaches) end,
            function()
                local sides = { actor = side, target = side.counter }
                local dealt, back, joint, wear = M.exchangeOf(M.played(api.cpu, call, sim, S,
                    function()
                        local worn = { actor = M.worn(mem, S.gBattleActor),
                                       target = M.worn(mem, S.gBattleTarget) }
                        local hits = Board.hits()
                        return lost(S.gBattleTarget), lost(S.gBattleActor), worn.actor,
                               worn.target, M.wornBy(hits, sides, worn), M.cutOf(hits)
                    end))
                return { dealt, back, joint, wear = wear }
            end)
        side.dealt, side.back, side.joint, side.exp = known[1], known[2], known[3], known[4]
        side.wear, side.wearAt = known.wear.actor, known.wear.actorAt
        side.counter.wear, side.counter.wearAt = known.wear.target, known.wear.targetAt
        return side
    end

    function s.attack(u, e, x, y, slot)
        local w = Board.weaponFor(s.weapons(u), x, y, e.x, e.y, slot)
        if not w then return nil end
        local ours = sandbox(function(call, proc)
            return exchange(call, proc,
                { S.BattleGenerateSimulation, { u.addr, e.addr, x, y, w.slot } }, "actor")
        end)
        return M.attackOf(ours, e.hp, u.hp)
    end

    -- `u`'s strike from (x, y) on the wall `o` ({ x, y, hp }), as the Attack menu forecasts
    -- it (AttackMapSelect_SwitchIn: the wall's place and HP in gActionData, then
    -- InitObstacleBattleUnit and BattleGenerateSimulation with no target unit) -> what the
    -- strike takes off the wall in the game's own simulation. Kept by the unit's facts and the
    -- wall, its HP too: the blow reads the attacker's might against the wall's class.
    function s.strikeWall(u, o, x, y, slot)
        -- the wall's HP is in the key: the read is HP lost, which the wall's HP caps
        return mine("wall@" .. o.x .. "," .. o.y .. "/" .. tostring(slot) .. "#" .. o.hp, u,
                    function() return sandbox(function(call)
            return M.strikeWallIn(api, call, S, u, o, x, y, slot)
        end) end)
    end

    local function standOn(u, x, y) M.standOn(api, u, x, y) end

    -- The red slots no unit is loaded in (pCharacterData 0), by id, as memory stands.
    local function freeRed() return M.freeSlots(mem, S, RED_FIRST, RED_LAST) end

    -- s.arrivalUnits' answer once built (declared here for s.arrivalsDue)
    local arrivalUnits
    -- The scripted arrivals that act in the next enemy phase and in the one after it
    -- (M.arrivalsDue on the turn as memory stands), #764 ADR 0525. A chapter with fog has none
    -- here: its arrivals are the fog read's (Bot.unseenArrivals, ADR 0456), which ADR 0400 keeps
    -- a tie-break out of the cap. None before botrun built them (s.arrivalUnits, at a phase
    -- start, outside any sandbox). -> first, second
    function s.arrivalsDue()
        if not arrivalUnits or s.fogChapter() then return {}, {} end
        return M.arrivalsDue(arrivalUnits, mem.u16(S.gPlaySt + PLAY_TURN))
    end
    -- Hides every other unit the AI could choose, so its own routine can only pick `u`. Hidden
    -- units keep their gBmMapUnit entries: they still block as they do.
    -- `all` is units(), read before the sandbox stood `u` elsewhere.
    local function onlyTarget(u, all)
        for _, o in ipairs(all) do
            if o.faction ~= "red" and o.id ~= u.id and o.onField then M.hideUnit(api, o) end
        end
    end

    -- Enemy `e`'s own decision on the board as it stands, inside a sandbox: cp_decide.c
    -- CpDecide_Main's per-unit step, in its order, with every player unit still visible: the
    -- AI's danger map (AiFillDangerMap) is their threat, and its tile choice reads it. The step
    -- is CpDecide_Main's loop body, not a function: CpDecide_Main itself would start
    -- gProcScr_CpPerform, which plays the act on the sandbox's next frame. So its field
    -- assignments are written here and its calls made. Left out: RenderBmMap and
    -- RefreshUnitSprites (they draw) and the US_HAS_MOVED_AI it sets after (read only by
    -- cp_order.c's list building, done before any decision). `all` = the board's units (M.keepAi keeps
    -- their AI bytes; the caller holds them, so no decision reads the board for it). `before`
    -- runs just ahead of the decision (strike() narrows the targets there). `starts` = the
    -- decision is its phase's first act and nothing ordered it (strike()): the phase start
    -- (M.aiPhaseStart) leads its calls. Any other decision is inside a phase aiOrder started,
    -- the faction red (asserted: decided on the player's, it would read the player phase's
    -- gAiState again). Its calls are M.decisionCalls's, the heal flags read again first when
    -- a staged phase wrote an enemy's HP since (`healStale`: wound() sets it).
    -- -> the struck unit's id and the strike as
    -- the forecast reads it (M.side, with slot and tile), or nil when the AI does not attack;
    -- then, when it casts a status staff (M.staffAct) or steals (M.stealAct) instead, the act as a
    -- third value.
    local healStale = false
    -- A simulated phase's own HP write, on the unit at `addr`: `decides` = it is of the side
    -- deciding, whose heal flags the next decision must read again.
    local function wound(addr, hp, decides)
        api.write8(addr + UNIT_HP, hp)
        if decides then healStale = true end
    end
    local function aiDecide(call, proc, e, all, before, starts, tileOnly)
        M.keepAi(api, all)
        M.keepMaps(api, all)   -- `setup` refreshes the maps
        M.keepRide(api, S, e, all)
        api.write32(S.gActiveUnit, e.addr)
        api.write8(S.gActiveUnitId, e.id)
        -- written before AiUpdateNoMoveFlag, which touches only gAiState.flags, so the calls
        -- run as one list (cp_decide.c's order kept)
        api.write8(S.gAiState + AI_DECIDE_STATE, 0)
        api.write8(S.gAiState + AI_STAFF_HP, 0)
        api.write8(S.gAiState + AI_WEIGHT_TABLE,
            (mem.u16(e.addr + UNIT_AI_CONFIG) & AI_WEIGHT_MASK) >> AI_WEIGHT_SHIFT)
        api.write8(S.gAiState + AI_DANGER_FILLED, 0)
        local setup, decide
        if starts and e.faction == "blue" then
            -- our berserked unit's strike (Bot's exposure reads it as a threat, ADR 0544): the
            -- berserk phase's own start (M.berserkPhaseStart: the player's faction,
            -- AI_FLAG_BERSERKED), as the judged phase starts it, then its decision's setup
            setup, decide = M.decisionCalls(S, e.addr, false, true)
            -- kept per board like the enemy's start below, under a key of its own: the player's
            -- faction leaves other heal flags than the enemy's
            seen.phaseStart = seen.phaseStart or {}
            local key = "berserk:" .. M.phaseKey(mem, all)
            local known = seen.phaseStart[key]
            M.berserkPhaseStart(api, call, S, all, known)
            seen.phaseStart[key] = known or M.phaseStarted(mem, S, all)
            call(setup)
        elseif starts then
            -- the phase start as the two calls leave it on these HPs and states, read once
            -- for them (M.phaseKey) on a board (`seen`, dropped by refresh()): the setup's
            -- three calls write no aiFlags and no bestBlueMov
            setup, decide = M.decisionCalls(S, e.addr, false, true)
            seen.phaseStart = seen.phaseStart or {}
            local key = M.phaseKey(mem, all)
            local known = seen.phaseStart[key]
            M.aiPhaseStart(api, call, S, all, setup, known)
            seen.phaseStart[key] = known or M.phaseStarted(mem, S, all)
        else
            -- the player's berserked unit decides in the berserk phase (M.berserkPhaseStart's,
            -- the player's faction)
            local phase = e.faction == "blue" and M.PHASES[1] or M.PHASES[3]
            assert(mem.u8(S.gPlaySt + PLAY_FACTION) == phase,
                   "sight: a unit decides inside a phase aiOrder or berserkPhaseStart started, "
                   .. "or starts its own")
            setup, decide = M.decisionCalls(S, e.addr, healStale, before ~= nil)
            call(setup)
        end
        healStale = false   -- a phase start reads them too
        if before then before() end
        if decide then call(decide) end
        if tileOnly then return nil, nil end   -- the caller reads the tile (gAiDecision), not the blow
        local D = S.gAiDecision
        local DEC = Board.AI_DEC
        if mem.u8(D + DEC.ACTION) ~= Board.AI_ACTION_COMBAT then
            return nil, nil, M.staffAct(mem, Board, D, e.addr) or M.stealAct(mem, Board, D)
        end
        local target = mem.u8(D + DEC.TARGET)
        local addr = mem.u32(S.gUnitLookup + target * 4)
        local sx, sy, slot = mem.u8(D + DEC.X), mem.u8(D + DEC.Y), mem.u8(D + DEC.SLOT)
        local sim = slot == BALLISTA_SLOT
            and { S.BattleGenerateBallistaSimulation, { e.addr, addr, sx, sy } }
            or { S.BattleGenerateSimulation, { e.addr, addr, sx, sy, slot } }
        -- a player unit struck (a blue index) learns from its counter: its side is read too.
        -- Not by our own berserked unit: a battle between two player units awards none
        -- (BattleApplyExpGains, M.taughtMiss)
        local teaches = learning and target < 0x40 and e.faction ~= "blue" and "target" or nil
        local side = exchange(call, proc, sim, teaches)
        side.slot, side.tile = slot, { x = sx, y = sy }
        return target, side
    end

    -- `e` may be a stand-in (#713 fix 3, ADR 0456): an arrival of s.arrivalUnits, whose `words`
    -- are loaded into a free red slot for the strike (M.standIn), `from` its tile. With no free
    -- slot it makes no strike.
    function s.strike(u, e, x, y, slot, from)
        local all = units()
        if e.words then
            local free = freeRed()
            if #free == 0 then return M.strikeOf(nil) end
            local f = free[#free]
            e = { id = f.id, addr = f.addr, words = e.words, faction = "red" }
        end
        local t = learningAs(false, function() return sandbox(function(call, proc)
            if e.words then M.standIn(api, e) end
            -- a carried unit (a Drop's, Bot's dropExposure) is set down there first, as the Drop
            -- sets it: the AI skips one still US_RESCUED (cp_battle.c), so it read no strike
            if u.carriedBy then
                local carrier
                for _, o in ipairs(all) do
                    if o.id == u.carriedBy then carrier = o end
                end
                M.drop(api, u, carrier, x, y)
            else
                standOn(u, x, y)
            end
            if from then standOn(e, from.x, from.y) end
            M.equip(api, call, S, u, slot)
            -- the strike is the enemy's phase too, started on the board as stood (`starts`).
            -- `u` is made the one target only after the danger map: the AI's target loops
            -- skips hidden units.
            local target, side = aiDecide(call, proc, e, all,
                                          function() onlyTarget(u, all) end, true)
            if target ~= u.id then return nil end
            return side
        end) end)
        return M.strikeOf(t)
    end

    -- the enemy's turn order, built as on its phase (cp_order.c) after the phase's own start
    -- (M.aiPhaseStart: the faction red, the heal flags the order reads), inside an open
    -- sandbox. `all` = the board's units, as aiDecide's.
    local function aiOrder(call, all)
        local n = M.aiPhaseStart(api, call, S, all, { { S.BuildAiUnitList, {} } })
        healStale = false
        if n > 0 then call(S.SortAiUnitList, { n }) end
        local out = {}
        for i = 0, n - 1 do out[#out + 1] = mem.u8(S.gAiState + i) end
        return out
    end
    -- after aiDecide(e): e stood where the decision moves it -> that tile, or nil when it
    -- performs nothing
    local function followMove(e)
        local D, DEC = S.gAiDecision, Board.AI_DEC
        if mem.u8(D + DEC.PERFORMED) == 0 then return nil end
        local x, y = mem.u8(D + DEC.X), mem.u8(D + DEC.Y)
        standOn(e, x, y)
        return x, y
    end
    local function idleMove(e) return M.idleMove(api, mem, S, Board, followMove, e) end

    local CARRY = M.carried(Board)
    local function drop(t, r, x, y) M.drop(api, t, r, x, y) end

    -- The plan's Rescues and Drops, as the game writes them (bmunit.c UnitRescue,
    -- UnitDrop), inside an open sandbox: a carried unit off gBmMapUnit and hidden, so the AI
    -- never targets it (cp_battle.c skips US_RESCUED); its carrier US_RESCUING, so
    -- GetUnitSkill and GetUnitSpeed halve its stats in every forecast; a dropped one on its
    -- tile. `carry` is the planner's: [id] = { by = carrier } or { x, y } once dropped.
    -- `byId` is units() by id.
    local function stageCarry(byId, carry)
        for id, c in pairs(carry or {}) do
            local t = byId[id]
            local r = t and byId[c.by or mem.u8(t.addr + Board.UNIT_RESCUE)]
            if t and c.by and r then
                local tx, ty = mem.u8(t.addr + UNIT_X), mem.u8(t.addr + UNIT_Y)
                M.liftOff(api, tx, ty, t.id)
                api.write32(t.addr + UNIT_STATE, mem.u32(t.addr + UNIT_STATE) | CARRY)
                api.write32(r.addr + UNIT_STATE, mem.u32(r.addr + UNIT_STATE) | Board.US_RESCUING)
                api.write8(t.addr + Board.UNIT_RESCUE, r.id)
                api.write8(r.addr + Board.UNIT_RESCUE, t.id)
                api.write8(t.addr + UNIT_X, mem.u8(r.addr + UNIT_X))
                api.write8(t.addr + UNIT_Y, mem.u8(r.addr + UNIT_Y))
            elseif t and c.x then
                drop(t, r, c.x, c.y)
            end
        end
    end

    -- The HP the tile `terrain` heals the unit at `addr`, the game's own: its table's percent of
    -- GetUnitMaxHp. One owner for the board's read (s.terrainHeal) and the sandbox's (healFaction).
    local healPct = {}
    local function healAmount(call, terrain, addr)
        assert(S.GetTerrainHealAmount, "sight.terrainHeal: symbols.lua lacks GetTerrainHealAmount (run gen_symbols.py)")
        local pct = healPct[terrain]
        if pct == nil then
            pct = call(S.GetTerrainHealAmount, { terrain })   -- a ROM table: read once a terrain
            healPct[terrain] = pct
        end
        if pct == 0 then return 0 end
        return M.terrainHealPoints(pct, call(S.GetUnitMaxHp, { addr }))
    end

    -- The start of `faction`'s phase inside a sandbox: each of its units the game would heal (not
    -- Board.terrainHealSkips) gains its tile's heal, held to its max HP (Board.addHp), where it
    -- stands NOW (the second phase's units have moved). The game does this at the start of each
    -- faction's own phase (MakeTerrainHealTargetList(gPlaySt.faction)) before anyone acts, and our
    -- plan's HP on the reds (plan.reds) is the unhealed one, so every phase the planner judges
    -- starts from the same HP the game's own would (#709). Each unit's own writes are independent,
    -- so the order of `byId` does not matter.
    local function healFaction(call, byId, faction)
        for _, o in pairs(byId) do
            if o.faction == faction and not Board.terrainHealSkips({ state = mem.u32(o.addr + UNIT_STATE) }) then
                local hp = mem.u8(o.addr + UNIT_HP)
                if hp > 0 then
                    local terrain = grid(mem, S.gBmMapTerrain, mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y))
                    local heal = healAmount(call, terrain, o.addr)
                    if heal > 0 then
                        -- `decides`: only the reds, whose phase it is, read the heal flags again; a blue's or
                        -- green's heal changes no red's decision
                        wound(o.addr, Board.addHp(hp, heal, call(S.GetUnitMaxHp, { o.addr })),
                              faction == "red")
                    end
                end
            end
        end
    end

    -- The traps' tick (M.trapsDue) on every unit where it stands now: the game fires it after the
    -- reds' phase and the greens', before the player's phase begins, so after the greens'
    -- phase-start heal and before the player's (bm.c: the phase's start heals the active faction,
    -- then BmMain_UpdateTraps). It hits every faction (the unit map holds them all, M.trapStrike).
    -- A unit it kills is taken off as a kill is; a red's HP is written as a deciding side's
    -- (wound). In id order: a death sets its carried unit down (M.dieOff), so the order is the
    -- replay's too. A poisoned survivor's tick (M.trapBlows) is not played: the planner reads it.
    local function trapTick(byId, remove)
        local ids = {}
        for id in pairs(byId) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local o = byId[id]
            local x, y = mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y)
            local left = s.trapStrike(mem.u32(o.addr + UNIT_STATE), mem.u8(o.addr + UNIT_HP), x, y)
            if left then
                wound(o.addr, left, o.faction == "red")
                if left == 0 then remove(o, x, y) end
            end
        end
    end

    -- What the game does between two reds' phases, in its order (bm.c: a phase's start heals its
    -- own faction, the traps fire at the green phase's end): the greens' heal, the traps' tick,
    -- the player's heal.
    local function betweenReds(call, byId, remove)
        healFaction(call, byId, "green")
        trapTick(byId, remove)
        healFaction(call, byId, "blue")
    end

    -- the enemy phase against a staged plan, inside an open sandbox (enemyPhase, nextPhase):
    -- our units stood and their HP set, armed as the plan leaves them, the reds' HP and the
    -- uses their counters to our planned attacks spent, the gone off the map. `wearing.base` is
    -- the wear ledger (M.tally) the phase starts from: the plan's own wear on it. `live` (the
    -- playout judge's s.liveStage): the game's own phase start follows, and heals the reds itself.
    local function stagePhase(call, scratch, plan, live)
        local byId = {}
        for _, o in ipairs(units()) do byId[o.id] = o end
        for _, b in ipairs(plan.blues) do
            standOn(b.unit, b.x, b.y)
            api.write8(b.unit.addr + UNIT_HP, b.hp)
        end
        -- the plan's Trades (planner's tradesIn: { holder, taker, item, uses, back }): the bags
        -- as they leave them, so a thief steals from the bag a hand-off left (ADR 0483). One
        -- whose item is not where it names is a plan the game cannot play as judged (two Trades
        -- of one item): it raises, never priced on a bag the game will not have
        for _, t in ipairs(plan.trades or {}) do
            local h, k = byId[t.holder], byId[t.taker]
            local slot = h and k and M.slotOf(mem, Board, h.addr, t.item, t.uses)
            local back = slot and t.back and M.slotOf(mem, Board, k.addr, t.back.id, t.back.uses)
            if not (slot and (back or not t.back)) then
                error(("sight.lua: a plan's Trade of item %s from %s to %s cannot be staged")
                      :format(tostring(t.item), tostring(t.holder), tostring(t.taker)))
            end
            M.tradeItems(api, call, S, Board, h.addr, slot, k.addr, back)
        end
        -- the ghosts (#713) after our units: a cell the plan stands a player unit on holds none
        placeGhosts(units())
        -- each recruit the plan Talks over (plan.joined, a subset of plan.gone) is blue from
        -- here, as the game makes it (M.joinUs): on its tile, under its new blue id, which the
        -- reds may strike, and no heal or wait event of the reds' sees it red. Its red id stays
        -- in `gone` (takeGone below leaves it alone: it is off byId), so it never decides as an
        -- enemy. In id order, so two recruits take the free slots alike every run. Known limit:
        -- the game lets a recruit act on the turn it joins (the bot replans its move); the phase
        -- reads it where it stands, which can be worse than its best move.
        local joined, unjoined = M.joinTalked(api, call, S, byId, plan)
        -- the Phantoms the plan's Summons call (M.summonPhantoms): blue on their tiles, where the
        -- reds may strike them, as the game plays the command
        local summoned = M.summonPhantoms(api, call, S, byId, plan)
        -- the blue units the plan's acts load that a retry remembers (M.standLoads, #849): on
        -- their tiles, where the reds may strike them; one not stood is counted (`unloaded`)
        local loaded, unloaded = M.standLoads(api, byId, plan.loads)
        -- the waits the plan makes run the chapter's Misc events before the enemy phase: an AREA
        -- event that wakes an enemy (vanilla Ch16's Sage, #712) has done so by then
        seen.area = seen.area or { tiles = {}, scripts = {} }
        local _, area = M.areaWake(api, call, scratch, byId, plan.waits or {}, seen.area)
        -- after the join, which keeps her HP as it copies the struct: the plan's blows left her
        -- this HP (stageRedHp finds her under her blue id), and she is blue for the heal below
        M.stageRedHp(api, byId, joined, plan.reds)
        -- the reds' phase begins: a red-phase turn event's arrivals land first (ADR 0525), then a
        -- heal tile heals before any acts (a live stage's own start runs both)
        if not live then
            M.standArrivals(api, byId, (s.arrivalsDue()))
            healFaction(call, byId, "red")
        end
        local wearing = { base = M.stageWear(api, call, S, plan, byId, joined) }
        stageCarry(byId, plan.carry)
        -- a unit dies in the phase (a blow's kill, our counter's, a berserk strike's): a
        -- carrier first sets down whom it carries (M.dieOff)
        local function remove(e, x, y) M.dieOff(api, call, S, scratch, byId, e, x, y) end
        -- the plan's own gone units are only taken off: the list holds a recruit talked to (not
        -- dead; one that joined above is no longer in byId) as well as our kills, and no plan
        -- carry rides on an enemy (planner.lua fx.gone)
        local gone = M.takeGone(api, byId, plan.gone)
        -- the doors the plan opens and the walls it breaks (M.openMap): the enemies behind
        -- them reach through (vanilla Ch3: Colm opened (6,9) and the Brigand behind it killed
        -- him at 0%)
        M.openAll(api, call, S, plan.opened)
        -- each remembered arrival then takes its own move (#849, M.stepLoaded) on this staged
        -- board (the plan's kills gone, its doors open, its units blocking). Its reach and the
        -- danger count are read in a sandbox of their own: the maps they make are put back
        local picks = {}
        for i, l in ipairs(plan.loads or {}) do picks[i] = l.pick end
        M.stepLoaded(api, byId, loaded, function(u, x, y)
            return sandbox(function(call2)
                return { danger = dangerRead(call2), tiles = reachIn(call2, u, x, y) }
            end)
        end, picks)
        -- The berserk phase (#660): the player's berserked units (M.berserkers, `after` as its)
        -- on a phase start of their own (M.berserkPhaseStart) -> their ids, in the game's order.
        -- Its decisions refresh the maps under the player's faction, which rewrites a red unit's
        -- fog bits (bmmap.c RefreshUnitsOnBmMap) to what the plan's units see; the enemy order
        -- after reads them as the phase found them (`fogWas`, put back by order()), so `decides`
        -- sees what it sees with no berserked unit (sight's keepMaps: the seen read is before any
        -- refresh). The bits are kept per phase, every way of it alike.
        local fogWas
        local function berserkFirst(after)
            local ids = M.berserkers(mem, Board, byId, after)
            fogWas = nil
            if #ids == 0 then return ids end
            fogWas = M.keptFog(mem, Board, byId)
            M.berserkPhaseStart(api, call, S, byId)
            healStale = false   -- the start's own heal statuses read every HP
            return ids
        end
        local function order()
            M.putFog(api, Board, fogWas)
            return aiOrder(call, byId)
        end
        -- an enemy in the order that decides: not gone; seen (US_BIT9: hidden by fog), or
        -- remembered (knows(): an earlier attempt at this start showed it, ADR 0399), or a
        -- ghost on its last-seen tile (plays(), #713, ADR 0455); or our berserked unit
        -- (M.berserkers, never fogged); and alive: a berserk strike's likely kill can leave its
        -- target at 0 HP on the map
        local function decides(id)
            local e = byId[id]
            if not e or gone[id] or mem.u8(e.addr + UNIT_HP) == 0 then return false end
            return M.playsAsSeen(Board, mem.u32(e.addr + UNIT_STATE), s.plays(e)) and e
        end
        -- e strikes as it decided: stood on its tile, the target left at its likeliest HP, and
        -- the uses the exchange is expected to spend off both weapons (M.wear): a counter that
        -- spends the target's last use leaves it unarmed for the next enemy (#644). The ledger
        -- it adds to is the one the way's last strike (`done`'s) left, or the phase's base; the
        -- strike's own is kept beside it (`after`, weak: never on the strike, which is logged)
        local after = setmetatable({}, { __mode = "k" })
        -- the reds after position `k` of `list` worth a probe on the unit at `addr` left at `hp`
        -- (M.probeReds: those whose MOV and longest weapon reach it, a superset of their danger zone read
        -- with no search, that could take `hp` off it alone by the game's own forecast window
        -- (M.windowWorst), or together by its expected blows (M.windowMean)). The forecast is read once a
        -- phase for a red and a unit, in a sandbox of its own: the blow does not depend on the HP the
        -- target is left at.
        local blows = {}
        local function blowOn(o, target, addr)
            local key = o.id .. ">" .. target
            if blows[key] == nil then
                local worst, mean = 0, 0
                for _, w in ipairs(M.weapons(api, o, sandbox) or {}) do
                    local side = sandbox(function(call2, proc)
                        return forecast(call2, proc, { S.BattleGenerateSimulation,
                            { o.addr, addr, mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y), w.slot } })
                    end)
                    worst = math.max(worst, M.windowWorst(side))
                    mean = math.max(mean, M.windowMean(side))
                end
                blows[key] = { worst, mean }
            end
            return blows[key][1], blows[key][2]
        end
        local function killers(target, addr, hp, list, k)
            local reds = {}
            for j = (k or #(list or {})) + 1, #(list or {}) do
                local o = decides(list[j])
                if o and o.faction == "red" and o.items then   -- a stand-in has no bag read: no probe
                    reds[#reds + 1] = { id = o.id, x = mem.u8(o.addr + UNIT_X), y = mem.u8(o.addr + UNIT_Y),
                                        mov = movOf(o), reach = Board.itemsReach(o.items), unit = o }
                end
            end
            return M.probeReds(mem.u8(addr + UNIT_X), mem.u8(addr + UNIT_Y), hp, reds,
                               function(r) return blowOn(r.unit, target, addr) end)
        end
        local function strike(e, id, target, side, done, list, k)
            local addr = mem.u32(S.gUnitLookup + target * 4)
            local t = M.strikeAt(side, id, target, mem.u8(e.addr + UNIT_HP), mem.u8(addr + UNIT_HP),
                                 byId[target] and byId[target].level)
            local now = M.chain(done, t)
            standOn(e, side.tile.x, side.tile.y)
            -- how the board takes the target at another HP: a harder blow's way (M.hitSplit)
            t.hurt = M.hurter(wound, addr, byId[target] ~= nil and byId[target].faction == e.faction)
            -- a strike by the player's berserked unit (#660), marked for the planner: its
            -- striker is one of the player's, whose death to the counter is a loss
            t.berserk = e.faction == "blue" or nil
            -- The target is left at the likeliest HP it lives at (M.strikeLeft, #743, ADR 0463).
            -- An enemy's blow that may kill (M.deathSplit) also plays its death (t.kill) as a
            -- way of its own, or takes it off on the likelier side: the mean alone left a likely
            -- death on the map at 0 HP, and the enemies after it struck the corpse (fc743d19, 26
            -- of 748 decisions).
            local split = not t.berserk and M.deathSplit(t) or nil
            local left = M.strikeLeft(t, split)
            -- the blow it lives through, split by the hardest one (ADR 0526): on the alive side
            -- when the blow may kill, whole when not
            local living = split and split.alive or (not split and t or nil)
            local hit = living and M.hitSplit(living)
            if hit then
                -- only a red that acts later, reaches the unit and could kill it at that HP is
                -- worth a probe (ADR 0526); none, no way
                local kind
                hit.cands, kind = killers(target, addr, hit.hp, list, k)
                hit.pile = kind == "pile" or nil
                if #hit.cands == 0 then hit = nil end
            end
            if hit then living.harder = hit end
            if split then
                t.dies, t.deadT, t.aliveT = split.dies, split.dead, split.alive
                local o = byId[target]
                t.kill = function()
                    wound(addr, 0, o ~= nil and o.faction == e.faction)
                    if o then remove(o, mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y)) end
                end
            end
            -- the target's heal flag is stale when it is of the deciding side (the faction whose
            -- heal statuses the phase reads): a red struck by the player's berserked unit is not
            wound(addr, left, byId[target] ~= nil and byId[target].faction == e.faction)
            if M.berserkKills(t, left) and byId[target] then
                local o = byId[target]
                remove(o, mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y))
            end
            M.strikeLedger(api, call, S, after, wearing.base, done, t, side, e.addr, addr)
            -- each side's record ends its way's list in place of t: the same ledger after it
            if split then
                for _, r in ipairs({ split.dead, split.alive }) do
                    if r then after[r] = after[t] end
                end
            end
            if hit then
                after[hit.alt], after[hit.rest] = after[t], after[t]
            end
            return t, now, addr
        end
        -- the ledger the strikes `done` leave (the base when none)
        function wearing.after(done) return M.ledgerAfter(after, wearing.base, done) end
        -- e casts the status staff it decided (#674, M.staffAct): stood on its tile, the hit's
        -- chance read there (GetOffensiveStaffAccuracy reads the distance; bmusemind.c
        -- ExecStatusStaff rolls it once) -> the chance, and land(), which sets the status. The
        -- statuses a hit sets act through the game's own reads: a sleeping unit gives no counter
        -- (the simulation), and a berserked one moves in the berserk phase (M.berserkers)
        local function cast(e, act)
            standOn(e, act.tile.x, act.tile.y)
            local addr = mem.u32(S.gUnitLookup + act.target * 4)
            local q = call(S.GetOffensiveStaffAccuracy, { e.addr, addr }) / 100
            return q, function() M.setStatus(api, Board, addr, act.status) end
        end
        -- e steals as it decided (#711, M.stealAct, M.pilfer)
        local function pilfer(call, e, act)
            return M.pilfer(api, call, S, Board, standOn, e, act)
        end
        return byId, order, decides, strike, remove, gone, wearing, berserkFirst, cast, pilfer, area,
               joined, unjoined, summoned, loaded, unloaded
    end

    -- The phase over `list`, each enemy deciding in turn (M.phaseWays splits it where a counter
    -- may kill the striker) -> the likeliest outcome's strikes, with .outcomes and .unsplit.
    -- The berserk phase first (#660): `berserkFirst(after)` (stagePhase's) starts it and names
    -- the units it moves; each of its ways ends in the enemy phase `order()` lists on that way's
    -- board. `order` = stagePhase's, and `cast` (a status staff's, #674).
    local function playPhase(call, proc, byId, berserkFirst, after, order, decides, strike, remove,
                             mass0, cast, pilfer)
        -- each status staff the phase casts, once per caster and target, at its best hit's chance:
        -- the planner's read of what the cast leaves (Planner.statusLands, ADR 0544)
        local casts, cast1 = {}, {}
        local function ways(list, mass, tail, done0)
            return M.phaseWays(#list, function(k, done)
                local id = list[k]
                local e = decides(id)
                if not e then return nil end
                local target, side, act = aiDecide(call, proc, e, byId)
                return M.stepOf(act, target, {
                    -- a theft (#711): no strike and no chance, the board changes as it did; the
                    -- way's strikes list carries it (.thefts) for the planner's price
                    steal = function()
                        return { lands = 0 }, M.chain(done, nil, pilfer(call, e, act))
                    end,
                    -- a status staff (#674): no strike, its hit a way of its own
                    staff = function()
                        local q, land = cast(e, act)
                        local k = id .. ">" .. act.target
                        -- the likeliest way's hit: a way where it lands better stands for the cast
                        if not cast1[k] then
                            cast1[k] = { by = id, target = act.target, status = act.status, p = q }
                            casts[#casts + 1] = cast1[k]
                        else
                            cast1[k].p = math.max(cast1[k].p, q)
                        end
                        return { lands = q }, done, land
                    end,
                    strike = function()
                        local t, now = strike(e, id, target, side, done, list, k)
                        return t, now, function() remove(e, side.tile.x, side.tile.y) end
                    end,
                    none = function() idleMove(e) end,
                })
            end, sandbox, nil, mass, tail, done0)
        end
        local outcomes, unsplit, unprobed, probes
        local berserk = berserkFirst(after)
        if #berserk > 0 then
            local enemy, enemyUnprobed, enemyProbes = 0, 0, 0
            outcomes, unsplit, unprobed, probes = ways(berserk, mass0, function(done, mass)
                local o, u, p, n = ways(order(), mass, nil, done)
                enemy, enemyUnprobed, enemyProbes = enemy + u, enemyUnprobed + p, enemyProbes + n
                return o
            end)
            unsplit, unprobed = unsplit + enemy, unprobed + enemyUnprobed
            probes = probes + enemyProbes
        else
            outcomes, unsplit, unprobed, probes = ways(order(), mass0)
        end
        -- the list is the likeliest outcome's strikes; every outcome rides on it
        local top = outcomes[1]
        for _, o in ipairs(outcomes) do
            if o.p > top.p then top = o end
        end
        local out = M.phaseList(top, outcomes, unsplit, unprobed, probes)
        out.casts = casts
        return out
    end

    function s.enemyPhase(plan)
        return learningAs(true, function() return sandbox(ghostly(function(call, proc)
            local byId, order, decides, strike, remove, _, _, berserkFirst, cast, pilfer, area,
                  joined, unjoined, summoned, loaded, unloaded = stagePhase(call, proc, plan)
            local out = playPhase(call, proc, byId, berserkFirst, 0, order, decides, strike, remove,
                                  plan.mass, cast, pilfer)
            -- each remembered arrival the plan's acts load, by its index in plan.loads (#849)
            out.loaded, out.unloaded = loaded, unloaded
            -- each Phantom the plan's Summons stood (M.summonPhantoms), by its summoner's id:
            -- the id the strikes on it carry
            out.summoned = summoned
            -- what the plan's waits' events left unread (M.areaWake's stats), for the cost line
            out.areaPositional, out.areaTruncated = area.positional, area.truncated
            -- each Talked recruit's new blue id ({ [red id] = blue id }): its strikes' target
            out.joined, out.unjoined = joined, unjoined
            return out
        end)) end)
    end

    -- The playout judge (#764, ADR 0512): the memory a staged plan leaves, for the harness to play
    -- the game's own enemy phase on (INSPECT.playout). The plan is staged as enemyPhase stages it
    -- (stagePhase; the reds' heal is the real phase start's), then what the player cannot see
    -- leaves the board: every red that does not play (s.plays, as `decides` reads it) is taken
    -- off, so the real phase plays only the enemies a judged phase plays. The dice are seeded
    -- (InitRN(seed): other dice than the game's own, which the bot never reads) and the player
    -- phase is ended as the End command ends it (bmmenu.c CommandEffectEndPlayerPhase). All of
    -- it happens in a sandbox, whose load puts the game back; what it changed is read off the RAM
    -- first. `before` is M.ram(api.cpu, S) of the live game, read before the sandbox.
    -- -> M.ramDiff's runs: the writes that turn the live game into the staged one.
    -- the game as it really stands while this sight's sandboxes are open (M.realState), or nil
    function s.realState() return M.realState(api.cpu) end
    -- the work RAM as it stands now (M.ram): a live stage's `before`
    function s.ram() return M.ram(api.cpu, S) end
    function s.liveStage(plan, seed, before)
        assert(S.InitRN and S.EndPlayerPhaseSideWindows and S.Proc_EndEach and S.gProcScr_PlayerPhase,
               "sight.liveStage: symbols.lua lacks the playout's calls (run gen_symbols.py)")
        return learningAs(true, function() return sandbox(ghostly(function(call, proc)
            stagePhase(call, proc, plan, true)
            for _, o in ipairs(units()) do
                local st = mem.u32(o.addr + UNIT_STATE)
                if o.faction == "red" and (st & US_HIDDEN) == 0 and mem.u8(o.addr + UNIT_HP) > 0
                        and not M.playsAsSeen(Board, st, s.plays(o)) then
                    M.takeOff(api, o, mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y))
                end
            end
            call(S.InitRN, { seed })
            call(S.EndPlayerPhaseSideWindows, {})
            call(S.Proc_EndEach, { S.gProcScr_PlayerPhase })
            return M.ramDiff(before, M.ram(api.cpu, S))
        end)) end)
    end

    -- The army's reply between the lookahead's two enemy phases (#510 comment 6906859807): the
    -- turn our units would play there, read cheaply, in place of the hold. The hold read 71.5%
    -- death where 3.0% died: the army kills and blocks between the phases. First every kill
    -- our units can make at even odds or better (M.replyKills), taken as made, as nextPhase
    -- takes a striker our counter kills at even odds: its miss is not read (#510 PR 637 review:
    -- whether a kill the reply made left a death unread is checked on the runs, not assumed).
    -- The kill's chance is read once a weapon distance (the target's tile sets the blow), and
    -- every free tile at that distance offers it; the counter the killer takes is read again on
    -- the tile it is given, its weapon equipped as the attack would, and it is left at the
    -- likeliest HP it lives at (M.likeliestLeft; 1 when none, as nextPhase keeps a striker), the
    -- loss reported as `lost`.
    -- Then each unit that killed nothing steps to the free tile in its reach that the fewest
    -- enemies left reach (M.safest), the most threatened first. Greens are the AI's and hold.
    -- Inside nextPhase's sandbox, after its first phase; `remove` is stagePhase's. The faction
    -- written for the danger read is put back, so the turn after reads the phase as the hold's.
    -- A killer's weapon loses the uses its kill is expected to spend (#644 review), on
    -- `wearing.base`, stagePhase's ledger, which the second phase then starts from.
    -- A unit of `safe` (ids -> true: the wear's worn units, ADR 0496) makes no kill and steps
    -- as one that killed nothing: the bot's own turn retreats a unit its cap reads in danger, and
    -- a kill there read 13.6 deaths where 2 came (Ch21 x 4 starts, run wl1).
    -- -> { kills = { { unit, enemy, x, y, p, lost } }, steps = { { unit, x, y } } }
    local function armyReply(call, proc, byId, remove, wearing, safe)
        local ours, reds = {}, {}
        for _, o in pairs(byId) do
            local st = mem.u32(o.addr + UNIT_STATE)
            if (st & US_HIDDEN) == 0 and mem.u8(o.addr + UNIT_HP) > 0 then
                if o.faction == "blue" then
                    -- one asleep or berserked once the player phase's start ticks it (#674: the
                    -- enemy's staff) is the player's to move no more: it stands (bot.lua's
                    -- `held`, Board.statusHeld)
                    if not M.heldAtReply(mem, Board, o) then ours[#ours + 1] = o end
                elseif o.faction == "red" and M.playsAsSeen(Board, st, s.plays(o)) then
                    reds[#reds + 1] = o
                end
            end
        end
        local function byUnit(a, b) return a.id < b.id end
        table.sort(ours, byUnit)
        table.sort(reds, byUnit)
        local function at(o) return mem.u8(o.addr + UNIT_X), mem.u8(o.addr + UNIT_Y) end
        local function reach(u)
            local ux, uy = at(u)
            return reachIn(call, u, ux, uy)
        end
        local function strike(u, e, t, slot)
            return exchange(call, proc, { S.BattleGenerateSimulation,
                { u.addr, e.addr, t.x, t.y, slot } }, "actor")
        end
        local options = {}
        for _, u in ipairs(ours) do
            local weapons, tiles, uhp = s.weapons(u) or {}, reach(u), mem.u8(u.addr + UNIT_HP)
            -- a red the first phase left in fog (US_BIT9, as its refresh set it) that plays
            -- (remembered, a ghost, or in sight at the board read: s.plays) is a target only from
            -- a tile the striker sees it from (M.replyStrikable). The bit is the first phase's
            -- refresh: a reply kill that moves a striker does not re-light the fog for the next
            local view = call(S.GetUnitFogViewRange, { u.addr })
            for _, e in ipairs((safe or {})[u.id] and {} or reds) do
                local ex, ey = at(e)
                local ehp, read = mem.u8(e.addr + UNIT_HP), {}
                local fogged = not M.playsAsSeen(Board, mem.u32(e.addr + UNIT_STATE), false)
                for _, t in ipairs(tiles) do
                    local d = math.abs(t.x - ex) + math.abs(t.y - ey)
                    if not M.replyStrikable(fogged, d, view) then
                        read[d] = false
                    elseif read[d] == nil then
                        local wp = Board.weaponFor(weapons, t.x, t.y, ex, ey)
                        read[d] = wp and { slot = wp.slot,
                                           p = M.attackOf(strike(u, e, t, wp.slot), ehp, uhp).kill }
                                  or false
                    end
                    if read[d] then
                        options[#options + 1] = { unit = u.id, enemy = e.id, tile = t,
                                                  p = read[d].p, slot = read[d].slot }
                    end
                end
            end
        end
        local out, acted = { kills = {}, steps = {} }, {}
        for _, k in ipairs(M.replyKills(options)) do
            local u, e = byId[k.unit], byId[k.enemy]
            local hp = mem.u8(u.addr + UNIT_HP)
            local kill = strike(u, e, k.tile, k.slot)
            remove(e, at(e))
            standOn(u, k.tile.x, k.tile.y)
            wearing.base = M.replyArm(api, call, S, wearing.base, u, k, kill)
            local left = M.likeliestLeft({ kill.back }, hp) or 1
            wound(u.addr, left, false)
            acted[u.id] = true
            out.kills[#out.kills + 1] = { unit = k.unit, enemy = k.enemy, x = k.tile.x,
                                          y = k.tile.y, p = k.p, lost = hp - left }
        end
        -- the threat left, read on our phase (GenerateDangerZoneRange reads the non-active
        -- side's) with the fog as the first phase left it; the gone stand under a roof for it
        M.refresh(api, call, S, byId)
        local faction = mem.u8(S.gPlaySt + PLAY_FACTION)
        api.write8(S.gPlaySt + PLAY_FACTION, M.PHASES[1])
        local danger = dangerGrid(call, function(_, st) return (st & US_HIDDEN) ~= 0 end)
        api.write8(S.gPlaySt + PLAY_FACTION, faction)
        local function threat(x, y) return danger[y] and danger[y][x] or 0 end
        local rest, onTile = {}, {}
        for _, u in ipairs(ours) do
            if not acted[u.id] then
                rest[#rest + 1] = u
                onTile[u.id] = threat(at(u))
            end
        end
        table.sort(rest, function(a, b)
            if onTile[a.id] ~= onTile[b.id] then return onTile[a.id] > onTile[b.id] end
            return a.id < b.id
        end)
        for _, u in ipairs(rest) do
            local ux, uy = at(u)
            local t = M.safest(reach(u), threat, { x = ux, y = uy })
            if t and (t.x ~= ux or t.y ~= uy) then
                standOn(u, t.x, t.y)
                out.steps[#out.steps + 1] = { unit = u.id, x = t.x, y = t.y }
            end
        end
        return out
    end

    -- The enemy phase AFTER the next one (#510 step 9's lookahead, FR-017), our units holding
    -- between (the R-8 spike's intervening player turn) unless `reply` asks armyReply's turn
    -- there (below). plan as enemyPhase's. The
    -- next phase is played along its expected way, unbranched: each enemy goes where its own
    -- decision takes it (a strike's tile, or the move it decides without striking), a strike
    -- leaves its target at its likeliest HP, a player unit it likely kills is off the map, and a
    -- striker our counter kills at even odds or better is gone. The turn then advances and the
    -- second phase is played as enemyPhase plays one, every way a counter may kill. Only what the
    -- player sees decides, in both: an enemy hidden by fog does not act unless a retry remembers it
    -- (knows(), ADR 0399) or this attempt saw it (a ghost, played from its last-seen tile:
    -- plays(), ADR 0455). The chapter's scripted arrivals land where the game's phases land them
    -- (s.arrivalsDue, ADR 0525; none in a fog chapter, whose fog read prices them).
    -- -> as enemyPhase, plus .hp = { [blue or green unit id] = its HP when the second phase
    -- begins, 0 when the first left it dead }
    -- and .moved = the units the first phase moved (enemies, and the player's berserked units,
    -- #660), { { id, x, y, gone } } (gone: it escaped from that tile, M.idleMove), .fell = the ids of the
    -- strikers our counters removed in it (a Rout's count, Planner.secondRead).
    -- `reply` (#510 comment 6906859807, ADR 0389's amendment of 2026-11-17): our units play
    -- armyReply's turn between the two phases in place of the hold; .reply = what they played.
    -- The planner asks it on every second phase but PT_REPLY=hold's.
    function s.nextPhase(plan, reply, safe)
        return learningAs(false, function() return sandbox(ghostly(function(call, proc)
            local byId, order, decides, strike, remove, _, wearing, berserkFirst, cast, pilfer, area,
                  joined, unjoined, _, loaded, unloaded = stagePhase(call, proc, plan)
            -- the arrivals that land before the second phase (ADR 0525), read before the turn
            -- advances: a green-phase event of this turn and a blue-phase one of the next land
            -- before the army's reply, a red-phase one of the next at the second phase's start
            local beforeReply, atSecond = M.landsBeforeReply(select(2, s.arrivalsDue()))
            local moved, fell = {}, {}
            -- the first phase's strikes in order, our berserked units' first (playPhase): each
            -- wears on what the last left (M.tally)
            local first = {}
            local function decideAll(ids)
                for _, id in ipairs(ids) do
                    local e = decides(id)
                    if e then
                        local target, side, act = aiDecide(call, proc, e, byId)
                        M.stepOf(act, target, {
                            -- a theft (#711): the board changes as it did (the first phase's
                            -- thefts are priced in enemyPhase; the lookahead reads its board)
                            steal = function()
                                pilfer(call, e, act)
                                moved[#moved + 1] = { id = id, x = act.tile.x, y = act.tile.y }
                            end,
                            -- a status staff (#674): it lands on the expected way when its hit
                            -- is even odds or better, as a counter kill is taken
                            staff = function()
                                local q, land = cast(e, act)
                                if Board.castLands(q) then land() end
                                moved[#moved + 1] = { id = id, x = act.tile.x, y = act.tile.y }
                            end,
                            strike = function()
                                local t, now, addr = strike(e, id, target, side, first)
                                first = now
                                moved[#moved + 1] = { id = id, x = side.tile.x, y = side.tile.y }
                                -- the expected way: a blow that kills at even odds or better takes
                                -- its target off, as a counter kill takes the striker (#743: the
                                -- unit is left at the HP it keeps alive, never 0; a berserk
                                -- strike's kill: strike() took it off already)
                                if t.kill and t.dies >= 0.5 then t.kill() end
                                if t.felled >= 0.5 then
                                    remove(e, side.tile.x, side.tile.y)
                                    -- a Rout's count: the player's berserked unit is none of it
                                    if not t.berserk then fell[#fell + 1] = id end
                                else
                                    -- it lives: at the likeliest HP our counter leaves it, as a
                                    -- strike leaves its target
                                    local hp = M.likeliestLeft({ t.counterDist }, t.strikerHp)
                                    wound(e.addr, hp or 1, true)
                                end
                            end,
                            none = function()
                                local x, y, escaped = idleMove(e)
                                if x then
                                    moved[#moved + 1] = { id = id, x = x, y = y, gone = escaped or nil }
                                end
                            end,
                        })
                    end
                end
            end
            decideAll(berserkFirst(0))
            decideAll(order())
            -- the second phase wears on what the first and the reply left
            wearing.base = wearing.after(first)
            M.standArrivals(api, byId, beforeReply)
            -- the greens' phase and then the player's begin between the two reds' phases: a heal
            -- tile heals each of those units as it does the reds, before the army's reply moves
            -- (and `hp` below); the traps fire between the two, after the greens' phase
            betweenReds(call, byId, remove)
            local played = reply and armyReply(call, proc, byId, remove, wearing, safe) or nil
            -- player units and the greens: a green whose death ends the game is protected too
            local hp = {}
            for id, o in pairs(byId) do
                if o.faction ~= "red" then
                    local hidden = (mem.u32(o.addr + UNIT_STATE) & US_HIDDEN) ~= 0
                    hp[id] = hidden and 0 or mem.u8(o.addr + UNIT_HP)
                end
            end
            api.write16(S.gPlaySt + PLAY_TURN, mem.u16(S.gPlaySt + PLAY_TURN) + 1)
            -- the fog as the first phase leaves it (RefreshUnitsOnBmMap sets US_BIT9 there): an
            -- enemy that walked out of it is seen; one that walked into it still decides if it
            -- plays (s.plays: remembered, a ghost, or in sight at the board read, ADR 0507), and
            -- otherwise not
            M.refresh(api, call, S, byId)
            -- the second reds' phase begins (after the army's reply, as the game's): its own
            -- turn event's arrivals land, then the heal
            M.standArrivals(api, byId, atSecond)
            healFaction(call, byId, "red")
            -- our berserked units again, those the next player phase's start leaves berserked
            local out = playPhase(call, proc, byId, berserkFirst, 1, order, decides, strike,
                                  remove, nil, cast, pilfer)
            out.hp, out.moved, out.reply, out.fell = hp, moved, played, fell
            -- as enemyPhase's: a joined recruit's .hp is under its blue id, a loaded arrival's
            -- under its own
            out.joined, out.unjoined, out.loaded, out.unloaded = joined, unjoined, loaded, unloaded
            out.areaPositional, out.areaTruncated = area.positional, area.truncated
            return out
        end)) end)
    end

    -- When each village or chest still open (explorable()) closes: the first enemy phase,
    -- numbered from this turn's as 1, after which an enemy has looted it, nil = not within `k`
    -- (default M.CLOSE_HORIZON).
    -- The field's looters (a red unit whose own AI scripts loot, M.loots on its ai1 and ai2) and
    -- the units the caller watches (below) play k enemy phases forward with the game's own AI
    -- (aiDecide, as enemyPhase plays one), in the game's turn order, every other unit held where
    -- it stands and the player's hidden from the AI (the question is when a tile falls
    -- undefended): a looter's decision is AI_ACTION_PILLAGE on the tile, and it is stood where
    -- it decided to go. Only those decide: replaying every enemy for 8 phases on every decision
    -- tripled a Ch5 attempt's AI calls (3,787 -> 11,086). Read again only when a looter, a watched
    -- unit, a player unit or an open tile changed. A wave not
    -- loaded yet (waves = { { turn, units = { { class, x, y, ai1, ai2, items = {ids} } } } },
    -- the guide's reinforcements resolved) loots when an AI script of its does (M.loots), chests too
    -- when it can open one (M.opensChests): from its spawn tile, on its class's costs, as soon
    -- as its moves reach the tile (M.waveCloses). Read once per board.
    -- A unit the caller watches (`watch` = { [unit id] = true }: Goals.closings names the field's
    -- recruits) is played the same way, and when the game's AI decides to escape with it
    -- (AI_ACTION_ESCAPE: AiTryMoveTowardsEscape, set only when the escape point is within its
    -- move, and AiEscapeAction then clears the unit) the answer holds "unit:<id>" -> that enemy
    -- phase: the phase the game removes it, so a Talk to it after that is no Talk (#699). The
    -- second answer is { [unit id] = { [enemy phase] = {x, y} } }, where each watched unit stands
    -- after each phase before it is gone (M.carryPaths: the escape phase is left out, so a path
    -- is as long as its deadline less one). A watched unit that never left its tile with our
    -- units hidden is played again with them visible (M.secondLook, #724): the game's AI then
    -- moves it toward the units it can see. Our units are taken to stand still for all k
    -- phases, and only a unit that stayed put is read again. A scripted removal (a turn event's
    -- DISA or KILL) is not played here: s.scriptedUnits reads it off the script's bytes and
    -- Goals.closings folds it in (#724). All are estimates, as the chest closings are: a
    -- recruit's moves and its escape phase are the ones he makes with our units hidden (or, for
    -- the second look, where they stand now); the planner uses them as the deadline it is.
    -- The third answer is { ["x,y"] = the field looter's unit id } for each tile a looter on the
    -- field takes (a wave's tile has none): a plan that kills it keeps the tile (planner's
    -- chanceOf, ADR 0483).
    -- closings() by what it reads: the turn, k, the waves, each looter or watched unit, and
    -- each player unit, as they stand (one an act kills, moves or hurts is a new read). newPhase()
    -- runs before every decision.
    local closingsAt = {}
    function s.closings(k, waves, watch)
        k = k or M.CLOSE_HORIZON
        local turn0 = mem.u16(S.gPlaySt + PLAY_TURN)
        local open, all = {}, units()
        for _, t in ipairs(s.explorable()) do open[t.x .. "," .. t.y] = t end
        local looter, looters, blockers = {}, {}, {}
        for _, o in ipairs(all) do
            if o.faction == "red" and o.onField and ((watch or {})[o.id]
                    or M.loots(mem, S.gpAi1Table, mem.u8(o.addr + UNIT_AI1))
                    or M.loots(mem, S.gpAi2Table, mem.u8(o.addr + UNIT_AI2))) then
                looter[o.id] = true
                looters[#looters + 1] = o
            elseif o.faction ~= "red" and o.onField then
                blockers[#blockers + 1] = o
            end
        end
        local ck = M.closingsKey(turn0, k, waves, looters, open, blockers, s.mapKey(), watch)
        if closingsAt[ck] then return closingsAt[ck].out, closingsAt[ck].paths, closingsAt[ck].by end
        -- a Rogue's chest fills his bag (M.playPick): each chest's item read now, in its own
        -- sandbox, so the replay's reads are the memo's and never borrow the AI's scratch
        for _, c in ipairs(commands) do
            if c.cmd == M.TILE_COMMAND_CHEST then s.chestItem(c.x, c.y) end
        end
        local out, paths, by = {}, {}, {}
        -- `id`: the field's looter that takes the tile (by[key]); a wave's has none
        local function close(x, y, phase, id)
            local key = x .. "," .. y
            if open[key] and (not out[key] or phase < out[key]) then out[key], by[key] = phase, id end
        end
        sandbox(function(call, proc)
            local byId = {}
            for _, o in ipairs(all) do byId[o.id] = o end
            local D, DEC = S.gAiDecision, Board.AI_DEC
            -- The enemy phases played, from the board as the sandbox it runs in found it: the units
            -- of `who` decide in the game's own order, `at` = each watched one's latest tile (a
            -- path of it is written to `into`), an escape is gone (`gone`, and out["unit:<id>"]),
            -- `onPillage(x, y, phase, id)` is asked of a looter's pillage, and `tileOnly` skips the
            -- battle simulation a decision to attack would run (only the tile it moves to is read).
            local function replay(who, at, into, gone, onPillage, tileOnly)
                for phase = 1, next(who) and k or 0 do
                    api.write16(S.gPlaySt + PLAY_TURN, turn0 + phase - 1)
                    for _, id in ipairs(aiOrder(call, all)) do
                        local e = who[id] and byId[id]
                        if e and M.playsAsSeen(Board, mem.u32(e.addr + UNIT_STATE), s.knows(e)) then
                            aiDecide(call, proc, e, all, nil, nil, tileOnly)
                            local x, y, escaped = idleMove(e)
                            -- a thief's Lockpick on a chest (ADR 0486), closed on the chest the
                            -- decision names. The second look passes no onPillage: it reads
                            -- paths only, and closes neither this nor a village pillage
                            local picked = onPillage and M.lockpickAct(mem, Board, D, e.addr, open)
                            if x then
                                if at[id] then at[id] = { x = x, y = y } end
                                if escaped then
                                    -- gone this phase (idleMove took it off): it plays no more
                                    out["unit:" .. id] = out["unit:" .. id] or phase
                                    who[id], gone[id] = nil, true
                                elseif onPillage and mem.u8(D + DEC.ACTION) == Board.AI_ACTION_PILLAGE then
                                    onPillage(x, y, phase, id)
                                elseif picked then
                                    onPillage(picked.x, picked.y, phase, id)
                                else
                                    -- a Rogue's door or chest opens (both looks: a shut door
                                    -- held Rennac still); a chest it takes closes in the first
                                    -- (playPick has emptied it: no sackedTerrain over it)
                                    -- the items closings read before its sandbox (a chest it
                                    -- did not list is no full chest, so puts nothing in)
                                    local px, py, chest = M.playPick(api, call, S, Board, e,
                                        function(cx, cy) return s.chestItem(cx, cy, true) end)
                                    if chest and onPillage then close(px, py, phase, id) end
                                end
                            end
                        end
                    end
                    M.carryPaths(into, at, phase, gone)
                end
            end
            -- each watched unit's tile now (path[0] is the goal's own), and those that escaped
            local at, gone = {}, {}
            for id in pairs(watch or {}) do
                local e = looter[id] and byId[id]
                if e then at[id] = { x = e.x, y = e.y } end
            end
            -- The first look, in a sandbox of its own (rolled back when it returns: the second
            -- look starts from the board as it stood, its AI words, tiles, terrain and fog bits).
            -- The question is when a tile falls if no player unit defends it: our units are
            -- hidden from the AI (they still block, as onlyTarget leaves them), or a looter
            -- beside one attacks it every phase of the replay and never loots (vanilla Ch2:
            -- (1,12) read "closes on turn 5" until our units came near, then nothing, and fell).
            -- The phase start skips a hidden unit too (SetupUnitInventoryAIFlags), so the
            -- replay's gAiState.bestBlueMov is 0: no tile is kept from a looter for a faster
            -- player unit (cp_utility.c AiTryMoveTowards), the same question asked. Read off
            -- the decomp; its effect on a closing turn is not measured. A wave's reach follows
            -- in it: its class's costs, on a stand-in unit struct (any on the board).
            sandbox(function()
                for _, o in ipairs(all) do
                    if o.faction ~= "red" and o.onField then M.hideUnit(api, o) end
                end
                replay(looter, at, paths, gone, function(x, y, phase, id)
                    close(x, y, phase, id)
                    -- the tile is taken: AiPillageAction opens a chest (it empties) or runs the
                    -- village's tile change, which the replay does not play; a terrain off the AI's
                    -- loot lists (cp_utility.c gTerrainList_Lootable*) keeps it from being chosen
                    -- again, so the looter goes on to its next target
                    api.write8(cell(mem, S.gBmMapTerrain, x, y), M.sackedTerrain(open[x .. "," .. y]))
                end)
                local stand = all[1]
                for _, wv in ipairs(waves or {}) do
                    if wv.turn > turn0 and stand then
                        for _, wu in ipairs(wv.units) do
                            local cls = call(S.GetClassData, { wu.class })
                            local items = {}
                            for _, id in ipairs(wu.items or {}) do items[#items + 1] = { id = id } end
                            local villages = M.loots(mem, S.gpAi1Table, wu.ai1)
                                or M.loots(mem, S.gpAi2Table, wu.ai2)
                            local chests = villages
                                and M.opensChests(items, mem.u32(cls + CLASS_ATTRIBUTES), Board.ITEM_COUNT)
                            for _, t in pairs(open) do
                                -- a House is never looted (AiLocationIsPillageTarget: no House)
                                if (t.kind == "visit" and villages and not t.house)
                                        or (t.kind == "chest" and chests) then
                                    local cost = costGrid(stand, t, cls)[wu.y][wu.x]
                                    local turns = cost and math.ceil(cost / mem.s8(cls + CLASS_MOV))
                                    local at = M.waveCloses(wv.turn, turn0, turns)
                                    if at then close(t.x, t.y, at) end
                                end
                            end
                        end
                    end
                end
            end)
            -- The second look (#724): a watched unit that never left its tile with our units
            -- hidden is played again, in a sandbox of its own from the board as it stood, our
            -- units visible and standing where they do for all k phases (an estimate: they will
            -- move), so the game's AI decides where it goes, toward the units it can see. Only a
            -- unit that stayed put is read again: every other path is as it was.
            local starts = {}
            for id in pairs(watch or {}) do
                local e = byId[id]
                if e and at[id] then starts[id] = { x = e.x, y = e.y } end
            end
            M.secondLook(paths, starts, gone, function(again)
                return sandbox(function()
                    local there, second, escaped = {}, {}, {}
                    for id in pairs(again) do there[id] = { x = starts[id].x, y = starts[id].y } end
                    local goneAgain = {}
                    replay(again, there, second, goneAgain, nil, true)
                    for id in pairs(goneAgain) do escaped[id] = true end
                    return second, escaped
                end)
            end)
        end)
        closingsAt[ck] = { out = out, paths = paths, by = by }
        return out, paths, by
    end

    function s.terrain(x, y) return grid(mem, S.gBmMapTerrain, x, y) end
    -- The red units the game counts for a Rout (CountRedUnits, bmunit.c): every valid red not
    -- dead -- carried, hidden and fogged ones too. Read once per board.
    function s.redCount()
        if seen.redCount == nil then
            seen.redCount = sandbox(function(call) return call(S.CountRedUnits, {}) end)
        end
        return seen.redCount
    end
    -- Whether a unit of class `classId` steals (CA_STEAL), for an arrival memory knows of and the
    -- board does not hold yet (Bot's releasesOf): the class's attributes (GetClassData). A unit on
    -- the field adds its character's (attrsOf); no vanilla character carries CA_STEAL
    -- (data_characters.c) and the injector writes only CA_FEMALE there (inject/stats.py), so the
    -- class is the whole read. Memoised for the chapter: class data is ROM.
    local stealsOf = {}
    function s.steals(classId)
        if stealsOf[classId] == nil then
            stealsOf[classId] = sandbox(function(call)
                local cls = call(S.GetClassData, { classId })
                return cls ~= 0 and (mem.u32(cls + CLASS_ATTRIBUTES) & M.CA_STEAL) ~= 0
            end)
        end
        return stealsOf[classId]
    end
    -- Whether the chapter has fog (gPlaySt.chapterVisionRange > 0): botrun's gate for reading
    -- the arrivals (s.arrivalUnits) before any plan's sandbox opens.
    function s.fogChapter() return mem.u8(S.gPlaySt + PLAY_VISION) > 0 end
    function s.unseen()
        local out = {}
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                if not M.seenTile(mem, S, x, y) then out[#out + 1] = { x = x, y = y } end
            end
        end
        return out
    end
    -- the unseen tiles as a set { ["x,y"] = true }, nil when the chapter has no fog
    -- (Board.tileSet; botrun's explore log asks it each player phase)
    function s.unseenSet()
        if not s.fogChapter() then return nil end
        return Board.tileSet(s.unseen())
    end

    function s.opens(u, terrain)
        return mine("opens" .. terrain, u, function() return sandbox(function(call)
            return M.opensAt(call, S, u.addr, terrain)
        end) end) or false
    end

    -- Whether `u` holding `item` would open `terrain` (M.keyItemOpens): the game's check reads
    -- UNIT_CATTRIBUTES, the character's and the class's (a thief's lockpick), and the item, so
    -- it is kept by all three.
    local wouldOpen = {}
    local function opensWith(u, item, terrain)
        local k = u.charId .. ":" .. u.classId .. ":" .. item .. ":" .. terrain
        if wouldOpen[k] == nil then
            wouldOpen[k] = sandbox(function(call)
                return M.keyItemOpens({ read16 = mem.u16, write16 = api.write16 }, call, S,
                                      Board, u.addr, item | (1 << 8), terrain)
            end)
        end
        return wouldOpen[k]
    end
    function s.keySources(u, terrain)
        local out = {}
        for _, e in ipairs(units()) do
            local last = e.items and e.items[#e.items]
            if last and s.seenRed(e) and (e.state or 0) & Board.US_DROP_ITEM ~= 0
                and opensWith(u, last.id, terrain) then
                out[#out + 1] = e
            end
        end
        return out
    end

    -- the convoy's key for `terrain` (a door's by default; a chest's for the chest goals, #699)
    function s.convoyKey(u, terrain)
        terrain = terrain or M.TERRAIN_DOOR
        return M.convoyKey(Board, u, function(id) return opensWith(u, id, terrain) end)
    end

    -- The first item of teammate `m`'s bag that would open `terrain` for `u` (opensWith: the
    -- game's own key check, as `u`), { id, uses, slot (0-based) }, or nil: what a Trade between
    -- the two would hand `u` for that lock (a thief's Lockpick opens nothing for a non-thief).
    function s.bagKey(u, m, terrain)
        for k, it in ipairs(m.items or {}) do
            if opensWith(u, it.id, terrain) then return { id = it.id, uses = it.uses, slot = k - 1 } end
        end
        return nil
    end

    -- Whether `item` (an id) opens a lock of `kind` ("doors" | "chests", M.LOCK_TERRAIN's keys;
    -- nil for either) for `u` (opensWith: the game's own key check, as `u`). A Trade's hand-off
    -- reads it on both ends: a Lockpick opens nothing for a non-thief (ADR 0485). opensWith
    -- owns the check; this only names the lock kinds (holdsKey and locked ask a unit's own bag).
    function s.keyOpens(u, item, kind)
        for k, terrain in pairs(M.LOCK_TERRAIN) do
            if (kind == nil or kind == k) and opensWith(u, item, terrain) then return true end
        end
        return false
    end

    -- What Bot.fullBag weighs of `u`'s bag and of the item `new` ({ id, uses }) handed to it:
    -- { held = { facts }, new = facts }, the game's facts (outer.itemFacts, the harness's
    -- INSPECT.unitItemFacts), or nil with no such read. A Trade into a full bag gives back
    -- what the game's full-bag chooser would send (Bot.giveBack).
    function s.bagFacts(u, new)
        if not outer.itemFacts then return nil end
        return sandbox(function(call)
            local out = { held = {} }
            for _, it in ipairs(u.items or {}) do out.held[#out.held + 1] = outer.itemFacts(call, u.addr, it) end
            out.new = outer.itemFacts(call, u.addr, new)
            return out
        end)
    end

    -- (like opensDoor: the bot asks the one lock, not the terrain)
    function s.opensChest(u) return s.opens(u, M.LOCK_TERRAIN.chests) end
    function s.isChestLock(terrain) return terrain == M.LOCK_TERRAIN.chests end

    function s.locked(u, x, y)
        local t = s.terrain(x, y)
        if (t == M.LOCK_TERRAIN.doors or t == M.LOCK_TERRAIN.chests) and not s.opens(u, t) then
            return t
        end
        return nil
    end

    function s.opensDoor(u) return s.opens(u, M.LOCK_TERRAIN.doors) end
    function s.holdsKey(u) return s.opensDoor(u) or s.opensChest(u) end

    function s.canTalk(u, t)
        return sandbox(function(call)
            return call(S.CheckForCharacterEvents, { u.charId, t.charId }) & 0xFF ~= 0
        end)
    end

    -- The gold `u`'s Talk to `t` hires `t` for (M.talkPrice of its script), 0 for a free one or
    -- none: the game's Talk check knows no gold, its paid script refuses a hire the party cannot
    -- pay (#766). Every entry of the chapter's table is read, available now or not (a talk's
    -- script is its own whatever its flag), once per Sight; a pair named by more than one entry
    -- is priced at the dearest.
    local allTalks, prices = nil, {}
    function s.talkPrice(u, t)
        local k = u.charId .. ">" .. t.charId
        if prices[k] == nil then
            allTalks = allTalks or M.talks(api, sandbox, true)
            prices[k] = M.pairPrice(mem, allTalks, S.EventScr_9EEB00, u.charId, t.charId)
        end
        return prices[k]
    end
    -- the party's gold as the paid-recruit script's CHECK_MONEY reads it (M.spendableGold), on
    -- this Sight's own sandbox: the bot asks it inside a sight.batch, where a call on another
    -- machine (harness.lua's INSPECT.gameCalls) did not return (#770's review fix, `r766h`)
    function s.gold()
        return sandbox(function(call) return M.spendableGold(call, S) end)
    end

    local function asActive(u, x, y) M.asActive(api, u, x, y) end

    -- A razed village keeps its Visit command (GetAvailableTileEventCommand), but the Visit
    -- menu is shown to no one there (VisitCommandUsability reads the tile): ch02's (12,3) on
    -- turn 8. Silence greys it out and leaves it shown, so it stays open.
    local function visitShown(x, y)
        for _, u in ipairs(units()) do
            if u.faction == "blue" and u.onField and sandbox(function(call)
                asActive(u, x, y)
                return call(S.VisitCommandUsability, { 0, 0 }) ~= M.MENU_NOTSHOWN
            end) then return true end
        end
        return false
    end

    -- The location entry at (x, y) (SearchAvailableEvent over the chapter's locationBasedEvents,
    -- as GetAvailableTileEventCommand finds it) filled into `info`, a sandbox's scratch; ->
    -- whether one is there
    local function locationAt(call, info, x, y)
        eventSearch(api, call, info, CHAPTER_LOCATIONS)
        api.write8(info + EVENT_X, x)
        api.write8(info + EVENT_Y, y)
        return call(S.SearchAvailableEvent, { info }) ~= 0
    end
    -- Whether the Visit at (x, y) is a House: its location entry has flag 0, so its Visit never
    -- closes and it marks nothing taken (eventinfo House(0, ...)); a village's entry sets a flag.
    local function isHouse(call, info, x, y)
        return locationAt(call, info, x, y) and mem.u32(info + EVENT_FLAG) == 0
    end
    -- The item the chest at (x, y) puts in its opener's bag, or false for gold or none
    -- (eventinfo.c StartAvailableTileEvent's TILE_COMMAND_CHEST: the entry's givenItem, ITEM_GOLD
    -- pays the party instead; a givenItem of 0 rolls one from the table at its script, whose
    -- first entry stands for the roll: what the AI reads of it is a bag one item fuller). The
    -- forecast's Rogue fills his bag with them (M.playPick). Read once: a chest's entry never
    -- changes. `known` reads the memo alone (nil when it was never read), for a caller inside a
    -- sandbox whose scratch a nested one must not borrow (closings' replay: the AI's proc).
    local chestItems = {}
    function s.chestItem(x, y, known)
        local k = x .. "," .. y
        if chestItems[k] == nil and not known then
            chestItems[k] = sandbox(function(call, info)
                if not locationAt(call, info, x, y) then return false end
                local item = mem.u32(info + EVENT_ITEM) & 0xFFFF
                if item == 0 then
                    local table = mem.u32(info + EVENT_SCRIPT)
                    item = table ~= 0 and mem.u8(table) or 0
                end
                return item ~= 0 and item ~= M.ITEM_GOLD and item or false
            end)
        end
        return chestItems[k] or nil
    end

    function s.explorable()
        if not seen.explorable then
            seen.explorable = sandbox(function(call, info)
                local out = {}
                for _, c in ipairs(commands) do
                    local kind = (c.cmd == M.TILE_COMMAND_VISIT and "visit")
                        or (c.cmd == M.TILE_COMMAND_CHEST and "chest")
                    -- a chest another side has emptied keeps its tile command (a green unit
                    -- opened ours-ch03's (6,3)): only a full chest's terrain is one to open
                    if kind and call(S.GetAvailableTileEventCommand, { c.x, c.y }) == c.cmd
                        and (kind ~= "visit" or visitShown(c.x, c.y))
                        and (kind ~= "chest" or s.terrain(c.x, c.y) == M.TERRAIN_CHEST_FULL) then
                        out[#out + 1] = { x = c.x, y = c.y, kind = kind,
                                          house = kind == "visit" and isHouse(call, info, c.x, c.y)
                                              or nil }
                    end
                end
                return out
            end)
        end
        return seen.explorable
    end

    -- Usability reads the unit and the tile it stands on, never where anyone else is, and is
    -- only asked of a tile explorable() still offers: kept by the unit's facts, the tile and its
    -- terrain. The terrain is in the key because Usability reads it (ChestCommandUsability: a
    -- full chest), and another side may change it: a green unit opened ours-ch03's (6,3) and
    -- the kept yes sent unit 3 to an empty chest (held-out seed 2001, 2026-11-10).
    function s.canExplore(u, x, y, kind)
        return mine(M.exploreKey(kind, x, y, s.terrain(x, y)), u, function() return sandbox(function(call)
            asActive(u, x, y)
            local check = kind == "visit" and S.VisitCommandUsability or S.ChestCommandUsability
            return call(check, { 0, 0 }) == M.MENU_ENABLED
        end) end) or false
    end

    -- the unit menu's own check for each act it has one for (bmmenu.c)
    local MENU_CHECK = { talk = "TalkCommandUsability", door = "DoorCommandUsability",
                         visit = "VisitCommandUsability", chest = "ChestCommandUsability",
                         seize = "UnitActionMenu_CanSeize", rescue = "RescueUsability",
                         drop = "DropUsability", supply = "SupplyUsability",
                         summon = "SummonCommandUsability",
                         trade = "ItemSubMenu_IsTradeAvailable" }

    -- whether the last target list built holds unit `id`, or the tile `at` with uid `uid` (a
    -- wall's is 0, a door's TERRAIN_DOOR: TryAddClosedDoorToTargetList)
    local function listed(call, id, at, uid)
        for k = 0, call(S.GetSelectTargetCount, {}) - 1 do
            local t = call(S.GetTarget, { k })
            if at then
                if mem.u8(t + 2) == (uid or 0) and mem.u8(t) == at.x and mem.u8(t + 1) == at.y then
                    return true
                end
            elseif mem.u8(t + 2) == id then
                return true
            end
        end
        return false
    end

    -- Inside a sandbox with the unit active: the unit menu's own check for `act` is enabled
    -- and, given a target, the list it built holds it (a unit by its id, a door by its tile).
    local function menuOffers(call, act, target)
        -- Trade is shown once a selection (BM_TAKEN_ACTION_TRADE): the game clears the flags
        -- when a unit is selected (bmunit.c), as the unit asked about would be
        if act == "trade" then api.write8(S.gBmSt + M.BMST_TAKEN_ACTION, 0) end
        if call(S[MENU_CHECK[act]], { 0, 0 }) ~= M.MENU_ENABLED then return false end
        if not target then return true end
        if act == "door" then return listed(call, nil, target, M.TERRAIN_DOOR) end
        return listed(call, target.id)
    end

    function s.offers(u, tiles, act, target)
        return sandbox(function(call)
            local out = {}
            for _, t in ipairs(tiles) do
                asActive(u, t.x, t.y)
                if menuOffers(call, act, target) then out[#out + 1] = t end
            end
            return out
        end)
    end

    -- Where `u` may move on to after its act `a` on a.move (Canto, playerphase.c
    -- TryMakeCantoUnit): nothing for an act not in M.CANTO_ACTS, nor unless its character or class carries CA_CANTO, it has not
    -- already had its second move (US_HAS_MOVED) and the move to the act's tile left it Mov
    -- (moveCount, the movement map's cost of that tile). Then the game's own map from the
    -- act's tile with what is left (GenerateUnitMovementMapExt(unit, MOV - moveCount)), on the
    -- board as the act leaves it and as the game refreshes it before the second move
    -- (PlayerPhase_FinishAction: RefreshEntityBmMaps, so a Rescue's target is off the map and a
    -- Drop's on its tile), less every tile another unit stands on -> { {x, y} }, the act's tile
    -- among them. Kept for the board, per unit, tile and carry.
    function s.cantoTiles(u, a)
        if not M.CANTO_ACTS[a.act] then return {} end
        local x, y = a.move.x, a.move.y
        local carry = M.carryOf(a, u.id)
        local k = u.id .. "@" .. x .. "," .. y .. "/" .. (a.act == "rescue" and ("r" .. a.targetId)
            or a.act == "drop" and ("d" .. a.dropAt.x .. "," .. a.dropAt.y) or "-")
        seen.canto = seen.canto or {}
        if seen.canto[k] then return seen.canto[k] end
        local out = {}
        -- a unit with no character or class is no unit to move (and movOf reads the class)
        if (attrsOf(u.addr) & Board.CA_CANTO) ~= 0
                and (mem.u32(u.addr + UNIT_STATE) & Board.US_HAS_MOVED) == 0 then
            local mov = movOf(u)
            out = sandbox(function(call)
                call(S.GenerateUnitMovementMap, { u.addr })
                local spent = grid(mem, S.gBmMapMovement, x, y)
                if spent >= mov then return {} end
                local byId = {}
                for _, o in ipairs(units()) do byId[o.id] = o end
                standOn(u, x, y)
                stageCarry(byId, carry)
                M.refresh(api, call, S, byId)
                call(S.GenerateUnitMovementMapExt, { u.addr, mov - spent })
                return tilesIn(call, u, x, y)
            end)
        end
        seen.canto[k] = out
        return out
    end

    -- Each tile of `tiles` from which `u`, carrying a unit, may Drop it, and where: the game's
    -- own list (DropUsability builds it, bmtarget.c MakeDropTargetList: an empty adjacent tile
    -- the carried unit can stand on) -> { { x, y, drops = { {x, y} } } }
    function s.drops(u, tiles)
        return sandbox(function(call)
            local out = {}
            for _, t in ipairs(tiles) do
                asActive(u, t.x, t.y)
                if call(S[MENU_CHECK.drop], { 0, 0 }) == M.MENU_ENABLED then
                    local at = {}
                    for k = 0, call(S.GetSelectTargetCount, {}) - 1 do
                        local p = call(S.GetTarget, { k })
                        at[#at + 1] = { x = mem.u8(p), y = mem.u8(p + 1) }
                    end
                    if #at > 0 then out[#out + 1] = { x = t.x, y = t.y, drops = at } end
                end
            end
            return out
        end)
    end

    -- Whether `u` can summon: its class or character carries CA_SUMMON and its character is one
    -- gSummonConfig names (SummonCommandUsability asks both), read from the game's own tables
    -- and never from a name
    function s.summoner(u)
        return (attrsOf(u.addr) & Board.CA_SUMMON) ~= 0 and M.summonOf(mem, S, u.charId) ~= nil
    end

    -- the characters that are summons (M.summonChars), once: { [charId] = true }
    local phantomChars
    function s.phantoms()
        phantomChars = phantomChars or M.summonChars(mem, S)
        return phantomChars
    end

    -- Each tile of `tiles` from which `u` may Summon, and where: the game's own list
    -- (SummonCommandUsability builds it, bmtarget.c MakeTargetListForSummon: a free, unfogged
    -- tile beside the unit that its class may cross, and no Phantom of its own standing)
    -- -> { { x, y, summons = { {x, y} } } }
    function s.summonTiles(u, tiles)
        return sandbox(function(call)
            local out = {}
            for _, t in ipairs(tiles) do
                asActive(u, t.x, t.y)
                if call(S[MENU_CHECK.summon], { 0, 0 }) == M.MENU_ENABLED then
                    local at = {}
                    for k = 0, call(S.GetSelectTargetCount, {}) - 1 do
                        local p = call(S.GetTarget, { k })
                        at[#at + 1] = { x = mem.u8(p), y = mem.u8(p + 1) }
                    end
                    if #at > 0 then out[#out + 1] = { x = t.x, y = t.y, summons = at } end
                end
            end
            return out
        end)
    end

    -- Whether a Trade act `a` of `u`'s still finds its items where it names them: the item
    -- (`item`, `uses`) in the holder's bag (`u`'s own with a.gives, else the target's), and
    -- the taker with room, or holding the item it gives back (`back`).
    local function tradeHolds(u, a)
        local t
        for _, o in ipairs(units()) do
            if o.id == a.targetId then t = o end
        end
        if not t then return false end
        local holder, taker = t, u
        if a.gives then holder, taker = u, t end
        local function has(bag, id, uses)
            for _, it in ipairs(bag or {}) do
                if it.id == id and it.uses == uses then return true end
            end
            return false
        end
        if not has(holder.items, a.item, a.uses) then return false end
        if a.back then return has(taker.items, a.back.id, a.back.uses) end
        return #(taker.items or {}) < Board.ITEM_COUNT
    end

    -- Whether `u` can refresh an ally: its class or character carries Dance or Play
    -- (CA_REFRESHER), read from the game's own attributes and never from a class name
    function s.refresher(u) return (attrsOf(u.addr) & M.CA_REFRESHER) ~= 0 end

    function s.legal(a, u)
        local x, y = a.move.x, a.move.y
        local reached = false
        for _, t in ipairs(s.reach(u)) do
            if t.x == x and t.y == y then reached = true end
        end
        if not reached then return "the next move is out of reach" end
        if a.act == "staff" then
            for _, st in ipairs(s.heals(u, x, y)) do
                if st.slot == a.slot then
                    for _, id in ipairs(st.targets) do
                        if id == a.targetId then return nil end
                    end
                end
            end
            return "the game offers no such heal"
        end
        local weapons = a.act == "attack" and s.weapons(u)
        local ok = sandbox(function(call)
            asActive(u, x, y)
            if a.act == "attack" then
                for _, w in ipairs(weapons) do
                    if a.slot == nil or a.slot == w.slot then
                        call(S.MakeTargetListForWeapon, { u.addr, itemOf(u.items[w.slot + 1]) })
                        if listed(call, a.targetId, a.obstacle) then return true end
                    end
                end
                return false
            elseif a.act == "item" then
                local it = u.items[a.slot + 1]
                return it ~= nil and call(S.CanUnitUseItem, { u.addr, itemOf(it) }) ~= 0
            elseif a.act == "supply" then
                -- the key the act names is still the convoy's for this unit
                local key = s.convoyKey(u, a.terrain)
                return menuOffers(call, "supply") and key ~= nil and key.id == a.item
                    and key.uses == a.uses
            elseif a.act == "trade" then
                -- the Trade command lists the other unit, and the bags still hold what the act
                -- names: the item with its holder, and the item given back with the taker
                return menuOffers(call, "trade", { id = a.targetId }) and tradeHolds(u, a)
            elseif a.act == "drop" then
                return call(S[MENU_CHECK.drop], { 0, 0 }) == M.MENU_ENABLED
                    and listed(call, nil, a.dropAt)   -- a drop tile's uid is 0 (TryAddToDropTargetList)
            elseif a.act == "summon" then
                -- the Summon command lists the free tiles beside the unit (a tile's uid is 0)
                return call(S[MENU_CHECK.summon], { 0, 0 }) == M.MENU_ENABLED
                    and listed(call, nil, a.summonAt)
            elseif a.act == "dance" then
                -- the command Dance or Play, whichever the class has: its list is the adjacent
                -- allies that have acted (MakeTargetListForRefresh), and holds the target
                local check = (attrsOf(u.addr) & M.CA_DANCE) ~= 0 and "DanceCommandUsability"
                    or "PlayCommandUsability"
                return call(S[check], { 0, 0 }) == M.MENU_ENABLED and listed(call, a.targetId)
            elseif MENU_CHECK[a.act] then
                local target = (a.act == "talk" or a.act == "rescue") and { id = a.targetId } or nil
                return menuOffers(call, a.act, target)
            end
            return true
        end)
        if ok and a.canto then
            for _, t in ipairs(s.cantoTiles(u, a)) do
                if t.x == a.canto.x and t.y == a.canto.y then return nil end
            end
            return "the game offers no Canto move to that tile"
        end
        if ok then return nil end
        return "the game offers no " .. (a.obstacle and "strike on that wall" or a.act)
    end

    function s.doors()
        local out = {}
        for _, c in ipairs(commands) do
            if c.cmd == M.TILE_COMMAND_DOOR and s.terrain(c.x, c.y) == M.TERRAIN_DOOR then
                out[#out + 1] = { x = c.x, y = c.y }
            end
        end
        return out
    end

    function s.staves(u)
        return mine("staves", u, function()
            return sandbox(function(call) return M.healStaves(api.Board, call, S, u) end)
        end)
    end

    function s.heals(u, x, y, hurt)
        local staves = s.staves(u)
        if #staves == 0 then return {} end
        if hurt then s.maxHps(hurt) end
        return sandbox(function(call)
            -- as the menu finds the healer: off the unit map, so it never lists itself
            asActive(u, x, y)
            -- a planned heal: these allies read as wounded, so the game's list offers them
            for _, o in ipairs(hurt or {}) do
                if mem.u8(o.addr + UNIT_HP) >= o.maxhp then api.write8(o.addr + UNIT_HP, o.maxhp - 1) end
            end
            local out = {}
            for _, st in ipairs(staves) do
                local slot = st.slot
                local item = itemOf(u.items[slot + 1])
                if call(S.CanUnitUseItem, { u.addr, item }) ~= 0 then
                    local targets = {}
                    for k = 0, call(S.GetSelectTargetCount, {}) - 1 do
                        targets[#targets + 1] = mem.u8(call(S.GetTarget, { k }) + 2)
                    end
                    out[#out + 1] = { slot = slot, targets = targets, exp = st.exp,
                                      amount = call(S.GetUnitItemHealAmount, { u.addr, item }) }
                end
            end
            return out
        end)
    end

    -- The experience `u` would earn killing `e` (M.killExp), for a unit that strikes nothing this
    -- decision (a skirmish's trainee: the planner's charge on a strong unit's kill). It runs in a
    -- sandbox (its own at depth 0, nested otherwise), which puts the battle units back. Memoised
    -- on both units' keys (ownKey: level, class, status and items, as every per-unit read here).
    function s.killExp(u, e)
        local k = ownKey("killexp", u, "-") .. "|" .. ownKey("killexp", e, "-")
        if own[k] == nil then
            own[k] = sandbox(function(call) return M.killExp(api, call, S, u.addr, e.addr) end)
        end
        return own[k]
    end

    -- Each unit's max HP as the game reads it, GetUnitMaxHp: maxHP plus the equipped weapon's
    -- HP bonus, the cap AddUnitHp holds every heal to (bmunit.c). Set on each unit as `maxhp`,
    -- the misses asked in one sandbox.
    function s.maxHps(units)
        local miss = {}
        for _, u in ipairs(units) do
            if own[ownKey("maxhp", u, "-")] == nil then miss[#miss + 1] = u end
        end
        if #miss > 0 then
            sandbox(function(call)
                for _, u in ipairs(miss) do own[ownKey("maxhp", u, "-")] = call(S.GetUnitMaxHp, { u.addr }) end
            end)
        end
        for _, u in ipairs(units) do u.maxhp = own[ownKey("maxhp", u, "-")] end
    end

    -- healFaction on its own, the units as { faction, addr } by id (the phase's `byId`)
    function s.healFaction(byId, faction) sandbox(function(call) healFaction(call, byId, faction) end) end

    -- betweenReds on its own, the units as { faction, addr } by id; `remove(o, x, y)` as the phase's
    function s.betweenReds(byId, remove) sandbox(function(call) betweenReds(call, byId, remove) end) end

    -- Which of the units `ids` (unit ids) are dead after the game's own order between the reds'
    -- phase and the player's (betweenReds, the one owner of that order: a green's heal, the
    -- traps' tick), read where the units stand now through gUnitLookup. One with no struct, no
    -- HP or US_DEAD is dead already; the rest are ticked. The playout judge's read, whose phase
    -- is cut before it, given the raw ids (`noTick`: the game ended, so only what is dead already).
    -- -> { [id] = true }
    function s.tickDead(ids, noTick)
        local dead, byId = {}, {}
        for _, id in ipairs(ids) do
            local addr = mem.u32(S.gUnitLookup + id * 4)
            if addr == 0 or mem.u32(addr) == 0 or mem.u8(addr + UNIT_HP) == 0
                    or (mem.u32(addr + UNIT_STATE) & Board.US_DEAD) ~= 0 then
                dead[id] = true
            else
                byId[id] = { id = id, addr = addr, faction = M.factionOfId(id) }
            end
        end
        if noTick then return dead end
        sandbox(function(call)
            betweenReds(call, byId, function() end)
            for id, o in pairs(byId) do
                if mem.u8(o.addr + UNIT_HP) == 0 then dead[id] = true end
            end
        end)
        return dead
    end

    function s.terrainHeal(u)
        if Board.terrainHealSkips(u) then return 0 end
        local terrain = s.terrain(u.x, u.y)
        local k = ownKey("terrainheal", u, "-") .. ":" .. terrain
        if own[k] == nil then
            own[k] = sandbox(function(call) return healAmount(call, terrain, u.addr) end)
        end
        return own[k]
    end

    function s.mends(u)
        return mine("mend", u, function() return sandbox(function(call)
            return M.mends(api.Board, call, S, u)
        end) end)
    end

    -- Whether `u` holds a heal for itself at all, whatever its HP now: the items s.mends offers
    -- once it is hurt (CanUnitUseItem refuses one at full HP). One read for every HP.
    function s.salve(u)
        return mine("salve", u, function() return sandbox(function(call)
            return M.bestSalve(M.selfHeals(api.Board, call, S, u))
        end) end, "-")
    end

    -- The map as a phase can change it: the terrain of every tile with a command (a door
    -- opened, a chest emptied, a village razed) and every wall's HP. Read once per board. A
    -- read kept across a board (bot.lua's phase memos of attacks and strikes) keys on it: an
    -- enemy's path runs through what the plan opened.
    function s.mapKey()
        if not seen.mapKey then
            local parts = {}
            for _, c in ipairs(commands) do parts[#parts + 1] = s.terrain(c.x, c.y) end
            for _, o in ipairs(s.obstacles()) do
                parts[#parts + 1] = o.x .. "," .. o.y .. "=" .. o.hp .. "/" .. s.terrain(o.x, o.y)
            end
            seen.mapKey = table.concat(parts, ";")
        end
        return seen.mapKey
    end

    -- What opening the door or breaking the wall at (x, y) opens: the tiles of its map change
    -- the march walks, on fieldUnit()'s costs (M.mapChangeTiles), each with
    -- its cost; nil when it has no change. A change is the chapter's data, so the read is kept
    -- for the run, per class.
    local changes = {}
    function s.mapChange(x, y)
        local unit = s.fieldUnit()
        if not unit then return nil end
        local k = mem.u32(unit.addr + UNIT_CLASS) .. "@" .. x .. "," .. y
        if changes[k] == nil then
            changes[k] = sandbox(function(call)
                local costs = call(S.GetUnitMovementCost, { unit.addr })
                return M.mapChangeTiles(mem, call, S, x, y, costs)
            end) or false
        end
        return changes[k] or nil
    end

    -- the trap hit a unit left on (x, y) takes at the end of this turn (M.trapMap's entry), or nil
    function s.trapAt(x, y)
        if not seen.traps then seen.traps = M.trapMap(M.trapsDue(mem, S), w, h) end
        return seen.traps[x .. "," .. y]
    end
    s.trapBlows = M.trapBlows
    -- the HP the tick leaves a unit of `state` and `hp` on (x, y) (M.trapStrike), nil when it spares it
    function s.trapStrike(state, hp, x, y) return M.trapStrike(Board, state, hp, s.trapAt(x, y)) end

    function s.obstacles()
        if not seen.obstacles then
            local out = {}
            for i = 0, M.TRAP_MAX - 1 do
                local t = S.sTrapPool + i * M.TRAP_SIZE
                local kind = mem.u8(t + 2)
                if kind == 0 then break end
                if kind == M.TRAP_OBSTACLE then
                    local x, y, hp = mem.u8(t), mem.u8(t + 1), mem.u8(t + 3)
                    local here = s.terrain(x, y)
                    -- `trap`: the one trap both tiles of a two-tile wall share, and so one HP
                    -- (a strike on either takes it off both: bot.lua's wallKey)
                    local trap = x .. "," .. y
                    if here == M.TERRAIN_WALL_DAMAGED or here == M.TERRAIN_SNAG then
                        out[#out + 1] = { x = x, y = y, hp = hp, trap = trap }
                    end
                    if y + 1 < h and s.terrain(x, y + 1) == M.TERRAIN_WALL_DAMAGED then
                        out[#out + 1] = { x = x, y = y + 1, hp = hp, trap = trap }
                    end
                end
            end
            seen.obstacles = out
        end
        return seen.obstacles
    end

    function s.fieldUnit()
        local first
        for _, u in ipairs(units()) do
            if u.faction == "blue" and u.onField then
                if s.canSeize(u) then return u end
                first = first or u
            end
        end
        return first
    end

    -- The game's turn-event check (eventinfo.c: the phase-change hook searches turnBasedEvents
    -- with SearchAvailableEvent), asked at each later turn and phase (M.eventOrder). A script
    -- already available now (a repeating event) is no change; the first turn offering a new one
    -- is. Cost: a frame or more per call, ~765 for a full scan to turn 255 -- paid only when a
    -- board repeats, against a chapter's tens of thousands.
    function s.nextTurnEvent(turn)
        return sandbox(function(call, info)
            local function scriptsAt(t, phase) return M.turnScripts(api, call, info, t, phase) end
            local now = scriptsAt(turn, M.PHASES[1])
            for _, at in ipairs(M.eventOrder(turn)) do
                local found = M.firstNewEvent(now, { { turn = at.turn,
                                                       scripts = scriptsAt(at.turn, at.phase) } })
                if found then return found end
            end
            return nil
        end)
    end

    -- What the chapter's turn events do to the recruits, read once from the built ROM's scripts
    -- (#724): { arrivals = { { charId, x, y, turn, boardTurn } }, removals = { [charId] =
    -- boardTurn } }. Each turn event the game offers on turns 1..M.SCRIPT_HORIZON (turnScripts,
    -- the game's own turn/phase/flag check, each script at the first phase it is offered, and a
    -- script with no completion flag again on each later turn it is offered: M.walksAgain) has
    -- its bytes walked with that turn's guards read (M.scriptEffects' ctx, ADR 0525: no event is
    -- run, nothing is written but the sandbox's turn and phase, which it puts back); a repeat
    -- that neither loads nor removes adds nothing (M.keepsWalk). `boardTurn` is the first player turn its effect is on the
    -- board: the turn itself for a blue-phase event, the next for a green or red one; `turn` is
    -- the same, as botrun's arrivals_seen reads an arrival no enemy was seen acting on (the
    -- board of the next player phase). `truncated` is set when a script's walk hit the budget. A
    -- unit's earliest arrival and earliest removal are kept, and a removal at or before the
    -- unit's earliest arrival is dropped (a cast loaded in one event and removed in a later one
    -- is no removal of a unit that was on the field). About 3 x the horizon game calls once a
    -- run, i.e. each attempt (cached in this sight), none a turn.
    -- An estimate where scriptEffects' is: a guard on an unknown value is walked as if it ran both
    -- ways (each one is in `unread`, M.foldScripted, and botrun's guard_unread anomaly), a load
    -- tile is not where a REDA leaves the unit. The flags the scan reads are those of its first call (the chapter's
    -- first plan), so an event a later flag opens is not in it. A read made inside a sandbox (a
    -- decision's batch) may see flags that sandbox set, so it is returned but not kept.
    local scripted
    function s.scriptedUnits()
        if scripted then return scripted end
        local read = sandbox(function(call, info)
            local events, done = {}, {}
            -- the game the guards read (M.scriptEffects' ctx): types.h PlaySt chapterStateBits
            -- +0x14 PLAY_FLAG_HARD 0x40, config +0x40 controller bit 21 (harness's liveDifficulty)
            local hard = (mem.u8(S.gPlaySt + 0x14) & 0x40) ~= 0
            local controller = ((mem.u32(S.gPlaySt + 0x40) >> 21) & 1) == 1
            for t = 1, M.SCRIPT_HORIZON do
                for _, phase in ipairs(M.PHASES) do
                    local fresh, flags = {}, M.turnScripts(api, call, info, t, phase)
                    for script, flag in pairs(flags) do
                        if M.walksAgain(done[script], flag, t) then fresh[#fresh + 1] = script end
                    end
                    table.sort(fresh)   -- pairs() order is no order: a run must replay
                    for _, script in ipairs(fresh) do
                        local again = done[script] ~= nil
                        done[script] = t
                        local fx = M.scriptEffects(mem, script,
                                                   { turn = t, hard = hard, controller = controller })
                        local boardTurn = phase == M.PHASES[1] and t or t + 1
                        if M.keepsWalk(again, fx) then
                            events[#events + 1] = { turn = boardTurn, boardTurn = boardTurn,
                                                    eventTurn = t, phase = phase, loads = fx.loads,
                                                    removals = fx.removals, truncated = fx.truncated,
                                                    unread = fx.unread }
                        end
                    end
                end
            end
            return M.foldScripted(events)
        end)
        if not open() then scripted = read end
        return read
    end

    -- The enemies the chapter's turn events bring on (#713 fix 3, ADR 0456), each as the game
    -- itself loads it: of s.scriptedUnits' arrivals, every red LOAD1-3 load, through the game's
    -- own event loader on its quiet path (eventscr.c LoadUnit_800F704(def, 1, TRUE, 0), as
    -- EventScr's quiet load calls it, :2264: LoadUnit, the difficulty's bonus levels, the last
    -- REDA tile at once by MoveUnitExt). One arrival at a time on the board as it stands: each
    -- is read (M.arrivalOf) and its slot emptied before the next. All in ONE sandbox at the top
    -- level, which loads the whole state back after (RAM, RNG, the sprites it refreshed).
    -- -> { { charId, x, y, eventTurn, boardTurn, phase, classId, level, items, mov, reach, words } },
    -- x and y where the loader leaves it. An ESTIMATE: its stats are one draw of the game's
    -- RNG (GetAutoleveledStatIncrease, bmbattle.c:1241), not the draw it will make; a single
    -- spawn (LOADSINGLEUNIT) has no definition and is not built, nor a load that finds no free
    -- red slot (the loader would read a NULL unit). Read once a sight, never inside a sandbox
    -- (asserted: a nested one does not undo the loader's writes): botrun reads it at each
    -- player phase, any chapter (the judged phases stand them in, ADR 0525), with no plan's
    -- sandbox open, whatever the fog shows then: a plan's sandbox may hide tiles the phase start
    -- saw. Kept for the sight's
    -- life, one attempt (botrun's play makes a sight each attempt): the levels and items are
    -- that one draw for the whole attempt, an estimate either way.
    -- The struct of the unit at `addr` as its halfwords (M.wordsAt): botrun keeps a blue unit our
    -- act loaded so (joins_seen, #849), for a retry's judged phase to stand it (M.standLoads)
    function s.unitWords(addr) return M.wordsAt(mem, Board, addr) end

    function s.arrivalUnits()
        if arrivalUnits then return arrivalUnits end
        assert(not open(), "sight.arrivalUnits inside a sandbox: botrun reads it at the phase start")
        assert(S.LoadUnit_800F704, "sight.arrivalUnits: symbols.lua lacks LoadUnit_800F704 (run gen_symbols.py)")
        local wanted = {}
        for _, a in ipairs(s.scriptedUnits().arrivals) do
            if a.def and a.red then wanted[#wanted + 1] = a end
        end
        arrivalUnits = sandbox(function(call)
            local out = {}
            for _, a in ipairs(wanted) do
                local free = freeRed()
                if #free > 0 then
                    call(S.LoadUnit_800F704, { a.def, 1, 1, 0 })
                    for _, f in ipairs(free) do
                        if mem.u32(f.addr) ~= 0 then
                            local o = M.arrivalOf(mem, S, Board, f.id)
                            o.eventTurn, o.boardTurn, o.phase = a.eventTurn, a.boardTurn, a.phase
                            out[#out + 1] = o
                            api.write32(f.addr, 0)   -- the slot free again for the next
                            call(S.RefreshEntityBmMaps, {})
                            break
                        end
                    end
                end
            end
            return out
        end)
        return arrivalUnits
    end

    return s
end

-- A unit's attack reach without a whole sight (harness.lua's unitAttackRange): the weapon FE8
-- has equipped (GetUnitEquippedWeapon) and its range, { min, max } or nil. `sandbox` is
-- optional (a sight passes its own).
function M.range(api, u, sandbox)
    local S = api.SYM
    local item = (sandbox or M.machine(api.cpu))(function(call)
        return call(S.GetUnitEquippedWeapon, { u.addr })
    end)
    local mn, mx = api.Board.itemRange(item)
    return mn and { min = mn, max = mx } or nil
end

-- Inside a sandbox (or Sight.machine's), after `u`'s movement map from `from` (default its own
-- tile; a Canto move's, the act's): `tiles` less those a ballista's rider may not end on. A
-- rider moves with its ballista, and the game's own check (CanMoveActiveUnitTo, playerphase.c)
-- lets it end on no tile a ballista stands on but the one it set out from; the ridden one's
-- trap keeps the tile it was boarded on until the rider exits (TryRemoveUnitFromBallista).
-- An ally's tile (`by`, reach's `friends`) is asked with the ally lifted off gBmMapUnit, as it
-- will be once it has moved. A unit on foot keeps them all. The callers: s.reach,
-- s.cantoTiles, and harness.lua's marchToward.
function M.riderTiles(api, call, u, tiles, from)
    if not M.riding(u.state) then return tiles end
    local S = api.SYM
    local ox, oy = from and from.x or u.x, from and from.y or u.y
    api.write32(S.gActiveUnit, u.addr)
    api.write16(S.gActiveUnitMoveOrigin, ox)
    api.write16(S.gActiveUnitMoveOrigin + 2, oy)
    local out = {}
    for _, t in ipairs(tiles) do
        local lifted = t.by and M.liftOff(api, t.x, t.y, t.by)
        if (t.x == ox and t.y == oy) or call(S.CanMoveActiveUnitTo, { t.x, t.y }) ~= 0 then
            out[#out + 1] = t
        end
        if lifted then M.putOn(api, t.x, t.y, t.by) end
    end
    return out
end

-- The convoy's first item that would let `u` open a door or chest (`opens(id)`: sight's
-- opensWith, the game's own key check), { id, uses }; nil when its bag has no room for it or
-- the convoy holds none, or when the convoy is not the game's (Board.convoyFault). What the
-- Supply command's Take would hand it (prep_itemsupply.c: Take refuses a full bag).
-- sight.convoyKey.
function M.convoyKey(Board, u, opens)
    if #(u.items or {}) >= Board.ITEM_COUNT or Board.convoyFault() then return nil end
    for _, c in ipairs(Board.convoyItems()) do
        if opens(c.id) then return { id = c.id, uses = c.uses } end
    end
    return nil
end

-- `u`'s weapons as Weapon Select lists them (sight.weapons), without a whole sight.
function M.weapons(api, u, sandbox)
    local S = api.SYM
    -- A ballista's rider is shown no Attack (AttackCommandUsability's US_IN_BALLISTA gate):
    -- only Attack w/Ballista, which the bot never plays. Vanilla Ch10 (Eirika's route): Innes
    -- (charId 11) joined riding an emptied ballista and the bot planned his bow (#510).
    if M.riding(u.state) then return {} end
    return (sandbox or M.machine(api.cpu))(function(call)
        local out = {}
        for i, it in ipairs(u.items) do
            local item = itemOf(it)
            if call(S.CanUnitUseWeaponNow, { u.addr, item }) ~= 0 then
                local mn, mx = api.Board.itemRange(item)
                out[#out + 1] = { slot = i - 1, min = mn, max = mx }
            end
        end
        return out
    end)
end

-- Whether the game shows `u` the Attack command where it stands (AttackCommandUsability, `u`
-- the active unit), without a whole sight (harness.lua's clear loop).
function M.canAttack(api, u, sandbox)
    local S = api.SYM
    return (sandbox or M.machine(api.cpu))(function(call)
        M.asActive(api, u, api.mem.u8(u.addr + UNIT_X), api.mem.u8(u.addr + UNIT_Y), true)
        return call(S.AttackCommandUsability, { 0, 0 }) == M.MENU_ENABLED
    end)
end

-- The game's CanUnitSeize for `u` without a whole sight (harness.lua's clear loop).
function M.canSeize(api, u, sandbox)
    return (sandbox or M.machine(api.cpu))(function(call)
        return call(api.SYM.CanUnitSeize, { u.addr }) ~= 0
    end)
end

-- The chapter's talk events the game would run now, without a whole sight (the run's owed
-- recruits): SearchAvailableEvent walks the chapter's characterBasedEvents asking for a pair no
-- entry names, a breakpoint on each talk check (EvCheck03_CHAR, EvCheck04_CHARASM) reads the
-- entry it is handed, and CheckForCharacterEvents(a, b) keeps the ones available (flag unset,
-- condition met; `all`: every entry, available or not). -> { { a = pidA, b = pidB, script } },
-- a = 0 being anyone.
function M.talks(api, sandbox, all)
    local mem, S = api.mem, api.SYM
    return (sandbox or M.machine(api.cpu))(function(call, info)
        eventSearch(api, call, info, CHAPTER_TALKS)
        api.write8(info + EVENT_PID_A, NO_PID)
        api.write8(info + EVENT_PID_B, NO_PID)
        local seen = {}
        local function entry()
            local at = mem.u32(info)
            seen[#seen + 1] = { a = mem.u8(at + TALK_PID_A), b = mem.u8(at + TALK_PID_B),
                                script = mem.u32(at + TALK_SCRIPT) }
        end
        M.withBreaks(api.cpu, { { S.EvCheck03_CHAR, entry }, { S.EvCheck04_CHARASM, entry } },
            function() call(S.SearchAvailableEvent, { info }) end)
        if all then return seen end
        local out = {}
        for _, t in ipairs(seen) do
            if call(S.CheckForCharacterEvents, { t.a, t.b }) ~= 0 then out[#out + 1] = t end
        end
        return out
    end)
end

-- The talks of `talks` (M.talks) that would bring a unit over: a pair the table also holds the
-- other way round with the same script is the game's CharacterEventBothWays (two entries, one
-- script), a conversation between two of our units (E_15's Duessel and Cormag,
-- ch15a-eventinfo.h), never a recruit (#699). Two one-way talks with their own scripts both
-- stay. -> the recruit talks.
function M.recruitTalks(talks)
    local pair = {}
    for _, t in ipairs(talks) do pair[t.a .. ">" .. t.b .. ">" .. tostring(t.script)] = true end
    local out = {}
    for _, t in ipairs(talks) do
        if not pair[t.b .. ">" .. t.a .. ">" .. tostring(t.script)] then out[#out + 1] = t end
    end
    return out
end

-- What each stolen item costs a clean clear (ADR 0379): its AiGetItemStealRank, and whether
-- that ranks it above ITEM_BOOSTER_SKL in the game's own list. -> { [item] = { rank, spoils } }
function M.stealRanks(api, items)
    local S = api.SYM
    return M.machine(api.cpu)(function(call)
        local out = {}
        for _, item in ipairs(items) do
            local rank, spoils = M.stealSpoils(call, S, item)
            out[item] = { rank = rank, spoils = spoils }
        end
        return out
    end)
end
-- Inside a sandbox: `item`'s AiGetItemStealRank and whether the game's own list ranks it above
-- ITEM_BOOSTER_SKL, so its theft spoils a clean clear (ADR 0379). The one reading of that line:
-- the record's (stealRanks) and the forecast's (pilfer, which the planner forfeits on).
-- An item off the list (AiGetItemStealRank's -1; gAiStealPriorityItemList holds no weapon) is
-- one no thief is after, so it spoils nothing. The register reads -1 signed: compared as it came,
-- every weapon read as ranked above the boosters (replay l764c handed weapons around, ADR 0483).
-- Its unsigned word is read the same way.
function M.stealSpoils(call, S, item)
    local rank = call(S.AiGetItemStealRank, { item })
    if rank < 0 or rank >= 0x80000000 then return -1, false end
    return rank, rank < call(S.AiGetItemStealRank, { M.ITEM_BOOSTER_SKL })
end

-- InitRN(seed) run in the sandbox, its three seeds then written into the live game: the run's
-- whole RNG stream is the game's own function of `seed`.
function M.seed(api, seed)
    local S = api.SYM
    local words = M.machine(api.cpu)(function(call)
        call(S.InitRN, { seed })
        return M.dice(api)
    end)
    M.setDice(api, words)
    return words
end

-- The game's RNG state: the three u16 words at gRNSeeds. A record that keeps them shows whether
-- two attempts rolled the same dice.
function M.dice(api)
    local S = api.SYM
    return { api.mem.u16(S.gRNSeeds), api.mem.u16(S.gRNSeeds + 2), api.mem.u16(S.gRNSeeds + 4) }
end

-- The three words written into the live gRNSeeds (the one writer: seed and advance use it).
function M.setDice(api, words)
    for i, v in ipairs(words) do api.write16(api.SYM.gRNSeeds + (i - 1) * 2, v) end
end

-- One NextRN (rng.c) on the three u16 words `w` = { s0, s1, s2 }, in place; returns the draw.
-- Pure, so a test checks it against rng.c's arithmetic with no emulator.
function M.nextRN(w)
    local s0, s1, s2 = w[1], w[2], w[3]
    local rn = ((s1 << 11) + (s0 >> 5)) & 0xFFFF
    s2 = (s2 * 2) & 0xFFFF
    if s1 & 0x8000 ~= 0 then s2 = (s2 + 1) & 0xFFFF end
    rn = rn ~ s2
    w[3], w[2], w[1] = s1, s0, rn
    return rn
end

-- `n` NextRN draws thrown away from the live gRNSeeds: the same effect as the game rolling `n`
-- more times. It does not re-seed (InitRN would restart the stream at one of seven starts); it
-- moves the run along the stream it is on. 0 draws touch nothing (not even a write).
function M.advance(api, n)
    if n <= 0 then return end
    local w = M.dice(api)
    for _ = 1, n do M.nextRN(w) end
    M.setDice(api, w)
end

return M
