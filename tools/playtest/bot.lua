-- bot.lua -- the bot's policy, PURE (#510 step 9; the greedy clear-bot core since #60).
--
-- No emulator: every input is a plain table, so tools/playtest/test_bot.lua runs it with a
-- fake `sight`. The bot plays the game and re-creates none of it: whether a tile is in danger,
-- what a fight does and what the chapter asks for are read from the game's memory by the
-- caller and handed in as `sight`. This file only chooses.
--
-- ── Bot.decide(board, sight, style, opts) -> action | nil ──────────────────────────────────
--   board: Board.read's shape (board.lua). Blue units on the field that have not acted are the
--          ones that can act; on-field reds are the enemies.
--   opts (optional): { unpaid = { ["<talker charId>><target charId>"] = true } }, the Talks
--          this attempt that recruited no one (botrun's, #679), offered no more; and, for
--          Bot.candidates, pending = { { charId, x, y, turn } }: owed recruits an earlier attempt
--          saw arrive (botrun's pendingRecruits, ADR 0436); owedRecruits = { [charId] = true }, the
--          recruits the game still owes (api.recruits less the party), for the scripted removals.
--   style: { aggression = "careful"|"even"|"bold"|"greedy", deploy = {charIds},
--            claims = {claim ids}, route = 1|2 }, plus the fields the claim behaviours add
--          (Claims, below). Bot.STYLES lists the sampled axes; "greedy" is not sampled -- it is
--          the clear scenarios' old bot and ignores `sight` except reach, range and the
--          objective, and every claim field but `deploy`.
--   sight: every answer FE8's own code gives (sight.lua's contract; ADR 0369) --
--          { danger(x, y) -> the game's danger zone at (x, y): 0 when no enemy reaches it,
--              else gBmMapRange's coverage (1 per tile an enemy could strike it from);
--            threat(enemy) -> function(x, y) -> n, the game's danger zone of that ONE enemy:
--              0 = it cannot strike (x, y) this turn;
--            attack(unit, target, x, y, slot) -> sight.lua's (Sight.attackOf): the window's
--              numbers, and as the game plays it: kill, die, sure, expected, counterWorst,
--              dealt, counterDist, joint (the two together: { { p, dealt, back } }; a fake
--              may leave it out) | nil (out of range);
--            strike(unit, enemy, x, y) -> sight.lua's (Sight.strikeOf): the enemy's own strike
--              on `unit` standing on (x, y), on its phase, as its AI makes it and the game
--              plays it: takenDist, takenWorst; nothing taken when it does not strike there;
--            reach(unit) -> {{x,y}...}, the tiles the unit can move to this phase;
--            range(unit) -> { min, max }|nil, the reach of the weapon FE8 has equipped;
--            canSeize(unit) -> bool, the game's CanUnitSeize;
--            objective = { kind = "rout"|"boss"|"seize"|"survive"|"special",
--                          tile = {x,y}|nil, turnsLeft = n|nil, boss = charId|nil } (a
--                          Defense map is "survive"; `boss` marks that red unit isBoss on the
--                          board, beside CA_BOSS);
--            field(goal) -> dist|nil, OPTIONAL: dist[y][x] = the distance from `goal` to
--              (x, y), lower nearer (nil = unreached); FE8's own march map. A function of the
--              goal because the bot chooses the goal (the boss, the nearest enemy). Without it
--              the march falls back to Manhattan, which strands a unit against a wall (#60).
--            cache = {}|nil, OPTIONAL: a table the caller keeps for ONE player phase (an
--              AI a turn event rewrote between phases is in no key). Attacks are kept in it
--              keyed by what FE8's simulation reads -- both fighters (id, HP, level, every item
--              and its uses), both tiles, and every other unit within support range (3,
--              bmreliance.h) of either; strikes keyed by the exchange, every unit that is not
--              red and the reds the enemy's strike can read (strikeScope: range + 3 of the
--              tile, MOV + 1 of the enemy, a blue's flood; the whole board for a staff, a
--              ballista or a script that reads reds).
--              Reach and worst case are per call only.
--            itemReach(unit) -> the widest max range of a weapon item in its bag, and
--              readsReds(unit) -> bool (a staff, a ballista or a script that reads reds anywhere),
--              OPTIONAL: both keep the strike memo narrow; without either it keys the whole board.
--              strikeCheck = {}|nil: PT_STRIKECHECK's log (a memo hit is also read and a read
--              that differs is appended as a line).
--            terrain(x, y) -> FE8 terrain id, OPTIONAL: only a terrain claim reads it; without
--              it that claim is a no-op.
--            explorable() -> {{x, y, kind = "visit"|"chest"}...}, canExplore(unit, x, y, kind)
--              -> bool, OPTIONAL (sight.lua's): the open villages and chests, and the unit
--              menu's own check; without them nothing is explored.
--            locked(unit, x, y) -> terrain|nil, keySources(unit, terrain) -> {enemy}, OPTIONAL
--              (sight.lua's): a chest or door the unit holds no key for, and the enemies
--              whose fall gives it one; without them no way runs through a key.
--            bagKey(unit, mate, terrain) -> { id, uses, slot }|nil, bagFacts(unit, item),
--              OPTIONAL: a teammate's key the unit could Trade for, and what a full bag gives
--              back (Bot.fullBag's facts); without them no way runs through a teammate's bag.
--            keyOpens(unit, item, kind) -> bool, OPTIONAL: whether the item opens a "doors" or
--              "chests" lock (nil: either) for the unit; without it a Trade reads no key. }
--   Returns ONE action, for the unit that should act next, or nil when no unit can act (the
--   caller ends the phase): { unit = charId, unitId = id, move = {x,y},
--   act = "attack"|"wait"|"seize", target = charId|nil, targetId = id|nil, slot = n|nil }.
--   `unitId`/`targetId` are Board's index byte: generics share a charId, the id is unique.
--   `slot` is the item an attack strikes with (one of sight.weapons), the weapon a wait holds
--   (a bait's or a gentle wait's: equipped first), a heal's staff or a used item; nil =
--   the first the Weapon Select menu lists.
--   "talk" and "staff" are acts the claim behaviours add; "visit", "chest", "rescue",
--   "drop" (a Drop's `dropAt` is the tile it sets the carried unit on), "summon" (`summonAt`,
--   the tile a Summoner's Phantom appears on) and "supply" (the
--   convoy's door key taken, `item`/`uses`, then Wait: supplyKey) and "trade" (a teammate's
--   key, `item`/`uses`/`lock`, handed over on the Trade screen with the target: taken by the
--   actor, or with `gives` handed by it; `back` the { id, uses } a full bag gives back; then
--   Wait: trades) only the planner's proposals (Bot.candidates) make. `canto` (optional, the
--   proposals'): the tile a Canto
--   unit moves on to after the act (cantoMoves); the unit ends there (Board.endTile).
--
-- Worst case on an end tile = the sum, over every enemy that reaches it, of the most that
-- enemy's strike can take as the game plays it (takenWorst). An enemy "reaches" the
-- tile when sight.threat(enemy) covers it; danger(x, y) = 0 skips the walk. The target of a
-- SURE kill (every way the attack goes kills it) is left out: it is dead before the enemy
-- phase. An attack's own counter is its worst case too (counterWorst: nothing when the enemy
-- cannot answer or is dead before it can, as the game plays the exchange). An attack
-- whose counter alone can kill the unit is refused by every style but greedy (a known break of
-- ADR 0396: a ban the game does not make, so the planner's cap never sees that risk); then:
--   careful: the worst case < the unit's HP after that counter
--   even:    no SINGLE enemy's worst case >= that same HP
--   bold:    nothing more (the exchange alone)
--   greedy:  nothing
-- None of these was chosen by a survival rate (ADR 0368).
--
-- Who acts: the lord seizes when it can reach the seize tile (the chapter ends there, so no
-- enemy phase follows and no gate applies); else the unit with an allowed sure kill; else a
-- claimed unit's move (a carry's attack, then a wall's attack or approach); else the unit
-- whose own tile has the largest worst case (more danger-zone coverage breaks a tie); else slot
-- order. Greedy keeps the old order: seize, then slot order.
--
-- What it does: attack when an allowed attack exists -- an answered class first, then a sure
-- kill, then the likeliest kill (the hit rate once per blow it needs), then the most expected
-- damage, then the boss, then the lowest HP -- else march toward the objective (its tile, the
-- boss, or the nearest enemy) over allowed tiles. With none allowed, or nothing to march to
-- (survive, or an arrival hold), it ends where the worst case is smallest, its own tile
-- first on a tie.
--
-- ── Claims: Bot.CLAIM_BEHAVIOURS[kind](claim, style) -> a NEW style (the given one is kept) ──
-- A claim reaches the bot RESOLVED by the runner, which reads the Strategy YAML (the kinds are
-- tools/strategy.py's): { id, kind, unit = {charIds}, vs = {classIds}|"boss"|"all",
-- tile = terrain id }, each kind with the fields it uses. The bot
-- maps no name: every unit, class and turn must be an integer, and a claim missing a field
-- its kind needs, or holding a name, raises naming its id (one with no string id or kind
-- raises before dispatch).
--   carry {unit, vs}:   its units go AHEAD of style.deploy (deduped; Bot.team fills its cap in
--                       that order, so a full sampled list never cuts them) and, ahead of
--                       the most-threatened rule, attack an enemy `vs` names when one can.
--   answer {unit, vs}:  those units rank an enemy `vs` names above every other target.
--   wall {unit, vs}:    ahead of the most-threatened rule a wall attacks an enemy `vs` names,
--                       else ends on its approach -- the allowed wait tile nearest that enemy
--                       among those it reaches -- else takes the normal pick. Every other unit
--                       marches only to tiles no nearer that enemy than the nearest wall (when
--                       any is left); its attacks are not held.
--   terrain {tile, vs}: the march keeps to allowed tiles of that terrain that an enemy `vs`
--                       names reaches, when any is in reach -- it holds the tile AGAINST them;
--                       a unit out of their reach marches on. Needs sight.terrain.
--   reward {item, needs}: an end-of-chapter reward the game gives when every goal `needs`
--                       names is taken (villages, chests or tiles): style.rewards, which the
--                       goals share out over those goals.
-- Bot.applyClaims(claims, style) folds them in order. Bot.unplayed(claims) -> the ids of every
-- claim whose kind has no behaviour (threat, kits, unmodelled, an unknown kind), so a run
-- reports what it did not play instead of dropping it.
--
-- The throne: a unit that cannot Seize never ends on the seize tile, nor on or beside it
-- (needsToStepOff) -- to wait or to attack -- unless its target stands ON the seize tile (the
-- boss on the throne is struck from its approach). A body there blocks a single-approach
-- throne for the lord.
--
-- ── Between chapters (ADR 0368): pure rules over plain tables the caller reads from memory ──
-- Every game rule here is the GAME's answer, read by the caller and handed in: the bot weighs
-- no rank, level or class (ADR 0369).
-- roster entry (a unit, slot order): { id, charId, level, forced = bool|nil,
--   canUse = {[item] = true}, items = {{ id, uses, kind, type = weaponType|"staff"|nil,
--   usable, vulnerary = true|nil, maxUses, use = "seal"|"booster"|nil, promotes = bool|nil,
--   gains = bool|nil }...} }: each item is the game's facts about it for THIS unit (harness.lua
--   unitItemFacts). `canUse` is the game's can-use (a weapon's CanUnitUseWeapon, a staff's
--   CanUnitUseStaff) for this unit over the stock; `use` says the item is a seal or a booster
--   (the game's own Use switch); `promotes` is the game's promotion-item check for THIS unit
--   (class and level), asked only of a seal, and `gains` its stat-gain check, only of a
--   booster (ADR 0418).
-- stock entry: { item, price = {[charId] = n}, type = weaponType|"staff"|nil, vulnerary = true|nil };
--   price is the game's for each buyer (GetItemPurchasePrice reads the unit: a Silver Card
--   halves it). The caller says which stock item is the Vulnerary, so no item id lives here.
-- Bot.team(t) -> { deploy = {charIds}, reasons = {[charId] = reason}, give = {} }: whom the
--   prep screen fields (#510 plan comment, "Party selection"). t = { roster, cap,
--   maxima = {[group] = n}, demands = {{ id, kind, need, locks }...}, answers = {[charId] =
--   {[demandId] = true}}, strength = {[charId] = {[demandId] = n}}, carried = {[charId] = true},
--   style, dried = {charIds} (Timeline.driedHealers: the healers whose staves ran dry in an
--   earlier attempt) }. Each roster entry carries `items`, `stored` (the convoy's items it can
--   use, api.roster's) and `group`, the
--   caller's read of team_groups.py (the bot weighs no class); a unit without one raises.
--   A demand is what the map asks (an enemy class, chests, fog...), `kind` sight.demandsOf's
--   name for what it is ("enemy" for an enemy class; a demand without one raises), `need` how
--   many answerers cover it (`locks`, a chests or doors demand's: the tiles a key may still be
--   needed for, is read by Bot.supply's takeKeys alone, never by Bot.team); `answers` and
--   `strength` are measured by the caller in the game.
--   In order: forced units (slot order, past every ceiling); then style.deploy, a followed
--   claim's units; then, while a demand still needs answerers, the scarcest one first (ADR
--   0402): the open demand the fewest units still fitting can answer (ties: a demand of
--   another kind before an enemy class, which the rest of the party still fights; then the
--   first listed) gets, of those units, the one answering the most open demands (ties: a
--   carried unit, then the earlier joiner = slot order). A demand nobody fitting answers is
--   passed over. Then the unit that refreshes an ally (a roster entry's `refresher`, the
--   game's CA_DANCE | CA_PLAY: the Dance the planner plays), while a slot is left. Then, when
--   no fielded unit can heal from afar, one that can (Prep.reachHealer: a Physic in its bag or
--   the convoy's); then, when `dried` names a healer, a second unit answering the sustain
--   demand (ADR 0539). Then fill: the
--   highest strength on the biggest demand (largest need, first listed), same ties. Everything after the forced units obeys `maxima`: a full group benches
--   the later joiner, even if a slot stays empty.
--   reason = { why = "forced"|"claim"|"covers"|"dance"|"reach heal"|"second healer"|"fill",
--   demands = {ids} (covers),
--   carried = bool }. No transfer rule is decided yet, so `give` is always empty.
-- Bot.shop(gold, stock, party, short) -> {{ unit = charId, item }...}, one entry per purchase in the
--   order made, each naming the unit it is for (FE8's shop screen buys into the inventory of
--   the unit that opened it, bmshop.c StartShopScreen). party is the deployed roster entries,
--   in roster order (the order Bot.arms reads them in). One Vulnerary (the cheapest) per unit
--   holding none first, then for each
--   unit and each weapon or staff type among the stock it can use (type names in order) in
--   which it holds no USABLE item with uses left (a held weapon the game says it cannot use, or
--   a tome with 0 uses, counts as none), the cheapest stock item of that type it can use. A
--   purchase gold cannot cover, or a full bag has no room for, is skipped and the later ones are
--   still tried; a unit with nothing usable in hand keeps a slot free of a Vulnerary for its arms.
--   Bot.shop(gold, stock, party, short): then the keys `short` (Bot.supply's) still wants, then (the
--   6th argument `stocking`, a story prep's, ADR 0534) a cheap weapon by type for the escort and
--   SKIRMISH_TRAINEES of the fighters holding it only costly, last of all.
-- Bot.armed(unit) -> bool: it holds a weapon it can use, or a staff it heals with, with uses left.
-- Bot.arms(gold, stock, roster, convoy) -> { [charId] = { { id, uses }... } }: the weapons
--   and staves the convoy, then the shop, would give each unit that is not armed, in their
--   order, the convoy and the purse shared (none: nothing in reach arms it, its bag is full, or
--   the units before it took it), and every convoy key that opens a lock for it and not for
--   every unit (a thief's Lockpick; a key anyone opens with is the party's, ADR 0511). The
--   pick reads such a unit as holding them (harness.lua api.needs), so a unit the supply or
--   the shop can arm ranks as armed, by the game's own numbers, not as the unarmed unit it is
--   now, and a thief whose Lockpick is stored answers the chapter's chests (#711).
-- Bot.supply(party, convoy, benched, demands, most) -> acts, short: before the shop, what the roster
--   (benched units too) gives the convoy because it cannot use it this chapter, and the weapons
--   and keys the fielded units take from it; `short`, the lock uses still wanted per kind.
--   `most`, the most chest tiles any chapter so far had (the campaign keeps it), is a reserve:
--   the chest uses held beyond this chapter's own locks answer it, the rest joins short.chests.
--   Bot.chestLocks(demands) -> the chest tiles a chapter's demands count.
-- Bot.wanted(stock, party, short) -> gold, what Bot.shop's plan costs with no limit on the purse;
--   Bot.sales(gap, party, convoy) -> acts: what to sell for a `gap` of gold, only money items (ADR
--   0513), { act = "take" | "sell", unit, item, uses, price, why }.
--   Bot.uses(party, convoy, style) -> acts: after the shop, the seals and boosters they take
--   and use; style.sealAt is the level a seal is used at (#639). Their docstrings have the
--   rules.
-- Bot.route(options, style) -> style.route, validated as an index into options.
-- Bot.fullBag(held, new, convoyFull) -> slot, why: a unit given an item with no room (FE8's
--   chooser, convoymenu.c) sends one item to the convoy -- or discards it when the convoy is
--   full (convoyFull) -- and this is which (Nicolas, 2026-10-28): 0 = the new item, else the
--   index into `held`. Each item is the game's facts about it for this unit: { id, kind =
--   "weapon" (a staff included) | "heal" | "key" | "passive" | "money" | "other", type,
--   rank, maxRange, effective (its effectiveness list, compared by identity), usable, uses }.
--   The new item stays only when it is wanted: a healing item when the unit carries none, a
--   key, or a weapon it can use that it lacks the type of, that adds range or bonus damage its
--   others of the type lack, or that outranks one of them that does neither. Then what leaves
--   is, in order, money, a seal or booster, a weapon the unit cannot use (the lowest rank), a
--   spare healing item (the fewest uses), the weapon the new one beats; a discard takes only
--   the beaten weapon, the spare heal or the unusable weapon. Nothing to leave, or a new item
--   not wanted, and the new item goes.
--
-- ── The greedy core (the clear scenarios drive these directly) ─────────────────────────────
-- pickTarget(reachable, enemies, prefs) -> { target = <enemy>, tile = {x,y}, slot } | nil
--   reachable: list of {x,y} tiles the unit can move to this turn (its own tile included)
--   enemies:   list of {x,y,hp,is_boss}
--   prefs.weapons:   the unit's weapons, { slot, min, max } (sight.weapons; Board.weaponFor
--                    says which strikes a tile). A bow's min is 2: it CANNOT hit an adjacent
--                    foe, so its strike tile sits min..max away, not 1..max.
--   prefs.tilesFor:  optional function(enemy) -> tiles, the strike tiles for THAT enemy in
--                    place of `reachable` (decide's throne rule); absent = `reachable`.
--   Returns the best attackable enemy, the reachable tile to strike from and the weapon's
--   slot, or nil if no weapon strikes an enemy from any reachable tile. Preference: the boss
--   first, then the lowest-HP enemy (likeliest kill).

local M = {}

-- goals.lua, beside this file: what each open village or chest is worth, and its chance
local Goals = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "goals.lua")

-- board.lua is pure too. In a run the wrapper's PLAYTEST_DIR names this directory (run.sh);
-- under plain `lua` (test_bot.lua) it is read off this chunk's own path.
local Board = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/board.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "board.lua"))

-- for a module handed only Bot (campaign.lua's api.Bot): Board.copy is the one shallow copy
M.Board = Board

-- timeline.lua: a retry's memory, what earlier attempts showed (#765). The hold reads it here;
-- botrun and campaign.lua reach it as Bot.Timeline
local Timeline = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/timeline.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "timeline.lua"))
M.Timeline = Timeline

-- jobs.lua: who does which job over several turns (#766): exploring's assignment
local Jobs = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/jobs.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "jobs.lua"))

-- planner.lua, for its style weights (Planner.WEIGHTS: a Talk's job is the recruit's worth less
-- its hire in the same points, #766) and its death cap (capFor). planner.lua loads no Bot, so
-- there is no cycle; it is loaded on the first ask, not with this file
local PLANNER_PATH = PLAYTEST_DIR and (PLAYTEST_DIR .. "/planner.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "planner.lua")
local plannerModule
local function planner()
    plannerModule = plannerModule or dofile(PLANNER_PATH)
    return plannerModule
end
local function weightsFor(aggression)
    return planner().WEIGHTS[aggression]
        or error("bot.lua: no weights for style " .. tostring(aggression))
end
-- The death chance `charId` is admitted at under the decision's style: the planner's own
-- (Planner.capOf), so what the bot calls refused is what the planner refuses.
local function capFor(ctx, charId) return planner().capOf(ctx.style, charId) end

local manhattan = Board.distance   -- FE8's RECT_DISTANCE

-- json.lua, beside this file: the strike memo's guard compares and prints two reads with it
local Json = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "json.lua")

-- A reachable tile from which one of `weapons` strikes `e` (so a bow, min 2, won't pick an
-- adjacent tile it can't fire from), and that weapon; nil when none does.
local function attackTileFor(reachable, e, weapons)
    for _, t in ipairs(reachable) do
        local w = Board.weaponFor(weapons, t.x, t.y, e.x, e.y)
        if w then return t, w end
    end
    return nil
end

-- True if candidate c is a better target than the current best b.
local function preferred(c, b)
    if c.is_boss ~= b.is_boss then return c.is_boss end      -- boss beats non-boss
    return (c.hp or math.huge) < (b.hp or math.huge)         -- else lowest HP
end

function M.pickTarget(reachable, enemies, prefs)
    local best, bestTile, bestWeapon
    for _, e in ipairs(enemies) do
        local from = prefs.tilesFor and prefs.tilesFor(e) or reachable
        local tile, w = attackTileFor(from, e, prefs.weapons)
        if tile and (not best or preferred(e, best)) then
            best, bestTile, bestWeapon = e, tile, w
        end
    end
    if best then return { target = best, tile = bestTile, slot = bestWeapon.slot } end
    return nil
end

local tileKey = Board.tileKey

-- Off-field sentinel: a tile the BFS never reached must score worse than ANY real
-- field distance. Real distances are bounded by map area (FE8 maps are < 65536
-- tiles); Manhattan by map perimeter -- both far under this.
local OFFFIELD = 1000000

-- pickMove(reachable, opts) -> {x,y} | nil -- the march decision when nothing is
-- attackable this turn (#60 last-mile breach). Pure, like pickTarget: the scenario
-- reads reachability/field/positions and owns the actual moving.
--   opts.field:   BFS distance field to the boss (pathing.lua); nil-tolerant
--   opts.cur:     the unit's current {x,y}
--   opts.goal:    the boss {x,y} (Manhattan fallback where the field has no value)
--   opts.blocked: set (keyed "x,y") of tiles claimed by OTHER friendly units this
--                 phase, so two marchers stop fighting over the same chokepoint tile
--   opts.enemies: live enemies -- cork pressure when the boss path is jammed
-- Decision: the unblocked reachable tile with the lowest field distance, Manhattan
-- tiebroken (keeps momentum on field plateaus). If that does NOT improve on the
-- unit's current field distance -- the walled-camp jam -- push toward the nearest
-- CORK enemy: one at least as boss-near as we are (fd(e) <= curFd). Stragglers
-- BEHIND the advance never trigger the fallback, so a follower whose best tile is
-- merely claimed by its leader holds the line instead of marching backward; among
-- equally-cork-near tiles the boss-nearest wins (no oscillation).
function M.pickMove(reachable, opts)
    opts = opts or {}
    local field, cur, goal = opts.field, opts.cur, opts.goal
    local blocked = opts.blocked or {}
    local enemies = opts.enemies or {}
    local function fd(x, y) return field and field[y] and field[y][x] end
    local function score(t)
        local m = goal and manhattan(t.x, t.y, goal.x, goal.y) or 0
        return (fd(t.x, t.y) or (OFFFIELD + m)) * 1000 + m
    end
    local best, bestScore
    for _, t in ipairs(reachable) do
        if not blocked[tileKey(t.x, t.y)] then
            local s = score(t)
            if not bestScore or s < bestScore then best, bestScore = t, s end
        end
    end
    if not best then return nil end
    -- a nil fd (unit/tile off the field, e.g. terrain-disconnected from the boss)
    -- counts as maximally far, so a fully-disconnected unit still gets the cork
    -- fallback rather than silently Manhattan-pressing against a wall
    local curFd = (cur and fd(cur.x, cur.y)) or OFFFIELD
    local bestFd = fd(best.x, best.y) or OFFFIELD
    if bestFd >= curFd and #enemies > 0 then
        local corks = {}
        for _, e in ipairs(enemies) do
            local efd = fd(e.x, e.y) or OFFFIELD
            if efd <= curFd then corks[#corks + 1] = e end
        end
        local eb, ebs
        for _, t in ipairs(reachable) do
            if not blocked[tileKey(t.x, t.y)] then
                local near = math.huge
                for _, e in ipairs(corks) do
                    near = math.min(near, manhattan(t.x, t.y, e.x, e.y))
                end
                if near < math.huge then
                    local s = near * (OFFFIELD * 1000) + score(t)
                    if not ebs or s < ebs then eb, ebs = t, s end
                end
            end
        end
        if eb then return eb end
    end
    return best
end

M.tileKey = tileKey
M.distance = manhattan   -- the planner's too (which player unit could save a green unit)

-- The stall watchdog's distance (#510 step 9): the nearest field distance to the target among
-- the units that could still be the one to finish -- on the field, and not excluded.
--   units:    {slot, x, y, onField} tables
--   field:    field[y][x] = distance to the target (the boss, or once it is dead the seize
--             tile), or nil
--   excluded: [slot] = true for a unit the game says cannot Seize (CanUnitSeize). Without it
--             a non-lord parked beside the throne pins the minimum while the lord's march --
--             the only progress left -- goes unseen.
-- Returns math.huge when nobody qualifies or there is no field.
function M.seizeDistance(units, field, excluded)
    local best = math.huge
    if not field then return best end
    for _, u in ipairs(units) do
        if u.onField and not (excluded and excluded[u.slot]) then
            local d = field[u.y] and field[u.y][u.x]
            if d and d < best then best = d end
        end
    end
    return best
end

-- A unit that has shown it cannot Seize (it stood on the tile; no Seize command) must not park
-- on or beside the throne: on a single-approach throne that body blocks the lord forever.
function M.needsToStepOff(cur, seize)
    return manhattan(cur.x, cur.y, seize.x, seize.y) <= 1
end

-- Where such a unit should Wait: of its reachable tiles, the one FARTHEST from the seize tile
-- (out of the approach, not merely off the tile), never on or beside it; ties go to the
-- shorter move. nil when every reachable tile is on or beside the throne.
function M.stepOffTile(reachable, cur, seize)
    local best, bestFar, bestMove
    for _, t in ipairs(reachable) do
        local far = manhattan(t.x, t.y, seize.x, seize.y)
        if far >= 2 then
            local move = manhattan(t.x, t.y, cur.x, cur.y)
            if not best or far > bestFar or (far == bestFar and move < bestMove) then
                best, bestFar, bestMove = t, far, move
            end
        end
    end
    return best
end

-- Did a turn make progress? Nearer the target, or fewer enemies. `last` holds the best
-- {dist, enemies, key} seen so far, `now` this turn's. `key` names WHAT the distance is
-- measured to (the boss, or the seize tile once it is dead): when it changes the old best
-- distance belonged to another question, and the
-- change is itself progress. Without that, a non-lord's distance to the boss (4) stood as the
-- bar the lord's march to the throne (10, then 5) had to beat, and clear_ch01 read two turns
-- of marching as a stall.
function M.madeProgress(last, now)
    if last.key ~= now.key then return true end
    return now.dist < last.dist or now.enemies < last.enemies
end

-- ── Bot.decide ─────────────────────────────────────────────────────────────────────────────

-- The axes a run's style is sampled on: aggression, a closed set, and the claims a run follows
-- (the runner's list). The team is not an axis: Bot.team picks it from the map and the claims.
-- The route is not one either: a campaign SETTING (#510 plan comment, "Lords").
M.HOLDS = 3        -- hold tiles offered per unit (candidates), safest first
M.SUMMON_FROM = 3   -- wait tiles a Summoner may Summon from (candidates), safest first
M.SUMMON_AT = 2     -- Phantom tiles offered from each, nearest an enemy first
M.GENTLE = 2       -- waits, and attacks, holding a recruit-sparing weapon offered per unit,
                   -- each menu apart (#730), the best first

M.STYLES = {
    aggression = { "careful", "even", "bold" },
    claims = {},   -- Strategy claim ids the run follows
}

-- bmreliance.h SUPPORT_BONUSES_MAX_DISTANCE, by RECT_DISTANCE. Copied because it is compiled
-- in as an immediate, with no symbol to read. It only bounds attackKey, a memo key: a unit
-- further away cannot move the simulation's support bonus (bmreliance.c). The link arena's
-- unlimited range (BM_FLAG_LINKARENA) never applies in a campaign.
local SUPPORT_RANGE = 3


-- The chance the attack kills, as a whole number of billionths: equal chances must compare
-- equal, and a sum of float products differs in its last bit with the order it was added in.
local function killChance(f) return math.floor(f.kill * 1e9 + 0.5) end

-- A unit as an attack or strike reads it within a phase: id, HP, level (a level-up mid-phase
-- changes its stats) and every item with its uses (which one is equipped is the game's call:
-- GetUnitEquippedWeapon, the first usable, not a fixed slot).
local function unitKey(u)
    local parts = { u.id, u.hp, u.level or "-" }
    for _, it in ipairs(u.items or {}) do parts[#parts + 1] = it.id .. "x" .. it.uses end
    return table.concat(parts, ":")
end

-- One decide call's view: the board split by role, and memos so an attack, a strike or a reach
-- the caller pays for (an emulator round trip, in the ROM) is asked for once.
-- The enemies a player knows of on `board`: every red on the field the game does not hide in
-- fog (US_BIT9, board.lua), the Defeat Boss map's boss marked as the game names it
-- (sight.objective.boss), CA_BOSS or not. The planner asks it again for a board it judges on
-- that is not the one its acts were read on (a full-information replay's, opts.offer).
-- -> those in sight, and the threats: those plus every fogged one a retry remembers
-- (sight.knows, ADR 0399), which can strike a tile but not be targeted (bmtarget.c refuses a
-- unit on a fogged tile): the danger reads take them (exposure), and on a Defeat Boss map the
-- march's goal when one is the boss (objectiveTile, ADR 0401). A fogged one this attempt saw
-- and no retry remembers is a threat as a ghost (sight.ghostOf, #713, ADR 0455): a copy of it
-- standing on its last-seen tile, `ghost` true, as sight's danger reads place it.
function M.enemiesOf(board, sight)
    local o, out, threats = sight.objective, {}, {}
    for _, u in ipairs(board.units) do
        if o and o.boss and u.faction == "red" and u.charId == o.boss then u.isBoss = true end
        if u.onField and u.faction == "red" then
            if not u.fogged then out[#out + 1] = u end
            local how, at = Board.placeOf(u, sight)
            if how == "ghost" then
                local copy = Board.copy(u)
                copy.x, copy.y, copy.ghost = at.x, at.y, true
                threats[#threats + 1] = copy
            elseif how then
                threats[#threats + 1] = u
            end
        end
    end
    return out, threats
end

-- One unit across a chapter start's attempts (Board's, ADR 0399): campaign.lua holds Bot only
M.memoryKey = Board.memoryKey

-- The turn a red the chapter placed before turn 1 first acts: the enemy phase of turn 1. Before
-- turn T's enemy phase it has moved T - 1 times (M.arrivalRegion's count, ADR 0529).
M.GARRISON_TURN = 1
-- The gold one use of a weapon the game gives no price costs a plan over the cheapest weapon
-- that makes the same strike (#642): a Sacred Twin, Excalibur, the legendaries (ItemData
-- costPerUse 0). PT_USEPRICE overrides it ("off": no price and no spares, the bot before
-- #642). 300: one use stays under one death's weight in every style (ADR 0423).
M.RARE_USE = 300

-- What one use of a strike's weapon costs a plan over the cheapest weapon the unit makes the
-- same strike with (#642, ADR 0423), in gold. `price` is the weapon's own price per use
-- (sight.usePrice; nil: the game gives it none), `least` and `most` the lowest and highest of
-- the priced ones there (nil: none is priced), `rare` M.RARE_USE or its knob. A weapon with no
-- price is always the dearest: it costs `rare` a use over the dearest shop weapon there, so
-- over any one spare it costs `rare` at least, whatever that spare's shop price. Priced at a
-- flat `rare`, a shop weapon dearer per use than `rare` (a Spear 600, Eclipse 800:
-- data_items.c) made the legendary the cheaper weapon, and it rode as that one's spare.
-- Between shop weapons the charge is the difference in price; with no priced weapon there,
-- nothing (the price never decides whether to strike).
function M.useCharge(price, least, most, rare)
    if price == nil then return most and most + rare - least or 0 end
    return price - least
end

-- The fog read (#510 PR A; #713 fix 3, ADR 0456; #764, ADR 0529): what a player knows may stand
-- unseen and strike a unit, which the judged phase does not play (it plays the enemies in sight,
-- the ghosts and the ones a retry remembers). A unit on (x, y) meets, summed (sight.odds of every
-- strike's damage together), one strike from each red no one has seen this attempt that the game's
-- data says is on the field:
--   * each red the chapter placed before turn 1 (sight.garrison: its placement tile, MOV and
--     reach; M.unseenGarrison), as it stands in its slot;
--   * each arrival the game's turn events bring on (M.unseenArrivals over sight.arrivalUnits: each
--     as the game loads it).
-- Each is stood where its moves since it came could have taken it unseen, and counted by the
-- chance it is within its own MOV + reach there (M.arrivalRegion, M.arrivalFrom, M.present): a
-- player knows the chapter's placements and waves, not where an unseen red went. Seen so far is
-- `seen` (unit slot -> charId, botrun's: every red a board showed out of fog this attempt), else
-- the enemies in sight. The planner reads it into each unit's death, so admission prices it
-- (ADR 0529).
-- -> { die(u, x, y, hp): the chance those strikes kill `u` at `hp`, 0 with none in reach;
-- reaches(x, y): whether any of those reds may strike (x, y); unseen: every tile the fog hides;
-- hidden: the same as a set (Board.tileSet) }.
-- Its strikes are kept for the decision: a placed red's by its kit (class, items, level, AI),
-- one strike a kit and tile, from the first of its reds' tiles asked (an estimate: the tile it
-- strikes from, and stats past its level's draw, may differ); an arrival's its own.
-- A sight's odds (sight.odds), or none where a sight carries no odds (a test's bare board).
local function oddsOf(sight) return sight.odds or function() return 0 end end

-- Whether red `u` lives on the field and no one has seen it: not in `seen` (botrun's sightings;
-- nil: the units in sight) and not known (`knows`, sight.knows: a retry remembers it, the judged
-- phase plays it). A ghost was seen (ADR 0455), so it is none.
local function unseenRed(u, seen, knows)
    return u.onField and not u.dead
        and not (seen and seen[u.id] == u.charId or not seen and not u.fogged)
        and not (knows and knows(u))
end

-- The reds of `placed` (sight.garrison's: the chapter placed each before turn 1) a player has not
-- seen (#764, ADR 0529): each still in its slot under its character, on the field, unseen
-- (unseenRed). As an arrival of M.unseenArrivals: { a = { charId, x, y (its placement tile),
-- eventTurn (M.GARRISON_TURN), mov, reach, kit }, unit }, `kit` what its strike reads: its
-- class, items, level and AI.
function M.unseenGarrison(placed, board, seen, knows)
    local byId = {}
    for _, u in ipairs(board.units) do byId[u.id] = u end
    local out = {}
    for _, g in ipairs(placed or {}) do
        local u = byId[g.id]
        if u and u.faction == "red" and u.charId == g.charId and unseenRed(u, seen, knows) then
            local ids = {}   -- board.lua's items: { id, uses }
            for _, it in ipairs(u.items or {}) do ids[#ids + 1] = it.id end
            -- what its strike reads: its class, items, level (its stats) and AI (sight.garrison's)
            local kit = string.format("%s:%s:L%s:%s", tostring(u.classId), table.concat(ids, ","),
                                      tostring(u.level), tostring(g.ai))
            out[#out + 1] = { unit = u, a = { charId = g.charId, x = g.x, y = g.y,
                                              eventTurn = M.GARRISON_TURN, mov = g.mov,
                                              reach = g.reach, kit = kit } }
        end
    end
    return out
end

-- The arrivals of `arrivals` (sight.arrivalUnits') a player has not seen by `turn` (#713 fix 3,
-- ADR 0456): each matched, by character and arrival turn (`arrivalOf`, sight.arrivalOf: the
-- turn botrun stamped it on the board), to a red unit of `board` not matched before. A matched
-- one is kept while it lives on the field unseen: not in `seen` (botrun's sightings; nil: the
-- units in sight) and not known (`knows`, sight.knows: a retry remembers it). An unmatched one
-- is kept when its event runs by this turn's enemy phase and it is not yet on the board
-- (eventTurn <= turn < boardTurn); one that should be on the board and is not never came (the
-- event's guard held it) or is gone. -> { { a = arrival, unit = the matched unit or nil } }
function M.unseenArrivals(arrivals, board, turn, seen, knows, arrivalOf)
    local onBoard = {}
    for _, u in ipairs(board.units) do
        local t = u.faction == "red" and arrivalOf and arrivalOf(u)
        if t and t > 0 then
            local k = u.charId .. "@" .. t
            onBoard[k] = onBoard[k] or {}
            table.insert(onBoard[k], u)
        end
    end
    local out = {}
    for _, a in ipairs(arrivals or {}) do
        if a.eventTurn <= turn then
            local list = onBoard[a.charId .. "@" .. a.boardTurn]
            local u = list and table.remove(list, 1)
            if u then
                if unseenRed(u, seen, knows) then out[#out + 1] = { a = a, unit = u } end
            elseif a.boardTurn > turn then
                out[#out + 1] = { a = a }
            end
        end
    end
    return out
end

-- Where arrival `a` (M.unseenArrivals' entry's) may stand at the enemy phase of `turn`, unseen,
-- to strike (x, y) from, and the chance it is there (#713 fix 3, ADR 0456). A player knows the
-- wave came, not where it went. On its load tile when it arrives this phase (it acts the phase
-- it comes: eventTurn = turn), for certain; none when another unit, `x, y` or an earlier
-- stand-in holds it, since the loader would move it, unread. Else it may be on any tile of its
-- `region` (M.arrivalRegion), each alike. It strikes from the one nearest (x, y) that no other
-- stand-in takes (`used`), and the chance is the share of the region, (x, y) aside, within its
-- MOV + reach of (x, y).
-- `held`: tile key -> the unit on it. -> from ({ x, y }), chance; nil when no tile of the
-- region reaches (x, y).
function M.arrivalFrom(a, unit, turn, x, y, region, held, used)
    local own = unit and unit.id
    if turn - a.eventTurn <= 0 then
        local k = tileKey(a.x, a.y)
        if used[k] or (held[k] and held[k] ~= own) or (a.x == x and a.y == y) then return nil end
        if manhattan(a.x, a.y, x, y) > a.mov + a.reach then return nil end
        return { x = a.x, y = a.y }, 1
    end
    -- the unit's own tile (x, y) is not one the arrival can stand on: it is out of the count
    -- too, else the chance is too low (3 of 10 where it is 3 of 9)
    local from, near, within, tiles = nil, nil, 0, 0
    for _, t in ipairs(region) do
        local d = manhattan(t.x, t.y, x, y)
        if d > 0 then
            tiles = tiles + 1
            if d <= a.mov + a.reach then
                within = within + 1
                if not used[tileKey(t.x, t.y)] and (not near or d < near) then from, near = t, d end
            end
        end
    end
    if not from then return nil end
    return from, within / tiles
end

-- The tiles arrival `a` may stand on unseen at the enemy phase of `turn` (#713 fix 3): every
-- tile of `unseen` its moves since could reach, (turn - eventTurn) x its MOV from the load tile
-- (Manhattan: no terrain, so more tiles than it can reach), that no unit but its own
-- (`unit`) holds (`held`). Empty when it arrives this phase: it stands on its load tile.
function M.arrivalRegion(a, unit, turn, unseen, held)
    local out, own = {}, unit and unit.id
    local moves = turn - a.eventTurn
    if moves <= 0 then return out end
    for _, t in ipairs(unseen) do
        local by = held[tileKey(t.x, t.y)]
        if (not by or by == own) and manhattan(t.x, t.y, a.x, a.y) <= moves * a.mov then
            out[#out + 1] = t
        end
    end
    return out
end

-- A strike's damage `dist` ({ [HP lost] = p }) made by an enemy there with chance `chance`:
-- with 1 - chance it takes nothing. Pure.
function M.present(dist, chance)
    if chance >= 1 then return dist end
    local out = { [0] = 1 - chance }
    for d, p in pairs(dist) do out[d] = (out[d] or 0) + p * chance end
    return out
end

function M.fogRead(board, sight, seen, ask)
    local unseen = sight.unseen and sight.unseen() or {}
    local memo = {}
    -- the unit on each tile, hidden ones too (board.lua reads every unit's tile)
    local held = {}
    for _, u in ipairs(board.units) do
        if u.onField and not u.dead then held[tileKey(u.x, u.y)] = u.id end
    end
    -- every unseen red the game's data puts on the field: { a, unit, e (who strikes: the arrival
    -- as loaded, or the placed red in its slot), key (its strike's memo key), region }
    local threats = {}
    if #unseen > 0 and sight.strike then
        if sight.arrivalUnits then
            local list = M.unseenArrivals(sight.arrivalUnits(), board, board.turn, seen,
                                          sight.knows, sight.arrivalOf)
            for i, p in ipairs(list) do
                p.e, p.key = p.a, "arrival" .. i
                threats[#threats + 1] = p
            end
        end
        if sight.garrison then
            for _, p in ipairs(M.unseenGarrison(sight.garrison(), board, seen, sight.knows)) do
                p.e, p.key, p.kit = p.unit, "kit " .. p.a.kit, true
                threats[#threats + 1] = p
            end
        end
        for _, p in ipairs(threats) do
            p.region = M.arrivalRegion(p.a, p.unit, board.turn, unseen, held)
        end
    end
    local odds = oddsOf(sight)
    -- a placed red's strike is one per kit and tile (the header's estimate); an arrival's is
    -- its own from each tile
    local function struck(u, x, y, p, from)
        local k = u.id .. "@" .. x .. "," .. y .. "/" .. p.key
        if not p.kit then k = k .. "<" .. from.x .. "," .. from.y end
        local f = memo[k]
        if not f then
            f = (ask or sight.strike)(u, p.e, x, y, nil, from)
            memo[k] = f
        end
        return f.takenDist
    end
    local function die(u, x, y, hp)
        if hp <= 0 then return 0 end
        local dists = {}
        -- a tile one enemy is stood on for this read holds no other
        local used = {}
        for _, p in ipairs(threats) do
            local from, chance = M.arrivalFrom(p.a, p.unit, board.turn, x, y, p.region, held, used)
            if from then
                used[tileKey(from.x, from.y)] = true
                dists[#dists + 1] = M.present(struck(u, x, y, p, from), chance)
            end
        end
        if #dists == 0 then return 0 end
        return (odds(dists, hp))
    end
    -- whether any unseen red read may stand within its reach of (x, y): the same region and
    -- reach die() reads (M.arrivalFrom), with no strike asked
    local function reaches(x, y)
        for _, p in ipairs(threats) do
            if M.arrivalFrom(p.a, p.unit, board.turn, x, y, p.region, held, {}) then
                return true
            end
        end
        return false
    end
    return { die = die, reaches = reaches, unseen = unseen, hidden = Board.tileSet(unseen) }
end

-- the phase's strike memo (defined below, with its exact key: strikeKey)
local strike

-- `opts`: botrun's memory of the run (M.candidates' opts), nil for none; the context keeps what
-- every reader of it shares: `neverSeen`, the tiles never seen this attempt (objectiveTile's fog
-- march)
local function context(board, sight, opts)
    local cache = sight.cache or {}
    cache.attacks, cache.strikes = cache.attacks or {}, cache.strikes or {}
    local ctx = { sight = sight, map = board.map, actors = {}, enemies = {}, blues = {}, standing = {},
                  onField = {}, attacks = cache.attacks, strikes = cache.strikes, reaches = {},
                  worsts = {}, exposures = {}, routeLosses = {}, jobPrices = {}, options = {}, priced = {}, breaches = {}, keyed = {}, talks = {},
                  talkTiles = {}, openers = {}, scopes = {}, floods = {}, rescueTiles = {}, carried = {},
                  -- our units the berserk phase after this player phase moves (Board.berserks),
                  -- each a threat to a tile as a red is (exposure, ADR 0544), and the tiles each
                  -- strikes (M.berserkReaches' memo)
                  berserkers = {}, berserkReach = {} }
    local o = sight.objective
    if o and o.kind == "seize" and o.tile then ctx.seizeTile = o.tile end
    -- the map the phase memos are kept on (sight.mapKey): a door or wall the phase opened
    ctx.mapKey = sight.mapKey and sight.mapKey() or "-"
    ctx.neverSeen = opts and opts.neverSeen
    ctx.enemies, ctx.threats = M.enemiesOf(board, sight)
    -- the fog read (M.fogRead), built when first asked: ctx.seen is M.candidates' opts.seen
    local fog
    ctx.fogRead = function()
        -- its strikes through the phase's memo (strike, strikeKey): a later decision on a board
        -- the strike cannot tell apart asks the game nothing (#843's cost)
        fog = fog or M.fogRead(board, sight, ctx.seen, function(u, e, x, y, slot, from)
            return strike(ctx, u, e, x, y, slot, from)
        end)
        return fog
    end
    for _, u in ipairs(board.units) do
        -- a carried unit (Rescue): off the field, at its carrier's tile, by its id
        if u.carriedBy and not u.dead then ctx.carried[u.id] = u end
        if u.onField then
            ctx.onField[#ctx.onField + 1] = u
            ctx.standing[tileKey(u.x, u.y)] = u
            if u.faction == "blue" then ctx.blues[#ctx.blues + 1] = u end
            if u.faction == "blue" and Board.canAct(u) then
                ctx.actors[#ctx.actors + 1] = u
            end
            if u.faction == "blue" and u.status and Board.berserks(u.status, u.state, 0) then
                ctx.berserkers[#ctx.berserkers + 1] = u end
        end
    end
    table.sort(ctx.actors, function(a, b) return a.slot < b.slot end)
    -- the max HP a heal fills to, as the game reads it (the board's maxhp is the raw stat): for
    -- every unit on the field, the enemy a terrain heal fills too (planner's M.healed)
    if sight.maxHps then sight.maxHps(ctx.onField) end
    return ctx
end

-- An attack's key: what FE8's simulation reads for it -- both fighters (unitKey), our tile, the
-- enemy's tile, the map (ctx.mapKey: the phase memo outlives a door the phase opens), and every
-- other unit within support range of either fighter (support bonuses move with them). An
-- action elsewhere leaves it standing.
local function attackKey(ctx, u, e, x, y, slot)
    local parts = { unitKey(u), slot or "-", x, y, unitKey(e), e.x, e.y, ctx.mapKey, "near" }
    for _, o in ipairs(ctx.onField) do
        if o ~= u and o ~= e and (manhattan(o.x, o.y, x, y) <= SUPPORT_RANGE
                or manhattan(o.x, o.y, e.x, e.y) <= SUPPORT_RANGE) then
            parts[#parts + 1] = o.id .. "@" .. tileKey(o.x, o.y)
        end
    end
    return table.concat(parts, ";")
end

-- Which reds can change an enemy's strike, as strikeKey keeps them (#671, ADR 0431). The strike is
-- the AI's whole decision for `e` against our unit `u` on a tile (sight.strike), and the game
-- reads a red three ways there:
--  * A tile in `e`'s movement and within its weapon's range of the struck tile is a candidate
--    unless a unit stands on it, and its score counts the units within 3 of it
--    (cp_battle.c AiSimulateBestBattleAgainstTarget, AiGetFriendZoneCombatPositionScoreComponent
--    via AiGetCombatPositionScore). So a red within range + 3 of the struck tile.
--  * The score also takes the danger map (gBmMapOther / 8, filled for every decision by
--    AiInitDangerMap, cp_decide.c, no config gate) from AiFillDangerMap (cp_0803E2F4.c): the
--    movement flood and weapon reach of each unit that is not `e`'s ally (a blue or a green;
--    GenerateMovementMap, bmidoten.c, stops at a unit of the other side, so a red blocks it;
--    a hidden unit is not on the unit map, RefreshUnitsOnBmMap, bmmap.c). The weapon it takes
--    is the strongest seen so far by ANY unit (its `item` is never reset), so the reach used
--    here is the widest of every non-red unit's. A red changes a candidate tile's danger only
--    if it is within mov(b) of such a unit b, and b's flood plus reach can reach a tile within
--    range of the struck tile: mov(b) + reach + range(e) >= its distance to that tile.
--  * Before the script, `e` heals or escapes (DecideHealOrEscape: the nearest heal point reads
--    the allies on tiles in its movement), and a script action may steal from a tile beside a
--    target: allies within its movement, so a red within mov(e) + 1 of `e`.
-- A red beyond all three cannot change the strike. `e` reads reds elsewhere through a staff, a
-- ballista, or an AI script that decides on one (sight.readsReds), and its range is unknown
-- with no weapon: those key the whole board (`false`). The range is sight.itemReach's, every
-- weapon item in the bag, not `sight.weapons` (a seal on the tile drops a magic weapon there,
-- which the game's candidate loop still counts).
local STRIKE_ZONE = 3
local function strikeScope(ctx, e)
    local scope = ctx.scopes[e.id]
    if scope ~= nil then return scope end
    local s = ctx.sight
    scope = false
    if s.itemReach and s.readsReds then
        local range = s.itemReach(e)
        if range > 0 and not s.readsReds(e) then
            scope = { range = range, near = s.mov(e) + 1 }
        end
    end
    ctx.scopes[e.id] = scope
    return scope
end

-- The widest weapon reach of any unit that is not red: what AiFillDangerMap takes for each.
-- ctx.onField holds every unit the game's loop counts: it skips US_HIDDEN, US_DEAD,
-- US_NOT_DEPLOYED and US_BIT16 (cp_0803E2F4.c AiFillDangerMap), onField drops US_HIDDEN,
-- US_NOT_DEPLOYED, US_RESCUED and US_DEAD (board.lua OFF_FIELD), and a rescue sets US_HIDDEN
-- with US_RESCUED and a drop clears both (bmunit.c UnitRescue, UnitDrop). So the
-- key's units are the game's or more, never fewer.
local function dangerReach(ctx)
    local far = ctx.dangerFar
    if far then return far end
    far = 0
    for _, o in ipairs(ctx.onField) do
        if o.faction ~= "red" then far = math.max(far, ctx.sight.itemReach(o)) end
    end
    ctx.dangerFar = far
    return far
end

-- A strike's key: the exchange, the map (ctx.mapKey), every unit that is not red, and the reds
-- the enemy's strike can read (strikeScope); `e` itself is always in it.
local function strikeKey(ctx, u, e, x, y, slot)
    local parts = { unitKey(u), x, y, slot or "-", unitKey(e), e.x, e.y, ctx.mapKey, "board" }
    local scope = strikeScope(ctx, e)
    local flooders
    if scope then
        -- the non-red units whose danger can reach this strike's tiles, with their flood's radius:
        -- the same for every strike on this tile at this range, so read once per board (ctx)
        local fk = scope.range .. ":" .. tileKey(x, y)
        flooders = ctx.floods[fk]
        if not flooders then
            flooders = {}
            local reach = dangerReach(ctx) + scope.range
            for _, o in ipairs(ctx.onField) do
                if o.faction ~= "red" then
                    local mov = ctx.sight.mov(o)
                    if mov + reach >= manhattan(o.x, o.y, x, y) then
                        flooders[#flooders + 1] = { o = o, mov = mov }
                    end
                end
            end
            ctx.floods[fk] = flooders
        end
    end
    for _, o in ipairs(ctx.onField) do
        local keep = o.faction ~= "red" or o == e or not scope
            or manhattan(o.x, o.y, x, y) <= scope.range + STRIKE_ZONE
            or manhattan(o.x, o.y, e.x, e.y) <= scope.near
        if not keep then
            for _, f in ipairs(flooders) do
                if manhattan(o.x, o.y, f.o.x, f.o.y) <= f.mov then keep = true; break end
            end
        end
        if keep then parts[#parts + 1] = unitKey(o) .. "@" .. tileKey(o.x, o.y) end
    end
    return table.concat(parts, ";")
end

local function remembered(memo, k, ask)
    local v = memo[k]
    if v == nil then
        v = ask() or false
        memo[k] = v
    end
    return v or nil
end

-- Our attack from (x, y) on `e` with the weapon in item `slot` (nil when it does not reach),
-- and `e`'s own strike on `u` there, `u` holding the weapon in `slot` (nil: as it is) after
-- striking with it.
local function attack(ctx, u, e, x, y, slot)
    return remembered(ctx.attacks, attackKey(ctx, u, e, x, y, slot),
        function() return ctx.sight.attack(u, e, x, y, slot) end)
end
-- `from` (optional, { x, y }): `e` stood there first (sight.strike's own `from`), as a way's
-- holder that struck a stop before reads from where that strike left it (legLive).
function strike(ctx, u, e, x, y, slot, from)
    local ask = function() return ctx.sight.strike(u, e, x, y, slot, from) end
    local k = strikeKey(ctx, u, e, x, y, slot) .. (from and ("<" .. tileKey(from.x, from.y)) or "")
    -- PT_STRIKECHECK=1 only (sight.strikeCheck is the run's log, nil otherwise): a memo hit
    -- also runs the strike on this board, as the whole-board key did, and a read that differs
    -- is logged and replaced by the fresh one, so it is logged once
    local log, kept = ctx.sight.strikeCheck, ctx.strikes[k]
    if log and kept ~= nil then
        local fresh = ask()
        if not Json.same(kept or nil, fresh) then
            -- the fields that differ: a read is numbers and tables, with number keys Json.encode refuses
            local fields, all = {}, {}
            for f in pairs(kept or {}) do all[f] = true end
            for f in pairs(fresh or {}) do all[f] = true end
            for f in pairs(all) do
                if not Json.same((kept or {})[f], (fresh or {})[f]) then fields[#fields + 1] = tostring(f) end
            end
            table.sort(fields)
            log[#log + 1] = ("strike memo: enemy %s striking %s at %d,%d (slot %s) read differently "
                .. "from the memo and on this board (%s): strikeKey left out a unit the AI reads "
                .. "(bot.lua strikeScope)"):format(tostring(e.id), tostring(u.id), x, y,
                tostring(slot), #fields > 0 and table.concat(fields, ",") or "one read is nil")
            ctx.strikes[k] = fresh or false
        end
        return fresh
    end
    return remembered(ctx.strikes, k, ask)
end

-- sight.reach, with the unit's own tile always in it (attacking or waiting where it stands),
-- and the tiles our own units stand on (FE8's movement map passes through them; endTiles).
local function reachOf(ctx, u)
    local r = ctx.reaches[u.id]
    if r then return r end
    r = {}
    local own = false
    for _, t in ipairs(ctx.sight.reach(u, true) or {}) do
        r[#r + 1] = t
        if t.x == u.x and t.y == u.y then own = true end
    end
    if not own then r[#r + 1] = { x = u.x, y = u.y } end
    -- a re-listing's unit (M.candidates' opts.tiles): only the tiles the plan's changes opened
    -- to it, so every act built over its reach is one its board menu could not hold
    local only = ctx.tiles and ctx.tiles[u.id]
    if only then
        local kept = {}
        for _, t in ipairs(r) do
            if only[tileKey(t.x, t.y)] then kept[#kept + 1] = t end
        end
        r = kept
    end
    ctx.reaches[u.id] = r
    return r
end

local function canSeize(ctx, u) return ctx.sight.canSeize(u) end

-- Whether threat `e` can strike (x, y) next phase: a red by the game's own danger zone for it
-- (sight.threat); our berserked unit (ctx.berserkers) by its own reach and weapons
-- (M.berserkReaches), as the game's danger zone counts the other faction's units only
-- (bmidoten.c GenerateDangerZoneRange).
local function reaches(ctx, e, x, y)
    if e.faction == "blue" then return M.berserkReaches(ctx, e, x, y) end
    return ctx.sight.threat(e)(x, y) > 0
end

-- Whether our berserked unit `e` strikes (x, y) in the berserk phase: some tile it may end on
-- (sight.reach) has a weapon of its in range of it (Board.weaponFor, the game's range test).
-- Memoised per unit and tile on ctx (berserkReach). A bound, as the danger zone is: the AI's
-- own pick of target and tile is the judged phase's (ADR 0432), which confirms the plan.
function M.berserkReaches(ctx, e, x, y)
    local memo = ctx.berserkReach[e.id] or {}
    ctx.berserkReach[e.id] = memo
    local k = tileKey(x, y)
    if memo[k] == nil then
        local weapons, hit = ctx.sight.weapons(e) or {}, false
        for _, t in ipairs(ctx.sight.reach(e) or {}) do
            if Board.weaponFor(weapons, t.x, t.y, x, y) then
                hit = true
                break
            end
        end
        memo[k] = hit
    end
    return memo[k]
end

-- The charIds whose death ends the game, as a set (charId -> true): the game's own list,
-- sight.objective.gameOver (a lord's death quote sets EVFLAG_GAMEOVER). The planner and botrun
-- both read it from here.
function M.gameOver(sight)
    local set = {}
    for _, c in ipairs(sight.objective and sight.objective.gameOver or {}) do set[c] = true end
    return set
end

local listed = Board.listed

-- A resolved claim's `vs` against an enemy on the board.
local function matchesVs(vs, e)
    if vs == "all" then return true end
    if vs == "boss" then return e.isBoss end
    return listed(vs, e.classId)
end

-- The nearest enemy `vs` names that reaches (x, y), and its distance; nil when none does.
-- A wall's approach and a terrain claim's hold are both "a tile those enemies reach".
local function nearestReaching(ctx, vs, x, y)
    local best, bestD
    for _, e in ipairs(ctx.enemies) do
        local d = manhattan(x, y, e.x, e.y)
        if matchesVs(vs, e) and (not bestD or d < bestD) and reaches(ctx, e, x, y) then
            best, bestD = e, d
        end
    end
    return best, bestD
end

-- The tiles `u` can end on: its reach, less every tile another unit stands on, and less the
-- seize tile for a unit that cannot Seize there -- unless it already stands on it: its own
-- tile is always left, so a unit boxed in on the throne still has somewhere to wait.
-- A tile an ally who has yet to act stands on is left in: the plan may move that ally first
-- (vacated, below; the planner holds the act until it has), unless ctx.freeOnly is set
-- (candidates' second march and retreat). Manchego Stars ch03: the corner's safe tiles held our
-- lightest hitters, and Braulo, the heaviest, never reached the boss.
local function vacated(ctx, u, x, y)
    local there = ctx.standing[tileKey(x, y)]
    if there and there ~= u and there.faction == "blue" and Board.canAct(there) then return there end
    return nil
end

local function endTiles(ctx, u)
    local s = ctx.seizeTile
    local barred = s and not canSeize(ctx, u)
    local out = {}
    for _, t in ipairs(reachOf(ctx, u)) do
        local there = ctx.standing[tileKey(t.x, t.y)]
        local own = t.x == u.x and t.y == u.y
        if (not there or there == u or (not ctx.freeOnly and vacated(ctx, u, t.x, t.y)))
            and (own or not (barred and t.x == s.x and t.y == s.y)) then
            out[#out + 1] = t
        end
    end
    return out
end

-- Where `u` may Wait: its end tiles, and for a unit that cannot Seize none on or beside the
-- seize tile (needsToStepOff) while any other is left -- it aims at the throne, it does not
-- stand in the lord's way to it.
-- An avoid claim on `u` keeps it off every tile an enemy its `vs` names reaches, while any
-- other is left -- and not on a stalled board (ctx.stalled), where a careful player that has
-- stopped making progress takes the least it must (vanilla Ch5: Natasha dead, every unit
-- kept out of Joshua's reach between them and the boss, the same board for ten turns).
local function outOfReach(ctx, u, tiles)
    if ctx.stalled then return tiles end
    local vs = {}
    for _, c in ipairs(ctx.style.avoids or {}) do
        if listed(c.units, u.charId) then vs[#vs + 1] = c.vs end
    end
    if #vs == 0 then return tiles end
    return M.keepOr(tiles, function(t)
        for _, v in ipairs(vs) do
            if nearestReaching(ctx, v, t.x, t.y) then return false end
        end
        return true
    end)
end

-- A talker's spot (sendStagers' `wait`: a release's stand-on goal) is held for it: no other
-- unit waits there while any other tile is left. A striker sent to the door ended on the spot,
-- the nearest tile it could reach, and the talker stood 1-3 short of it for eleven turns while
-- the door waited for her (vanilla Ch14 s4007 a2, `d766b`: L'Arachel's (22,19), turns 3-13).
-- (M.keepOr is defined below; these call it at run time, after the chunk has loaded.)
-- `u`'s own spot is never held from it, though another talker (another recruit's) may share it.
-- A talker sent to the door with no spot (kind STAGE, met beside it) holds nothing.
-- M fields, not locals: bot.lua is at Lua's top-level local ceiling.
function M.offHeldSpots(ctx, u, tiles)
    local goals = ctx.exploreGoal or {}
    local own = goals[u.id]
    own = own and own.release and own.kind == nil and tileKey(own.x, own.y)
    local held = {}
    for id, g in pairs(goals) do
        if id ~= u.id and g.release and g.kind == nil and tileKey(g.x, g.y) ~= own then
            held[tileKey(g.x, g.y)] = true
        end
    end
    if next(held) == nil then return tiles end
    return M.keepOr(tiles, function(t) return not held[tileKey(t.x, t.y)] end)
end

-- Of `tiles`, those `keep` passes, or every tile when none does: waitTiles' filters keep a
-- unit off a tile while any other is left, never boxed in with nowhere to wait.
function M.keepOr(tiles, keep)
    local out = {}
    for _, t in ipairs(tiles) do
        if keep(t) then out[#out + 1] = t end
    end
    return #out > 0 and out or tiles
end

local function waitTiles(ctx, u)
    local tiles, s = M.offHeldSpots(ctx, u, outOfReach(ctx, u, endTiles(ctx, u))), ctx.seizeTile
    if not s or canSeize(ctx, u) then return tiles end
    return M.keepOr(tiles, function(t) return not M.needsToStepOff(t, s) end)
end

-- The tiles `u` may strike `e` from: anywhere it may end when `e` stands on the seize tile
-- (the boss on the throne is reached from its approach), else only where it may wait.
local function strikeTiles(ctx, u, e)
    local s = ctx.seizeTile
    if s and e.x == s.x and e.y == s.y then return endTiles(ctx, u) end
    return waitTiles(ctx, u)
end

-- `u`'s march grid to `goal` (sight.march, kept per class and tile for the board): its OWN
-- movement costs, as a flier's crosses the cliffs a walker's leaves nil (#730). nil when the
-- caller has no grid.
local function fieldFor(ctx, goal, u, open)
    if not (goal and u and ctx.sight.march) then return nil end
    return ctx.sight.march(u, goal, open)
end

-- The style's claim entries in `field` that name `u` (a carry, answer or wall's units).
local function claimsOn(ctx, field, u)
    local out = {}
    for _, c in ipairs(ctx.style[field] or {}) do
        if listed(c.units, u.charId) then out[#out + 1] = c end
    end
    return out
end

-- Whether threat `a` is unit `b` (nil: none): by id, as a fogged red's ghost in ctx.threats is a
-- copy of the board's unit (enemiesOf), so the identity of the two tables says nothing. The
-- spared target of worstCase, counterOn and dieAt is matched by it.
local function sameUnit(a, b) return b ~= nil and a ~= nil and a.id == b.id end

-- What can strike `u` next enemy phase if it ends on (x, y): per enemy seen or remembered
-- (ctx.threats) that reaches
-- the tile, that enemy (`by`) and its own strike there (sight.strike: the AI's weapon), `u`
-- holding the weapon in `slot` when it struck with that one. And per unit of the army the berserk
-- phase before it moves (ctx.berserkers), its strike there too (ADR 0544): the game's danger
-- map counts reds only, so a tile it reaches is read whatever sight.danger says. Without it no
-- menu saw a berserked ally, and every tile a unit was offered was in its reach (vanilla Ch14
-- s4002 a4, turn 10: L'Arachel's two tiles, both beside a berserked Cormag).
local function exposure(ctx, u, x, y, slot)
    local k = u.id .. "@" .. tileKey(x, y) .. "/" .. (slot or "-")
    local list = ctx.exposures[k]
    if list then return list end
    list = {}
    if ctx.sight.danger(x, y) > 0 then
        for _, e in ipairs(ctx.threats) do
            if reaches(ctx, e, x, y) then
                list[#list + 1] = { by = e, f = strike(ctx, u, e, x, y, slot) }
            end
        end
    end
    for _, e in ipairs(ctx.berserkers) do
        if e.id ~= u.id and reaches(ctx, e, x, y) then
            list[#list + 1] = { by = e, f = strike(ctx, u, e, x, y, slot) }
        end
    end
    ctx.exposures[k] = list
    return list
end

-- exposure() as an act carries it for the planner (its `exposure`, its Drop's `dropExposure`):
-- per striker, its id and the damage its strike deals (`dist`)
local function exposureOf(ctx, u, x, y, slot)
    local out = {}
    for _, s in ipairs(exposure(ctx, u, x, y, slot)) do
        out[#out + 1] = { id = s.by.id, dist = s.f.takenDist }
    end
    return out
end

-- The enemy phase's worst case for `u` ending on (x, y): {sum, max} of each reaching enemy's
-- damage, `spared` (a sure kill's target) left out.
local function worstCase(ctx, u, x, y, spared)
    local k = u.id .. "@" .. tileKey(x, y) .. "-" .. (spared and spared.id or "")
    local w = ctx.worsts[k]
    if w then return w end
    w = { sum = 0, max = 0 }
    for _, s in ipairs(exposure(ctx, u, x, y)) do
        if not sameUnit(s.by, spared) then
            local dmg = s.f.takenWorst
            w.sum, w.max = w.sum + dmg, math.max(w.max, dmg)
        end
    end
    ctx.worsts[k] = w
    return w
end

-- `tiles`, safest first: the lowest worst case, then the fewest enemies the game's danger zone
-- has reaching the tile (sight.danger: those in sight, remembered ones and ghosts), the unit's
-- own tile first on a tie (holding costs nothing), then the most ground by `gain(x, y)` when
-- given (a step aside's, the retreat's), then board order. safest is its first.
-- A worst case of 0 where an enemy reaches says only that the AI is read to pass the unit by,
-- a read the fog or a misread can break; where none reaches, no enemy the player knows of can
-- strike. So it ranks above holding: board order alone put a 1-HP Syrene on tiles where a
-- fogged Warrior then struck, ten unreached tiles left (vanilla Ch19 s4009, #764, ADR 0505).
local function bySafety(ctx, u, tiles, gain)
    local out = {}
    for i, t in ipairs(tiles) do
        out[i] = { t = t, i = i, sum = worstCase(ctx, u, t.x, t.y, nil).sum,
                   d = ctx.sight.danger(t.x, t.y),
                   own = t.x == u.x and t.y == u.y, g = gain and gain(t.x, t.y) or 0 }
    end
    table.sort(out, function(a, b)
        if a.sum ~= b.sum then return a.sum < b.sum end
        if a.d ~= b.d then return a.d < b.d end
        if a.own ~= b.own then return a.own end
        if a.g ~= b.g then return a.g > b.g end
        return a.i < b.i
    end)
    for i, o in ipairs(out) do out[i] = o.t end
    return out
end

local function safest(ctx, u, tiles) return bySafety(ctx, u, tiles)[1] end

-- The tiles of `tiles` the gate lets `u` end on (no target: a wait, a march's step, a heal's)
local function gated(ctx, u, tiles, gate)
    local out = {}
    for _, t in ipairs(tiles) do
        if gate(ctx, u, t.x, t.y, nil) then out[#out + 1] = t end
    end
    return out
end

-- Whether a style lets `u` end its move on (x, y), `spared` left out of the worst case and
-- `spent` (the attack's own counter, f.counterWorst) already off its HP. An attack whose
-- counter alone can kill is refused before any gate is asked (every style but greedy; a known
-- break of ADR 0396).
-- bold's gate never weighs the enemy phase, so it asks for no strike to do so.
local GATES = {
    careful = function(ctx, u, x, y, spared, spent)
        return worstCase(ctx, u, x, y, spared).sum < u.hp - (spent or 0)
    end,
    even = function(ctx, u, x, y, spared, spent)
        return worstCase(ctx, u, x, y, spared).max < u.hp - (spent or 0)
    end,
    bold = function() return true end,
}

local function action(u, tile, act, target, slot)
    return { unit = u.charId, unitId = u.id, move = { x = tile.x, y = tile.y }, act = act,
             target = target and target.charId, targetId = target and target.id, slot = slot }
end

-- An attack option's act: its tile, target and weapon.
local function strikeAct(u, c) return action(u, c.tile, "attack", c.target, c.slot) end

-- True if attack candidate c beats b: a priority target, an answered class, sure kill, kill
-- chance, expected damage, boss, low HP.
local function betterAttack(c, b)
    if c.first ~= b.first then return c.first end
    if c.answered ~= b.answered then return c.answered end
    if c.sure ~= b.sure then return c.sure end
    if c.killChance ~= b.killChance then return c.killChance > b.killChance end
    if c.expected ~= b.expected then return c.expected > b.expected end
    if c.target.isBoss ~= b.target.isBoss then return c.target.isBoss end
    return c.target.hp < b.target.hp
end

-- What our counter does to the enemies `want` names that strike `u` ending on (x, y) holding the
-- weapon in `slot` (nil: the one it holds): the chance it kills, and the chance it hurts
-- (sight.odds of the strike's counterDist), summed over them. The one read of a held weapon's
-- counter, as the bait's boss and the sparing menus' recruits ask it (#641, #730). `spared`: a
-- target the attack kills for sure, whose strike never comes.
local function counterOn(ctx, u, x, y, slot, want, spared)
    local kill, dealt = 0, 0
    for _, s in ipairs(exposure(ctx, u, x, y, slot)) do
        if not sameUnit(s.by, spared) and want(s.by) and s.f and s.f.counterDist then
            local k, d = oddsOf(ctx.sight)({ s.f.counterDist }, s.by.hp)
            kill, dealt = kill + k, dealt + d
        end
    end
    return kill, dealt
end

-- `u`'s chance to die ending on (x, y) holding `slot` with `hp` left (nil: its HP now; an attack's
-- is what its target's counter leaves), summed over what strikes it there (the strikes' own
-- takenDist; an overcount where two strikes share one death, which only orders). `spared`: a
-- target the attack kills for sure, whose strike never comes (worstCase's own treatment).
-- `pick` (optional): the strike to read for each exposure entry, nil to leave it out (a job's
-- way reads only some reds on a later stop, legLive); default its own.
local function strikeDie(ctx, f, hp) return (oddsOf(ctx.sight)({ f.takenDist }, hp)) end
local function dieAt(ctx, u, x, y, slot, hp, spared, pick)
    local die = 0
    for _, s in ipairs(exposure(ctx, u, x, y, slot)) do
        local f = s.f
        if pick then f = pick(s) end
        if not sameUnit(s.by, spared) and f and f.takenDist then
            die = die + strikeDie(ctx, f, hp or u.hp)
        end
    end
    return die
end

-- `u`'s wait on `tile` holding the weapon in bag slot `slot`: the act's `slot` and its key's
-- too; the harness equips it before the Wait and the judged phase arms the unit with it. Slot 0
-- (or nil) is the weapon the unit fights with already (the game equips the first usable one,
-- GetUnitEquippedWeapon): a plain Wait. The one owner of that act, for the bait and the gentle wait.
local function waitHolding(u, tile, slot)
    local a = action(u, tile, "wait")
    if slot and slot > 0 then a.slot, a.slotKey = slot, true end
    return a
end

-- An attack option's act, with what a strike carries (its forecast, what it spends, the target's
-- priority) and, under a price on uses, the charge its weapon pays over the cheapest one that
-- makes the same strike (#642). The one owner of that act: proposeOne's picks and its spares, and
-- sparingStrikes' attacks.
local function strikeActOf(u, c)
    local a = strikeAct(u, c)
    a.f, a.spent, a.first = c.f, c.spent, c.first
    if c.charge then a.useCharge, a.useCost = c.charge, (c.f.wear or 0) * c.charge end
    return a
end

-- The key of a strike's spot, one target from one tile: what a pick's dedupe, a weapon price's
-- group (proposeOne's `others`) and the sparing menu's group all read.
local function spotKey(targetId, x, y) return targetId .. "@" .. tileKey(x, y) end

-- Who the sparing menus protect: the recruits (ctx.recruits, or ctx.looseRecruits, owed with no
-- talker yet, whose fall is a forfeit all the same), asked of `u` only when it holds two weapons or
-- more and the board has any recruit. -> a test of an enemy, or nil
local function sparingRecruit(ctx, u)
    if #ctx.sight.weapons(u) < 2 or (next(ctx.recruits) == nil and next(ctx.looseRecruits) == nil) then
        return nil
    end
    return function(e) return Goals.isRecruit(ctx, e.id) end
end

-- The acts of `u` that spare a recruit (#730, ADRs 0451, 0453): per spot, where our counter
-- would fell a recruit striking `u` on (x, y) holding `slot` (nil: the first usable weapon), the
-- same act holding another of the spot's `slots`, when the recruits' fall plus `u`'s own death
-- there is less than with the weapon held now by more than Goals.DUST. Per spot the least wins;
-- the M.GENTLE (or `cap`) best over all spots are offered (the cap is per menu: waits and strikes each),
-- since each is a judged phase in the mend. A range-2 bow against a recruit's melee strike
-- answers nothing: the no-counter choice a player has. A spot no recruit can reach is skipped
-- before any strike is read (the cost bound: boards with no recruit near cost nothing).
-- spots: { x, y, slot, slots = { slot... }, make = function(slot) -> act,
--          after = function(slot) -> the HP `u` enters the enemy phase with, the enemy a sure
--          kill spares (an attack's: its counter taken; nil: a wait's, `u`'s HP now) }
-- -> the acts, each labelled "gentle"
local function sparingPicks(ctx, u, recruit, spots, cap)
    local function reached(x, y)
        for _, e in ipairs(ctx.threats) do
            if recruit(e) and reaches(ctx, e, x, y) then return true end
        end
        return false
    end
    local function cost(p, slot)
        local hp, spared
        if p.after then hp, spared = p.after(slot) end
        return (counterOn(ctx, u, p.x, p.y, slot, recruit, spared))
            + dieAt(ctx, u, p.x, p.y, slot, hp, spared)
    end
    local picks = {}
    for _, p in ipairs(spots) do
        local spared = p.after and select(2, p.after(p.slot)) or nil
        if reached(p.x, p.y) and counterOn(ctx, u, p.x, p.y, p.slot, recruit, spared) > Goals.DUST then
            local base, pick, least = cost(p, p.slot), nil, nil
            for _, slot in ipairs(p.slots) do
                local c = cost(p, slot)
                if c < base - Goals.DUST and (not least or c < least) then pick, least = slot, c end
            end
            if pick then
                local b = p.make(pick)
                b.why = "gentle"
                picks[#picks + 1] = { a = b, c = least, i = #picks }
            end
        end
    end
    table.sort(picks, function(p, q)
        if p.c ~= q.c then return p.c < q.c end
        return p.i < q.i
    end)
    local out = {}
    for i = 1, math.min(cap or M.GENTLE, #picks) do out[i] = picks[i].a end
    return out
end

-- (The spot builders hang off M: bot.lua's chunk is at Lua's 200-local cap.)
-- sparingPicks' spot for `u`'s plain wait `a` (none for a wait that holds a slot or moves on by
-- Canto): the wait holding each weapon after the first usable one.
function M.waitSpot(ctx, u, a)
    if a.act ~= "wait" or a.slot or a.canto then return nil end
    local weapons, later = ctx.sight.weapons(u), {}
    for i = 2, #weapons do later[#later + 1] = weapons[i].slot end
    return { x = a.move.x, y = a.move.y, slots = later,
             make = function(slot) return waitHolding(u, a.move, slot) end }
end

-- The waits of `u` that spare a recruit (#730, ADR 0451): each tile a wait of `u` already ends
-- on, the wait holding another bag slot (sparingPicks).
local function sparingWaits(ctx, u, acts)
    local recruit = sparingRecruit(ctx, u)
    if not recruit then return {} end
    local spots, done = {}, {}
    for _, a in ipairs(acts) do
        local k = tileKey(a.move.x, a.move.y)
        local spot = not done[k] and M.waitSpot(ctx, u, a)
        if spot then
            done[k] = true
            spots[#spots + 1] = spot
        end
    end
    return sparingPicks(ctx, u, recruit, spots)
end

-- attackOptions' `options` by spot (spotKey: one target from one tile), each spot's options one
-- per weapon, and the spots in their first option's order. -> groups, order
function M.strikeGroups(options)
    local groups, order = {}, {}
    for _, c in ipairs(options) do
        local k = spotKey(c.target.id, c.tile.x, c.tile.y)
        if not groups[k] then groups[k] = {}; order[#order + 1] = k end
        table.insert(groups[k], c)
    end
    return groups, order
end

-- sparingPicks' spot for `u`'s strikes on one target from one tile (`here`: attackOptions'
-- options there, one per weapon), the weapon held being `base`'s (the act kept there) or, on a
-- tile no act took, the one betterAttack keeps. A weapon the attack can break is never the
-- sparing one (sparingStrikes says why).
function M.strikeSpot(u, here, base)
    local held, byslot = base and base.slot, {}
    for _, c in ipairs(here) do
        byslot[c.slot] = c
        if not base and (not held or betterAttack(c, byslot[held])) then held = c.slot end
    end
    local slots = {}
    for _, c in ipairs(here) do
        local it = u.items and u.items[c.slot + 1]
        local breaks = it and it.uses and it.uses <= (c.f.hits or 1)
        if c.slot ~= held and not breaks then slots[#slots + 1] = c.slot end
    end
    return {
        x = here[1].tile.x, y = here[1].tile.y, slot = held, slots = slots,
        make = function(slot) return strikeActOf(u, byslot[slot]) end,
        after = function(slot)
            local c = byslot[slot]
            return u.hp - (c.spent or 0), c.sure and c.target or nil
        end }
end

-- The attacks of `u` that spare a recruit (#730, ADR 0453): its attack on each target from each
-- tile its options reach, holding the weapon that spares it where the pick kept there (or the one
-- betterAttack would keep, on a tile no pick took) would have the counter fell it. proposeOne
-- keeps one strike per target and kind, deduped by tile and target without a slot, and none reads
-- a recruit's counter: the unit that struck this turn holds that weapon into the enemy phase. The
-- judge decides the trade: a weaker weapon may fail the kill. `options`: attackOptions' (priced).
-- Its own cap, M.GENTLE: a unit strikes or waits, never both, so the two menus do not share a plan.
-- A strike's own cost is read where the attack leaves the unit: on the HP its target's counter
-- leaves it (the option's `spent`), the target a sure kill spared; a weapon whose uses the attack
-- can spend entirely is never the sparing one, since the game equips the next usable after it
-- breaks and the read would be of the wrong weapon. A wall's strike (no target) is no counter.
local function sparingStrikes(ctx, u, acts, options)
    local recruit = sparingRecruit(ctx, u)
    if not recruit then return {} end
    local kept = {}
    for _, a in ipairs(acts) do
        if a.act == "attack" and a.targetId then
            kept[spotKey(a.targetId, a.move.x, a.move.y)] = a
        end
    end
    local groups, order = M.strikeGroups(options)
    local spots = {}
    for _, k in ipairs(order) do spots[#spots + 1] = M.strikeSpot(u, groups[k], kept[k]) end
    local out = sparingPicks(ctx, u, recruit, spots)
    -- the slot is the key's too (Planner.key): another weapon, another act
    for _, a in ipairs(out) do a.slotKey = true end
    return out
end

-- A priority claim's enemy, or under a keys claim one the game says holds a key or lockpick
-- (sight.holdsKey): struck before the rest.
local function isPriority(ctx, e)
    for _, c in ipairs(ctx.style.priorities or {}) do
        if matchesVs(c.vs, e) then return true end
    end
    if ctx.style.keys and ctx.sight.holdsKey then
        if ctx.keyed[e.id] == nil then ctx.keyed[e.id] = ctx.sight.holdsKey(e) end
        return ctx.keyed[e.id]
    end
    return false
end

-- Under a heal claim against `e`: the most HP a healer that has not acted can give `u` after
-- it strikes from `t` -- a staff the healer holds (sight.staves), a tile of its reach beside
-- `t` (the adjacent staves; a Physic's reach is not counted). 0 otherwise.
local function healCredit(ctx, u, e, t)
    local claimed = false
    for _, c in ipairs(ctx.style.heals or {}) do
        if matchesVs(c.vs, e) then claimed = true end
    end
    if not (claimed and ctx.sight.staves) then return 0 end
    local best = 0
    for _, h in ipairs(ctx.actors) do
        if h ~= u then
            for _, st in ipairs(ctx.sight.staves(h)) do
                if st.amount > best then
                    for _, r in ipairs(endTiles(ctx, h)) do
                        if manhattan(r.x, r.y, t.x, t.y) == 1 then best = st.amount break end
                    end
                end
            end
        end
    end
    return best
end

-- Every attack the gate allows `u` this call, worked out once (decide's pass and a claim's
-- filtered pass read the same list). `priced` (the planner's proposals): an attack whose
-- counter can kill is offered, its death chance (the forecast's `die`) judged against the
-- cap like any other (ADR 0396: only the game forbids). Without it, decide's own refusal of
-- every attack whose counter's worst case reaches the unit's HP (ADR 0368's gates).
local function attackOptions(ctx, u, gate, priced)
    local store = priced and ctx.priced or ctx.options
    local opts = store[u]
    if opts then return opts end
    opts = {}
    local answers = claimsOn(ctx, "answers", u)
    local weapons = ctx.sight.weapons(u)
    for _, e in ipairs(ctx.enemies) do
        local answered = false
        for _, c in ipairs(answers) do
            if matchesVs(c.vs, e) then answered = true end
        end
        local first = isPriority(ctx, e)
        for _, t in ipairs(strikeTiles(ctx, u, e)) do
            for _, w in ipairs(weapons) do
                local f = Board.weaponFor(weapons, t.x, t.y, e.x, e.y, w.slot)
                    and attack(ctx, u, e, t.x, t.y, w.slot)
                local sure = f and f.sure
                local spent = f and f.counterWorst
                -- what the counter leaves before the enemy phase, a heal claim's heal counted
                local left = f and math.max(u.hp - (u.maxhp or u.hp),
                                            spent - healCredit(ctx, u, e, t))
                if f and (priced or spent < u.hp) and gate(ctx, u, t.x, t.y, sure and e or nil, left) then
                    opts[#opts + 1] = { tile = t, target = e, slot = w.slot, sure = sure,
                                        answered = answered, first = first, f = f,
                                        spent = spent, killChance = killChance(f),
                                        expected = f.expected }
                end
            end
        end
    end
    store[u] = opts
    return opts
end

-- `only`, a resolved `vs`, limits the targets to that enemy (a carry's or a wall's).
local function bestAttack(ctx, u, gate, only)
    local best
    for _, c in ipairs(attackOptions(ctx, u, gate)) do
        if (not only or matchesVs(only, c.target)) and (not best or betterAttack(c, best)) then
            best = c
        end
    end
    return best
end

-- Where the march heads: the recruit, village or chest the unit is sent to (exploring, below),
-- else, for a healer, the nearest ally it can restore whole (M.healGoal), else its way to the objective
-- (objectiveTile); nil = hold.
-- objectiveTile: the objective's tile, the boss, or the nearest enemy; nil on a Survive map.
-- The win condition says what the march is for: on a Defeat Boss map it is the boss once the
-- party knows where it stands -- in sight, or in fog and remembered by a retry (ctx.threats,
-- ADR 0399) -- and on a Rout map the nearest enemy in sight. A retry that marched on its
-- nearest remembered enemy instead reached vanilla Ch6's boss turns late (ADR 0401). A
-- remembered boss is aimed at where it stands now, as every remembered unit is read (ADR 0399).
-- With no enemy in sight (fog) and no boss known, the nearest tile the party cannot see: a
-- player knows no more than the fog shows, so it pushes the fog back. On a Rout map an enemy
-- seen before in fog comes first (below).
local objectiveTile
-- defined below; objectiveTile's fog march asks turnsFor
local keyWay, turnsFor, turnsOn, strikersNear
local function goalFor(ctx, u, objective)
    local explore = ctx.exploreGoal and ctx.exploreGoal[u.id]
    if explore then return explore end
    -- a healer with no job heads for the nearest ally it can restore whole (M.healGoal, ADR 0540)
    return M.healGoal(ctx, u) or objectiveTile(ctx, u, objective)
end
objectiveTile = function(ctx, u, objective)
    local kind = objective and objective.kind
    if objective and objective.tile then return objective.tile end
    if kind == "survive" then return nil end
    if kind == "boss" then
        -- the unit the objective names, whose death ends the chapter (sight.objective.boss):
        -- another CA_BOSS unit the party knows of is no goal beside it. With none named, the
        -- first CA_BOSS unit known.
        for _, e in ipairs(ctx.threats) do
            if e.isBoss and (not objective.boss or e.charId == objective.boss) then return e end
        end
    end
    if #ctx.enemies == 0 and ctx.sight.unseen then
        local best, bestD
        local fog = ctx.fogRead()
        -- a Rout map's enemies seen this attempt (ghosts) or remembered by a retry, gone into
        -- the fog (every threat is, with none in sight): the nearest whose tile the fog still
        -- hides. A player who saw where the last enemies stood walks there; the nearest hidden
        -- tile alone flips as each step reveals it (run tr764i: Seth paced between two tiles
        -- for ten turns while three enemies he had seen held their ground, and the try ended
        -- stuck). A tile now seen and empty is no goal: the enemy left it. Not on a Defeat Boss
        -- map, which marches on the boss alone (ADR 0401)
        if kind == "rout" then
            for _, e in ipairs(ctx.threats) do
                local d = manhattan(u.x, u.y, e.x, e.y)
                if fog.hidden[tileKey(e.x, e.y)] and (not bestD or d < bestD) then
                    best, bestD = e, d
                end
            end
            if best then return best end
        end
        -- else the nearest hidden tile the army has never seen this attempt (ctx.neverSeen,
        -- botrun's; every hidden tile before the first phase's record): each step then reveals
        -- ground for good and the goals only shrink. The hidden tiles alone flip as a step
        -- leaves one behind in the fog (run tr764l: four units paced on the map's north edge
        -- for ten turns while the last enemy, never seen, stood to the south, and the try ended
        -- stuck). With every hidden tile seen before, the nearest hidden one: an enemy may have
        -- walked into ground seen empty. Nearest by the map's distance, the first `u` has a
        -- way to (turnsFor): a never-seen tile in a wall or past a cliff would hold the goal
        -- for good; the nearest by the map's distance alone when none has one
        local never = ctx.neverSeen
        local nearest
        for pass = 1, 2 do
            local list = {}
            for _, t in ipairs(fog.unseen) do
                if pass == 2 or not never or never[tileKey(t.x, t.y)] then
                    list[#list + 1] = { t = t, d = manhattan(u.x, u.y, t.x, t.y) }
                end
            end
            table.sort(list, function(a, b)
                if a.d ~= b.d then return a.d < b.d end
                if a.t.y ~= b.t.y then return a.t.y < b.t.y end
                return a.t.x < b.t.x
            end)
            for _, c in ipairs(list) do
                if turnsFor(ctx, u, c.t) then return c.t end
            end
            nearest = nearest or (list[1] and list[1].t)
        end
        return nearest
    end
    local best, bestD
    for _, e in ipairs(ctx.enemies) do
        local d = manhattan(u.x, u.y, e.x, e.y)
        if not bestD or d < bestD then best, bestD = e, d end
    end
    return best
end

-- The obstacle that opens `u`'s way to `goal` when no walk reaches it: u's own field to the
-- goal is known and leaves u's tile unreached (cutOff). Of the obstacles the Attack command
-- can strike (sight.obstacles), one whose opening opens onto ground the goal's field reaches
-- (stepsThrough): first one whose own field reaches u, the nearest u by that field; else one u
-- has turns to through others (turnsFor, which asks this again for that obstacle), the fewest
-- -- a way through two doors in a row is still a way, as a player opens them one after
-- another (vanilla Ch14 (Eirika): three doors to the throne). nil when u is not cut off, or
-- nothing opens the way. A door is one when u can open it, now or with a key it can take on
-- the way (doorOpens).
local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- The ground opening the door or wall `o` opens, "x,y" -> the cost to walk onto it: its map
-- change's tiles the march walks (sight.mapChange) -- the game opens the change's whole
-- rectangle (ApplyMapChangesById), so a gate two doors deep, or a door onto a roofed room,
-- opens with its first tile (vanilla Ch9 (Ephraim): a 2x2 gate) -- and o's own tile, which a
-- door opened or a wall broken always leaves to walk, even where the change draws none.
local function opensTiles(ctx, o)
    local out = { [tileKey(o.x, o.y)] = 1 }
    for _, t in ipairs(ctx.sight.mapChange and ctx.sight.mapChange(o.x, o.y) or {}) do
        out[tileKey(t.x, t.y)] = t.cost or 1
    end
    return out
end

-- The steps from the obstacle `o` onto the goal's ground (`field`, the goal's), the fewest over
-- the ground opening it opens (opensTiles): from o to a tile of it, walked over that ground
-- alone (a change's shut tiles are walked round), one step off it onto a tile the field
-- reaches, and that tile's own way on. nil = what o opens touches none of the goal's ground,
-- so o is no way to it. Second and third: that tile, where a walk on from o joins the field
-- (routeLoss's next leg).
local function stepsThrough(ctx, field, o)
    local ground = opensTiles(ctx, o)
    -- the walk over the opened ground from o: a few tiles, so the cheapest open tile each pass
    local dist, done = { [tileKey(o.x, o.y)] = 0 }, {}
    while true do
        local k, best
        for key, d in pairs(dist) do
            if not done[key] and (not best or d < best) then k, best = key, d end
        end
        if not k then break end
        done[k] = true
        local x, y = k:match("(-?%d+),(-?%d+)")
        for _, side in ipairs(SIDES) do
            local nk = tileKey(tonumber(x) + side[1], tonumber(y) + side[2])
            local c = ground[nk]
            if c and (not dist[nk] or best + c < dist[nk]) then dist[nk] = best + c end
        end
    end
    local best, bx, by
    for k, d in pairs(dist) do
        local x, y = k:match("(-?%d+),(-?%d+)")
        for _, side in ipairs(SIDES) do
            local nx, ny = tonumber(x) + side[1], tonumber(y) + side[2]
            local row = field[ny]
            local v = row and row[nx]
            v = v and d + 1 + v
            if v and (not best or v < best) then best, bx, by = v, nx, ny end
        end
    end
    return best, bx, by
end

-- The goal's field distance at (x, y): the walk from there, nil when cut off or no field; on
-- `u`'s costs when given (fieldFor).
local function walkFrom(ctx, goal, x, y, u, open)
    local field = fieldFor(ctx, goal, u, open)
    return field and field[y] and field[y][x]
end

-- `u` is cut off from `goal`: its field is known and leaves u's tile unreached (breachFor's
-- case). With no field known, nothing says a way is cut.
local function cutOff(ctx, goal, u)
    return fieldFor(ctx, goal, u) ~= nil and walkFrom(ctx, goal, u.x, u.y, u) == nil
end

-- `u` holds a key or lockpick for doors (sight.opens, the Door command's own check).
local function opener(ctx, u)
    if ctx.openers[u.id] == nil then
        ctx.openers[u.id] = ctx.sight.opensDoor ~= nil and ctx.sight.opensDoor(u) or false
    end
    return ctx.openers[u.id]
end

-- A unit and a goal as one key, "unit id>goal id", or "unit id>x,y" for a goal known by its tile
-- alone: the one owner. A job's (notePrice, the planner's `jobs` rows) and, by tile,
-- breachFor's cache and M.candidates' record of the goals units are blocked from (goalKey).
local function jobKey(id, goal, x, y) return id .. ">" .. tostring(goal or tileKey(x, y)) end
M.jobKey = jobKey
local function goalKey(id, t) return jobKey(id, nil, t.x, t.y) end

-- What `u` lacks to use the tile (x, y): the chest's or door's terrain when the game says it
-- holds nothing that opens it (sight.locked), else nil.
local function lockAt(ctx, u, x, y)
    return ctx.sight.locked and ctx.sight.locked(u, x, y) or nil
end

-- A key on the way (#510, vanilla Ch5x: two chests in a room behind a door, both keys on
-- enemies). `seeking` = the locks a way is fetching a key for, so a key behind its own lock is
-- no way. A key taken on the way opens the one lock it was fetched for (`unlocked`: the tile's
-- own), never a second: a Door Key or Chest Key is one use (FE8's item data).
local function withLock(set, lock)
    local out = { [lock] = true }
    for k in pairs(set or {}) do out[k] = true end
    return out
end
local function lockSig(set)
    local out = {}
    for k in pairs(set or {}) do out[#out + 1] = tostring(k) end
    table.sort(out)
    return table.concat(out, ",")
end

-- The enemies whose fall gives `u` what opens `lock` (sight.keySources), read once a decision.
local function keySources(ctx, u, lock)
    if not ctx.sight.keySources then return {} end
    ctx.keySrc = ctx.keySrc or {}
    local k = u.id .. ":" .. tostring(lock)
    if ctx.keySrc[k] == nil then ctx.keySrc[k] = ctx.sight.keySources(u, lock) end
    return ctx.keySrc[k]
end

-- The chest lock at (x, y) `u` holds nothing to open (lockAt), never a door's: a door's convoy
-- key is supplyKey's own way (lockedOnWay), and doorOpens must not count it.
local function chestLockAt(ctx, u, x, y)
    local lock = lockAt(ctx, u, x, y)
    return lock and ctx.sight.isChestLock and ctx.sight.isChestLock(lock) and lock or nil
end

-- The wait tiles where the game's Supply command is enabled for `u` (sight.offers), read once a
-- decision: where a key can be taken from the convoy this turn.
local function supplyTiles(ctx, u)
    ctx.supplyAt = ctx.supplyAt or {}
    if ctx.supplyAt[u.id] == nil then
        ctx.supplyAt[u.id] = ctx.sight.offers and ctx.sight.offers(u, waitTiles(ctx, u), "supply")
            or {}
    end
    return ctx.supplyAt[u.id]
end

-- The key the convoy holds for the chest at `tile` that `u` could take now (sight.convoyKey:
-- a free bag slot, a key its class or character may use) and a wait tile where Supply is
-- offered this turn (supplyTiles: the take is this turn's act, so a unit that cannot reach one
-- would arrive at the chest with no key), or nil. Vanilla Ch21's two chests
-- (ch21a-eventinfo.h) have no key in the army, only in the convoy: with no taker the goals
-- dropped them and 134 of 135 recorded attempts missed one (#699).
local function convoyChestKey(ctx, u, tile)
    local lock = chestLockAt(ctx, u, tile.x, tile.y)
    if not (lock and ctx.sight.convoyKey) or #supplyTiles(ctx, u) == 0 then return nil end
    return ctx.sight.convoyKey(u, lock)
end

-- The teammates whose key `u` could take by Trade for the chest at `tile` (Goals.spareKey: a
-- holder's key counts only once its own trip to that chest stalled), read once a decision
-- (#688). Each is a key source as keyWay reads one, { x, y, id, holder = the teammate, lock, key
-- = { id, uses, slot } }: `u` walks to it, they Trade (tradeAct), and `u` walks on. The holder's
-- hand-over is offered only where it already reaches a tile beside `u`; it is never priced.
local function bagHolders(ctx, u, lock, tile)
    ctx.bagSrc = ctx.bagSrc or {}
    local k = u.id .. ":" .. tostring(lock) .. "@" .. tileKey(tile.x, tile.y)
    if ctx.bagSrc[k] == nil then
        local out = {}
        for _, s in ipairs(Goals.spareKeys(ctx.sight, ctx, u, lock, tile, ctx.blues)) do
            local m = s.unit
            out[#out + 1] = { x = m.x, y = m.y, id = m.id, holder = m, lock = lock, key = s.key }
        end
        ctx.bagSrc[k] = out
    end
    return ctx.bagSrc[k]
end

-- The goal kind of a recruit a Talk is made to (goals.lua's), carried on the goal tiles the march
-- reads (Goals.beside).
local RECRUIT = "recruit"

-- Whether `tile` (a goal tile the march reads: an assigned goal's, carrying its kind, or the
-- nearest enemy's unit table, which is a recruit's when recruitsOf lists it) is met beside it.
-- The one answer for every read of a goal tile (Goals.beside).
local function besideGoal(ctx, tile)
    local recruit = tile and tile.id and ctx.recruits and ctx.recruits[tile.id]
    return Goals.beside(tile and tile.kind or recruit and RECRUIT)
end

-- Whether `from` is a start whose `acted` is `u`'s own, so its turns begin next turn: `u` or a
-- copy of it by id, or a planner position (no id). Not another unit's table (a key source
-- standing in as `from`): its acted flag is not `u`'s. By id, not table identity, so a copy of
-- the unit reads as the unit and the memo keys (turnsFor's, obstacleTurns') agree (#710).
local function startsLate(u, from)
    return (from.id == nil or from.id == u.id) and from.acted and true or false
end

-- Whether `u` can open the door `d`: it holds a key, or it has a way to an enemy whose fall
-- gives it one and from there to the door (keyWay). A key no one can reach opens nothing, so a
-- wall the unit can strike is still its way through.
local function doorOpens(ctx, u, d, seeking)
    local lock = lockAt(ctx, u, d.x, d.y)
    if not lock then return true end
    return keyWay(ctx, u, d, u, lock, seeking) ~= nil
end

local function obstacleKey(o) return (o.door and "door " or "wall ") .. tileKey(o.x, o.y) end
local obstacleTurns

-- The living teammates of `u` who open doors themselves (opener): a door one of them opens
-- opens its whole map change for every unit (ApplyMapChangesById), so it is a way for `u`
-- too, escorting its opener (escortTurns). Only those who hold the means: one fetching a key
-- from an enemy is that key's way, and asking it here would ask `u`'s way back. An opener's
-- own way never asks this (no door is locked to it), so the read cannot cycle. `chests`: the
-- teammates who open chests instead (sight.opensChest; supplyKey's test that the chest is
-- already someone's).
local function doorMates(ctx, u, chests)
    local out = {}
    for _, m in ipairs(ctx.blues or {}) do
        local opens = chests and ctx.sight.opensChest and ctx.sight.opensChest(m)
            or not chests and opener(ctx, m)
        if m.id ~= u.id and not m.dead and opens then out[#out + 1] = m end
    end
    return out
end

-- A sort of { [unit] = a unit, [field] = a number } rows: the least number first, slot order on
-- a tie (the unit nearest a door, a release's nearest striker).
local function soonestThenSlot(field, unit)
    return function(a, b)
        if a[field] ~= b[field] then return a[field] < b[field] end
        return (a[unit].slot or 0) < (b[unit].slot or 0)
    end
end

-- The teammates of `u` (doorMates) that have a way to the door `d`, through what they open on
-- the way, with their turns there: soonest first, slot order on a tie. A key holder cut off
-- from the door opens nothing, so it is not listed.
local function matesTo(ctx, u, d)
    local out = {}
    for _, m in ipairs(doorMates(ctx, u)) do
        local n = obstacleTurns(ctx, m, m)[obstacleKey(d)]
        if n then out[#out + 1] = { m = m, n = n } end
    end
    table.sort(out, soonestThenSlot("n", "m"))
    return out
end

-- The soonest turns a teammate of `u` (doorMates) needs to the door `d`, through what it opens
-- on its way; nil when none has a way there (a key holder cut off from it opens nothing).
local function mateTurns(ctx, u, d)
    local first = matesTo(ctx, u, d)[1]
    return first and first.n
end

-- The doors `u` can open, then the walls (sight.obstacles): what may open a way, in the order
-- a unit takes them -- opening a door costs one act, a wall the turns its strikers need to
-- break it (obstacleTurns' fallTurn, #655). A door is one when u can
-- open it, now or with a key it can take on the way (doorOpens), or a teammate can (doorMates).
local function openables(ctx, u, seeking)
    local doors = {}
    for _, d in ipairs(ctx.sight.doors and ctx.sight.doors() or {}) do
        local door = { x = d.x, y = d.y, door = true }
        if opener(ctx, u) or (ctx.sight.locked and (doorOpens(ctx, u, d, seeking)
                                                    or mateTurns(ctx, u, door) ~= nil)) then
            doors[#doors + 1] = door
        end
    end
    local lists = { ctx.sight.obstacles() }
    if #doors > 0 then table.insert(lists, 1, doors) end
    return lists
end

-- `u`'s turns from `from` to the door `d` it holds no key for, opened by a teammate
-- (doorMates): the later of its own walk to the door and the soonest opener's turns there --
-- it gains no ground running ahead of the one who opens it, so the army arrives with its
-- opener (vanilla Ch10 on Eirika's route: the only key holder walked to the door alone while
-- every other unit read no way, and died there). nil with no opener who has a way to it.
local function escortTurns(ctx, u, d, from)
    local walk = ctx.sight.turnsTo and ctx.sight.turnsTo(u, d, from, ctx.cleared)
    local soonest = walk and mateTurns(ctx, u, d)
    return soonest and math.max(walk, soonest) or nil
end

-- The steps from the obstacle `o` onto `goal`'s ground (stepsThrough over `u`'s field to the
-- goal), kept for the decision: every way read asks it per obstacle pair, per unit and start.
-- The field is u's own, so the unit is in the key. Second and third: the tile it joins the
-- field on (stepsThrough's).
local function stepsOnto(ctx, goal, field, o, u)
    ctx.onto = ctx.onto or {}
    -- a plan's kills (ctx.cleared, keyed in ctx.wallSig by turnsOn) open a leg a holder bars
    local k = u.id .. ":" .. tileKey(goal.x, goal.y) .. ">" .. obstacleKey(o) .. "|" .. (ctx.wallSig or "")
    if ctx.onto[k] == nil then
        -- the leg on the field with the holders standing (sight.legFields), else past one: the
        -- open field's steps and a MOV of steps a turn for its fall, as sight.turnsTo reads a
        -- walk past one (#767)
        local barred, open, fall
        if ctx.sight.legFields then barred, open, fall = ctx.sight.legFields(u, goal, ctx.cleared) end
        local n, x, y
        if barred then
            n, x, y = stepsThrough(ctx, barred, o)
            if not n and open then
                n, x, y = stepsThrough(ctx, open, o)
                n = n and n + fall * ctx.sight.mov(u)
            end
        else
            n, x, y = stepsThrough(ctx, field, o)
        end
        ctx.onto[k] = n and { n, x, y } or false
    end
    local hit = ctx.onto[k]
    if not hit then return nil end
    return hit[1], hit[2], hit[3]
end

-- A wall's HP as this read sees it: the plan's (ctx.wallHp, set by ctx.turnsTo from the
-- planner's st.walls) or the board's (sight.obstacles). Every strike lowers it, so every way
-- through the wall reads shorter after one (#655).
-- The key of a wall's HP: its trap's tile (sight.obstacles' `trap`), which a two-tile wall's
-- tiles share, so a strike on either takes HP off both; its own tile where the sight gives none.
local function wallKey(o) return o.trap or tileKey(o.x, o.y) end

local function wallHp(ctx, o)
    local hp = ctx.wallHp and ctx.wallHp[wallKey(o)]
    return hp or o.hp
end

-- What one strike of `m` takes off the wall `o`, the game's forecast (sight.strikeWall) from the
-- first tile on the map its weapon reaches the wall from and its blow takes something there
-- (the four beside it, then two away for a bow); nil when there is none.
local WALL_SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 } }
local function wallBlow(ctx, m, o)
    local weapons = ctx.sight.weapons(m)
    for _, d in ipairs(WALL_SIDES) do
        local x, y = o.x + d[1], o.y + d[2]
        local map = ctx.map or { w = math.huge, h = math.huge }
        local w = Board.inMap(x, y, map.w, map.h) and Board.weaponFor(weapons, x, y, o.x, o.y)
        local blow = w and ctx.sight.strikeWall(m, o, x, y, w.slot)
        if blow and blow.dealt > 0 then return blow.dealt end
    end
    return nil
end

-- The units that can break the wall `o` (#655): each living blue whose blow takes something
-- off it (wallBlow), with that blow and its weapons (every plan's read asks them). Read once
-- a decision; nil with no forecast of a blow (a sight with no strikeWall): the wall is then
-- costed by the walk alone.
local function strikersOf(ctx, o)
    local s = ctx.sight
    if not (s.strikeWall and s.weapons) then return nil end
    ctx.strikers = ctx.strikers or {}
    local k = tileKey(o.x, o.y)
    if ctx.strikers[k] then return ctx.strikers[k] end
    local out = {}
    for _, m in ipairs(ctx.blues or {}) do
        local dmg = not m.dead and wallBlow(ctx, m, o)
        if dmg then out[#out + 1] = { unit = m, dmg = dmg, weapons = ctx.sight.weapons(m) } end
    end
    ctx.strikers[k] = out
    return out
end

-- The turn a striker `m` (a strikersOf entry) first strikes the wall `o` on this read: only
-- where the read stands it (`p`, default the plan's tile, ctx.wallPos, else the board's) on a tile its
-- weapon reaches the wall from: this turn, or the next once it has acted. nil anywhere else
-- (Nicolas, 2026-11-18): counted from its walk there, every unit that could reach the wall was
-- a striker, so vanilla Ch8's wall always fell on turn 2 while the army marched past it to the
-- throne, and no strike was ever worth making (#655). A striker the plan brings to the wall is
-- counted; one that only could come is not. Second: its chance to be alive to strike (`alive`,
-- the planner's positions after the judged enemy phase; 1 on the board), which its blows are
-- counted at: a striker the plan leaves to die at the wall does not break it.
local function firstStrike(ctx, m, o, p)
    p = p or ctx.wallPos and ctx.wallPos[m.unit.id] or m.unit
    if not Board.weaponFor(m.weapons, p.x, p.y, o.x, o.y) then return nil end
    return p.acted and 2 or 1, p.alive or 1
end

-- The turn the wall `o` falls on this read (#655): every striker (strikersOf) the read stands
-- at the wall strikes once a turn from its first (firstStrike), its blow counted at its chance
-- to be alive, `u` from its arrival `n` on this read; the wall falls on the first turn the
-- blows summed by then reach its HP (wallHp). `late` 1 reads from a tile `u`
-- has already acted from: the read's turns start next turn. -> priced, turn: priced false with
-- no forecast (strikersOf nil); turn nil when no one can break it, else in the read's turns (0
-- for a wall the plan has broken).
local function fallTurn(ctx, o, u, n, late)
    local list = strikersOf(ctx, o)
    if not list then return false end
    local hp = wallHp(ctx, o)
    if hp <= 0 then return true, 0 end
    local starts = {}
    for _, m in ipairs(list) do
        -- u's own chance to live is the goals' (Goals.chance's `alive`), not counted again here
        local first, alive = nil, 1
        if m.unit.id == u.id then
            first = math.max(1, math.ceil(n - Goals.DUST)) + late
        else
            first, alive = firstStrike(ctx, m, o)
        end
        local dmg = m.dmg * (alive or 0)
        if first and dmg > 0 then starts[#starts + 1] = { first = first, dmg = dmg } end
    end
    if #starts == 0 then return true, nil end
    table.sort(starts, function(a, b) return a.first < b.first end)
    -- turn by turn at the summed rate, counted a span at a time between strikers' first turns:
    -- a striker counted at a small chance to live deals a small blow, and a 50-HP wall would
    -- take thousands of turns of the loop one at a time (#659 re-review)
    local i, rate, dealt, turn = 1, 0, 0, starts[1].first
    while true do
        while starts[i] and starts[i].first <= turn do rate, i = rate + starts[i].dmg, i + 1 end
        local need = math.max(1, math.ceil((hp - dealt) / rate - Goals.DUST))
        local nextAt = starts[i] and starts[i].first
        if not nextAt or turn + need - 1 < nextAt then return true, turn + need - 1 - late end
        dealt, turn = dealt + rate * (nextAt - turn), nextAt
    end
end

-- The turns `u` needs from `from` to each obstacle it may open (openables), by obstacleKey:
-- the walk there (sight.turnsTo), a door it has no key for through its key (keyWay), and on
-- from any obstacle it reaches through the ground opening that one opens (stepsThrough), the
-- fewest -- the turns through any number of doors and walls, opened one after another as a
-- player opens them (vanilla Ch14 (Eirika): three doors to the throne). A wall is passed when
-- it falls (#655): the later of `u`'s own arrival and the turn u and the strikers the read
-- stands at it would have broken it at its HP now (fallTurn), as a door locked to `u` is
-- passed with its opener (escortTurns) -- running ahead of the strikers gains nothing, and a
-- wall no one there can break is no way. Charged the walk alone, a 50-HP wall only a 9-damage thief could reach read
-- as open (vanilla Ch8, #655). One shortest-path read (Dijkstra) per unit, start and keys
-- sought, and the plan's wall HP (ctx.wallSig), kept for the decision. Asked per obstacle by
-- recursion instead, X's way asked Y's and Y's asked X's: a guard cut the cycle, its answer
-- was wrong for every later question, and dropping such answers ran a row of doors in time
-- doubling with each door (#612 review). One asked again while it is being worked out (a key's
-- way back to a door of the same read) reads as none. Second: the obstacle each one's fewest
-- turns came through (the chain's step before it; none for one reached on its own), which
-- stepFor follows so the march walks the way these turns count. Third: the obstacles read.
obstacleTurns = function(ctx, u, from, seeking)
    ctx.ways = ctx.ways or {}
    local late = startsLate(u, from) and 1 or 0
    local k = u.id .. "@" .. from.x .. "," .. from.y .. (late == 1 and "!" or "") .. "|"
        .. lockSig(seeking) .. "|" .. (ctx.wallSig or "")
    if ctx.ways[k] then return ctx.ways[k][1], ctx.ways[k][2], ctx.ways[k][3] end
    ctx.ways[k] = { {}, {}, {} }
    local s, all, turns, prev, done = ctx.sight, {}, {}, {}, {}
    for _, list in ipairs(openables(ctx, u, seeking)) do
        for _, o in ipairs(list) do all[#all + 1] = o end
    end
    -- `u` at a wall on turn n is through it when it falls; a door costs the arrival
    local function past(o, n)
        if not n or o.door then return n end
        local priced, fall = fallTurn(ctx, o, u, n, late)
        if not priced then return n end
        return fall and math.max(n, fall) or nil
    end
    for _, o in ipairs(all) do
        local lock = o.door and lockAt(ctx, u, o.x, o.y)
        local n
        if lock then
            n = select(2, keyWay(ctx, u, o, from, lock, seeking))
            -- `lock` is only a door's here: its key's way or its opener's, the sooner
            local e = escortTurns(ctx, u, o, from)
            if e and (not n or e < n) then n = e end
        else
            n = past(o, s.turnsTo and s.turnsTo(u, o, from, ctx.cleared))
        end
        turns[obstacleKey(o)] = n
    end
    while true do
        local p, best
        for _, o in ipairs(all) do
            local n = turns[obstacleKey(o)]
            if n and not done[obstacleKey(o)] and (not best or n < best) then p, best = o, n end
        end
        if not p then break end
        done[obstacleKey(p)] = true
        for _, o in ipairs(all) do
            -- a door locked to u opens only with its key: no way round that
            local field = not done[obstacleKey(o)] and not (o.door and lockAt(ctx, u, o.x, o.y))
                and fieldFor(ctx, o, u)
            local steps = field and stepsOnto(ctx, o, field, p, u)
            local n = steps and past(o, best + steps / s.mov(u))
            if n and (not turns[obstacleKey(o)] or n < turns[obstacleKey(o)]) then
                turns[obstacleKey(o)], prev[obstacleKey(o)] = n, p
            end
        end
    end
    ctx.ways[k] = { turns, prev, all }
    return turns, prev, all
end

-- `u`'s cheapest way from `from` to `tile` through an obstacle (#655): of the obstacles it may
-- open (obstacleTurns), the one whose turns there (through any before it) and steps on to the
-- tile's ground (stepsOnto) are the fewest -> { o, turns }, nil when none opens onto it. Every
-- way through an obstacle is read, a cut-off unit's or not: the chain is one measure beside
-- the walk round (turnsFor), so a wall the army breaks soon is the shorter way where it is.
local function viaObstacle(ctx, u, tile, from, seeking)
    if not (tile and ctx.sight.obstacles and ctx.sight.turnsTo) then return nil end
    local field = fieldFor(ctx, tile, u)
    if not field then return nil end
    local turns, _, all = obstacleTurns(ctx, u, from, seeking)
    local best
    for _, o in ipairs(all) do
        local t = not (o.x == tile.x and o.y == tile.y) and turns[obstacleKey(o)]
        local steps = t and stepsOnto(ctx, tile, field, o, u)
        local n = steps and t + steps / ctx.sight.mov(u)
        if n and (not best or n < best.turns) then best = { o = o, turns = n } end
    end
    return best
end

-- The obstacle `u` goes through last on its way to `goal` (viaObstacle), when that way takes
-- fewer turns than its walk (sight.turnsTo) -- nil when the walk is as short, or there is no
-- way through. Was: only for a unit cut off from the goal, and the obstacle nearest it, so a
-- unit with any walk round never weighed a wall (#655). Kept for the decision (ctx.breaches);
-- one still being worked out reads as none: a door's key way can ask for this same breach
-- again (the key's holder cut off from the door), and that way would never end. `from`: where
-- the way starts (a chain's tile, turnsFor's `from`); where u stands when nil.
local function breachFor(ctx, u, goal, seeking, from)
    if not (goal and ctx.sight.obstacles) then return nil end
    from = from or u
    local k = goalKey(u.id, goal) .. "|" .. lockSig(seeking) .. "|" .. (ctx.wallSig or "")
        .. "@" .. tileKey(from.x, from.y) .. (startsLate(u, from) and "!" or "")
    local b = ctx.breaches[k]
    if b ~= nil then return b or nil end
    ctx.breaches[k] = false
    local via = viaObstacle(ctx, u, goal, from, seeking)
    local walk = via and ctx.sight.turnsTo(u, goal, from, ctx.cleared)
    b = via and (not walk or via.turns < walk) and via.o or false
    ctx.breaches[k] = b
    return b or nil
end

-- The turns `u` needs from `from` (default: where it stands) to `tile`, the goals' read
-- (goals.lua's turnsTo): the fewer of sight.turnsTo on its own costs and the way through the
-- obstacles that open onto it (viaObstacle) -- its turns to the last obstacle (through any
-- before it, each wall when the army breaks it: obstacleTurns), the steps through what it
-- opens, the field beyond. Without the way through, vanilla Ch3's throne (behind walls) was
-- unreachable for every unit, so nothing pulled the army and a run took 22 turns. A chest or
-- door `u` has no key for is reached by way of the enemy whose fall gives it one (keyWay): the
-- walk to that enemy, then on from its tile with the key. Memoised for the decision
-- (ctx.keyTurns): the goals ask it per goal, taker and partial plan.
-- `unlocked`: the lock on `tile` is left out of the read, for either of two reasons: the key is
-- in hand (keyWay's second leg, the convoy way's walk with the key: it opens the one lock it was
-- fetched for) or a Talk is made beside the tile, never on it (Goals.beside, ctx.turnsTo's 4th
-- argument). Both read the walk alone, so they share a memo entry.
turnsFor = function(ctx, u, tile, from, seeking, unlocked)
    from = from or u
    ctx.keyTurns = ctx.keyTurns or {}
    local late = startsLate(u, from) and "!" or ""
    local mk = u.id .. "@" .. from.x .. "," .. from.y .. late .. ">" .. tile.x .. "," .. tile.y
        .. "|" .. lockSig(seeking) .. (unlocked and "+" or "") .. "|" .. (ctx.wallSig or "")
    local hit = ctx.keyTurns[mk]
    if hit ~= nil then return hit or nil end
    local s, n = ctx.sight, nil
    local lock = not unlocked and lockAt(ctx, u, tile.x, tile.y)
    if lock then
        n = select(2, keyWay(ctx, u, tile, from, lock, seeking))
        -- a chest key in the convoy is a way too (#699): taken with Supply (supplyKey), after
        -- which the chest is the walk alone, so the walk with the key is its turns
        -- only from where `u` stands: the take is this turn's act. By coordinates, not table
        -- identity: a planner position is never `u`, and the memo key above reads coordinates, so
        -- identical arguments must read alike (#710). `acted` is deliberately not read here, as
        -- `from == u` did not: the way is offered whether or not `u` has acted, and the walk
        -- below reads its own late start (viaObstacle, its own memo key)
        if from.x == u.x and from.y == u.y and convoyChestKey(ctx, u, tile) then
            local c = turnsFor(ctx, u, tile, from, seeking, true)
            if c and (not n or c < n) then n = c end
        end
    else
        n = s.turnsTo and s.turnsTo(u, tile, from, ctx.cleared)
        local via = viaObstacle(ctx, u, tile, from, seeking)
        if via and (not n or via.turns < n) then n = via.turns end
    end
    ctx.keyTurns[mk] = n or false
    return n
end

-- The source of what opens `lock` at `tile` for `u` on the fewest turns there and on
-- (turnsFor), and those turns; nil when none has a way. A source is an enemy whose fall gives
-- it the key (keySources) or a teammate whose bag holds it (bagHolders: a Trade, #688).
keyWay = function(ctx, u, tile, from, lock, seeking)
    if seeking and seeking[lock] then return nil end
    local fetching, best, bestN = withLock(seeking, lock), nil, nil
    for _, e in ipairs(keySources(ctx, u, lock)) do
        local a = turnsFor(ctx, u, e, from, fetching)
        local b = a and turnsFor(ctx, u, tile, e, seeking, true)
        if b and (not bestN or a + b < bestN) then best, bestN = e, a + b end
    end
    -- a teammate's key (bagHolders): `u` walks to the holder, they Trade, and `u` walks on from
    -- there. Never the holder's walk to `u`: nothing sends the holder, so that price counted a
    -- meeting no one walks (vanilla Ch21 s4009, replay t688a: Dozla stood by the (21,18) chest
    -- four turns, priced 1 turn through Gerik's Chest Key, while Gerik held back and died). The
    -- holder's hand-over (tradeAct's `gives`) is still offered when it stands beside the taker.
    for _, h in ipairs(bagHolders(ctx, u, lock, tile)) do
        local a = turnsFor(ctx, u, h, from, fetching)
        local b = a and turnsFor(ctx, u, tile, h, seeking, true)
        if b and (not bestN or a + b < bestN) then best, bestN = h, a + b end
    end
    return best, bestN
end

-- Where `u` marches for `tile`: the enemy holding the key it lacks (keyWay), else the obstacle
-- that opens the way (breachFor), else the tile; a door it has no key for, through its key.
-- turnsFor in moves, as marchLength counts a march (cost, not turns); nil = no way
local function movesFor(ctx, u, tile)
    local n = turnsFor(ctx, u, tile, nil, nil, besideGoal(ctx, tile))
    return n and n * ctx.sight.mov(u)
end

-- The obstacles on `u`'s cheapest way to `tile` (breachFor), first to last: the last one,
-- then each one's step before it (obstacleTurns' second read). Empty when the walk is as short.
-- `from` as breachFor's: the march's from where u stands, a job's loss (wayLegs) from its start.
local function chainTo(ctx, u, tile, seeking, from)
    local b = breachFor(ctx, u, tile, seeking, from)
    if not b then return {} end
    local prev, out = select(2, obstacleTurns(ctx, u, from or u, seeking)), { b }
    while prev[obstacleKey(out[1])] do table.insert(out, 1, prev[obstacleKey(out[1])]) end
    return out
end

-- Where `u` steps for `tile`: the first obstacle on the way turnsFor counts (chainTo), so
-- the march and the goals read one measure (#655: the march walked round while the turns
-- counted the wall); a door u has no key for, through its key.
local function stepFor(ctx, u, tile, seeking)
    -- a recruit's tile has no lock to fetch a key for: the Talk is beside it (Goals.beside, #710)
    local lock = tile and not besideGoal(ctx, tile) and lockAt(ctx, u, tile.x, tile.y)
    if lock then
        local e = keyWay(ctx, u, tile, u, lock, seeking)
        return e and stepFor(ctx, u, e, withLock(seeking, lock)) or tile
    end
    local first = chainTo(ctx, u, tile, seeking)[1]
    if not first then return tile end
    -- a door u has no key for is reached through its key (or with its opener: then the door)
    if first.door and lockAt(ctx, u, first.x, first.y) then return stepFor(ctx, u, first, seeking) end
    return first
end

-- Where `u` marches: its goal, or what opens the way to it (stepFor).
local function marchGoal(ctx, u, objective)
    return stepFor(ctx, u, goalFor(ctx, u, objective))
end

-- `u`'s act on the obstacle `b` (a door it opens, a wall it strikes), from the first wait tile
-- the gate allows where the game offers it; nil when it has no weapon or no such tile is in
-- range this turn.
local function openAct(ctx, u, b, gate)
    -- a door opens where the Door command offers it (sight.offers); a wall is struck by a
    -- weapon that reaches it
    local weapons = not b.door and ctx.sight.weapons(u)
    if not (b.door or #weapons > 0) then return nil end
    local tiles = waitTiles(ctx, u)
    if b.door then tiles = ctx.sight.offers(u, tiles, "door", b) end
    for _, t in ipairs(tiles) do
        local can = b.door or Board.weaponFor(weapons, t.x, t.y, b.x, b.y)
        if can and gate(ctx, u, t.x, t.y, nil) then
            if b.door then
                -- the door it opens: the judged enemy phase plays with it open (planner.lua)
                local a = action(u, t, "door", nil)
                a.door = { x = b.x, y = b.y }
                return a
            end
            -- its HP and the strike's blow (the game's forecast): the planner tracks the wall. A
            -- tile the forecast says takes nothing is no strike: the next is tried (#659
            -- re-review: a strike with no blow read earned the flat `breach` of an unforecast one)
            local blow = ctx.sight.strikeWall and ctx.sight.strikeWall(u, b, t.x, t.y, can.slot)
            if blow and blow.dealt > 0 or not ctx.sight.strikeWall then
                local a = action(u, t, "attack", nil, can.slot)
                a.obstacle = { x = b.x, y = b.y, hp = b.hp, at = wallKey(b), blow = blow }
                return a
            end
        end
    end
    return nil
end

local function isWall(b) return b ~= nil and not b.door and b.hp ~= nil and b.id == nil end

-- A unit's act on the obstacle its own march steps to (stepFor): a locked door's way may be a
-- wall in front of its key's holder, and that wall is the one to strike now.
local function breach(ctx, u, gate, objective)
    local b = stepFor(ctx, u, goalFor(ctx, u, objective))
    if not (b and (b.door or isWall(b))) then return nil end
    return openAct(ctx, u, b, gate)
end

-- The walls whose fall would shorten some unit's way to its goal, in board order, read once a
-- decision (#655): each on the cheapest way (chainTo, the way turnsFor counts), and each the
-- unit could pass sooner than that way if it stood open (its walk there, sight.turnsTo, and the
-- steps on to the goal's ground, stepsOnto). A strike on one is offered to every unit that can
-- hurt it (proposeOne), not only to the unit whose way it is: the strike lowers the wall's HP,
-- and the goals' turns through it (fallTurn) are how the judge prices it. The cheapest way
-- alone never named vanilla Ch8's wall: priced with no striker at it, the thief's 9 a blow
-- made the door round the cheaper way, and with no strike offered no striker ever came.
-- Each way is read to its goal and to each obstacle on it (chainTo) (#663): a goal behind a
-- door has a field that stops at the door (a door is no ground to walk), so a wall that
-- opens onto the door's side was never on a way to the goal. Vanilla Ch8's west chests sit
-- behind the (1,5) door; the cracked wall at (4,8) opens onto that door's room, and the thief
-- walked the south route round to it for 9 turns, never striking or waiting for a strike.
local function wallsOnWays(ctx, objective)
    if ctx.wallWays then return ctx.wallWays end
    local out, seen, s = {}, {}, ctx.sight
    local function put(o)
        if isWall(o) and not seen[tileKey(o.x, o.y)] then
            seen[tileKey(o.x, o.y)] = true
            out[#out + 1] = o
        end
    end
    -- the walls that would bring `h` to `to` sooner than its way there now, stood open
    local function shorter(h, to)
        local field = s.turnsTo and fieldFor(ctx, to, h)
        local now = field and turnsFor(ctx, h, to)
        for _, o in ipairs(field and s.obstacles and s.obstacles() or {}) do
            local walk = isWall(o) and not seen[tileKey(o.x, o.y)] and s.turnsTo(h, o, h, ctx.cleared)
            local steps = walk and stepsOnto(ctx, to, field, o, h)
            if steps and (not now or walk + steps / s.mov(h) < now - Goals.DUST) then put(o) end
        end
    end
    for _, h in ipairs(ctx.blues) do
        local goal = not h.dead and goalFor(ctx, h, objective)
        local chain = goal and chainTo(ctx, h, goal) or {}
        for _, o in ipairs(chain) do put(o) end
        if goal then shorter(h, goal) end
        for _, o in ipairs(chain) do shorter(h, o) end
    end
    ctx.wallWays = out
    return out
end

-- `u`'s strikes on the walls on the army's ways (wallsOnWays) that its blow hurts: it is one
-- of the wall's strikers (strikersOf, the game's forecast read once a decision). None where
-- the sight forecasts no blow: such a strike is worth no turns to anyone (a wall is then
-- costed by the walk), so only the unit whose own way it is strikes it (breach).
local function wallStrikes(ctx, u, gate, objective)
    local out = {}
    for _, w in ipairs(wallsOnWays(ctx, objective)) do
        for _, m in ipairs(strikersOf(ctx, w) or {}) do
            local a = m.unit.id == u.id and openAct(ctx, u, w, gate)
            if a then out[#out + 1] = a end
        end
    end
    return out
end

-- A door locked to `u` on its way to `goal`: `u` is cut off from it (cutOff), walks to the
-- door, and the door's opening opens onto ground the goal's field reaches (stepsThrough, as
-- breachFor reads an obstacle). nil when there is none.
local function lockedOnWay(ctx, u, goal)
    if not (goal and ctx.sight.doors and cutOff(ctx, goal, u)) then return nil end
    local field = fieldFor(ctx, goal, u)
    for _, d in ipairs(ctx.sight.doors()) do
        if lockAt(ctx, u, d.x, d.y) and walkFrom(ctx, d, u.x, u.y, u)
                and stepsThrough(ctx, field, d) then
            return d
        end
    end
    return nil
end

-- A Take `a` (a "supply" act) with the item it takes filled in: the convoy's key for `u` now
-- (sight.convoyKey), for the door or, with `a.terrain`, the chest lock it is taken for, or nil
-- with none. An act's key does not carry the item, so a Take built from a key (botrun's forced
-- act) is filled here too; the terrain is in the key (Planner.key), so a chest's Take replays
-- as one.
function M.takeItem(sight, u, a)
    local key = sight.convoyKey and sight.convoyKey(u, a.terrain)
    if not key then return nil end
    a.item, a.uses = key.id, key.uses
    return a
end

-- The convoy's key, taken with the Supply command (#510, vanilla Ch10 on Eirika's route: the
-- one key holder died, the dropped key sat in the convoy, and every unit read no way to the
-- throne). Offered for a door locked to `u` on its way to its goal (lockedOnWay) when no fielded
-- unit opens doors (with one, the door is already every unit's way: doorMates); and, for the
-- chest `u` is sent to (#699: vanilla Ch21's two chests, no key in the army), when no fielded
-- unit opens chests (with one, the chest is that unit's). Either way the convoy must hold what
-- lets `u` open it (sight.convoyKey): from the safest wait tile the gate allows where the
-- game's Supply command is enabled (the lord's, or beside the lord). The game would let it act
-- on after the Take (SupplyCommandEffect returns to the unit menu); the act ends with a Wait,
-- the one act the plan models after it.
local function supplyKey(ctx, u, gate, objective)
    local s = ctx.sight
    if not (s.convoyKey and s.offers and s.locked) then return nil end
    local goal = goalFor(ctx, u, objective)
    local terrain
    if opener(ctx, u) or #doorMates(ctx, u) > 0 or not lockedOnWay(ctx, u, goal) then
        terrain = goal and not besideGoal(ctx, goal) and chestLockAt(ctx, u, goal.x, goal.y)
        if not terrain or #doorMates(ctx, u, true) > 0 then return nil end
    end
    local best = safest(ctx, u, gated(ctx, u, supplyTiles(ctx, u), gate))
    if not best then return nil end
    local a = action(u, best, "supply", nil)
    a.terrain = terrain
    return M.takeItem(s, u, a)
end

-- The gold `u`'s Talk hires `t` for (sight.talkPrice; 0: free, or a sight that cannot price
-- one): the one reader, the bot's and a forced replay's (botrun's forcedAct).
function M.hirePrice(sight, u, t)
    return sight.talkPrice and sight.talkPrice(u, t) or 0
end
-- M.hirePrice and the party's gold (sight.gold), each read once per decide.
local function hirePrice(ctx, u, t)
    ctx.hirePrices = ctx.hirePrices or {}
    local k = u.charId .. ">" .. t.charId
    if ctx.hirePrices[k] == nil then ctx.hirePrices[k] = M.hirePrice(ctx.sight, u, t) end
    return ctx.hirePrices[k]
end
local function partyGold(ctx)
    if ctx.partyGold == nil then
        ctx.partyGold = ctx.sight.gold and ctx.sight.gold() or math.huge
    end
    return ctx.partyGold
end

local trades
do
    -- The teammate's key `u`'s way to `tile` is fetched by (keyWay's bagHolders source), on the
    -- chain stepFor walks: the tile's own lock, else the first locked door on the cheapest way
    -- (chainTo); nil when the way takes no Trade.
    local function tradeFor(ctx, u, tile, seeking)
        local lock = tile and lockAt(ctx, u, tile.x, tile.y)
        if lock then
            local e = keyWay(ctx, u, tile, u, lock, seeking)
            if e and e.holder then return e end
            return e and tradeFor(ctx, u, e, withLock(seeking, lock)) or nil
        end
        local first = chainTo(ctx, u, tile, seeking)[1]
        if first and first.door and lockAt(ctx, u, first.x, first.y) then
            return tradeFor(ctx, u, first, seeking)
        end
        return nil
    end

    -- What a taker `u` with a full bag gives back for the item `new`: the item the game's full-bag
    -- chooser would send (Bot.fullBag over sight.bagFacts), as { id, uses }; nil when everything it
    -- carries is needed (no Trade) or there is no such read.
    local function giveBack(ctx, u, new)
        local facts = ctx.sight.bagFacts and ctx.sight.bagFacts(u, new)
        if not facts then return nil end
        local slot = M.fullBag(facts.held, facts.new, false)
        local it = slot > 0 and u.items[slot]
        return it and { id = it.id, uses = it.uses } or nil
    end

    -- Whether a Trade of `item` (an id) from `holder` leaves it no chest opener (sight.keyOpens,
    -- the game's check as the holder): the planner's march to a chest then reads it keyless
    -- (planner st.opens, ADR 0485). Vanilla Ch16 s4005 (`k711a` a1, turn 8): Colm's Lockpick
    -- handed to Eirika left his walk to (3,12) counted as an opener's. Chests only: the
    -- planner's per-plan opener read (st.opens) is a chest march's; a door's way is read on the
    -- live bags (sight.locked), which no plan's Trade moves.
    local function spendsOpener(s, holder, item)
        if not s.keyOpens or not s.keyOpens(holder, item, "chests") then return false end
        -- the one copy traded is skipped: a second Lockpick still opens (#792 review)
        local skipped = false
        for _, it in ipairs(holder.items or {}) do
            if it.id == item and not skipped then
                skipped = true
            elseif s.keyOpens(holder, it.id, "chests") then
                return false
            end
        end
        return true
    end

    -- Whether `taker` could use `item` the way `holder` does: each lock kind it opens for the
    -- holder it opens for the taker (sight.keyOpens). A hand-off that moves a key to a unit it
    -- opens nothing for saves it from the thief and still loses its chest (ADR 0485).
    local function usableBy(s, holder, taker, item)
        if not s.keyOpens then return true end
        for _, kind in ipairs({ "doors", "chests" }) do
            if s.keyOpens(holder, item, kind) and not s.keyOpens(taker, item, kind) then return false end
        end
        return true
    end

    -- `actor`'s Trade with `other` that moves the key `h` (a bagHolders source) to its taker: the
    -- actor takes it from the holder, or (`gives`) the actor is the holder and hands it over. From
    -- the safest wait tile the gate allows where the game's Trade command lists `other`
    -- (ItemSubMenu_IsTradeAvailable: an adjacent ally, before any Canto move). The taker gives one
    -- back only with a full bag (giveBack); nil when it would give nothing. The game returns to the
    -- unit menu after a Trade (UNIT_ACTION_TRADED); the act ends with a Wait, which earns no Canto
    -- (TryMakeCantoUnit), as Supply's Take does.
    local function tradeAct(ctx, actor, other, h, gives, gate)
        local s = ctx.sight
        if not s.offers then return nil end
        local taker = gives and other or actor
        local back
        if #(taker.items or {}) >= Board.ITEM_COUNT then
            back = giveBack(ctx, taker, { id = h.key.id, uses = h.key.uses })
            if not back then return nil end
        end
        local tiles = s.offers(actor, waitTiles(ctx, actor), "trade", other)
        local best = safest(ctx, actor, gated(ctx, actor, tiles, gate))
        if not best then return nil end
        local a = action(actor, best, "trade", other)
        a.item, a.uses, a.lock, a.back, a.gives = h.key.id, h.key.uses, h.lock, back, gives or nil
        a.spends = spendsOpener(s, gives and actor or other, h.key.id) or nil
        a.restores = s.keyOpens and s.keyOpens(taker, h.key.id, "chests") or nil
        return a
    end

    -- Each unit's Trade (tradeFor on its goal), read once a decision: every unit's proposals ask
    -- every teammate's.
    local function need(ctx, u, objective)
        ctx.tradeNeed = ctx.tradeNeed or {}
        if ctx.tradeNeed[u.id] == nil then
            ctx.tradeNeed[u.id] = tradeFor(ctx, u, goalFor(ctx, u, objective)) or false
        end
        return ctx.tradeNeed[u.id] or nil
    end

    -- The hand-offs of robbed unit `u`'s items out of a thief's reach (ADR 0483, #688's items
    -- half): each item of its bag the judged phase's thefts take (`taken`, a set of item ids:
    -- the planner's st.stolen, so a thief the calendar brings this phase counts, and a holder of a
    -- Chest Key and a Crest hands off the one stolen), given by `u` to each teammate within its
    -- move and one, or taken from it by each teammate within theirs, as { unit = the actor, a =
    -- its act }. The planner's mend offers them for a unit its judged phase robs
    -- (M.handoffsFor); the judged phase plays the bags the Trade leaves (planner tradesIn), so a
    -- hand-off is worth what the theft it moves out of reach costs. On every unit's menu they
    -- were offered on quiet turns too, and Trades passed crests back and forth (replay l764d)
    M.handoffs = function(ctx, u, taken)
        local s, out = ctx.sight, {}
        local open = function() return true end
        for _, it in ipairs(u.items or {}) do
            if (taken or {})[it.id] then
                local h = { key = { id = it.id, uses = it.uses } }
                for _, t in ipairs(ctx.blues or {}) do
                    local reach = math.max(s.mov(u), s.mov(t)) + 1
                    if t.id ~= u.id and not t.dead and Board.distance(u.x, u.y, t.x, t.y) <= reach
                        and usableBy(s, u, t, it.id) then
                        -- the Trade is its actor's act: one that has acted makes none
                        for _, a in ipairs({ Board.canAct(u) and tradeAct(ctx, u, t, h, true, open) or false,
                                             Board.canAct(t) and tradeAct(ctx, t, u, h, false, open) or false }) do
                            if a then
                                a.handoff, a.why = true, "trade"
                                out[#out + 1] = { unit = a.unitId == u.id and u or t, a = a }
                            end
                        end
                    end
                end
            end
        end
        return out
    end

    -- The Trades on the army's key ways (#688): `u` takes the key its own way is fetched by
    -- (tradeFor), and, holding one, hands it to each teammate whose way is fetched by it.
    trades = function(ctx, u, gate, objective)
        local out = {}
        local h = need(ctx, u, objective)
        out[#out + 1] = h and tradeAct(ctx, u, h.holder, h, false, gate)
        for _, t in ipairs(ctx.blues or {}) do
            local n = t.id ~= u.id and not t.dead and need(ctx, t, objective)
            if n and n.holder.id == u.id then out[#out + 1] = tradeAct(ctx, u, t, n, true, gate) end
        end
        return out
    end
end

-- Whether the game lets `u` Talk to `t` (sight.canTalk), asked once per pair per decide.
local function talks(ctx, u, t)
    -- a Talk that recruited no one this attempt is not offered again: the game re-arms a paid
    -- recruit the party cannot pay (common-events.h EventScr_9EEB00, ENUF), and its check knows
    -- no gold, so the same Talk would spend the talker's act every turn (#679; botrun's unpaid)
    if ctx.unpaid and ctx.unpaid[u.charId .. ">" .. t.charId] then return false end
    -- nor one whose price is over the party's gold: the paid script then refuses the hire
    -- (EventScr_9EEB00's CHECK_MONEY), so the talker can recruit no one (#766: Ch14's Eirika,
    -- 9,980 gold against 9,420, was sent on Rennac while the free talker marched on the boss)
    local price = hirePrice(ctx, u, t)
    if price > 0 and price > partyGold(ctx) then return false end
    local k = u.id .. ">" .. t.id
    if ctx.talks[k] == nil then
        ctx.talks[k] = ctx.sight.canTalk ~= nil and ctx.sight.canTalk(u, t) or false
    end
    return ctx.talks[k]
end

-- The Rescues `u` may make: of each green unit on the field (an ally, bmphase.c
-- AreUnitsAllied), from each wait tile beside it the gate allows where the game's Rescue
-- command lists it (sight.offers: RescueUsability, CanUnitRescue's Aid against Con). Which one,
-- if any, is the planner's: what it saves is the judged phase's to read (ADR 0396). A blue
-- unit is not offered as a target: one carried cannot act, and the guides' Rescue is of a
-- green in danger (vanilla Ch2's Ross; docs/research/0014).
local function rescues(ctx, u, gate)
    local out = {}
    if not ctx.sight.offers or u.carrying then return out end
    for _, t in ipairs(ctx.onField) do
        if t.faction == "green" and not t.fogged then
            local k = u.id .. ">" .. t.id
            if not ctx.rescueTiles[k] then
                local beside = {}
                for _, tile in ipairs(waitTiles(ctx, u)) do
                    if manhattan(tile.x, tile.y, t.x, t.y) == 1 then beside[#beside + 1] = tile end
                end
                ctx.rescueTiles[k] = #beside > 0 and ctx.sight.offers(u, beside, "rescue", t) or {}
            end
            for _, tile in ipairs(ctx.rescueTiles[k]) do
                if gate(ctx, u, tile.x, tile.y, nil) then out[#out + 1] = action(u, tile, "rescue", t) end
            end
        end
    end
    return out
end

-- The Drops `u` may make of the unit it carries (board's `carrying`): from its own tile and
-- from each wait tile beside a unit that may Talk it over (recruitsOf: a carried recruit is
-- talked to once set down), onto each tile the game's drop list holds (sight.drops). Which is
-- the planner's to rank.
local function drops(ctx, u, gate)
    local out = {}
    local t = u.carrying and ctx.carried[u.carrying]
    if not t or not ctx.sight.drops then return out end
    local near, from = {}, {}
    for _, id in ipairs(ctx.recruitTalkers and ctx.recruitTalkers[t.id] or {}) do
        for _, b in ipairs(ctx.blues) do
            if b.id == id and b ~= u then near[#near + 1] = b end
        end
    end
    for _, tile in ipairs(waitTiles(ctx, u)) do
        local keep = tile.x == u.x and tile.y == u.y
        for _, b in ipairs(near) do
            if manhattan(tile.x, tile.y, b.x, b.y) <= 2 then keep = true end
        end
        if keep and gate(ctx, u, tile.x, tile.y, nil) then from[#from + 1] = tile end
    end
    for _, d in ipairs(#from > 0 and ctx.sight.drops(u, from) or {}) do
        for _, at in ipairs(d.drops) do
            local a = action(u, d, "drop", t)
            a.dropAt = { x = at.x, y = at.y }
            -- what can strike the unit set down there next phase: the planner pays it beside
            -- the carrier's own (Planner's risk). Read with the carrier's alone, a Drop beside
            -- two killers outranked holding the escort carried, and the hold never reached the
            -- judged phase (vanilla Ch19 s4009, #764)
            a.dropExposure, a.dropHp = exposureOf(ctx, t, at.x, at.y, nil), t.hp
            out[#out + 1] = a
        end
    end
    return out
end

-- The Summons `u` may make (Army growth: the Summoner's command, bmmenu.c SummonCommandUsability):
-- from each of the SUMMON_FROM safest wait tiles the gate allows, onto the SUMMON_AT free tiles
-- the game lists beside it (sight.summonTiles) that are nearest an enemy, where the Phantom
-- draws the strikes meant for a unit of the party. Which is the planner's to judge: the enemy phase
-- is played with the Phantom standing there.
local function summons(ctx, u, gate)
    local out = {}
    local sight = ctx.sight
    if not (sight.summoner and sight.summonTiles and sight.summoner(u)) then return out end
    local from = {}
    for _, t in ipairs(bySafety(ctx, u, waitTiles(ctx, u))) do
        if #from < M.SUMMON_FROM and gate(ctx, u, t.x, t.y, nil) then from[#from + 1] = t end
    end
    local function nearest(at)
        local d = math.huge
        for _, e in ipairs(ctx.enemies) do d = math.min(d, manhattan(e.x, e.y, at.x, at.y)) end
        return d
    end
    for _, t in ipairs(#from > 0 and sight.summonTiles(u, from) or {}) do
        local at = {}
        for i, p in ipairs(t.summons) do at[i] = { p = p, d = nearest(p), i = i } end
        table.sort(at, function(a, b)
            if a.d ~= b.d then return a.d < b.d end
            return a.i < b.i
        end)
        for i = 1, math.min(M.SUMMON_AT, #at) do
            local a = action(u, t, "summon")
            a.summonAt = { x = at[i].p.x, y = at[i].p.y }
            out[#out + 1] = a
        end
    end
    return out
end

-- A Talk from a wait tile the gate allows where the Talk command offers `t` (sight.offers);
-- nil when `u` cannot reach one. The tiles are asked once per pair per decide.
local function talkFrom(ctx, u, t, gate)
    if not talks(ctx, u, t) then return nil end
    local k = u.id .. ">" .. t.id
    ctx.talkTiles[k] = ctx.talkTiles[k] or ctx.sight.offers(u, waitTiles(ctx, u), "talk", t)
    for _, tile in ipairs(ctx.talkTiles[k]) do
        if gate(ctx, u, tile.x, tile.y, nil) then
            local a = action(u, tile, "talk", t)
            -- the gold the hire spends, for the planner to charge (st.priced)
            local price = hirePrice(ctx, u, t)
            if price > 0 then a.hirePrice = price end
            return a
        end
    end
    return nil
end

-- The march from `u` to `t` by the game's field from `t`, or the way through an obstacle where
-- that is shorter (breachFor), counted as turnsFor counts it (movesFor); nil = no way at all.
-- Both are movement cost: the field's is u's own cost grid to `t`, movesFor's is u's own grid
-- (sight.turnsTo is cost / MOV), so units are ranked on one count. A wall's wait is in the
-- second because that march is that long: running ahead of the wall's fall gains nothing.
local function marchLength(ctx, u, t)
    if breachFor(ctx, u, t) then return movesFor(ctx, u, t) end
    return walkFrom(ctx, t, u.x, u.y, u)
end

-- Whether `u` may Talk `t` over: the game's own check (talks), for a unit not on our side
-- and not hidden by the fog (a player knows no more than the fog shows).
local function mayTalkOver(ctx, u, t)
    return t.faction ~= "blue" and not t.fogged and talks(ctx, u, t)
end

-- The units able to act that could go and Talk `t` over (mayTalkOver, and `by` names them,
-- when given) with a way to it, in slot order: { { u, d = the march } }.
local function talkersOf(ctx, t, by)
    local out = {}
    for _, u in ipairs(ctx.actors) do
        if (not by or listed(by, u.charId)) and mayTalkOver(ctx, u, t) then
            local d = marchLength(ctx, u, { x = t.x, y = t.y, kind = RECRUIT })
            if d then out[#out + 1] = { u = u, d = d } end
        end
    end
    return out
end

-- The tile a talker can walk to that is nearest (x, y): where a pending recruit is met. Where it
-- arrived may be a tile no talker can walk to (a wyvern rider lands over a cliff: ch13's
-- Cormag). One march field per talker, from where it stands (sight.march, memoised by the sight
-- per class and tile for the board), then the nearest tile of it; ties go to the first in
-- reading order, so the choice is the same every read.
local function meetingTile(ctx, talkers, x, y)
    local best, bestD
    if not ctx.map then error("meetingTile: the board has no map (board.map)", 0) end
    for _, u in ipairs(talkers) do
        local field = ctx.sight.march(u, { x = u.x, y = u.y }) or {}
        for ty = 0, ctx.map.h - 1 do
            for tx = 0, ctx.map.w - 1 do
                local d = manhattan(tx, ty, x, y)
                if (not bestD or d < bestD) and field[ty] and field[ty][tx] then
                    best, bestD = { x = tx, y = ty }, d
                end
            end
        end
    end
    return best
end

-- The units a player unit may Talk over (mayTalkOver), by id: a recruit lost to any blow spoils
-- the clear (botrun's recruits_missing), as a green unit's death does. Every blue counts, one
-- that has acted too: it Talks next turn, so its recruit is no less one after a replan.
-- Then those a retry saw arrive and that are not on the board yet (ctx.pending: botrun's
-- pendingRecruits, ADR 0436): an owed recruit not on it counts as one at the tile it arrived on,
-- under the id "arrival:<charId>", from the turn it is read on until the first player turn it
-- stood on the board (boardTurn: T+1 after an enemy-phase arrival of turn T, T itself for a
-- start-of-turn one; a record without it reads turn + 1): a unit not there by then is not coming
-- this attempt, and its goal is none after. One our own act loaded (`by`: a door, chest or
-- village, #741) has no such turn: it is a goal until it comes. Its talkers are the units the
-- game's own check (mayTalkOver) lets Talk its charId -- that check reads the two charIds and
-- the event flags, never the unit. The
-- goal is the tile a talker can reach nearest to where it arrived (meetingTile), none when no
-- talker reaches anywhere.
-- -> out[id] = true, talkers[id] = the player units' ids that may Talk it over (goals.lua's
-- takers), and pending[id] = { id, charId, x, y } for the arrivals.
-- Then `loose` (#730 fix 2, ADR 0452): the red units on the field the game still owes
-- (ctx.owedRecruits) that no blue unit may Talk yet (vanilla Ch10's Marisa before Gerik joins).
-- They are NOT in `out`: no one can Talk them, so the march has nothing to stand beside and a
-- red keeps its damage and advance credit; only their death is priced (Planner's looseHit,
-- Goals.forfeited's `owed`, ADR 0475), with no goal and no row: a row nobody can take would hold the win.
-- Then `unlocks` (ADR 0541): for each talker recruit, the owed units no blue may Talk yet that
-- its recruit opens the way to (below); Goals.worth prices them on its goal.
local function recruitsOf(ctx)
    local out, talkers, loose = {}, {}, {}
    -- a carried recruit too (ctx.carried): a Drop sets it down to be talked to
    local units = {}
    for _, t in ipairs(ctx.onField) do units[#units + 1] = t end
    for _, id in ipairs(Board.sortedKeys(ctx.carried or {})) do
        units[#units + 1] = ctx.carried[id]
    end
    for _, t in ipairs(units) do
        for _, u in ipairs(ctx.blues) do
            if mayTalkOver(ctx, u, t) then
                out[t.id] = true
                talkers[t.id] = talkers[t.id] or {}
                table.insert(talkers[t.id], u.id)
            end
        end
    end
    local owed = ctx.owedRecruits or {}
    local locked = {}
    for _, t in ipairs(ctx.onField) do
        if t.faction == "red" and not t.fogged and owed[t.charId] and not out[t.id] then
            loose[t.id] = true
        end
        if t.faction ~= "blue" and not t.fogged and owed[t.charId] and not out[t.id] then
            locked[#locked + 1] = t
        end
    end
    -- The chains (ADR 0541): an owed unit on the field no blue may Talk yet (`locked`: a loose
    -- red, or a green no blue may Talk) that a talker recruit R would Talk over once R
    -- joins (mayTalkOver with R as the talker: the game's check reads the two charIds and the
    -- event flags, never R's side), and so on through it (vanilla Ch10: Innes unlocks Gerik and
    -- Tethys, Gerik unlocks Marisa). unlocks[R's id] = the sorted ids R's recruit opens the way
    -- to, transitively; none without a locked owed unit, so no other board reads anything new
    local unlocks = {}
    for _, r in ipairs(#locked > 0 and units or {}) do
        if out[r.id] then
            local got, frontier = {}, { r }
            while #frontier > 0 do
                local u = table.remove(frontier)
                for _, l in ipairs(locked) do
                    if not got[l.id] and mayTalkOver(ctx, u, l) then
                        got[l.id] = true
                        frontier[#frontier + 1] = l
                    end
                end
            end
            if next(got) then unlocks[r.id] = Board.sortedKeys(got) end
        end
    end
    local pending, here = {}, {}
    for _, t in ipairs(ctx.onField) do here[t.charId] = true end
    for id, t in pairs(ctx.carried or {}) do here[t.charId] = true end
    for _, p in ipairs(ctx.pending or {}) do
        -- one our own act loaded (`by`, #741) comes when we act, on no turn: botrun drops it
        -- once it has come this attempt
        if not here[p.charId] and (p.by or (ctx.turn or 0) < (p.boardTurn or p.turn + 1)) then
            local t = { id = "arrival:" .. p.charId, charId = p.charId, faction = "red", x = p.x,
                        y = p.y, by = p.by }
            local by = {}
            for _, u in ipairs(ctx.blues) do
                if mayTalkOver(ctx, u, t) then by[#by + 1] = u end
            end
            local at = #by > 0 and meetingTile(ctx, by, p.x, p.y)
            if at then
                t.x, t.y = at.x, at.y
                out[t.id], pending[t.id], talkers[t.id] = true, t, {}
                for _, u in ipairs(by) do table.insert(talkers[t.id], u.id) end
            end
        end
    end
    return out, talkers, pending, loose, unlocks
end

-- The blue units an earlier attempt saw our own act load (Timeline.joins, #849), by the act's
-- trigger key ("visit:5,12", Timeline.triggerKey): the planner stands each in the judged phase of
-- a plan that makes that act (its loadsIn). One whose character stands on the board now (on the
-- field or carried, any side) has come, or is someone else's to read: it is left out. No memory,
-- or none our acts loaded: {}, and no plan stands anyone.
local function loadsOf(ctx)
    local memory = ctx.style and ctx.style.memory
    if not memory then return {} end
    local here, out = {}, {}
    for _, u in ipairs(ctx.board and ctx.board.units or {}) do
        if u.charId and not u.dead and (u.onField or u.carriedBy) then here[u.charId] = true end
    end
    for k, list in pairs(Timeline.joins(memory)) do
        local kept = {}
        for _, j in ipairs(list) do
            if not here[j.charId] then kept[#kept + 1] = j end
        end
        if #kept > 0 then out[k] = kept end
    end
    return out
end

-- The recruits a talker marches on: those on the field, then each pending one (ctx.pendingRecruits,
-- at its meeting tile) in id order. A pending recruit our own act loads (`by`, #741) is no less a
-- recruit to march on: the talker that waits for it to appear is a turn or two behind a unit that
-- leaves the map faster than it chases (vanilla Ch14's Rennac).
local function recruitTargets(ctx)
    local out = {}
    for _, t in ipairs(ctx.onField) do out[#out + 1] = t end
    for _, id in ipairs(Board.sortedKeys(ctx.pendingRecruits or {})) do
        out[#out + 1] = ctx.pendingRecruits[id]
    end
    return out
end

-- A recruit claim, before anything else: a talker it names (any the game lets, when it names
-- none) talks the recruit over when it can reach it, else the nearest such talker (by the
-- field from the recruit) marches on it. Bot.decide's greedy path only: ctx.pending is the
-- planner's, so no pending recruit reaches it.
local function recruitFirst(ctx, gate)
    for _, c in ipairs(ctx.style.recruits or {}) do
        for _, t in ipairs(ctx.onField) do
            if t.faction ~= "blue" and listed(c.units, t.charId) then
                -- the Talk is the game's own check (talkFrom), the field's way or not: the field
                -- is one class's costs, not the talker's; only the march needs a way
                for _, u in ipairs(ctx.actors) do
                    if not c.by or listed(c.by, u.charId) then
                        local a = talkFrom(ctx, u, t, gate)
                        if a then return a end
                    end
                end
                local near, nearD
                for _, p in ipairs(talkersOf(ctx, t, c.by)) do
                    if not nearD or p.d < nearD then near, nearD = p.u, p.d end
                end
                if near then
                    local field = fieldFor(ctx, t, near)
                    local allowed = {}
                    for _, tile in ipairs(waitTiles(ctx, near)) do
                        if gate(ctx, near, tile.x, tile.y, nil) then allowed[#allowed + 1] = tile end
                    end
                    local tile = #allowed > 0 and M.pickMove(allowed, { cur = near, goal = t,
                                                                        field = field })
                    return action(near, tile or { x = near.x, y = near.y }, "wait")
                end
            end
        end
    end
    return nil
end

-- A habit, no claim needed: any Talk the game offers to a unit not on our side is taken.
local function talkHabit(ctx, gate)
    for _, u in ipairs(ctx.actors) do
        for _, t in ipairs(ctx.onField) do
            if t.faction ~= "blue" then
                local a = talkFrom(ctx, u, t, gate)
                if a then return a end
            end
        end
    end
    return nil
end

-- A wall's line: of `tiles`, those no nearer any walled enemy than the nearest of that claim's
-- walls on the field. A unit that is itself one of the claim's walls is not held by it. When
-- no tile is behind the line the unit is not held (it is already past it).
local function behindWalls(ctx, u, tiles)
    local kept = tiles
    for _, c in ipairs(ctx.style.walls or {}) do
        if not listed(c.units, u.charId) then
            for _, e in ipairs(ctx.enemies) do
                local line
                for _, w in ipairs(matchesVs(c.vs, e) and ctx.blues or {}) do
                    local d = manhattan(w.x, w.y, e.x, e.y)
                    if listed(c.units, w.charId) and (not line or d < line) then line = d end
                end
                if line then
                    local behind = {}
                    for _, t in ipairs(kept) do
                        if manhattan(t.x, t.y, e.x, e.y) >= line then behind[#behind + 1] = t end
                    end
                    kept = behind
                end
            end
        end
    end
    return #kept > 0 and kept or tiles
end

-- A terrain claim holds that tile AGAINST its enemies: of the allowed `tiles`, those of the
-- first claimed terrain that an enemy `vs` names reaches; all of them when there are none, so
-- a unit out of those enemies' reach marches on. Without sight.terrain this is a no-op: the
-- bot never guesses a tile's terrain.
local function onTerrain(ctx, tiles)
    local terrainAt = ctx.sight.terrain
    if not terrainAt then return tiles end
    for _, c in ipairs(ctx.style.terrains or {}) do
        local on = {}
        for _, t in ipairs(tiles) do
            if terrainAt(t.x, t.y) == c.tile and nearestReaching(ctx, c.vs, t.x, t.y) then
                on[#on + 1] = t
            end
        end
        if #on > 0 then return on end
    end
    return tiles
end

-- The turns from `turn` to the next arrival a retry's `memory` (style.memory) saw a turn bring
-- (Timeline.holdTurns), or nil when none is left. botrun hashes it too: it is part of what
-- decide reads.
function M.nextArrival(memory, turn)
    for _, t in ipairs(Timeline.holdTurns(memory)) do
        if t > turn then return t - turn end
    end
    return nil
end

-- A remembered arrival: the turn before it, the march holds (the no-goal rule above); attacks
-- are still made. The turn is board.turn (decide has checked it is there).
local function holding(ctx) return M.nextArrival(ctx.style.memory, ctx.turn) == 1 end

local function march(ctx, u, gate, objective)
    local tiles = behindWalls(ctx, u, waitTiles(ctx, u))
    local allowed = onTerrain(ctx, gated(ctx, u, tiles, gate))
    local goal = nil
    if not holding(ctx) then goal = marchGoal(ctx, u, objective) end
    if #allowed == 0 or not goal then
        -- nowhere is safe enough, or nothing to march to (or a hold): end where the worst
        -- case is smallest, the unit's own tile first on a tie (holding costs nothing)
        return safest(ctx, u, #allowed > 0 and allowed or tiles)
    end
    -- no enemies passed: pickMove's cork fallback pushes at a foe when the march is jammed,
    -- and over tiles the style allowed that push is the greedy bot's charge, not this one's
    return M.pickMove(allowed, { cur = u, goal = goal, field = fieldFor(ctx, goal, u) })
end

-- A wall's approach: of the wait tiles the gate allows, one a walled enemy reaches, the
-- nearest that enemy; nil when there is none (then the wall takes the normal pick).
local function approach(ctx, u, gate, vs)
    local best, bestD
    for _, t in ipairs(waitTiles(ctx, u)) do
        if gate(ctx, u, t.x, t.y, nil) then
            local e, d = nearestReaching(ctx, vs, t.x, t.y)
            if e and (not bestD or d < bestD) then best, bestD = t, d end
        end
    end
    return best
end

-- The claimed units' move, before the most-threatened rule: a carry's units attack the
-- carried enemy, then a wall's attack the walled enemy or stand on its approach. Claim order,
-- then slot order; nil when no claimed unit has such a move.
local function claimedMove(ctx, gate)
    for _, field in ipairs({ "carries", "walls" }) do
        for _, c in ipairs(ctx.style[field] or {}) do
            for _, u in ipairs(ctx.actors) do
                if listed(c.units, u.charId) then
                    local a = bestAttack(ctx, u, gate, c.vs)
                    if a then return strikeAct(u, a) end
                    local t = field == "walls" and approach(ctx, u, gate, c.vs)
                    if t then return action(u, t, "wait") end
                end
            end
        end
    end
    return nil
end

local function seize(ctx)
    local s = ctx.seizeTile
    if not s then return nil end
    for _, u in ipairs(ctx.actors) do
        if canSeize(ctx, u) then
            for _, t in ipairs(endTiles(ctx, u)) do
                if t.x == s.x and t.y == s.y then return action(u, t, "seize") end
            end
        end
    end
    return nil
end

-- A heal act's staff, from the game's heal read (`h`: sight.heals' entry, or a candidate that
-- copied it): its slot, the HP it restores (the planner reads what the target is short by when
-- it lands) and the experience it teaches the healer (sight.staffExp: the planner's score).
local function healWith(a, h)
    a.slot, a.amount, a.exp = h.slot, h.amount, h.exp
end

-- Whether `healer`, standing on `from`, can stand within reach `r` of tile `p` next turn (one of
-- its staves' own reach, the game's staff range): a tile 1 to r away (Manhattan), on `map`,
-- that its own MOV gets it to. sight.turnsTo with the healer's tile `from` as its `tile`
-- (GenerateExtendedMovementMap: the costs out from it, units not blocking, as for the AI), read
-- at each tile; the walk goes round the holders (sight.solidFor), as the game's move map does,
-- so a red standing on the way bars the reach too. The planner's wear (healsNext, ADR 0421)
-- and the wounded's step to a healer (toHealer, ADR 0540) both ask it, each with its own
-- `memo` (a table, for the decision): the answer per healer, its tile, the reach and the tile.
function M.healerReaches(sight, map, healer, from, p, r, memo)
    local k = healer.id .. "@" .. from.x .. "," .. from.y .. ">" .. p.x .. "," .. p.y .. "/" .. r
    if memo and memo[k] ~= nil then return memo[k] end
    local ok = false
    for dx = -r, r do
        local span = r - math.abs(dx)
        for dy = -span, span do
            local x, y = p.x + dx, p.y + dy
            if not ok and (dx ~= 0 or dy ~= 0) and x >= 0 and y >= 0 and x < map.w
                    and y < map.h then
                local t = sight.turnsTo(healer, from, { x = x, y = y })
                ok = t ~= nil and t <= 1 + Goals.DUST
            end
        end
    end
    if memo then memo[k] = ok end
    return ok
end

-- The heal staves `healer` can use (sight.staves, the game's own list), each { slot, amount,
-- range, uses }: the one read of them the healer's goal (M.healGoal), the wounded's step
-- (M.toHealer) and the planner's wear (healsFor) all take. {} for a unit with none.
function M.healStaves(sight, healer)
    local out = {}
    for _, sv in ipairs(sight.staves and sight.staves(healer) or {}) do
        if (sv.amount or 0) > 0 then out[#out + 1] = sv end
    end
    return out
end

-- The reach at which `healer` can restore `ally` whole (ADR 0540): the longest range of its heal
-- staves whose amount the ally misses at least (the heal is spent whole, the game's own
-- GetUnitItemHealAmount, not a share of max HP); 0 when none does or the ally is not hurt.
-- The one bar both the healer's goal (it leaves its march only for such an ally) and the
-- wounded's step (it steps only to such a healer) hold. A heal of an ally already in reach
-- (staffHeal) has no bar: any wounded ally is healed.
function M.healBar(sight, healer, ally)
    if not (ally.maxhp and ally.hp < ally.maxhp) then return 0 end
    local missing, r = ally.maxhp - ally.hp, 0
    for _, sv in ipairs(M.healStaves(sight, healer)) do
        if sv.amount <= missing then r = math.max(r, sv.range or 1) end
    end
    return r
end

-- Each wounded unit's missing HP, { [unit id] = missing }, and how many there are: staffHeal's
-- measure of a heal (the ally's missing HP up to the staff's amount).
function M.missingHp(ctx)
    local missing, hurt = {}, 0
    for _, b in ipairs(ctx.blues) do
        if b.maxhp and b.hp < b.maxhp then missing[b.id], hurt = b.maxhp - b.hp, hurt + 1 end
    end
    return missing, hurt
end

-- The ally healer `u` heads for when it has no job of its own (ADR 0540): of the other units of
-- the army it could restore whole (M.healBar: one that misses at least what a staff of its
-- restores), the nearest on `u`'s own movement (turnsFor), then the one missing the most, then
-- board order. A tile { x, y, heal = that ally's id }; nil for a unit with no heal staff, with
-- no such ally or no way to one, and for a unit a Seize needs (the game lets it take the
-- throne: the win waits on its march). goalFor reads it after a job and before the objective.
-- Memoised for the decision: it reads the board as the decision found it.
function M.healGoal(ctx, u)
    ctx.healGoals = ctx.healGoals or {}
    local memo = ctx.healGoals[u.id]
    if memo ~= nil then return memo or nil end
    local best
    -- Only the Seize unit is exempt: a unit with a job keeps it ahead of the heal goal (goalFor's
    -- order), and neither vanilla lord can use a staff, so a lord or boss-kill unit leaving its
    -- objective for a heal does not arise.
    if not (ctx.seizeTile and canSeize(ctx, u)) then
        for _, b in ipairs(ctx.blues) do
            if b ~= u and M.healBar(ctx.sight, u, b) > 0 then
                local turns = turnsFor(ctx, u, { x = b.x, y = b.y })
                local missing = b.maxhp - b.hp
                if turns and (not best or turns < best.turns - Goals.DUST
                        or (turns <= best.turns + Goals.DUST and missing > best.missing)) then
                    best = { turns = turns, missing = missing,
                             tile = { x = b.x, y = b.y, heal = b.id } }
                end
            end
        end
    end
    ctx.healGoals[u.id] = best and best.tile or false
    return best and best.tile
end

-- The wounded unit `u`'s step to a healer (ADR 0540): of its wait tiles, the safest (bySafety,
-- the most ground toward its goal on a tie, `gain`) from which an ally healer can heal it next
-- turn from where that healer stands (M.healerReaches, at the reach M.healBar gives: a staff
-- counts only where `u` misses at least what it restores). nil when no healer's staff
-- qualifies or no tile is in reach. A tile can be in reach only within the healer's move and
-- the staff's range of it (Manhattan), so the safest first and the first tile the game's read
-- passes: the move read is asked of a few tiles, not every one.
-- Two reads are left to the planner on purpose: the healer's reach is read from the tile it
-- starts on (the plan may move it, and the wear's healsNext reads it again from where the plan
-- leaves it), and no gate is taken (a march gate would drop the safest tile, which bySafety
-- already ranks first) nor does it keep two wounded units off one tile. A plan that puts two
-- on one tile, or leaves the step unhealed, is the planner's admission and wear to refuse; the
-- step is one offered act among others.
function M.toHealer(ctx, u, gain)
    if not (ctx.sight.staves and ctx.sight.turnsTo and u.maxhp and u.hp < u.maxhp) then
        return nil
    end
    local reach = {}
    for _, h in ipairs(ctx.blues) do
        local r = h ~= u and M.healBar(ctx.sight, h, u) or 0
        if r > 0 then reach[#reach + 1] = { h = h, r = r, far = ctx.sight.mov(h) + r } end
    end
    if #reach == 0 then return nil end
    local near = {}
    for _, t in ipairs(waitTiles(ctx, u)) do
        for _, q in ipairs(reach) do
            if manhattan(t.x, t.y, q.h.x, q.h.y) <= q.far then
                near[#near + 1] = t
                break
            end
        end
    end
    ctx.healReach = ctx.healReach or {}
    for _, t in ipairs(bySafety(ctx, u, near, gain)) do
        for _, q in ipairs(reach) do
            if M.healerReaches(ctx.sight, ctx.map, q.h, q.h, t, q.r, ctx.healReach) then return t end
        end
    end
    return nil
end

-- A healer's staff, once the fighters have acted: of the heals the game offers (sight.heals) from wait
-- tiles the gate allows, the one restoring the most HP -- the ally's missing HP up to the
-- staff's amount -- then the most wounded ally, then the safest tile. Slot order picks among
-- healers. nil when no ally is wounded or no healer reaches one.
local function staffHeal(ctx, gate, only)
    local missing, hurt = M.missingHp(ctx)
    if not (hurt > 0 and ctx.sight.heals) then return nil end
    local best
    for _, u in ipairs(only and { only } or ctx.actors) do
        -- a shortcut only: sight.heals reads the game's list, which never holds the healer
        -- (Sight.asActive), so a healer wounded alone is skipped without asking it
        if hurt > (missing[u.id] and 1 or 0) and #ctx.sight.staves(u) > 0 then
            for _, t in ipairs(waitTiles(ctx, u)) do
                if gate(ctx, u, t.x, t.y, nil) then
                    for _, h in ipairs(ctx.sight.heals(u, t.x, t.y)) do
                        for _, id in ipairs(h.targets) do
                            local gain = math.min(missing[id] or 0, h.amount)
                            local c = { u = u, tile = t, slot = h.slot, id = id, gain = gain,
                                        amount = h.amount, exp = h.exp,
                                        left = -(missing[id] or 0),
                                        worst = worstCase(ctx, u, t.x, t.y, nil).sum }
                            if gain > 0 and (not best or c.gain > best.gain
                                    or (c.gain == best.gain and (c.left < best.left
                                        or (c.left == best.left and c.worst < best.worst)))) then
                                best = c
                            end
                        end
                    end
                end
            end
        end
        if best then break end
    end
    if not best then return nil end
    local a = action(best.u, best.tile, "staff", nil)
    a.targetId, a.gain = best.id, best.gain
    healWith(a, best)
    for _, b in ipairs(ctx.blues) do
        if b.id == best.id then a.target = b.charId end
    end
    return a
end

-- A unit's own heals (sight.mends: a Vulnerary, an Elixir) as the game allows them, at any HP
-- below max (CanUnitUseItem): { { slot, amount } }, one per item kind; {} when none.
local function ownHeals(ctx, u)
    if not (ctx.sight.mends and u.maxhp and u.maxhp > u.hp) then return {} end
    return ctx.sight.mends(u)
end

-- `acts` of `u`, each told the ally its act's tile asks to move (`vacate`) and what can strike
-- it where it ends (Board.endTile: a Canto move's tile) next phase (`exposure`, each enemy's own
-- strike: the planner's odds).
local function withExposure(ctx, u, acts)
    for _, a in ipairs(acts) do
        local friend = vacated(ctx, u, a.move.x, a.move.y)
        a.vacate = friend and friend.id
        -- a strike's weapon, or the one a wait holds (M.baitAt's, the sparing menus')
        local held = (a.act == "attack" or a.act == "wait") and a.slot or nil
        local at = Board.endTile(a)
        a.exposure = exposureOf(ctx, u, at.x, at.y, held)
        -- a strike's spares (#642) too: what strikes the unit next phase depends on the weapon
        -- it holds, and a spare is played in its strike's place
        if a.spares then withExposure(ctx, u, a.spares) end
    end
    return acts
end

-- That heal's "item" act on `tile`. `keyed`: the unit holds more than one heal kind, so each
-- act is told apart by its slot (slotKey, the planner's key, as a strike's spare is); with one
-- the key is as it always was.
local function healAct(u, m, tile, keyed)
    local a = action(u, tile, "item", nil)
    a.slot, a.gain, a.amount = m.slot, math.min(u.maxhp - u.hp, m.amount), m.amount
    if keyed then a.slotKey = true end
    return a
end

-- The planner's offer of a unit's own heals (`heals`, ownHeals', when the caller has read
-- them), each on the safest tile the gate allows: one act per heal. Offered whenever the game
-- allows it; the planner prices the HP each throws away (ADR 0408) and so picks between them.
-- {} when there is none.
local function mends(ctx, u, gate, heals)
    heals = heals or ownHeals(ctx, u)
    if #heals == 0 then return {} end
    local allowed = gated(ctx, u, waitTiles(ctx, u), gate)
    -- no tile at all only for a re-listing's unit (M.candidates' opts.tiles)
    local tile = safest(ctx, u, #allowed > 0 and allowed or waitTiles(ctx, u))
    local out = {}
    for _, m in ipairs(tile and heals or {}) do out[#out + 1] = healAct(u, m, tile, #heals > 1) end
    return out
end

-- One act `a` of `u` the planner builds itself (the heal swap's, the bait's), told its tile's
-- ally and its exposure as every offered act is (withExposure): without the `vacate`, the swap's
-- heal took Kyle's (charId 0x11) tile before he left it, and the harness could not end the
-- move there (vanilla E_19, 2026-11-16: "could not perform item").
local function offeredAt(ctx, u, a) return withExposure(ctx, u, { a })[1] end

-- The planner's mend of a unit a thief robs (ADR 0483): the Trades that move the items its
-- judged phase takes (`taken`, item ids) to a teammate (M.handoffs), each offered as the menus'
-- acts are (withExposure). ctx: M.candidates' second value.
function M.handoffsFor(ctx, u, taken)
    local out = {}
    for _, h in ipairs(M.handoffs(ctx, u, taken)) do out[#out + 1] = offeredAt(ctx, h.unit, h.a) end
    return out
end

-- The planner's mend of a recruit our counter fells (#730): `u`'s own act `a` in the plan, a plain
-- wait or a strike, holding the weapon whose counter spares it (sparingPicks on that one spot), or
-- nil. The menus offer M.GENTLE such acts per unit, the cheapest by a read of every enemy that
-- reaches a tile; the judge's phase may play another, so the act the plan chose had no twin on
-- the menu (vanilla Ch10 s4005 a1, turn 5: Franz, 0x04, struck from (1,19) holding his Iron
-- Lance, the two gentle strikes offered were on another target, and his counter killed Amelia,
-- 0x12). Read on the decision's own board (ctx: M.candidates' second value), as the menus' gentle
-- acts are: an act the planner re-listed on a board its plan changes (`needs`, menusFor) has no
-- twin here, its own re-listed menu carries the gentle acts read on that board. In a later mend
-- round an earlier act may have killed a threat the twin's cost still counts; the cost only picks
-- the weapon, and the judged phase decides the plan.
function M.sparingTwin(ctx, u, a)
    local recruit = sparingRecruit(ctx, u)
    if not recruit or a.needs then return nil end
    local spot = M.waitSpot(ctx, u, a)
    if not spot and a.act == "attack" and a.targetId and not a.slotKey then
        local here = M.strikeGroups(ctx.priced[u] or {})[spotKey(a.targetId, a.move.x, a.move.y)]
        if here then spot = M.strikeSpot(u, here, a) end
    end
    local twin = spot and sparingPicks(ctx, u, recruit, { spot }, 1)[1]
    if not twin then return nil end
    if a.act == "attack" then twin.slotKey = true end
    return offeredAt(ctx, u, twin)
end

-- The planner's heal swap: unit `u`'s own heals on `tile`, one act each, {} when none (ctx:
-- M.candidates' second value).
function M.mendsAt(ctx, u, tile)
    local out, heals = {}, ownHeals(ctx, u)
    for _, m in ipairs(heals) do
        out[#out + 1] = offeredAt(ctx, u, healAct(u, m, tile, #heals > 1))
    end
    return out
end

-- The planner's bait (#641): `u`'s wait on `tile` holding the weapon in bag slot `slot` (the
-- act's `slot`, its key's too: the harness equips it before the Wait, and the judged phase arms
-- the unit with it), where the boss `boss` reaches it (its exposure there, with that weapon
-- held; whether the AI picks `u` over another target is the judged phase's read) and the
-- counter takes HP off it. nil when it is not: a tile `u` may not strike the boss from
-- (strikeTiles: the throne's rule and the avoid claims, as the strike itself), one the boss
-- does not reach, or a counter that cannot hurt it (a range-2 tile against a
-- range-1 boss). No march or hold offers a strike tile (vanilla E_20: Ephraim, charId 0x0F,
-- never offered 11,12 to wait on), and no style gate is asked: the strikes it stands for are
-- offered ungated (`priced`, ADR 0396) and the cap judges the plan.
function M.baitAt(ctx, u, boss, tile, slot)
    local may = false
    for _, t in ipairs(strikeTiles(ctx, u, boss)) do
        if t.x == tile.x and t.y == tile.y then may = true end
    end
    if not may then return nil end
    local _, back = counterOn(ctx, u, tile.x, tile.y, slot, function(e) return e.id == boss.id end)
    if back > Goals.DUST then
        return offeredAt(ctx, u, waitHolding(u, tile, slot))
    end
    return nil
end

-- The old clear-bot through decide: the first unit in slot order, pickTarget's pick, else
-- pickMove toward the goal over u's own march distance (sight.march) when there is one. With
-- no field pickMove's cork rule sends it at the nearest enemy, which is the charge the greedy
-- bot has always made.
local function greedy(ctx, objective)
    local u = ctx.actors[1]
    local targets = {}
    for _, e in ipairs(ctx.enemies) do
        targets[#targets + 1] = { x = e.x, y = e.y, hp = e.hp, is_boss = e.isBoss, unit = e }
    end
    -- tilesFor gives the strike tiles per target, so no shared reach is passed
    local pick = M.pickTarget(nil, targets, { weapons = ctx.sight.weapons(u),
        tilesFor = function(t) return strikeTiles(ctx, u, t.unit) end })
    if pick then return action(u, pick.tile, "attack", pick.target.unit, pick.slot) end
    local b = breach(ctx, u, function() return true end, objective)
    if b then return b end
    local goal = marchGoal(ctx, u, objective)
    local tile = M.pickMove(waitTiles(ctx, u), { cur = u, goal = goal,
                                                 field = fieldFor(ctx, goal, u), enemies = targets })
    return action(u, tile, "wait")
end

-- An experiment's benched unit (style.bench: a playthrough without it, botrun's api.bench)
-- only waits where it stands, and is still in the enemy's reach there: its wait, else nil.
-- Every way the bot acts reads it, the planner's candidates and decide alike, so a benched
-- run never plays the unit (PR #585 review: decide, the greedy style's and the planner's
-- fallback, played it).
local function benchedWait(ctx, u)
    if ctx.style and ctx.style.bench and listed(ctx.style.bench, u.charId) then
        return action(u, u, "wait")
    end
end

function M.decide(board, sight, style, opts)
    local aggression = style and style.aggression
    local gate = GATES[aggression]
    if not gate and aggression ~= "greedy" then
        error("bot.lua: unknown aggression " .. tostring(aggression))
    end
    if #Timeline.holdTurns(style.memory) > 0 and board.turn == nil then
        error("bot.lua: a remembered arrival (Timeline.holdTurns) needs board.turn")
    end
    local ctx = context(board, sight, opts)
    ctx.style, ctx.turn = style, board.turn
    ctx.unpaid = opts and opts.unpaid
    -- this attempt's first board turn per arrival (botrun's stamps): a retry dates a loss by a
    -- unit the play brought from it (Timeline.deadlines, #765)
    ctx.appeared = opts and opts.appeared
    if #ctx.actors == 0 then return nil end
    for _, u in ipairs(ctx.actors) do
        local held = benchedWait(ctx, u)
        if held then return held end
    end
    local objective = sight.objective
    local s = seize(ctx)
    if s then return s end
    if not gate then return greedy(ctx, objective) end
    local recruit = recruitFirst(ctx, gate)
    if recruit then return recruit end

    local attacks = {}
    for _, u in ipairs(ctx.actors) do
        local a = bestAttack(ctx, u, gate)
        attacks[u] = a
        if a and a.sure then return strikeAct(u, a) end
    end
    local talk = talkHabit(ctx, gate)
    if talk then return talk end
    local claimed = claimedMove(ctx, gate)
    if claimed then return claimed end
    -- Healers act after the fighters, as a player heals after the attacks: the staff then
    -- covers what this phase's counters cost, before the enemy phase.
    local fighters = {}
    for _, c in ipairs(ctx.actors) do
        if not (sight.staves and #sight.staves(c) > 0) then fighters[#fighters + 1] = c end
    end
    if #fighters == 0 then
        local healed = staffHeal(ctx, gate)
        if healed then return healed end
    end
    -- the most threatened: the largest worst case where it stands, then the most coverage
    local pool = #fighters > 0 and fighters or ctx.actors
    local u, most, count = pool[1], 0, 0
    for _, c in ipairs(pool) do
        local w, d = worstCase(ctx, c, c.x, c.y, nil).sum, sight.danger(c.x, c.y)
        if w > most or (w == most and d > count) then u, most, count = c, w, d end
    end
    local a = attacks[u]
    if a then return strikeAct(u, a) end
    -- decide, which judges no plan, heals only when no HP of the item is thrown away: the
    -- largest heal that fits
    local fit
    for _, m in ipairs(ownHeals(ctx, u)) do
        if u.maxhp - u.hp >= m.amount and (not fit or m.amount > fit.amount) then fit = m end
    end
    local healed = fit and mends(ctx, u, gate, { fit })[1] or nil
    return healed or breach(ctx, u, gate, objective)
        or action(u, march(ctx, u, gate, objective), "wait")
end

-- Why decide holds, as log lines, for a run that ends `stuck`: the objective, every enemy, and
-- per blue unit what decide weighs -- its wait tiles and how many the style's gate allows, the
-- march goal, the obstacle that opens the way to it when it is cut off, and the field distance
-- from the goal (where it stands, the best wait tile, the best allowed one), and per enemy it can strike, the tiles in range, how many the gate allows, and
-- the best (largest-margin) exchange: our hit/damage and its counter against our HP.
-- Exploring (#510 step 9; Nicolas: a new player does not know the rewards, so it visits
-- every village and opens every chest it can): each village or chest still open
-- (sight.explorable) sends one unit the game lets use it (sight.canExplore) marching to it, the
-- nearest by the game's own field from the tile; each tile one unit, each unit one tile, the
-- nearest pair first. A Talk recruit comes before them all, paired with its talkers the same way.
-- ctx.exploreGoal[unit id] = the tile, which goalFor reads.
-- `sent` (the last plan's goals, { {id, x, y} }) is kept first: a unit sent to a tile keeps it
-- while the tile is open and the unit can still reach and use it, acted this turn or not.
-- Re-picking each decision handed ch02's (12,3) between two units, and no one reached it.
-- The game's check is a menu's, asked only of a unit that can act: an acted unit keeps its
-- tile on the path alone (asked anyway, ch02's turn-7 "no" was cached into turn 8).
-- A unit cut off from the tile is sent when breachFor finds the door or wall that opens the
-- way (the march then opens it, as for any goal): ch03's (6,12) chest sits behind a door,
-- and pairing only the units a path reached left it unopened in every attempt.
-- The villages and chests still worth a trip: what the game offers (sight.explorable) less
-- the tiles this run has already explored (ctx.explored), each with its worth and when it
-- closes (Goals.openTiles). A House keeps its Visit for good (eventinfo House(0, ...)):
-- vanilla Ch1's two held Seth and Eirika for nine turns.
local function openTiles(ctx) return Goals.openTiles(ctx.sight, ctx.style, ctx) end

-- The reds that hold their tile (sight.holders: their own AI moves them only to strike a unit in
-- their reach), as a set of ids, read once a decision. Such a red reaches the same tiles at every
-- enemy phase while it lives, so it is the one threat a later phase of a way is read against
-- (legLive). None where the sight reads none.
local function holderIds(ctx)
    if ctx.holderIds then return ctx.holderIds end
    local set = {}
    for _, r in ipairs(ctx.sight.holders and ctx.sight.holders() or {}) do set[r.id] = true end
    ctx.holderIds = set
    return set
end

-- The death chance on one stop of a way (legLive): `u` on (x, y) in the enemy phase the way stands
-- it there in, `way` the way's own read so far (routeLoss). `last`: the stop the way ends on.
-- - The coming enemy phase (way.now, its first stop) is the board as it stands, read as the
--   planner admits a plan: every red that reaches the stop (dieAt, the planner's own exposure
--   read) against the unit's cap (capFor, Planner.admits: what closerThreats reads). A first stop
--   over the cap is one the planner refuses, so the way is refused (way.refused) and the job is
--   none (#764's `twq` T9: the talker at 5 HP read its Talk tile as a death the planner's plan
--   never chose, turn after turn).
-- - A later phase reads only the reds that hold their tile (holderIds): a red that moves stands
--   elsewhere then (toward the army, fighting it, or dead), and the decision on that turn prices
--   the way again from the board it then has. A holder that struck u on an earlier stop has left
--   its tile for it (its AI moves it only to strike a unit in its reach): it is read from the tile
--   it struck from (way.drawn, sight.strike's `from`).
-- - The recruit a Talk way ends beside (way.target) joins on the Talk, so she is not read on its
--   last stop.
-- Was: every stop against the reds where they stand now, combined, so a Talk 6 turns away read
-- as a certain death through tiles reds held on turn 1 and had left long before the talker came
-- (vanilla Ch9 s4003, `tj3` a3: recruit 18's Talk netted -658 on turn 1 and was a job only once
-- its talker stood beside her on turn 10).
-- the planner's own admission of one unit's death odds: the one test a job's way and a
-- closer's lead both put to a read (ADR 0523)
local function overCap(ctx, u, die)
    return not planner().admits(die, capFor(ctx, u.charId))
end

local function stopDie(ctx, u, x, y, way, last)
    local spared = last and way.target or nil
    local die, hit = 0, {}
    local function note(e, f)
        if f and f.takenDist and f.takenTile then
            hit[e.id] = { e = e, x = f.takenTile.x, y = f.takenTile.y }
        end
    end
    if way.now then
        die = dieAt(ctx, u, x, y, nil, nil, spared)
        if overCap(ctx, u, die) then way.refused = true end
        for _, s in ipairs(exposure(ctx, u, x, y)) do
            if not sameUnit(s.by, spared) then note(s.by, s.f) end
        end
    else
        local held = holderIds(ctx)
        die = dieAt(ctx, u, x, y, nil, nil, spared, function(s)
            if held[s.by.id] and not way.drawn[s.by.id] then
                note(s.by, s.f)
                return s.f
            end
        end)
        for id, d in pairs(way.drawn) do
            if not sameUnit(d.e, spared) then
                local f = strike(ctx, u, d.e, x, y, nil, d)
                if f and f.takenDist then die = die + strikeDie(ctx, f, u.hp) end
                note(d.e, f)
            end
        end
    end
    for id, d in pairs(hit) do
        if holderIds(ctx)[id] then way.drawn[id] = d end
    end
    way.now = false
    return math.min(die, 1)
end

-- The survival of one leg: `u` down `field` from (x, y), a turn of MOV a stop, each stop read at
-- the enemy phase u stands there in (stopDie, ADR 0523); 1 when (x, y) is off the field. Each
-- leg starts a fresh turn: the march stops at a door to open it. `final`: the way's last leg,
-- which ends beside its target when it has one (a Talk), else on the tile.
local function legLive(ctx, u, field, x, y, way, final)
    if not (field and field[y] and field[y][x]) then return 1 end
    local mov, live = ctx.sight.mov(u), 1
    local stopAt = final and way.target and 1 or 0
    while field[y][x] > stopAt do
        -- one turn: down the field while each step's cost fits in what is left of MOV
        local left, moved = mov, false
        while true do
            local cur, bx, by, bn = field[y][x], nil, nil, nil
            for _, side in ipairs(SIDES) do
                local nx, ny = x + side[1], y + side[2]
                local n = field[ny] and field[ny][nx]
                if n and n < cur and n >= stopAt and cur - n <= left and (not bn or n < bn) then
                    bx, by, bn = nx, ny, n
                end
            end
            if not bn then break end
            left, x, y, moved = left - (cur - bn), bx, by, true
        end
        if not moved then break end
        live = live * (1 - stopDie(ctx, u, x, y, way, final and field[y][x] <= stopAt))
    end
    -- a way that starts this phase with no step (u already there) stands nothing new this phase
    way.now = false
    return live
end

-- The legs of `u`'s way from `from` (a unit, or a chain's tile as turnsFor reads it) to `tile`,
-- { goal, x, y } each, first to last: the walk alone when it is as short, else a walk to each
-- obstacle on turnsFor's way through them (chainTo, the march's own chain) and on to the tile,
-- each leg starting where its field is joined past the obstacle before it (stepsOnto). A lock
-- reached by its key's way (keyWay) is read as walked to directly. A leg with no join tile ends
-- the read there (the rest of the way is no loss): viaObstacle priced that way through the
-- same stepsOnto, so it is reached only when a field went missing in between.
local function wayLegs(ctx, u, tile, from)
    local chain = chainTo(ctx, u, tile, nil, from)
    chain[#chain + 1] = tile
    local legs, at = {}, from
    for i, g in ipairs(chain) do
        legs[#legs + 1] = { goal = g, x = at.x, y = at.y }
        local nxt = chain[i + 1]
        if not nxt then break end
        local field = fieldFor(ctx, nxt, u)
        local _, ex, ey
        if field then _, ex, ey = stepsOnto(ctx, nxt, field, g, u) end
        if not ex then break end
        at = { x = ex, y = ey }
    end
    return legs
end

-- The chance `u` dies on its march to `tile` (#766: a job is worth its goal for the least
-- expected loss, #764): the tiles its march stops on, a turn of MOV each down its own field to
-- the tile (sight.march), from `from` (a chain's last tile) or where it stands, each read at the
-- enemy phase u stands there in (legLive, ADR 0523), u at its HP now; the stops together. Only a
-- way that starts this player phase (`now`: u has not acted, and no earlier job comes first)
-- has a stop in the coming enemy phase; an acted unit's march, or a chain's next job, starts on a
-- later turn. An estimate: our army does not cover u. Vanilla Ch14 (`s766a`): a talker sent
-- west for Rennac and a thief sent to a chest behind a door both walked into the corridor the
-- enemy held, and the death cap turned the one back and wore the other down to its death.
-- Where the way turnsFor counts goes through doors or walls (viaObstacle: u is cut off, or that
-- way is the shorter), the march is read leg by leg along it (wayLegs), each leg after the first
-- in a later phase. Was: a goal with no field to u read as no loss, so a chest behind a shut
-- door was safe from anywhere (vanilla Ch21 s4009, `c688m`: Eirika's job to the (2,18) chest,
-- behind the (4,18) door, read loss 0 for 30 turns past a Draco Zombie that kills her in one
-- blow).
local function routeLoss(ctx, u, tile, from, target)
    from = from or u
    local now = not startsLate(u, from) and (from.late or 0) == 0
    local key = u.id .. ">" .. tileKey(tile.x, tile.y) .. "@" .. tileKey(from.x, from.y)
        .. (now and "" or "!") .. (target and ("+" .. target.id) or "")
    local memo = ctx.routeLosses[key]
    if memo then return memo.die, memo.refused end
    local way = { now = now, drawn = {}, target = target, refused = false }
    local live, legs = 1, wayLegs(ctx, u, tile, from)
    for i, leg in ipairs(legs) do
        live = live * legLive(ctx, u, fieldFor(ctx, leg.goal, u), leg.x, leg.y, way, i == #legs)
    end
    ctx.routeLosses[key] = { die = 1 - live, refused = way.refused }
    return 1 - live, way.refused
end
M.routeLoss = routeLoss   -- for the tests: a way's read on a board's own context

-- A job's expected loss in the style's points: the death on its way (routeLoss) x W.death, the
-- weight a death already carries (#764: no new weight), and whether the planner refuses the way's
-- first stop (routeLoss's second answer: the job is then none).
local function lossOf(ctx, u, tile, from, target)
    local die, refused = routeLoss(ctx, u, tile, from, target)
    return die * weightsFor(ctx.style.aggression).death, refused
end

-- Write one job's price to the decision's record (ctx.jobPrices, the plan's `jobs` in the
-- trace): unit `u` on goal `t`, `kind` (recruit or tile), its worth at chance 1, the chance it
-- gets there in time, the expected loss on its way (lossOf), the net the assignment reads, the
-- turn it arrives on and where (a meeting's tile). `unit` names what worth, loss and net count
-- in: a Talk job's are the style's points (Goals.worth, talkWorth), a tile's are gold
-- (sendWorth). #767's count (how often a job dies on its way's danger) reads these; nothing in
-- the bot does. A unit's first job only (a chain's second, priced `from` the first's tile, is
-- the search's, many a decision), the latest price of a (unit, goal) standing: a Talk job is
-- priced at its meetings once its recruit's goal is read.
local function notePrice(ctx, u, t, kind, unit, worth, c, loss, net, turns, at, from)
    if from then return end
    ctx.jobPrices[jobKey(u.id, t.id, t.x, t.y)] = {
        id = u.id, charId = u.charId, goal = t.id, kind = kind, unit = unit, x = t.x, y = t.y,
        worth = worth, chance = c, loss = loss, net = net, turns = turns,
        at = at and { x = at.x, y = at.y } or nil }
end

-- The Talk job's worth for talker `u` on recruit `t` (#766): the recruit's (Goals.worth) less
-- what the hire spends, so a free talker outranks a paid one, and a hire dearer than a unit is
-- worth to the style is not marched on. A ranking, not a ban (ADR 0396): the Talk stays offered,
-- and the planner may still play it, the hire charged (st.priced). The stage job: the talker is
-- sent where it meets him on his way (Goals.meetings, on `g`, his goal from Goals.recruits), not to
-- the tile he is leaving. The job is "get him": it is worth its best meeting, its chance there
-- less the death on its way there (lossOf), not its first (`h766c`: Rennac's first meeting was in
-- the corridor the enemy held, the job died on it, and nobody went for the safe one at the map's
-- edge). A talker that cannot meet him before he is removed has no job, which is dropped, not
-- chased (#764).
-- -> its net worth (0: no job), the turn it meets him on, and the meeting tile.
local function talkWorth(ctx, u, t, g)
    -- and what his recruit unlocks (g.unlocks, ADR 0541): one owner of a recruit's worth
    local v = Goals.worth({ kind = RECRUIT, gold = -hirePrice(ctx, u, t),
                            unlocks = g and g.unlocks }, weightsFor(ctx.style.aggression))
    if v <= 0 then
        notePrice(ctx, u, t, RECRUIT, "points", v, 0, 0, 0)
        return 0
    end
    -- a way whose first stop the planner refuses (lossOf's second answer) is never walked: its
    -- chance is 0, so it is no job
    if not g then
        local loss, refused = lossOf(ctx, u, t, nil, t)
        local c = refused and 0 or 1
        notePrice(ctx, u, t, RECRUIT, "points", v, c, loss, v * c - loss)
        return math.max(v * c - loss, 0)
    end
    local pos = { x = u.x, y = u.y, acted = u.acted, alive = 1 }
    local best
    for _, m in ipairs(Goals.meetings(g, u, pos, Goals.GAMMA, ctx.turnsTo)) do
        local loss, refused = lossOf(ctx, u, m.tile, nil, t)
        local c = refused and 0 or m.c
        local net = v * c - loss
        if not best or net > best.net then
            best = { net = net, turns = m.turns, at = m.tile, c = c, loss = loss }
        end
    end
    if not best then
        notePrice(ctx, u, t, RECRUIT, "points", v, 0, 0, 0)
        return 0
    end
    notePrice(ctx, u, t, RECRUIT, "points", v, best.c, best.loss, best.net, best.turns, best.at)
    return math.max(best.net, 0), best.turns, best.at
end

-- The chance `u` alone takes open tile `t` in its window, and its turns there (Goals.chance:
-- its own turns, none once a looter closes it first; the tile's own window, Goals.leads, ADR
-- 0519, as the planner's forfeit reads it). `from` as sendWorth's.
local function inTime(ctx, u, t, from)
    local goal = { id = t.id, tile = { x = t.x, y = t.y }, closes = t.closes, takerUnits = { u },
                   closer = t.closer, leads = t.leads }
    local p = from and { x = from.x, y = from.y, late = from.late, alive = 1 }
        or { x = u.x, y = u.y, acted = u.acted, alive = 1 }
    return Goals.chance(goal, { [u.id] = p }, Goals.GAMMA, ctx.turnsTo)
end

-- What sending `u` to open tile `t` is worth: its gold x the chance `u` gets there (Goals.chance:
-- its own turns, none once a looter closes it first), that chance, and the turn it gets there on.
-- A unit cut off from it goes through the breach (turnsFor). `from` (jobs.lua's chain: { x, y,
-- late }) starts the trip where an earlier job ends, `late` turns from now; nil: where u stands.
local function sendWorth(ctx, u, t, from)
    local c, turns = inTime(ctx, u, t, from)
    -- its gold x the chance, less the loss on the way in gold (the style's points / W.gold); a
    -- way whose first stop the planner refuses is never walked, so its chance is 0
    local loss, refused = 0, false
    if c > 0 then loss, refused = lossOf(ctx, u, t, from) end
    loss = loss / weightsFor(ctx.style.aggression).gold
    if refused then c = 0 end
    notePrice(ctx, u, t, t.kind or "tile", "gold", t.gold, c, loss, t.gold * c - loss, turns, nil, from)
    return t.gold * c - loss, c, turns
end

-- The one test of a village or chest job: it gets there in time (chance above 0), and the trip is
-- worth the death on its way (net, sendWorth's, 0 or above). worthSending's, and jobRefuses' on a
-- recorded price.
local function tileJob(c, net) return c > 0 and net >= 0 end

-- The one test of a Talk job: its net (talkWorth's, which floors it at 0, so 0 is no job) is above
-- 0. The talk assignment's, and jobRefuses' on a recorded price.
local function talkJob(net) return net > 0 end

-- Whether sending `u` to open tile `t` is a job (tileJob on sendWorth's read). `from` as
-- sendWorth's.
local function worthSending(ctx, u, t, from)
    local v, c = sendWorth(ctx, u, t, from)
    return tileJob(c, v)
end

-- Whether the jobs refuse `u` the dated goal `g` of Goals.list (a village, chest or recruit): this
-- decision's price of that (unit, goal) pair, the first job exploring priced for each actor whose
-- march reaches it (ctx.jobPrices, written before the planner lists the goals, so no cycle), is no
-- job (tileJob, talkJob). Goals.list hands it to the planner's goal read (Goals.chance), which
-- leaves that taker out unless the plan brings it nearer (ADR 0521). A unit that has acted, or one
-- with no price (the jobs judged nothing), is not refused.
local function jobRefuses(ctx, u, g)
    if u.acted then return false end
    local rec = g.kind == RECRUIT
    local p = ctx.jobPrices[jobKey(u.id, rec and g.unitId or g.id, g.tile.x, g.tile.y)]
    if not p then return false end
    if rec then return not talkJob(p.net) end
    return not tileJob(p.chance, p.net)
end

-- Whether the goal tile `t` is barred for unit `id` (the goals units are blocked from).
local function isBarred(barred, id, t) return barred[goalKey(id, t)] end

-- The door a taker's trip waits on gets its opener (#699: vanilla Ch21's two chests sit behind
-- doors, a Door Key and a Chest Key in the convoy, taken at prep by two units: the chest's taker
-- waited for an opener (escortTurns) whose goal was the boss, so no unit ever went to a door and
-- no chest was reached). For each unit sent to a tile whose first obstacle is a door locked to
-- it, the teammate that opens doors (doorMates) with the fewest turns to that door (matesTo; it
-- gets there first, so the taker's wait is shortest) and no goal of its own is sent to the door
-- itself (unless the goal is barred for it, as assign reads), which breach() opens from where
-- the Door command offers it. Once open the door is no
-- obstacle, and the taker walks on alone. One opener a door, however many units wait on it.
local function sendOpeners(ctx, barred)
    local sentTo, lords = {}, M.gameOver(ctx.sight)
    for _, u in ipairs(ctx.blues) do
        local g = ctx.exploreGoal[u.id]
        local first = g and not g.door and chainTo(ctx, u, g)[1]
        if first and first.door and lockAt(ctx, u, first.x, first.y)
            and not sentTo[tileKey(first.x, first.y)] then
            for _, c in ipairs(matesTo(ctx, u, first)) do
                -- never one whose loss ends the game, nor the seizer (its goal is the seize
                -- tile): a lord pulled to a door leaves the objective
                local free = not (ctx.exploreGoal[c.m.id] or lords[c.m.charId]
                    or ctx.seizeTile and canSeize(ctx, c.m))
                if free and not isBarred(barred, c.m.id, first) then
                    ctx.exploreGoal[c.m.id] = { x = first.x, y = first.y, door = true }
                    sentTo[tileKey(first.x, first.y)] = true
                    break
                end
            end
        end
    end
end

-- How far `u` is from striking the release `r`'s front this turn once its door is open: the
-- march cost from the door to u and from the door to the nearest front tile (one field from the
-- door reads both sides: GenerateExtendedMovementMap's flood, GenerateMovementMap, sets its
-- origin to 0 and spreads from it whatever the origin's own terrain, units not blocking), less u's MOV and longest reach. 0 or less: u can strike a red
-- the door brings the turn it opens. nil: u has no weapon, or no way there. Read on the map the
-- door's change leaves (releasesOf): a roofed room's tiles take their floor only then (ADR 0477;
-- on the shut map vanilla Ch14's corridor is unreached, and no unit ever read as a striker).
-- `reach` given (a talker's Talk: 1) stands for the weapons' and needs none; `tiles` given (a
-- recruit's arrival tile) stands for the front's; `from` given ({ x, y }), u is read as standing
-- there instead (a talker's spot, talkSpots).
local function strikeGap(ctx, u, r, reach, tiles, from)
    -- the Weapon Select list's reach (sight.weapons), not sight.itemReach: that one counts a
    -- weapon the unit cannot strike with now, and a strike the door's turn needs one it can
    if not reach then
        reach = 0
        for _, w in ipairs(ctx.sight.weapons(u) or {}) do reach = math.max(reach, w.max or 0) end
    end
    if reach == 0 then return nil end
    local door = { x = r.x, y = r.y }
    from = from or u
    -- u's walk to the door is the barred one, as the opener's (releasesOf's toDoor): a holder
    -- on the near side bars u today. The door's walk to its front is the one no holder bars
    -- (sight.march's `open`): the reds the door's room holds stand on or before its front, and
    -- they are what the strikers come to strike. Barred, every front tile past one read
    -- unreached, no unit was a striker or a talker, and the release read staged on turn 1
    -- (vanilla Ch14 s4007 a2, R7: the door opened, Rennac left unrecruited)
    local here = walkFrom(ctx, door, from.x, from.y, u)
    if not here then return nil end
    local best
    for _, f in ipairs(tiles or r.front) do
        local d = walkFrom(ctx, door, f.x, f.y, u, true)
        if d and (not best or d < best) then best = d end
    end
    return best and here + best - ctx.sight.mov(u) - reach
end

-- The tiles near release `r`'s door that talker `u` might wait on for recruit arrival tile
-- `at`, each with its Talk gap from there (strikeGap's, read on the map the door's change leaves:
-- releasesOf's gaps): every tile within a move and a step of the door, none beside it -- the
-- door's opener needs a tile beside it, and a talker on that one is stepped aside before the
-- door opens, its act spent (vanilla Ch14 s4007 a2, R6: L'Arachel on (22,18), the one tile the
-- (22,17) door opens from). -> { { x, y, gap } }
function M.talkSpots(ctx, u, r, at)
    local out, mov = {}, ctx.sight.mov(u)
    for dy = -(mov + 1), mov + 1 do
        for dx = -(mov + 1), mov + 1 do
            local d = math.abs(dx) + math.abs(dy)
            if d >= 2 and d <= mov + 1 then
                local t = { x = r.x + dx, y = r.y + dy }
                local g = strikeGap(ctx, u, r, 1, { at }, t)
                if g then out[#out + 1] = { x = t.x, y = t.y, gap = g } end
            end
        end
    end
    return out
end

-- Of `spots` (talkSpots), the one talker `u` waits on: the least Talk gap among the tiles it can
-- reach on the board as it stands (one march field from its own tile, sight.march: the shut
-- door's far side is unreached; sight.turnsTo would build a field per spot) that no enemy stands
-- on, then its least march cost there, then board order; nil when it reaches none.
function M.talkSpot(ctx, u, spots)
    local red = {}
    for _, e in ipairs(ctx.enemies or {}) do red[tileKey(e.x, e.y)] = true end
    local field = ctx.sight.march and ctx.sight.march(u, { x = u.x, y = u.y })
    local best, bestTurns
    for _, t in ipairs(spots) do
        local n = field and not red[tileKey(t.x, t.y)] and field[t.y] and field[t.y][t.x]
        if n then
            if not best or t.gap < best.gap or t.gap == best.gap and (n < bestTurns
                    or n == bestTurns and (t.y < best.y or t.y == best.y and t.x < best.x)) then
                best, bestTurns = t, n
            end
        end
    end
    return best
end

-- A release with no stake, talkers or opener (an arrival's, a Talk's): the door's shape, so the
-- stage job and the record read it as they read a door's. M fields, not locals: bot.lua is at
-- Lua's top-level local ceiling.
function M.newRelease(x, y, key, need, front)
    return { x = x, y = y, key = key, need = need, front = front,
             stake = { tiles = {}, gone = {} }, talkers = {}, owes = {}, talkReady = true }
end

-- A release that one red is, at its tile (a blocker's, a looter's): one striker needed there,
-- due now, staged once one is ready (markStrikers).
function M.redRelease(ctx, red, key)
    local rel = M.newRelease(red.x, red.y, key, 1, { { x = red.x, y = red.y } })
    local _, ready = M.markStrikers(ctx, rel)
    rel.due, rel.full, rel.staged = true, false, ready >= rel.need
    return rel
end

-- Each unit's strikeGap to release `r`'s front, less `slack(u)` when given (the moves it has
-- before the release's turn), nearest first: sets and returns r.strikers and r.ready (those at
-- 0 or less, who can strike its front in time).
function M.markStrikers(ctx, r, slack)
    local strikers, ready = {}, 0
    for _, u in ipairs(ctx.actors) do
        local g = strikeGap(ctx, u, r)
        if g then
            if slack then g = g - slack(u) end
            strikers[#strikers + 1] = { u = u, gap = g }
            if g <= 0 then ready = ready + 1 end
        end
    end
    table.sort(strikers, soonestThenSlot("gap", "u"))
    r.strikers, r.ready = strikers, ready
    return strikers, ready
end

-- The thieves the calendar brings, as releases (ADR 0483): a red that steals (sight.steals, its
-- class's CA_STEAL) an earlier attempt saw the game bring to a tile on a board turn still to come
-- (Timeline.calendar; a timed arrival comes on the same turn every try). A person who lost a key
-- to it knows to meet it: strikers in reach of its tile the turn it appears, as at a door that
-- brings reds (vanilla Ch16 s4005: the thief the game brings to (21,13) on turn 12 stole
-- Eirika's Chest Key or looted the (20,y) chests in every try, and no unit struck it on its
-- first turn). One release per tile and turn, `out`'s entries in the door's shape, so the stage
-- job (sendStagers) sends and the record reads them as it does a door's:
--   need: the thieves it brings, one striker each (the door rule's: its front's size)
--   strikers: each unit's strikeGap to the tile, less the moves it has before that turn
--     (`left` - 1 of them past this one): 0 or less, it can strike there on the arrival's turn
--     though it does not walk toward it now
--   due: the job is on once a move away from the tile would make the need-th nearest striker
--     late. It stays on to the arrival: that gap falls by at most a move a turn, as fast as the
--     moves left do, so a stager met early is held, not freed to walk off (no plan's act brings
--     the thief, so no forfeit holds anything for it, as the door's does)
-- No stake, talkers or opener: no act of the army brings it (planner's `released` never
-- matches).
function M.arrivalsOf(ctx, memory, out)
    if not (ctx.sight.steals and ctx.turn) then return end
    local byTile, order = {}, {}
    for _, a in ipairs(Timeline.calendar(memory)) do
        local left = a.boardTurn and a.boardTurn - ctx.turn
        if a.faction == "red" and left and left >= 1 and ctx.sight.steals(a.classId) then
            local key = "arrive:" .. tileKey(a.x, a.y) .. "@" .. a.boardTurn
            local r = byTile[key]
            if not r then
                r = M.newRelease(a.x, a.y, key, 0, { { x = a.x, y = a.y } })
                r.arrival, r.left = a.boardTurn, left
                byTile[key], order[#order + 1] = r, key
            end
            r.need = r.need + 1
        end
    end
    table.sort(order)
    for _, key in ipairs(order) do
        local r = byTile[key]
        local strikers, ready = M.markStrikers(ctx, r, function(u)
            return (r.left - 1) * ctx.sight.mov(u)
        end)
        -- the need-th nearest the job may send (never a lord: sendStagers' bar) is due once a
        -- move away from the tile now would make it late: its gap is within one move of the line
        local lords, last, n = M.gameOver(ctx.sight), nil, 0
        for _, st in ipairs(strikers) do
            if n < r.need and not lords[st.u.charId] then last, n = st, n + 1 end
        end
        r.due = last ~= nil and last.gap > -ctx.sight.mov(last.u)
        -- `full` gates the stage job: never full while due, so the stagers stay sent
        r.full = not r.due
        r.staged = ready >= r.need
        out[#out + 1] = r
    end
end

-- The unit of id `id` on the board this decision reads (ctx.board), or nil: one map a decision,
-- built when first asked (blockersOf, closersOf and closerThreats all read reds by id).
local function boardUnit(ctx, id)
    if not ctx.unitById then
        ctx.unitById = {}
        for _, o in ipairs(ctx.board and ctx.board.units or {}) do ctx.unitById[o.id] = o end
    end
    return ctx.unitById[id]
end

-- The holders that bar an open tile's way, as releases (#767): a red that leaves its tile only to
-- strike a unit in its reach (sight.holders) and stands in a one-tile way to a village or chest a unit may use
-- (sight.canExplore), so that unit's walk there is longer while it stands than once it falls
-- (sight.turnsTo's `cleared`). A person sends a striker to it; the walk alone never does, since
-- it led the opener up to the blocker and no further (vanilla Ch16: Colm waited at (2,16)-(2,17)
-- below the Armor Knight on (2,15) for 13 turns, R6 s4002 a2). Each is the door's shape with
-- one striker needed at its tile, and no stake, talkers or opener (planner's `released` never
-- matches), so the stage job (sendStagers) sends the nearest free striker. Due while it bars a
-- tile: once it falls or the tile closes it is no release. Never a recruit (his Talk is a job of
-- its own), nor a boss (on a boss map his death is the win, which forfeits the tile: ADR 0492's
-- plan without the win refuses that kill, so a striker sent there is a wasted trip). The
-- kill's worth is the planner's: its st.gone opens the way (bot's turnsOn).
-- The way is the goals' own read (ctx.turnsTo, and turnsOn with holders cleared), through the
-- doors and walls the army opens: the game's walk alone finds no way to a chest behind a door (a
-- closed door is impassable on every class's costs), so a holder before that door was no
-- blocker and the chest's goal held the win while nothing struck it (vanilla Ch8: the Armor
-- Knight on (1,6) below the (1,5) door to the (1,3)/(2,3) chests, 12 of 12 attempts).
function M.blockersOf(ctx, out)
    local s = ctx.sight
    if not (s.holders and s.canExplore and s.explorable) then return end
    local reds = s.holders()
    if #reds == 0 then return end
    local all, takers = {}, {}
    for _, r in ipairs(reds) do all[r.id] = true end
    local function walk(cleared) return turnsOn(ctx, nil, nil, cleared) end
    local barredWalk, freeWalk = walk(nil), walk(all)
    for _, t in ipairs(openTiles(ctx)) do
        for _, u in ipairs(ctx.blues) do
            if s.canExplore(u, t.x, t.y, t.kind) then
                local barred, free = barredWalk(u, t), freeWalk(u, t)
                if free and (not barred or barred > free + Goals.DUST) then
                    takers[#takers + 1] = { u = u, t = t, free = free }
                end
            end
        end
    end
    -- each holder alone (every other one cleared): one that bars the way by itself, so two in a
    -- row on one way are each a blocker
    for _, r in ipairs(reds) do
        local others, bars = {}, nil
        for id in pairs(all) do others[id] = id ~= r.id or nil end
        local aloneWalk = walk(others)
        for _, p in ipairs(takers) do
            local alone = aloneWalk(p.u, p.t)
            if alone and alone > p.free + Goals.DUST then bars = p.t; break end
        end
        local e = boardUnit(ctx, r.id)
        if bars and not Goals.isRecruit(ctx, r.id) and not (e and e.isBoss) then
            out[#out + 1] = M.redRelease(ctx, r, "block:" .. r.id)
        end
    end
end

-- A looter as a release (#767; R6's Ch16 s4003 a1, a2 and s4009 a1: the west thief looted the
-- (3,12) chest and nothing struck it). Each red that holds a chest's item the game gives back at
-- its fall (Goals.looters) is a release at its tile, in the blocker's shape: one striker needed
-- there, no stake, talkers or opener, so the stage job (sendStagers) sends the nearest free
-- striker after it (never a lord), and its kill is the planner's (the loot goal it takes).
-- Due while it holds the item: once it falls, escapes or gives the item on, it is no release.
-- Read on the board now: it moves, so the release is where the player may place it this
-- decision (Goals.looters' `at`: its tile in sight, else the last place it was seen).
function M.lootersOf(ctx, out)
    for _, l in ipairs(Goals.looters(ctx.board, ctx)) do
        out[#out + 1] = M.redRelease(ctx, l.at, "loot:" .. l.unit.id)
    end
end

-- A known closer as a release (ADR 0519): each red the forecast plays, or a retry remembers,
-- taking a village or chest still open that some blue unit able to act could take
-- (Goals.takes: a chest none may open, a village none may visit, sends no one) is a release
-- in the looter's shape, before it takes the tile: one striker needed, so the stage job
-- (sendStagers) sends the nearest free striker after it (never a lord). Its kill is the
-- planner's: a plan that kills it reads the tile with no closing date (chanceOf, ADR 0483), and
-- a sure kill forfeits nothing (ADR 0504); this only brings the striker within reach of it on
-- its way (vanilla Ch9 s4007, v330: the pirate that loots (1,11) in enemy phase 5 walked past
-- the army's west flank on turns 3 and 4, and no plan struck it). `closes` is its tile's: the
-- stage job serves the release that closes first first (urgentFirst). Placed as a looter is
-- (Goals.seenAt: in sight its tile, a remembered one on its remembered walk, else where it was
-- last seen); one the player cannot place (Board.placeOf: in fog, never seen) is none. No bound
-- on its distance, as a looter's has none: the nearest free striker is the one sent, and each
-- strike is the cap's to judge. Never a recruit nor a boss (blockersOf's reasons), and one red
-- one release: a red a looter's or a blocker's release already sends to is not sent to again.
function M.closersOf(ctx, out)
    if not ctx.sight.explorable then return end
    local sent = {}
    for _, r in ipairs(out) do sent[r.key] = true end
    -- a taker among the units that can act: the game's menu check is never asked of one that
    -- has acted (exploring's ownOpener: its cached answer outlived the turn on ch02)
    local function taken(t)
        for _, u in ipairs(ctx.actors) do
            if Goals.takes(ctx.sight, ctx, t, u, ctx.blues) then return true end
        end
        return false
    end
    for _, t in ipairs(openTiles(ctx)) do
        local e = t.closer and boardUnit(ctx, t.closer)
        local key = e and "close:" .. e.id
        if e and not e.dead and e.faction == "red" and not e.isBoss
            and not Goals.isRecruit(ctx, e.id) and not sent["loot:" .. e.id]
            and not sent["block:" .. e.id] and not sent[key] and Board.placeOf(e, ctx.sight)
            and taken(t) then
            sent[key] = true
            local r = M.redRelease(ctx, Goals.seenAt(e, t.tile, ctx), key)
            r.closes, r.tile = t.closes, t.id
            out[#out + 1] = r
        end
    end
end

-- `releases` with the ones that close first first (a release's `closes`, the enemy phase its
-- stake is lost after; none: last), the list's order kept otherwise: the stage job (sendStagers)
-- gives each release its strikers in this order, so a release with a deadline is not left the
-- strikers others took by list order (vanilla Ch9 s4007, dl1 turn 3: the units in reach of the
-- (1,11) village's closer had gone to the blockers' releases listed before it). Jobs.assign
-- orders a chain's jobs the same way (urgency).
function M.urgentFirst(releases)
    local order = {}
    for i, r in ipairs(releases) do order[r] = i end
    table.sort(releases, function(a, b)
        local ca, cb = a.closes or math.huge, b.closes or math.huge
        if ca ~= cb then return ca < cb end
        return order[a] < order[b]
    end)
    return releases
end

-- Whether a tile's known closer makes each unit that may take it (Goals.takes) refuse the take
-- on its closing turn (Goals.leads, ADR 0519, 0520), read once a decision on this board into
-- ctx.leadOf[goal id > unit id]. The unit on the tile at its HP now: its chance to die there is
-- the closer's strike (sight.strike, the game's AI with only that unit to target, from
-- closerSide) plus every other strike the phase brings there (dieAt, the planner's own
-- exposure read, the closer spared by id so a fogged closer's ghost is not read twice), and the
-- take is refused when that is over the unit's cap (capFor: the planner's). Only where the
-- closer strikes the taker at all (a strike that deals something): a closer that cannot hurt it
-- forces no lead, whatever else reaches the tile. A strike that only wounds it (Seth, 5 damage
-- at 48% on vanilla Ch9 s4003, v331 T3) is no lead either: the planner plays that take on the
-- closing turn, so it is in time. A unit that may not take the tile is never its taker, so
-- nothing is read for it. Only for a tile that closes after a later phase (closes >= 2: the
-- take now is never late). Not read on a re-listing past a change (opts.only): the planner
-- reads the board's own ctx, and a strike read there would open a sandbox inside the change's.
local function closerThreats(ctx)
    ctx.leadOf = {}
    ctx.closerThreat = function(u, g) return g.id ~= nil and ctx.leadOf[g.id .. ">" .. u.id] == true end
    if not (ctx.sight.strike and ctx.sight.explorable) then return end
    local odds = oddsOf(ctx.sight)
    for _, t in ipairs(openTiles(ctx)) do
        local e = t.closer and t.closes and t.closes >= 2 and boardUnit(ctx, t.closer)
        local from = e and not e.dead and Board.placeOf(e, ctx.sight) and M.closerSide(ctx, e, t)
        for _, u in ipairs(from and ctx.blues or {}) do
            if Goals.takes(ctx.sight, ctx, t, u, ctx.blues) then
                -- the lead is the closer's: one that does not strike the taker there, or deals
                -- it nothing, forces none, whatever else reaches the tile (that is the cap's
                -- on any turn, not the closing one's)
                local f = ctx.sight.strike(u, e, t.x, t.y, nil, from)
                local lead = false
                if f and f.takenDist and (f.takenWorst or 0) > 0 then
                    local die = (odds({ f.takenDist }, u.hp)) + dieAt(ctx, u, t.x, t.y, nil, nil, e)
                    lead = overCap(ctx, u, die)
                end
                ctx.leadOf[t.id .. ">" .. u.id] = lead
            end
        end
    end
end

-- Where closer `e` stands to strike a taker on its tile `t` in its closing phase (its move ends
-- on the tile, so it stands within a move of it): the side of the tile nearest where the
-- player places it (Goals.seenAt) that it can stand on: on the map, on its own class's
-- movement costs (sight.march's open field from the tile: nil where its class never goes, a
-- wall, water to a walker), and held by no other unit. With no side it can stand on, the tile
-- it is placed on (its strike from there is whatever the game reads: none out of range).
function M.closerSide(ctx, e, t)
    local at = Goals.seenAt(e, t.tile, ctx)
    local w, h = ctx.map and ctx.map.w, ctx.map and ctx.map.h
    local field = fieldFor(ctx, t.tile, e, true)
    local from
    for _, side in ipairs(SIDES) do
        local x, y = t.x + side[1], t.y + side[2]
        local o = ctx.standing[tileKey(x, y)]
        if x >= 0 and y >= 0 and (not w or x < w) and (not h or y < h)
            and (not field or field[y] and field[y][x] ~= nil) and (not o or o == e)
            and (not from or manhattan(x, y, at.x, at.y) < manhattan(from.x, from.y, at.x, at.y)) then
            from = { x = x, y = y }
        end
    end
    return from or { x = at.x, y = at.y }
end

-- A Talk as a release (#764, #730): the act turns its recruit blue where she stands, and every
-- red that reaches her tile then strikes a player unit. The planner protects her under the cap
-- from that phase (planner's `recruited`), so while those reds stand, every Talk reads over it
-- and none is played; nothing sent the army to kill them first. A person kills what would
-- strike the recruit, then Talks. One release per recruit on the field that a blue may Talk,
-- in the door's shape, read on the board now (no memory: the reds are in sight), so the stage
-- job (sendStagers) sends strikers to her and the record reads them as it does a door's:
--   front: each red whose threat reaches her tile: not she, nor another recruit, nor a loose
--     one (owed, no one may Talk her yet: still a recruit, never a foe to kill)
--   need: the front's size, one striker each (the door rule's)
--   strikers: each unit's strikeGap from her tile to the front; 0 or less, it can strike one
--     this turn
-- No stake, talkers or opener, and no forfeit (planner's `released` never matches): the cap
-- already judges the Talk; this only brings the strikers. `full` once ready >= need, so a
-- front the army cannot reach in full still has what it can send stay sent.
function M.joinsOf(ctx, out)
    if not (ctx.sight.threat and ctx.recruits) then return end
    local loose = ctx.looseRecruits or {}
    for _, t in ipairs(ctx.onField or {}) do
        -- danger 0 on her tile: no red reaches it, and no threat grid need be read
        if ctx.recruits[t.id] and t.faction == "red" and not t.fogged
            and ctx.sight.danger(t.x, t.y) > 0 then
            local front = {}
            for _, e in ipairs(ctx.enemies or {}) do
                if e.id ~= t.id and not ctx.recruits[e.id] and not loose[e.id]
                    and reaches(ctx, e, t.x, t.y) then
                    front[#front + 1] = { x = e.x, y = e.y }
                end
            end
            if #front > 0 then
                local r = M.newRelease(t.x, t.y, "join:" .. tostring(t.id), #front, front)
                M.markStrikers(ctx, r)
                r.full = r.ready >= r.need
                r.staged = r.full
                out[#out + 1] = r
            end
        end
    end
end

-- The releases this board can still make (Timeline.releases, #766): a door an earlier attempt
-- opened onto reds, still shut here, whose units lost something still open here (a tile they
-- closed, a recruit who left). A person who lost those by opening it with the army back opens
-- it with strikers at the door: the one vanilla Ch14 try that got Rennac had three there, and
-- killed three of the four Fighters it brought on the door's own turn; every miss had its
-- strikers 4-8 tiles back. Each: { x, y, key, need = the front's size, stake = { tiles, gone }
-- (the open part of its losses), strikers = { { u, gap } } nearest first (strikeGap), ready =
-- how many of them can strike its front this turn, less one when every unit that can open it
-- this turn is ready, talkers = { { u, gap, charId, spot, atDoor } } nearest first: for each
-- recruit it took (stake.gone: his arrival tile), each blue that may Talk him over (recruitsOf),
-- acted or not, gap a Talk's reach (1) of where he arrived, so 0 or less Talks him on the door's
-- turn (at least 1 for one that has acted or stands beside the door: ADR 0494), spot the tile it
-- waits on (talkSpot), atDoor it can come no nearer (Rennac arrives at (22,12), five past the
-- door and its four Fighters: a talker that reaches the Fighters is still a turn behind him),
-- talkReady = every such recruit has one at gap 0 or less (or none can Talk him), full =
-- ready >= need and talkReady, staged = full, or every unit the stage job could send is ready (sendStagers settles
-- it) }. The talker is staged as a striker is: in the one Ch14 try that got Rennac, L'Arachel
-- stood 7 tiles from where he was the turn after the door; in each of the 14 misses (R5, #766)
-- the strikers were staged and she was 10-16 back, and he was gone in two turns. Read once a
-- decision, on the board before anyone acts: a striker that moves in this turn has acted.
local function releasesOf(ctx)
    local out = {}
    M.joinsOf(ctx, out)
    M.blockersOf(ctx, out)
    M.lootersOf(ctx, out)
    M.closersOf(ctx, out)
    local memory = ctx.style and ctx.style.memory
    if not (memory and ctx.sight.march) then return out end
    M.arrivalsOf(ctx, memory, out)
    if not ctx.sight.doors then return out end
    local shut = {}
    for _, d in ipairs(ctx.sight.doors()) do shut[tileKey(d.x, d.y)] = true end
    -- each owed recruit by charId: his ids here (an arrival's, a field unit's) and who may Talk
    -- him over (recruitsOf), the one scan the stake and the talkers both read
    local openRecruit, openTile = {}, {}
    local function owe(t)
        local talkers = (ctx.recruitTalkers or {})[t.id]
        if not talkers then return end
        local o = openRecruit[t.charId] or { ids = {}, talkers = {} }
        openRecruit[t.charId] = o
        o.ids[t.id] = true
        for _, id in ipairs(talkers) do o.talkers[id] = true end
    end
    for _, id in ipairs(Board.sortedKeys(ctx.pendingRecruits or {})) do owe(ctx.pendingRecruits[id]) end
    for _, u in ipairs(ctx.onField or {}) do owe(u) end
    if ctx.sight.explorable then
        for _, t in ipairs(openTiles(ctx)) do openTile[tileKey(t.x, t.y)] = true end
    end
    for _, r in ipairs(Timeline.releases(memory)) do
        local key = tileKey(r.x, r.y)
        if r.act == "door" and shut[key] and #r.front > 0 then
            local stake, any = { tiles = {}, gone = {} }, false
            for k in pairs(r.tiles) do
                if openTile[k] then stake.tiles[k], any = true, true end
            end
            for c in pairs(r.gone) do
                if openRecruit[c] then stake.gone[c], any = r.gone[c], true end
            end
            if any then
                -- each unit's strike gap, and each owed recruit's talkers' Talk gap (a Talk's
                -- reach of his arrival tile), on the map the door's change leaves (sight.changed).
                -- Every game sight has `changed`; only a test's fake without a change lacks it,
                -- and reads its own one map
                local function gaps()
                    local out, talk, spots = {}, {}, {}
                    for _, u in ipairs(ctx.actors) do out[u.id] = strikeGap(ctx, u, r) end
                    -- every blue for the Talk, an acted one too: a talker that has
                    -- acted is still his talker, not ready this turn
                    for _, u in ipairs(ctx.blues) do
                        for c, at in pairs(stake.gone) do
                            if openRecruit[c].talkers[u.id] then
                                talk[c] = talk[c] or {}
                                talk[c][u.id] = strikeGap(ctx, u, r, 1, { at })
                                spots[c] = spots[c] or {}
                                spots[c][u.id] = M.talkSpots(ctx, u, r, at)
                            end
                        end
                    end
                    return { strike = out, talk = talk, spots = spots }
                end
                local both
                if ctx.sight.changed then
                    both = ctx.sight.changed({ opened = { [key] = true } }, gaps)
                else
                    both = gaps()
                end
                local gap = both.strike
                -- the door's opening spends its opener's act: a unit that lacks nothing for this
                -- door (lockAt) and stands about a move from it. When every such unit is among
                -- the ready, one of them opens it and strikes nothing
                local door = { x = r.x, y = r.y }
                local strikers, ready, openers, readyOpeners = {}, 0, 0, 0
                local toDoor = {}
                for _, u in ipairs(ctx.blues) do toDoor[u.id] = walkFrom(ctx, door, u.x, u.y, u) end
                for _, u in ipairs(ctx.actors) do
                    local near = toDoor[u.id]
                    local opens = not lockAt(ctx, u, r.x, r.y) and near ~= nil
                        and near <= ctx.sight.mov(u) + 1
                    if opens then openers = openers + 1 end
                    local g = gap[u.id]
                    if g then
                        strikers[#strikers + 1] = { u = u, gap = g }
                        if g <= 0 then
                            ready = ready + 1
                            if opens then readyOpeners = readyOpeners + 1 end
                        end
                    end
                end
                if openers > 0 and readyOpeners == openers then ready = ready - 1 end
                table.sort(strikers, soonestThenSlot("gap", "u"))
                -- each recruit it took: his talkers, and whether one stands a Talk's reach of him
                local talkers, talkReady, owes = {}, true, {}
                for c in pairs(stake.gone) do owes[c] = openRecruit[c].ids end
                -- over every blue: a talker that acted before the door this turn (an earlier
                -- decision's march) left ctx.actors, and with no talker listed the recruit read
                -- as Talk-ready, so the door opened behind her (vanilla Ch14 s4009 a2, `k766d`)
                for _, u in ipairs(ctx.blues) do
                    for c in pairs(stake.gone) do
                        local g = both.talk[c] and both.talk[c][u.id]
                        if g and not Board.canAct(u) then g = math.max(g, 1) end
                        if g then
                            -- where it waits for the door (talkSpot), read on this board. A
                            -- talker beside the door is not ready wherever its gap reads: the
                            -- opener's tile is beside it, and the step aside that frees it is the
                            -- talker's act, spent before the recruit is out (talkSpots)
                            local spot = M.talkSpot(ctx, u, both.spots[c][u.id])
                            if manhattan(u.x, u.y, r.x, r.y) <= 1 then g = math.max(g, 1) end
                            -- it can come no nearer: no way to the door, on its spot, or no
                            -- spot it reaches him from on the door's turn (waiting on it would
                            -- hold the door for good); with no spot read, a step from the door
                            -- (an acted, asleep or berserked one can still come: it acts again later)
                            local near = Board.canAct(u) and (toDoor[u.id] == nil
                                or (spot and (spot.gap > 0 or spot.x == u.x and spot.y == u.y))
                                or (not spot and toDoor[u.id] <= 1))
                            talkers[#talkers + 1] = { u = u, gap = g, charId = c, spot = spot,
                                                      atDoor = near and true or false }
                        end
                    end
                end
                for c in pairs(stake.gone) do
                    local any, ok = false, false
                    for _, t in ipairs(talkers) do
                        if t.charId == c then any, ok = true, ok or t.gap <= 0 end
                    end
                    if any and not ok then talkReady = false end
                end
                table.sort(talkers, soonestThenSlot("gap", "u"))
                local full = ready >= #r.front and talkReady
                out[#out + 1] = { x = r.x, y = r.y, key = key, need = #r.front, stake = stake,
                                  strikers = strikers, ready = ready, talkers = talkers,
                                  owes = owes,
                                  talkReady = talkReady, full = full, staged = full }
            end
        end
    end
    return out
end
M.releasesOf = releasesOf

-- Whether sending `u` to release `r` loses a dated tile only `u` is in time for (ADR 0520): a
-- village or chest that closes (t.closes), that `u` may take (Goals.takes), with a chance now
-- (inTime) and none once it has walked to the release (`late` the turns that walk takes, the
-- jobs' chain read: jobs.lua's `late`), and no other unit with a chance on it (that one keeps
-- it, as the forfeit reads the tile over every taker). The release's own tile (a closer
-- release's stake, r.tile) is not lost by striking its closer. The planner would forfeit that
-- tile on the plan that marches `u` to the release (Goals.forfeited), so the stage job does not
-- send it there:
-- vanilla Ch9 s4003 (v331 retries): the release on pirate 152 took Vanessa (charId 6), the one
-- unit in time for the (11,15) village, and the next turn every plan forfeited it. No open
-- tiles (no sight.explorable), none lost.
local function losesDated(ctx, u, r)
    if not ctx.sight.explorable then return false end
    -- where unit `o` is read from for a tile's chance: a unit this pass (or an earlier one)
    -- staged at a release is read from that release, after the walk there (`late` its turns,
    -- jobs.lua's chain read), as `u` is from `r`; nil when it cannot get there, false for a
    -- unit with no stage goal (read where it stands)
    local function staged(o, x, y)
        local turns = ctx.turnsTo(o, { x = x, y = y }, nil, true)
        if not turns then return nil end
        return { x = x, y = y, late = math.ceil(turns) + (o.acted and 1 or 0) }
    end
    -- another unit with a chance on the tile keeps it whatever `u` does: from its own stage
    -- goal if the stage job has sent it (two strikers in time for one tile are not both sent)
    local function another(t)
        for _, o in ipairs(ctx.blues) do
            if o ~= u and Goals.takes(ctx.sight, ctx, t, o, ctx.blues) then
                local g = ctx.exploreGoal and ctx.exploreGoal[o.id]
                local from = false
                if g and g.stage then from = staged(o, g.x, g.y) end
                if from ~= nil and inTime(ctx, o, t, from or nil) > 0 then return true end
            end
        end
        return false
    end
    local at   -- `u` at the release, read at the first dated tile it is in time for
    for _, t in ipairs(openTiles(ctx)) do
        if t.closes and t.id ~= r.tile and Goals.takes(ctx.sight, ctx, t, u, ctx.blues)
            and inTime(ctx, u, t) > 0 then
            if at == nil then at = staged(u, r.x, r.y) or false end
            if not at then return false end
            if inTime(ctx, u, t, at) <= 0 and not another(t) then return true end
        end
    end
    return false
end

-- The stage job (#764 R2, #766): each release not yet staged (ctx.releases) gets its `need`
-- nearest strikers that have no job, sent to its door, so the turn it opens they strike what it
-- brings. Never a unit whose loss ends the game (sendOpeners' reason: a lord pulled to a door
-- leaves the objective). The door's own act waits on the planner's forfeit (Goals.forfeited's
-- `released`), not on this: this brings the strikers, and says when no more can come. A door that
-- brings more reds than the army can gather would otherwise never read staged, and with the
-- objective behind it the chapter would stall: once every striker it sent is ready (none still
-- on its way), the release is staged with what it has.
local function sendStagers(ctx, barred)
    local lords = M.gameOver(ctx.sight)
    for _, r in ipairs(ctx.releases or {}) do
        if not r.full then
            -- met beside the door, never on it (Goals.beside): a keyless striker marches up to
            -- it, not off to fetch a key for it
            local n = 0
            for _, s in ipairs(r.strikers) do
                if n >= r.need then break end
                local g = ctx.exploreGoal[s.u.id]
                if g then
                    -- already this door's stager: it counts. A talker sent to its spot does not
                    -- (its goal is the spot, not the door): it is the recruit's, not a striker. A
                    -- striker this pass sends that the talker pass below moves to its spot leaves
                    -- the door one striker short until the next read, which sends another
                    if g.stage and g.x == r.x and g.y == r.y then n = n + 1 end
                elseif not (lords[s.u.charId] or isBarred(barred or {}, s.u.id, r)
                            or losesDated(ctx, s.u, r)) then
                    ctx.exploreGoal[s.u.id] = { x = r.x, y = r.y, kind = Goals.STAGE, stage = true }
                    n = n + 1
                end
            end
            -- each recruit it took with no talker ready: his nearest talker that is free or on
            -- his own Talk job (its first job "talk>" his id: that goal is past this door, the
            -- door is its way there), never one another job holds. A lord or a barred unit is not
            -- sent, the strikers' bars: with none sent the door is not held for him (staged below),
            -- as a door the army cannot fully strike is opened with what it has
            local function sending(c)
                for _, t in ipairs(r.talkers) do
                    local g = ctx.exploreGoal[t.u.id]
                    if t.charId == c and g and g.release == r.key then return true end
                end
                return false
            end
            -- whether talker `t` may be given a spot goal: free, on his own Talk job, or sent to
            -- this door as a striker by the loop above (a talker that strikes too waits where it
            -- Talks him: at the door the opener's step aside spends its act)
            local function free(t, c)
                local g, job = ctx.exploreGoal[t.u.id], ctx.jobs[t.u.id]
                if not g then return true end
                if g.stage and not g.release and g.x == r.x and g.y == r.y then return true end
                if g.kind == RECRUIT and job and job[1] then
                    for id in pairs(r.owes[c]) do
                        if job[1].id == "talk>" .. tostring(id) then return true end
                    end
                end
                return false
            end
            -- talker `t`'s goal: tile `at` stood on (no kind: not met beside it), this door's
            local function wait(t, at)
                ctx.exploreGoal[t.u.id] = { x = at.x, y = at.y, stage = true, release = r.key }
                ctx.jobs[t.u.id] = nil
            end
            for c in pairs(r.stake.gone) do
                local ready = false
                for _, t in ipairs(r.talkers) do
                    if t.charId == c and t.gap <= 0 then
                        -- a ready talker keeps the tile it is ready on until the door opens:
                        -- off it, a hold elsewhere unreadies it, and the door waits again
                        -- (`k766b`: L'Arachel stepped off (22,19) the turn she was ready, and
                        -- the door held 14 turns). Ready is never beside the door (releasesOf)
                        if not ready and free(t, c)
                            and not (lords[t.u.charId] or isBarred(barred or {}, t.u.id, r)) then
                            wait(t, t.u)
                        end
                        ready = true
                    end
                end
                if not ready and not sending(c) then
                    for _, t in ipairs(r.talkers) do
                        if t.charId == c and free(t, c)
                            and not (lords[t.u.charId] or isBarred(barred or {}, t.u.id, r)) then
                            -- to its spot; with none, to the door as a striker is
                            if t.spot then
                                wait(t, t.spot)
                            else
                                wait(t, r)
                                ctx.exploreGoal[t.u.id].kind = Goals.STAGE
                            end
                            break
                        end
                    end
                end
            end
            -- on its way: a striker short of striking, a talker short of its spot or acted this
            -- turn (a talker that can come no nearer, atDoor, has come as far as the stage job
            -- brings it: waiting on it would hold the door for good)
            local onWay = 0
            for _, s in ipairs(r.strikers) do
                local g = ctx.exploreGoal[s.u.id]
                if s.gap > 0 and g and g.stage and g.x == r.x and g.y == r.y then onWay = onWay + 1 end
            end
            for _, t in ipairs(r.talkers) do
                local g = ctx.exploreGoal[t.u.id]
                if t.gap > 0 and not t.atDoor and (t.u.acted or g and g.release == r.key) then
                    onWay = onWay + 1
                end
            end
            r.staged = onWay == 0
        end
    end
end
M.sendStagers = sendStagers   -- for the tests: the stage job on a hand-built release

-- R9 (#849, ADR 0536): a retry sends help with the goals its earlier attempts lost to the
-- holder's way (Timeline.lessons: the attempts' own job record, never a chapter, unit or tile
-- named here). A player whose village-visitor was cut down on the way sends a second unit with
-- it next time, a healer one step behind if there is one; the same loss again with that help
-- sent, another. Each helper follows the goal's holder (its march goal is the holder's tile, met
-- beside it: Goals.STAGE), or the goal itself while no unit holds it: a recruit's where a talker
-- was priced to meet him soonest (Goals.meetings), never the tile he is leaving. Helpers are the
-- units this decision left free: no goal, may act, not a unit whose death ends the game
-- (sendStagers' reason), not barred from the goal; the nearest first, a staff user first for a
-- goal's first helper. They are sent before the doors' strikers: the record says this goal was
-- lost for want of help, a door's strikers are its default reading. A ranking, never a ban (ADR
-- 0396): the march is a pull, the planner still judges every act. `helps` names the goal on the
-- helper's goal, for the trace.
function M.sendHelpers(ctx, barred)
    local lessons = Timeline.lessons(ctx.style and ctx.style.memory)
    if next(lessons) == nil then return end
    barred = barred or {}
    local lords = M.gameOver(ctx.sight)
    local blues = {}
    for _, u in ipairs(ctx.blues) do blues[u.id] = u end
    -- each goal open now, by its key, with its tile and its holder (if any)
    local goals = {}
    local open = {}
    for _, t in ipairs(ctx.sight.explorable and openTiles(ctx) or {}) do
        local k = Timeline.goalKey(t.kind, t.x, t.y)
        goals[k] = { key = k, tile = { x = t.x, y = t.y }, t = t }
        open[tileKey(t.x, t.y)] = goals[k]
    end
    for _, t in ipairs(recruitTargets(ctx)) do
        -- recruitTargets is every unit on the field: a unit that has joined (blue) is no goal (a
        -- recruit that had joined was sent to "help" her own Talk, staged on her own tile with
        -- two enemies beside her, and fell: Ch9 s4003, replay r9s2 attempt 3)
        if t.charId and t.faction ~= "blue" then
            local k = Timeline.goalKey(RECRUIT, nil, nil, t.charId)
            goals[k] = { key = k, tile = { x = t.x, y = t.y }, t = t, recruit = true }
            -- the soonest meeting any talker was priced at (notePrice's `at`)
            local soonest
            for _, p in pairs(ctx.jobPrices or {}) do
                if p.goal == t.id and p.kind == RECRUIT and p.at and p.turns
                    and (not soonest or p.turns < soonest.turns
                         or (p.turns == soonest.turns and p.id < soonest.id)) then
                    soonest = p
                end
            end
            if soonest then goals[k].tile = { x = soonest.at.x, y = soonest.at.y } end
        end
    end
    for uid, g in pairs(ctx.exploreGoal) do
        local c = ctx.jobs[uid]
        local t = c and c[1] and c[1].t
        local goal = t and t.charId and goals[Timeline.goalKey(RECRUIT, nil, nil, t.charId)]
            or (not g.stage and open[tileKey(g.x, g.y)]) or nil
        if goal and blues[uid] then goal.holder = blues[uid] end
    end
    local function free(u, goal)
        return not ctx.exploreGoal[u.id] and not lords[u.charId] and not u.acted
            and not isBarred(barred, u.id, goal.t)
    end
    local keys = {}
    for k in pairs(lessons) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local l, goal = lessons[k], goals[k]
        if goal and l.help > 0 then
            local to = goal.holder and { x = goal.holder.x, y = goal.holder.y } or goal.tile
            for n = 1, l.help do
                local best, bestRank
                for _, u in ipairs(ctx.actors) do
                    if u ~= goal.holder and free(u, goal) then
                        local d = marchLength(ctx, u, to)
                        if d then
                            local staff = n == 1 and ctx.sight.staves
                                and #ctx.sight.staves(u) > 0 and 0 or 1
                            if not bestRank or staff < bestRank[1]
                                or (staff == bestRank[1] and d < bestRank[2]) then
                                best, bestRank = u, { staff, d }
                            end
                        end
                    end
                end
                if not best then break end
                ctx.exploreGoal[best.id] = { x = to.x, y = to.y, kind = Goals.STAGE, stage = true,
                                             helps = k }
            end
        end
    end
end

local function exploring(ctx, sent, barred, triedIn)
    ctx.exploreGoal = {}
    -- each unit's chain of goals (jobs.lua), the first its exploreGoal: written for R3 (#767),
    -- whose per-turn planner plays these jobs; until then only the plan trace reads it (its
    -- `chosen`), and sendStagers clears a talker's chain when it sends it to a door
    ctx.jobs = {}
    ctx.tried = {}
    barred = barred or {}
    local taken = {}
    -- Whether `u` uses `t` on its own: the game's menu check, never asked of a unit that has acted
    -- (an acted unit keeps its tile on the path alone). Not Goals.list's takerUnits (any unit
    -- that opens it, or that an enemy's key would let), nor botrun's reading of a goal's takers:
    -- those ask who could ever take the goal, this who needs no one's key now.
    -- A tile closed in fog that no player has seen gone (t.hidden) is asked of the units that
    -- could use it when it was last listed (t.users): the game's menu no longer offers it.
    local function ownOpener(u, t)
        if t.hidden then return u.acted or (t.users ~= nil and t.users[u.id] == true) end
        return u.acted or ctx.sight.canExplore(u, t.x, t.y, t.kind)
    end
    -- Whether `u` is as sure of opening `t` as an opener: it opens it itself, or a teammate spares
    -- it the key (Goals.spareKey: a Trade hands it over, #688). A key an enemy's fall gives is not
    -- sure, so that unit pairs after the openers. Vanilla Ch21 s4009 (`t688c`): once Eirika's
    -- trip to the (2,18) chest stalled, ten units could take her Chest Key, but Gerik, holding his
    -- own from turn 3 in the north, five turns off, was paired first and never got there.
    local function sure(u, t)
        if ownOpener(u, t) then return true end
        local lock = t.kind == "chest" and lockAt(ctx, u, t.x, t.y)
        return lock and #bagHolders(ctx, u, lock, t) > 0 or false
    end
    local function reaches(u, t)
        if ownOpener(u, t) then return marchLength(ctx, u, t) end
        -- a chest it has no key for: by way of the enemy whose fall gives it one (turnsFor)
        return lockAt(ctx, u, t.x, t.y) and movesFor(ctx, u, t) or nil
    end
    -- each goal one unit, each unit its chain of goals (jobs.lua, #766): the assignment that gets
    -- the most worth before the goals close, not the best pair first (the greedy pairing gave
    -- the one unit able to make two villages the richer, and lost the other, which a slower
    -- unit could not reach in time, #764). `key` names a goal; the goal's `kind` rides on the
    -- unit's goal tile (Goals.beside: every read of a recruit's tile leaves its lock out).
    -- `chained`: a unit may be given a second goal, counted on from the first's tile (villages
    -- and chests; a Talk is one a unit). A pair's `v` is its worth (a Talk's: the recruit's
    -- less its hire; none: 1), `turns` its arrival turn, `d` its march: a tie in worth goes to
    -- the shorter marches
    local function assign(pairs_, key, kind, chained)
        local units, jobs, pair, isUnit, byKey = {}, {}, {}, {}, {}
        for _, p in ipairs(pairs_) do
            local k = key(p.t)
            if not taken[k] and not ctx.exploreGoal[p.u.id]
                and not isBarred(barred, p.u.id, p.t) then
                if not isUnit[p.u.id] then isUnit[p.u.id], units[#units + 1] = true, p.u end
                local j = byKey[k]
                if not j then
                    j = { id = k, t = p.t, tile = { x = p.t.x, y = p.t.y }, closes = p.t.closes,
                          worth = 0, takers = {} }
                    byKey[k], jobs[#jobs + 1] = j, j
                end
                -- the most the goal is worth to anyone, at chance 1: the search's bound
                j.worth = math.max(j.worth, p.v or 1, chained and p.t.gold or 0)
                if not pair[p.u.id .. ">" .. k] then j.takers[#j.takers + 1] = p.u end
                pair[p.u.id .. ">" .. k] = p
            end
        end
        local bySlot = function(a, b) return a.slot < b.slot end
        table.sort(units, bySlot)
        for _, j in ipairs(jobs) do table.sort(j.takers, bySlot) end
        local function value(u, j, from)
            local p = pair[u.id .. ">" .. j.id]
            if not p then return nil end
            if not from then return p.v or 1, p.turns or 1, p.d end
            if not worthSending(ctx, u, j.t, from) then return nil end
            local v, _, turns = sendWorth(ctx, u, j.t, from)
            -- the tie's cost in the first job's measure: the march from the chain's last tile
            -- (a way through an obstacle has no field walk: its turns at the unit's MOV)
            return v, turns, walkFrom(ctx, j.t, from.x, from.y, u)
                or turns * ctx.sight.mov(u)
        end
        local out = Jobs.assign(units, jobs, value, {
            chain = chained and Jobs.CHAIN or 1, takers = function(j) return j.takers end })
        for _, u in ipairs(units) do
            local c = out[u.id]
            if c then
                -- where the first job is had: a recruit's meeting tile (`at`), else the goal's
                local at = pair[u.id .. ">" .. c[1].id].at or c[1].t
                ctx.exploreGoal[u.id] = { x = at.x, y = at.y, kind = kind }
                ctx.jobs[u.id] = c
                for _, j in ipairs(c) do taken[j.id] = true end
            end
        end
    end
    -- A Talk recruit before any village: a unit that could Talk it over (talkersOf) marches on
    -- it, or the planner credits the Talk only once a talker happens into reach (vanilla Ch2:
    -- Ross, killed on turn 2 while Eirika marched on the brigands). A recruit the style claims
    -- goes to the claim's talker only, as recruitFirst marches it.
    local talkPairs = {}
    -- each recruit's goal (Goals.recruits): when he is removed, and where he walks till then
    local targets = recruitTargets(ctx)
    local recruitGoal = #targets > 0 and Goals.recruits(ctx.board, ctx.sight, ctx.style, ctx) or {}
    for _, t in ipairs(targets) do
        -- unclaimed: any talker; claimed: the first claim with a talker that can go, as
        -- recruitFirst falls through its claims in order
        local claims, talkers = claimsOn(ctx, "recruits", t), nil
        if #claims == 0 then talkers = talkersOf(ctx, t, nil) end
        for _, c in ipairs(claims) do
            talkers = talkersOf(ctx, t, c.by)
            if #talkers > 0 then break end
        end
        for _, p in ipairs(talkers) do
            -- the job's worth: the recruit's (Goals.worth) less what the hire spends, so a free
            -- talker outranks a paid one, and a hire dearer than a unit is worth to the style is
            -- not marched on (#766). A ranking, not a ban (ADR 0396): the Talk stays offered, and
            -- the planner may still play it, the hire charged (st.priced)
            local net, turns, at = talkWorth(ctx, p.u, t, recruitGoal[t.id])
            if talkJob(net) then
                talkPairs[#talkPairs + 1] = { t = t, u = p.u, d = p.d, v = net, turns = turns,
                                              at = at }
            end
        end
    end
    assign(talkPairs, function(t) return "talk>" .. t.id end, RECRUIT)
    if not ctx.sight.explorable then
        M.sendHelpers(ctx, barred)
        sendStagers(ctx, barred)
        return
    end
    local open, blues = {}, {}
    for _, t in ipairs(openTiles(ctx)) do open[tileKey(t.x, t.y)] = t end
    for _, u in ipairs(ctx.blues) do blues[u.id] = u end
    -- A keyless unit is one that reaches a chest only by way of the key an enemy drops (#719:
    -- vanilla Ch16, Colm freed by a thief's opening of his chest waited twenty turns at (14,4)
    -- while Eirika and Seth held the two chests he opens, through a Druid's key).
    -- Whether a free unit (no goal, not spent on a tile already) opens `t` itself and gets
    -- there; the one found is spent, so two keyless pairs and one opener drop one pair, not both
    -- (both dropped could swap chests and walk back: the handoff the sticky keep prevents).
    local spent = {}
    local function openerFree(t, but)
        for _, w in ipairs(ctx.actors) do
            if w ~= but and not spent[w.id] and not ctx.exploreGoal[w.id]
                and not isBarred(barred, w.id, t) and ownOpener(w, t) and reaches(w, t)
                and worthSending(ctx, w, t) then
                spent[w.id] = true
                return true
            end
        end
        return false
    end
    -- The sent pairs, openers' first: a keyless pair is dropped while a free opener stands to
    -- take the chest, and so is a pair of a unit that can act whose goal the ledger marks
    -- stalled (quietGoals: no unit has neared it over GOAL_QUIET waiting player phases, and the
    -- sticky keep is what held it there; a village stalls like a chest, nothing about it makes
    -- standing still fine). An acted unit keeps its tile, as it always did. Both are paired fresh
    -- below, and the unit a stalled pair dropped comes last for that goal (`dropped`): a stalled
    -- goal handed back to the same unit would stall on.
    -- `tried[goal id]` = the units a stalled goal was already given to (triedIn, last decision's,
    -- carried like `sent`; kept only while the goal stays quiet): a unit is dropped from a
    -- stalled goal once per quiet spell, so the goal does not swap between two units for ever
    -- (goalQuiet counts the goal, not the pair, and its nearest reading is a min over all takers)
    local quiet, tried = ctx.quietGoals or {}, ctx.tried
    local function triedOn(id)
        if not tried[id] then
            tried[id] = {}
            for k in pairs(triedIn and triedIn[id] or {}) do tried[id][k] = true end
        end
        return tried[id]
    end
    for id in pairs(triedIn or {}) do
        if quiet[id] then triedOn(id) end
    end
    -- a spare key (Goals.spareKey) reads `tried`, which was empty for every price read before
    -- this decision's exploring (stepsToward, releasesOf): those prices are read again
    if next(tried) then ctx.keyTurns, ctx.bagSrc, ctx.tradeNeed = {}, nil, nil end
    for _, keyless in ipairs({ false, true }) do
        for _, g in ipairs(sent or {}) do
            local t, u = open[tileKey(g.x, g.y)], blues[g.id]
            if t and u and not taken[tileKey(t.x, t.y)] and not ctx.exploreGoal[u.id]
                and sure(u, t) ~= keyless and not isBarred(barred, u.id, t) then
                if not u.acted and quiet[t.id] and not triedOn(t.id)[u.id] then
                    triedOn(t.id)[u.id] = true
                elseif reaches(u, t) and worthSending(ctx, u, t)
                    and not (keyless and openerFree(t, u)) then
                    taken[tileKey(t.x, t.y)], ctx.exploreGoal[u.id] = true, { x = t.x, y = t.y }
                end
            end
        end
    end
    -- each pair by what the trip is worth, the best first (a fast unit wins a race a nearer
    -- slow one would lose), the nearer on a tie; the units sure to open the tile (sure: their
    -- own key, or a teammate's spare one) first, then the keyless ones take what is left (a
    -- chest only an enemy's key opens for them goes to an opener, but two chests still go to
    -- two units while one opener is free for one: ch23's win took its chests in parallel that
    -- way), and last the unit a
    -- stalled pair just dropped, when no other is left to take its goal
    local byOpen = { {}, {}, {} }
    for _, t in ipairs(openTiles(ctx)) do
        for _, u in ipairs(ctx.actors) do
            local d = reaches(u, t)
            if d then
                local v, c, turns = sendWorth(ctx, u, t)
                if worthSending(ctx, u, t) then
                    local list = quiet[t.id] and triedOn(t.id)[u.id] and byOpen[3]
                        or byOpen[sure(u, t) and 1 or 2]
                    list[#list + 1] = { t = t, u = u, d = d, v = v, turns = turns }
                end
            end
        end
    end
    for _, list in ipairs(byOpen) do
        assign(list, function(t) return tileKey(t.x, t.y) end, nil, true)
    end
    -- a unit now holding a stalled goal has had its turn with it: the next decision keeps it
    for uid, g in pairs(ctx.exploreGoal) do
        local t = open[tileKey(g.x, g.y)]
        if t and not g.door and quiet[t.id] then triedOn(t.id)[uid] = true end
    end
    -- a retry's help for the goals it lost (R9, #849), before the doors' strikers take the rest
    M.sendHelpers(ctx, barred)
    sendOpeners(ctx, barred)
    sendStagers(ctx, barred)
end

function M.explain(board, sight, style)
    -- no opts: it reads no goal's deadline (no Goals call), so it needs no ctx.appeared
    local ctx = context(board, sight)
    ctx.style, ctx.turn = style, board.turn
    local gate = GATES[style.aggression] or GATES.bold
    local o = sight.objective or {}
    local function at(t) return t and tileKey(t.x, t.y) or "-" end
    local lines = { string.format("objective %s tile %s, turn %s", tostring(o.kind), at(o.tile),
                                  tostring(board.turn)) }
    for _, e in ipairs(ctx.enemies) do
        lines[#lines + 1] = string.format("  red id %d char 0x%02X class 0x%02X @%s hp %d%s",
            e.id, e.charId, e.classId or 0, at(e), e.hp, e.isBoss and " BOSS" or "")
    end
    for _, u in ipairs(ctx.blues) do
        local tiles = waitTiles(ctx, u)
        local allowed = gated(ctx, u, tiles, gate)
        local goal = goalFor(ctx, u, o)
        local function fd(t) return walkFrom(ctx, goal, t.x, t.y, u) end
        local function nearest(list)
            local best
            for _, t in ipairs(list) do
                local d = fd(t)
                if d and (not best or d < best) then best = d end
            end
            return best
        end
        lines[#lines + 1] = string.format(
            "  blue char 0x%02X @%s hp %d%s: wait %d allowed %d, goal %s, breach %s, field here "
            .. "%s best wait %s best allowed %s, worst here %d", u.charId, at(u), u.hp,
            u.acted and " acted" or "", #tiles, #allowed, at(goal), at(breachFor(ctx, u, goal)),
            tostring(fd(u)),
            tostring(nearest(tiles)), tostring(nearest(allowed)),
            worstCase(ctx, u, u.x, u.y, nil).sum)
        local weapons = ctx.sight.weapons(u)
        for _, e in ipairs(ctx.enemies) do
            local n, pass, best = 0, 0, nil
            for _, t in ipairs(strikeTiles(ctx, u, e)) do
                for _, w in ipairs(weapons) do
                    local f = attack(ctx, u, e, t.x, t.y, w.slot)
                    if f then
                        n = n + 1
                        local spent = f.counterWorst
                        if spent < u.hp and gate(ctx, u, t.x, t.y, f.sure and e or nil,
                                                 spent) then
                            pass = pass + 1
                        end
                        if not best or u.hp - spent > best.margin then
                            best = { margin = u.hp - spent, f = f, spent = spent, t = t }
                        end
                    end
                end
            end
            if n > 0 then
                local f = best.f
                lines[#lines + 1] = string.format(
                    "    vs 0x%02X: %d tiles, %d allowed; best @%s hit %d dmg %dx%d, counter "
                    .. "worst %d of hp %d", e.charId, n, pass, at(best.t), f.hit, f.dmg, f.hits,
                    best.spent, u.hp)
            end
        end
    end
    return lines
end

-- `a` moved on to tile `t` after it (a Canto variant): a copy, its spares (#642) moving on
-- with it, so a spare stays the same strike with another weapon, canto and all
local function cantoOf(a, t)
    local v = {}
    for k, x in pairs(a) do v[k] = x end
    v.canto = { x = t.x, y = t.y }
    if a.spares then
        v.spares = {}
        for i, b in ipairs(a.spares) do v.spares[i] = cantoOf(b, t) end
    end
    return v
end

-- Canto (playerphase.c TryMakeCantoUnit): per act in `acts` after which the game hands `u` a
-- second move (sight.cantoTiles: a Canto unit's Rescue, Drop, Visit, Chest or Talk with Mov
-- left), variants that move on (`canto`, the tile): the M.HOLDS safest tiles the game's map
-- offers from the act's tile and the one that gains the most ground (`gain`, the march's),
-- the safest of those on a tie. Staying is the plain act. Which is played is the planner's:
-- the judged phase reads what each leaves (ADR 0396). Nicolas (#510): Canto is a decision,
-- not a rule that always flies back.
local function cantoMoves(ctx, u, acts, gain)
    local out = {}
    if not ctx.sight.cantoTiles then return out end
    local s = ctx.seizeTile
    local barred = s and not canSeize(ctx, u)
    for _, a in ipairs(acts) do
        -- the act's own tile is in the set an avoid claim is asked about, then left out:
        -- staying is the plain act, so where it is clear, no move into reach is offered
        -- (outOfReach gives every tile back only when none is clear)
        local tiles = { { x = a.move.x, y = a.move.y } }
        for _, t in ipairs(ctx.sight.cantoTiles(u, a)) do
            if not (t.x == a.move.x and t.y == a.move.y)
                    and not (barred and t.x == s.x and t.y == s.y) then
                tiles[#tiles + 1] = t
            end
        end
        -- an avoid claim holds here as on every end tile (outOfReach, waitTiles' first rule):
        -- the second move is a move like the first
        local moves = {}
        for _, t in ipairs(#tiles > 1 and outOfReach(ctx, u, tiles) or {}) do
            if not (t.x == a.move.x and t.y == a.move.y) then moves[#moves + 1] = t end
        end
        local ranked = bySafety(ctx, u, moves)
        local pick = {}
        for i = 1, math.min(M.HOLDS, #ranked) do pick[#pick + 1] = ranked[i] end
        local front, fg
        for _, t in ipairs(ranked) do
            local g = gain(t.x, t.y)
            if g > 0 and (not fg or g > fg) then front, fg = t, g end
        end
        if front then pick[#pick + 1] = front end
        for _, t in ipairs(pick) do out[#out + 1] = cantoOf(a, t) end
    end
    return out
end

-- progress: how much nearer its march goal (the field to it on u's own costs) `u` ends on
-- (x, y), as gain(x, y); 0 where either end has no way to the goal.
local function groundFor(ctx, u, objective)
    local goal = marchGoal(ctx, u, objective)
    local function fd(x, y)
        if fieldFor(ctx, goal, u) then return walkFrom(ctx, goal, x, y, u) end
        return goal and manhattan(x, y, goal.x, goal.y)
    end
    local here = fd(u.x, u.y)
    return function(x, y)
        local there = fd(x, y)
        return (here and there) and (here - there) or 0
    end
end

-- One unit's acts this phase, from the view `ctx` holds (M.candidates' doc below says what
-- each is).
local function proposeOne(ctx, u)
    local held = benchedWait(ctx, u)
    if held then
        held.why = "hold"
        return { unit = u, acts = withExposure(ctx, u, { held }) }
    end
    local sight, objective = ctx.sight, ctx.sight.objective
    local open = function() return true end
    local acts, seen = {}, {}
    local function add(a, why)
        if not a then return end
        local k = a.act .. "@" .. a.move.x .. "," .. a.move.y .. ">" .. tostring(a.targetId)
            .. (a.obstacle and (a.obstacle.x .. "," .. a.obstacle.y) or "")
            .. (a.dropAt and ("/" .. a.dropAt.x .. "," .. a.dropAt.y) or "")
            .. (a.summonAt and ("/" .. a.summonAt.x .. "," .. a.summonAt.y) or "")
            .. (a.canto and ("~" .. a.canto.x .. "," .. a.canto.y) or "")
            .. (a.slotKey and ("#" .. tostring(a.slot)) or "")
        if seen[k] then return end
        seen[k] = true
        a.why = why
        acts[#acts + 1] = a
    end
    local s = ctx.seizeTile
    if s and canSeize(ctx, u) then
        for _, t in ipairs(endTiles(ctx, u)) do
            if t.x == s.x and t.y == s.y then add(action(u, t, "seize"), "seize") end
        end
    end
    -- per enemy, three strikes: the best, the least exposed to the enemy phase (`safe`), and
    -- the least likely to die by its own counter (`guard`, exposure breaking its ties). These
    -- attacks are `priced` (a counter that can kill is offered, ADR 0396), so either risk can
    -- be the one that matters; the planner weighs both, and ranking one strike by both would
    -- drop the other's best (PR #585 review and re-review).
    local best, safe, guard = {}, {}, {}
    -- the unit's weapons that make each strike, by target and tile (#642): a strike is
    -- priced over the cheapest of them (M.useCharge), and carries the cheaper ones as spares.
    -- One list of options: the boss's tiles below read the same, and each option keeps its
    -- price and charge (`at`, `price`, `charge`) for every strike made of it.
    local options = attackOptions(ctx, u, open, true)
    local others = {}
    for _, c in ipairs(options) do
        local e = c.target
        if ctx.priceUse then
            local it = u.items and u.items[c.slot + 1]
            c.at, c.price = spotKey(e.id, c.tile.x, c.tile.y), it and ctx.sight.usePrice(it.id)
            others[c.at] = others[c.at] or {}
            table.insert(others[c.at], c)
        end
        if not best[e] or betterAttack(c, best[e]) then best[e] = c end
        c.worst = worstCase(ctx, u, c.tile.x, c.tile.y, c.sure and e or nil).sum
        if not safe[e] or c.worst < safe[e].worst then safe[e] = c end
        local g = guard[e]
        if not g or c.f.die < g.f.die or (c.f.die == g.f.die and c.worst < g.worst) then
            guard[e] = c
        end
    end
    for _, here in pairs(others) do   -- each group alone: no order between groups matters
        local least, most
        for _, o in ipairs(here) do
            if o.price then
                least, most = math.min(least or o.price, o.price), math.max(most or o.price, o.price)
            end
        end
        for _, o in ipairs(here) do o.charge = M.useCharge(o.price, least, most, ctx.priceUse) end
    end
    -- option `c`'s strike: its act, and what it spends of its weapon over the cheapest weapon
    -- that makes the same strike (#642), in gold: its charge per use (useCharge), and useCost,
    -- the uses the game's played ways spend at the target's own HP (sight's `wear`, ADR 0423's
    -- 2026-11-18 note) at that charge. The judge charges the uses at the HP the plan leaves the
    -- target (Planner's st.wear); useCost orders the spares. A unit with no cheaper weapon there
    -- pays nothing, so the price chooses the weapon and never whether to strike (a Manakete's
    -- Divinestone is its only weapon: Ch17, #642 comment).
    local function strike(c) return strikeActOf(u, c) end
    -- The strike keeps the weapon expected damage picked (betterAttack), as with the price off:
    -- the beam never sees the price (an act it cuts on its own score is never judged, and a
    -- Twin's kill that keeps a unit alive was cut that way: #642's shadow runs). Each cheaper
    -- weapon that makes the same strike rides along as a `spare`: the planner judges the plan
    -- with it in this one's place (Planner's spare step), where the cap and the judge read what
    -- the swap costs beside what it saves.
    local function offer(c)
        local a = strike(c)
        for _, o in ipairs(c.charge and others[c.at] or {}) do
            if o.charge < c.charge then
                local b = strike(o)
                -- another weapon, another act: its slot tells the key apart (Planner.key)
                b.slotKey, b.why = true, "attack"
                a.spares = a.spares or {}
                a.spares[#a.spares + 1] = b
            end
        end
        add(a, "attack")
    end
    for _, e in ipairs(ctx.enemies) do      -- board order: a plan never depends on `pairs`
        for _, list in ipairs({ best, safe, guard }) do
            if list[e] then offer(list[e]) end
        end
    end
    -- the boss from every tile: the planner's assault seats several strikers around it,
    -- and two tiles per unit gave them all the same one (Manchego Stars ch03's corner Mogall: three
    -- of six strikers dropped, the rest of its tiles empty)
    for _, c in ipairs(options) do
        if c.target.isBoss then offer(c) end
    end
    add(breach(ctx, u, open, objective), "breach")
    for _, a in ipairs(wallStrikes(ctx, u, open, objective)) do add(a, "breach") end
    add(supplyKey(ctx, u, open, objective), "supply")
    for _, a in ipairs(trades(ctx, u, open, objective)) do add(a, "trade") end
    for _, t in ipairs(ctx.onField) do
        if t.faction ~= "blue" then add(talkFrom(ctx, u, t, open), "talk") end
    end
    for _, a in ipairs(rescues(ctx, u, open)) do add(a, "rescue") end
    for _, a in ipairs(drops(ctx, u, open)) do add(a, "drop") end
    for _, a in ipairs(summons(ctx, u, open)) do add(a, "summon") end
    add(staffHeal(ctx, open, u), "heal")
    -- a heal the plan may need after its blows land: per ally the game would let `u`
    -- heal were it hurt, from the safest tile that reaches it
    if ctx.sight.heals and ctx.sight.staves and #ctx.sight.staves(u) > 0 then
        local others, best = {}, {}
        for _, b in ipairs(ctx.blues) do
            if b ~= u then others[#others + 1] = b end
        end
        for _, t in ipairs(waitTiles(ctx, u)) do
            local w = worstCase(ctx, u, t.x, t.y, nil).sum
            for _, h in ipairs(ctx.sight.heals(u, t.x, t.y, others)) do
                for _, id in ipairs(h.targets) do
                    if not best[id] or w < best[id].w then
                        best[id] = { w = w, tile = t, slot = h.slot, amount = h.amount, exp = h.exp }
                    end
                end
            end
        end
        for _, b in ipairs(others) do
            local c = best[b.id]
            if c then
                local a = action(u, c.tile, "staff", b)
                healWith(a, c)
                add(a, "heal")
            end
        end
    end
    for _, a in ipairs(mends(ctx, u, open)) do add(a, "mend") end
    -- a village or chest the game lets `u` use, from the tile itself (whether it is worth
    -- the trip is the planner's: its worth against the unit's risk there, goals.lua)
    if ctx.sight.explorable then
        local ends = {}
        for _, t in ipairs(endTiles(ctx, u)) do ends[tileKey(t.x, t.y)] = true end
        for _, t in ipairs(openTiles(ctx)) do
            if ends[tileKey(t.x, t.y)] and ctx.sight.canExplore(u, t.x, t.y, t.kind) then
                add(action(u, t, t.kind), "explore")
            end
        end
    end
    -- the march over every tile, and over free tiles only: a tile an ally may vacate is
    -- an extra way forward, never the only one (vanilla Ch3: Eirika held behind the army
    -- for five turns, the throne open, every forward tile an ally's who stayed put)
    -- (no tile at all only for a re-listing's unit, M.candidates' opts.tiles: its new tiles
    -- may all be allies')
    local function marched(gate, why)
        local t = march(ctx, u, gate, objective)
        add(t and action(u, t, "wait"), why or "march")
    end
    -- `fn` over every tile, then over free tiles only (ctx.freeOnly)
    local function bothViews(fn)
        fn()
        ctx.freeOnly = true
        fn()
        ctx.freeOnly = nil
    end
    -- a healer's march heads for the nearest ally it can restore whole (goalFor's M.healGoal, ADR 0540),
    -- labelled so the planner's per-unit cut keeps it: its own score sees no heal to come
    local goal = goalFor(ctx, u, objective)
    bothViews(function() marched(open, goal and goal.heal and "to heal" or nil) end)
    local holds = bySafety(ctx, u, waitTiles(ctx, u))
    add(holds[1] and action(u, holds[1], "wait"), "hold")
    local gain = groundFor(ctx, u, objective)
    -- the retreat: of the tiles that gain ground, the safest (bySafety: worst case, then the
    -- danger zone, then the most ground), so a unit has a way forward that is not the march's
    -- exposed front. The unit's own tile gains nothing, so it is never the retreat
    local function retreatOver(tiles)
        local gaining = {}
        for _, t in ipairs(tiles) do
            if gain(t.x, t.y) > 0 then gaining[#gaining + 1] = t end
        end
        return bySafety(ctx, u, gaining, gain)[1]
    end
    bothViews(function()
        local retreat = retreatOver(waitTiles(ctx, u))
        if retreat then add(action(u, retreat, "wait"), "retreat") end
    end)
    -- the nearest tile where a death is impossible (`careful`'s gate, worst-case sum under HP),
    -- over every tile and free ones. The nearest tile is often over that cap (vanilla Ch10:
    -- Tana's, sum 39 against 20 HP) and the retreat gains little, so a deadline goal behind a
    -- threat had nothing between the two (#714); the risk cap stays, this finds the goalward tile
    -- under it. The tile carries its own `careful` label, which the planner keeps through the
    -- per-unit cut (its own score ranked it below PER_UNIT, Ch10 turn 1). It sits after the
    -- retreat because `add` keeps the first label of a duplicate tile, so a tile both pick stays
    -- the retreat. Where no tile passes the gate `march` falls back to the safest tile, the
    -- hold's duplicate, which `add` drops.
    bothViews(function() marched(GATES.careful, "careful") end)
    -- a wounded unit's step back into a healer's reach for next turn's heal (M.toHealer, ADR
    -- 0540), after the retreat and careful for `add`'s first label on a shared tile
    local back = M.toHealer(ctx, u, gain)
    add(back and action(u, back, "wait"), "to healer")
    -- the next safest holds too: another unit the plan moves first may take the safest,
    -- and with one hold the unit had only exposed tiles left (Manchego Stars ch03: Braulo, at 16
    -- HP, parked beside the Mogall at an 81% chance to die while a safe tile stood free)
    for i = 2, math.min(M.HOLDS, #holds) do add(action(u, holds[i], "wait"), "hold") end
    for _, a in ipairs(cantoMoves(ctx, u, acts, gain)) do add(a, a.why) end
    for _, a in ipairs(sparingWaits(ctx, u, acts)) do acts[#acts + 1] = a end
    for _, a in ipairs(sparingStrikes(ctx, u, acts, options)) do acts[#acts + 1] = a end
    return { unit = u, acts = withExposure(ctx, u, acts) }
end

-- The Dances unit `d` can make on ally `x` standing on `tile` (where its act left it, or where it
-- stands having acted): one per tile `d` may end on beside it (the command lists only the
-- adjacent allies, bmtarget.c MakeTargetListForRefresh), each with its exposure. Whether `x` has
-- acted, and that it is not refreshed twice, is the planner's (its plan holds the acts).
function M.danceActs(ctx, d, x, tile)
    local out = {}
    for _, t in ipairs(endTiles(ctx, d)) do
        if manhattan(t.x, t.y, tile.x, tile.y) == 1 then
            local a = action(d, t, "dance", x)
            a.why = "dance"
            out[#out + 1] = a
        end
    end
    return withExposure(ctx, d, out)
end

-- `c` (a unit's proposal, propose's) with the step aside offered to `c.unit`: of the tiles
-- it may wait on that no unit stands on, less its own, the safest, the most ground toward its
-- march goal on a tie, then board order (bySafety). `c` itself when an act of its already
-- ends there, for a benched unit (its claim holds it), or with no such tile.
local function aside(ctx, c)
    local u = c.unit
    if benchedWait(ctx, u) then return c end
    ctx.freeOnly = true
    local tiles = waitTiles(ctx, u)
    ctx.freeOnly = nil
    local others = {}
    for _, t in ipairs(tiles) do
        if t.x ~= u.x or t.y ~= u.y then others[#others + 1] = t end
    end
    local best = bySafety(ctx, u, others, groundFor(ctx, u, ctx.sight.objective))[1]
    if not best then return c end
    for _, a in ipairs(c.acts) do
        if a.act == "wait" and a.move.x == best.x and a.move.y == best.y then return c end
    end
    local a = action(u, best, "wait")
    a.why = "aside"
    local acts = {}
    for i, x in ipairs(c.acts) do acts[i] = x end
    acts[#acts + 1] = withExposure(ctx, u, { a })[1]
    -- `base` is the proposal without the aside: propose keeps that one for a unit whose goal
    -- has not changed, so the next pass asks again who needs its tile
    return { unit = u, acts = acts, base = c }
end

-- Every unit's acts (proposeOne). Given the last proposal `last` and the goals it was made for
-- (`was`, ctx.exploreGoal then), only the units whose goal has changed since are proposed again.
local function propose(ctx, last, was)
    local out, kept = {}, {}
    for _, c in ipairs(last or {}) do
        local a, b = was[c.unit.id], ctx.exploreGoal[c.unit.id]
        if (a == nil) == (b == nil) and (not a or (a.x == b.x and a.y == b.y)) then
            kept[c.unit.id] = c.base or c
        end
    end
    for _, u in ipairs(ctx.actors) do out[#out + 1] = kept[u.id] or proposeOne(ctx, u) end
    -- a unit whose tile a teammate's offered act asks for (its `vacate`) is offered a tile no one
    -- stands on: its march and holds may all end on its own tile or other allies', and allies
    -- asked in a loop leave no order of moves that frees the tile (vanilla Ch8: Joshua on the
    -- one tile beside the door, Garcia and Ross on the two he was offered)
    local asked = {}
    for _, c in ipairs(out) do
        for _, a in ipairs(c.acts) do
            if a.vacate then asked[a.vacate] = true end
        end
    end
    for i, c in ipairs(out) do
        if asked[c.unit.id] then out[i] = aside(ctx, c) end
    end
    return out
end

-- ctx.turnsTo on a board a plan leaves (#655): `walls` ("x,y" -> HP, the planner's st.walls)
-- the wall HP it leaves, `pos` (id -> { x, y, acted }, the planner's positions) where it puts
-- each unit. Only the walls it struck and the strikers it stands at a wall, or takes from one
-- (firstStrike against the board's), change a way, so only they key the read (ctx.wallSig, in
-- every memo): a plan that does neither reads, and memoises, as the board as it stands.
-- -> a turnsTo.
turnsOn = function(ctx, walls, pos, gone)
    local keys = {}
    for k, hp in pairs(walls or {}) do keys[#keys + 1] = k .. "=" .. hp end
    -- the holders the plan kills (`gone`, its st.gone): the walk reads their tiles open
    -- (sight.solidFor's `cleared`), so a kill that frees a one-tile way is worth the turns it
    -- takes off every way through it (#767)
    local cleared
    for _, r in ipairs(gone and ctx.sight.holders and ctx.sight.holders() or {}) do
        if gone[r.id] then
            cleared = cleared or {}
            cleared[r.id] = true
            keys[#keys + 1] = "x" .. r.id
        end
    end
    for _, o in ipairs(pos and ctx.sight.obstacles and ctx.sight.obstacles() or {}) do
        for _, m in ipairs(isWall(o) and strikersOf(ctx, o) or {}) do
            local p = pos[m.unit.id]
            local f, alive = nil, nil
            if p then f, alive = firstStrike(ctx, m, o, p) end
            -- the board's own, kept on the entry: every plan's read compares with it
            if m.board == nil then m.board = { firstStrike(ctx, m, o, m.unit) } end
            if p and (f ~= m.board[1] or alive ~= m.board[2]) then
                keys[#keys + 1] = m.unit.id .. ">" .. tileKey(o.x, o.y) .. "=" .. tostring(f)
                    .. "@" .. tostring(alive)
            end
        end
    end
    if #keys == 0 then return ctx.turnsTo end
    table.sort(keys)
    local sig = table.concat(keys, ";")
    return function(u, tile, from, beside)
        ctx.wallHp, ctx.wallPos, ctx.wallSig, ctx.cleared = walls, pos, sig, cleared
        -- cleared whatever happens: an error left inside it would key every later read as this
        -- plan's board
        local ok, n = xpcall(turnsFor, Board.traced, ctx, u, tile, from, nil, beside)
        ctx.wallHp, ctx.wallPos, ctx.wallSig, ctx.cleared = nil, nil, nil, nil
        if not ok then error(n, 0) end
        return n
    end
end

-- Whether `u`'s way to `g` can shorten this turn by a strike on a wall on it (#655): a way
-- through a wall is passed when the wall falls (fallTurn), so a unit waiting on the fall has
-- no step nearer of its own, and is held only while some unit able to act (u too) can strike
-- that wall this turn and the strike shortens u's way: for each striker (strikersOf) of each
-- wall on the way (chainTo), each tile it may end on that its weapon reaches the wall from,
-- and the read (turnsOn) with its blow taken off and it standing there, against `now`,
-- u's turns on the board as it stands. No one able to strike it this turn, the goal is barred
-- like any other: a wall's fall is never assumed.
strikersNear = function(ctx, u, g, now)
    for _, w in ipairs(chainTo(ctx, u, g)) do
        local hp = isWall(w) and wallHp(ctx, w)
        for _, m in ipairs(hp and strikersOf(ctx, w) or {}) do
            local a = m.unit
            if Board.canAct(a) then
                local weapons = ctx.sight.weapons(a)
                for _, t in ipairs(endTiles(ctx, a)) do
                    if Board.weaponFor(weapons, t.x, t.y, w.x, w.y) then
                        local p = { x = t.x, y = t.y, acted = true }
                        local read = turnsOn(ctx, { [wallKey(w)] = math.max(0, hp - m.dmg) },
                                             { [a.id] = p })
                        local n = read(u, g, a.id == u.id and p or nil)
                        if n and n < now - Goals.DUST then return true end
                    end
                end
            end
        end
    end
    return false
end

-- Whether `u` can get nearer goal tile `g` this turn by the game's turns (ctx.turnsTo) or take
-- it: it stands on it, a tile it may end on is nearer, or, with a recruit standing on `g` (a
-- tile no player unit ends on), it may end beside it, where a Talk is made. A unit with no tile
-- but its own is boxed in, and counts as able: no other goal would get it anywhere either. The
-- turns are the terrain's alone, so what stops a unit with moves is a unit in its way. A unit
-- whose way waits on a wall's fall is able while a strike on it can come this turn
-- (strikersNear, #655): vanilla Ch8's thief, waiting at the wall, read as stuck and its chests
-- were dropped.
local function stepsToward(ctx, u, g)
    local there = ctx.standing[tileKey(g.x, g.y)]
    -- a talker recruit (recruitsOf's `out`: one a player unit may Talk over; never a loose one,
    -- whom no one can Talk), not any unit: an enemy holding a village is no goal reached by
    -- standing beside it
    local recruit = there and ctx.recruits[there.id]
    local beside = besideGoal(ctx, g)
    local now = ctx.turnsTo(u, g, nil, beside)
    if now and now <= Goals.DUST then return true end
    local boxed = true
    for _, t in ipairs(endTiles(ctx, u)) do
        if recruit and manhattan(t.x, t.y, g.x, g.y) == 1 then return true end
        if t.x ~= u.x or t.y ~= u.y then
            boxed = false
            local n = now and ctx.turnsTo(u, g, t, beside)
            if n and n < now - Goals.DUST then return true end
        end
    end
    return boxed or (now ~= nil and strikersNear(ctx, u, g, now))
end

-- The planner's proposals (#510 step 9, the planner): per unit still able to act, the acts the
-- rules above would consider, with no style gate -- the planner weighs the risk itself. Per
-- target, the attack betterAttack ranks first and the one from the safest tile; a breach,
-- every Talk the game offers, each Rescue of a green unit and each Drop of the unit it carries
-- the game offers (rescues, drops), its best heal, a Vulnerary, a Visit or Chest on each open tile
-- it reaches (sight.canExplore), the march (to its exploring tile when it was sent to one; for
-- a healer with no job, to the nearest ally it can restore whole, "to heal"), the hold, the
-- retreat, a wounded unit's step into a healer's reach ("to healer", ADR 0540) and a Seize.
-- Each act carries `why`, its `progress` and its end tile's `exposure` (each enemy that can
-- strike it there next phase); an attack its forecast (`f`) and counter worst case (`spent`).
-- opts (botrun's memory of the run, nil for none): `sent`, the last plan's goals, the tiles
-- units were already sent to (exploring keeps them); `explored`, the "x,y" tiles this run
-- has visited or opened (never offered again); `neverSeen`, the "x,y" tiles every player phase
-- began with in fog (a fog march's goal is ground never seen, objectiveTile); `lost`, the "x,y"
-- tiles closed before we took them ("x,y" -> kind; a reward needing one is gone); `stalled`,
-- the board repeats (an avoid claim gives way); `quietGoals`, the ledger goal ids no unit has
-- neared over GOAL_QUIET waiting player phases (goals.lua's ledger marks their rows stalled);
-- `stuck`, the last call's ctx.stuck ("unit id>x,y" -> { id, x, y, since }: each goal a unit was
-- found with no step toward, and the turn it was first found so); `only`
-- ({ [unit id] = true }) and `tiles` ({ [unit id] = { ["x,y"] = true } }), the planner's
-- re-listing (#661, #670): only those units' acts are listed, each over those tiles of its
-- reach alone, every other unit standing as it is.
-- -> { { unit, acts } }, ctx (the planner scores with the same view; ctx.recruits, recruitsOf's
-- ids, are the units a player blow must not kill; ctx.recruitTalkers who may Talk each over;
-- ctx.looseRecruits the owed ones no one may Talk yet, whose death is a forfeit all the same).
function M.candidates(board, sight, style, opts)
    local ctx = context(board, sight, opts)
    ctx.style, ctx.turn = style, board.turn
    -- the units whose class or character refreshes an ally (the game's CA_DANCE | CA_PLAY): the
    -- planner offers each a Dance on an ally that has acted (M.danceActs)
    ctx.dancers = {}
    for _, u in ipairs(sight.refresher and ctx.actors or {}) do
        if sight.refresher(u) then ctx.dancers[u.id] = true end
    end
    ctx.board = board   -- exploring's Talk jobs read the recruits' goals off it (Goals.recruits)
    -- the board's Talk memo (#671): a re-list's read asks the same pairs again (recruitsOf, 224
    -- CheckForCharacterEvents per change key), and a pair's answer is keyed by its two units (ids
    -- are stable within the chapter) and depends on charIds and the event flags, which no door or
    -- kill moves. A dead enemy is out of the re-list's board, so its pairs are never asked,
    -- whatever the memo holds
    if opts and opts.talks then ctx.talks = opts.talks end
    ctx.unpaid = opts and opts.unpaid
    -- this attempt's first board turn per arrival (botrun's stamps): a retry dates a loss by a
    -- unit the play brought from it (Timeline.deadlines, #765)
    ctx.appeared = opts and opts.appeared
    if opts and opts.only then
        local kept = {}
        for _, u in ipairs(ctx.actors) do
            if opts.only[u.id] then kept[#kept + 1] = u end
        end
        ctx.actors = kept
    end
    ctx.tiles = opts and opts.tiles
    ctx.explored = opts and opts.explored or {}
    ctx.seen = opts and opts.seen
    ctx.lost = opts and opts.lost or {}
    -- the chests an enemy emptied and kept the item of (botrun's exploreLog.looted): Goals'
    -- loot goals and the stage job's looter releases (M.lootersOf) read them, #767
    ctx.looted = opts and opts.looted or {}
    -- the tiles closed that no player has seen gone (botrun's exploreLog.hidden): Goals.openTiles
    -- keeps them open, as a player's list does until the tile is in sight
    ctx.hidden = opts and opts.hidden or {}
    -- the tiles seen closed by an act that took no item: no looter for them (Goals.looters)
    ctx.noLoot = opts and opts.noLoot or {}
    ctx.stalled = opts and opts.stalled
    -- the weapon-use price (#642): the gold a use of an unpriced weapon costs, or nil (off:
    -- PT_USEPRICE=off, or a sight that cannot price an item)
    local knob = opts and opts.usePrice
    if knob ~= "off" and sight.usePrice then ctx.priceUse = tonumber(knob) or M.RARE_USE end
    ctx.quietGoals = opts and opts.quietGoals or {}
    -- the march record is written only for a caller that keeps one (botrun): { [unit id] = the
    -- phases its march row was flat }, Planner.marchRecord's scan gate
    ctx.marchFlat = opts and opts.marchFlat
    -- memoised for the decision (turnsFor's ctx.keyTurns, obstacleTurns' ctx.ways): the planner
    -- asks it per goal, taker and partial plan, and a unit cut off goes through breachFor and
    -- the field again each time
    ctx.keyTurns, ctx.ways = {}, {}
    -- `beside`: the tile's lock is left out (a Talk is beside a recruit, not on his tile)
    ctx.turnsTo = function(u, tile, from, beside)
        return turnsFor(ctx, u, tile, from, nil, beside)
    end
    ctx.beside = function(tile) return besideGoal(ctx, tile) end
    ctx.turnsOn = function(walls, pos, gone) return turnsOn(ctx, walls, pos, gone) end
    -- the tiles `u` may end a move on this decision (none for a unit that cannot act): the march
    -- record's scan of whether any is nearer a goal (Planner.marchRecord)
    ctx.moveTiles = function(u)
        for _, t in ipairs(ctx.actors) do
            if t.id == u.id then return endTiles(ctx, u) end
        end
        return {}
    end
    ctx.pending = opts and opts.pending
    ctx.loads = loadsOf(ctx)
    ctx.owedRecruits = opts and opts.owedRecruits   -- a set of charIds (botrun's owed), Goals.scriptedCloses'
    ctx.recruits, ctx.recruitTalkers, ctx.pendingRecruits, ctx.looseRecruits, ctx.recruitUnlocks =
        recruitsOf(ctx)
    -- the doors memory says bring reds, still shut, and whether their strikers stand ready
    -- (#766); not in the planner's re-listing past a change (opts.only), whose ctx it never
    -- reads: the plan's forfeit reads the board's own
    if not (opts and opts.only) then closerThreats(ctx) end
    ctx.releases = not (opts and opts.only) and M.urgentFirst(releasesOf(ctx)) or {}
    ctx.jobRefuses = function(u, g) return jobRefuses(ctx, u, g) end
    -- each unit's way to the objective, for the goals (goals.lua)
    ctx.objectiveTile = function(u) return objectiveTile(ctx, u, sight.objective) end
    -- each unit's own goal as its march reads it (goalFor): a job, a healer's wounded ally
    -- (M.healGoal) or the objective; the planner's progress measures each unit's way to it
    ctx.goalOf = function(u) return goalFor(ctx, u, sight.objective) end
    -- A unit sent where it has had no step nearer since an earlier turn is sent again,
    -- elsewhere or to the objective (FR-016): a goal it cannot step toward would hold it in
    -- place for good. One turn blocked is only a unit in the way, so it holds that turn: re-
    -- sending at once handed a tile between units (ch02's (12,3), which `sent` was made to
    -- stop). opts.stuck (botrun's memory, the last plan's `stuck`) holds each blocked goal and
    -- the turn it was first found blocked; each is tested again here, and kept while it still
    -- is, so a bar lifts once the way opens. ctx.stuck is the record to carry on.
    local turn, byId = board.turn or 0, {}
    for _, u in ipairs(ctx.blues) do byId[u.id] = u end
    local actor = {}
    for _, u in ipairs(ctx.actors) do actor[u.id] = true end
    ctx.stuck = {}
    for k, e in pairs(opts and opts.stuck or {}) do
        local u = byId[e.id]
        -- a unit that has acted keeps its record until it can move again
        if u and (not actor[u.id] or not stepsToward(ctx, u, e)) then ctx.stuck[k] = e end
    end
    local barred, out = {}, nil
    for _ = 0, #ctx.actors do
        for k, e in pairs(ctx.stuck) do
            if e.since < turn then barred[k] = true end
        end
        local before = ctx.exploreGoal
        exploring(ctx, opts and opts.sent, barred, opts and opts.tried)
        out = propose(ctx, out, before)
        local more = false
        for _, c in ipairs(out) do
            local g = ctx.exploreGoal[c.unit.id]
            local k = g and goalKey(c.unit.id, g)
            if g and not stepsToward(ctx, c.unit, g) then
                ctx.stuck[k] = ctx.stuck[k] or { id = c.unit.id, x = g.x, y = g.y, since = turn }
                more = more or (ctx.stuck[k].since < turn and not barred[k])
            end
        end
        if not more then break end
    end
    return out, ctx
end

-- prep.lua: claims and the prep screen's shopping (#327 split). Its names are Bot's too
local Prep = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/prep.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "prep.lua"))
for k, v in pairs(Prep) do M[k] = v end

return M
